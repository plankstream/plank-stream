// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "streambuffer.h"

#include <QDir>
#include <QHostAddress>
#include <QMap>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QPointer>
#include <QStandardPaths>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryFile>
#include <QTimer>

#include <algorithm>
#include <fcntl.h>
#include <linux/falloc.h>
#include <memory>
#include <utility>
#include <unistd.h>

using namespace Qt::StringLiterals;

namespace
{
// Before the length is known, a guess at how many bytes a second of video is: 20 Mbit/s
constexpr double guessedBytesPerSecond = 2.5e6;
// What is kept behind what plays, for a short jump back
constexpr qint64 keptBehind = 64 * 1024 * 1024;
// A jump forward this close to what is being fetched waits for it rather than asking again
constexpr qint64 nearJump = 4 * 1024 * 1024;
// The most read from the server or sent to the player in one go
constexpr qint64 chunk = 256 * 1024;
// The most waiting to be sent to the player, so a paused player isn't sent the whole buffer
constexpr qint64 socketQueue = 1024 * 1024;

QString bufferFolder()
{
    return QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + u"/buffer"_s;
}
}

// Runs in its own thread: the local server the player reads from, and the fetching from the media server
class BufferWorker : public QObject
{
    Q_OBJECT

public:
    quint16 start()
    {
        // Files left by a run that didn't end properly
        QDir folder(bufferFolder());
        for (const QString &name : folder.entryList({u"stream-*"_s}, QDir::Files)) {
            folder.remove(name);
        }
        folder.mkpath(u"."_s);

        m_network = new QNetworkAccessManager(this);
        m_server = new QTcpServer(this);
        connect(m_server, &QTcpServer::newConnection, this, &BufferWorker::onNewConnection);
        m_server->listen(QHostAddress::LocalHost, 0);

        m_statusTimer = new QTimer(this);
        m_statusTimer->setInterval(250);
        m_statusTimer->setSingleShot(true);
        connect(m_statusTimer, &QTimer::timeout, this, &BufferWorker::sendStatus);

        m_retryTimer = new QTimer(this);
        m_retryTimer->setSingleShot(true);
        connect(m_retryTimer, &QTimer::timeout, this, &BufferWorker::schedule);
        return m_server->serverPort();
    }

    void open(quint64 id, const QUrl &remote, qint64 ahead)
    {
        close();
        m_id = id;
        m_remote = remote;
        m_ahead = ahead;
        m_file = std::make_unique<QTemporaryFile>(bufferFolder() + u"/stream-XXXXXX"_s);
        if (!m_file->open()) {
            qWarning() << "Plank Stream: can't make a buffer file in" << bufferFolder();
            m_file.reset();
        }
        // Start fetching at once, while the player gets going
        schedule();
    }

    void setAhead(qint64 ahead)
    {
        m_ahead = ahead;
        schedule();
    }

    void close()
    {
        stopFetching();
        const QList<Client *> clients = std::exchange(m_clients, {});
        for (Client *client : clients) {
            client->socket->disconnect(this);
            client->socket->abort();
            client->socket->deleteLater();
            delete client;
        }
        m_have.clear();
        m_file.reset();
        m_total = -1;
        m_contentType.clear();
        m_lastPos = 0;
        m_retries = 0;
        m_retryTimer->stop();
        m_id = 0;
    }

Q_SIGNALS:
    void status(quint64 id, qint64 bytesAhead, bool atEnd, bool starving, qint64 total);

private:
    struct Client {
        QTcpSocket *socket = nullptr;
        QByteArray request;
        bool answered = false;
        bool wantsRange = false;
        qint64 pos = 0;
        qint64 last = -1; // the last byte asked for, or -1 for to the end
    };

    // Where the bytes from pos onwards stop being fetched; pos itself when it isn't
    qint64 coveredEnd(qint64 pos) const
    {
        auto it = m_have.upperBound(pos);
        if (it == m_have.begin()) {
            return pos;
        }
        --it;
        return it.value() > pos ? it.value() : pos;
    }

    void addCovered(qint64 start, qint64 end)
    {
        auto it = m_have.upperBound(start);
        if (it != m_have.begin()) {
            auto before = std::prev(it);
            if (before.value() >= start) {
                start = before.key();
                end = std::max(end, before.value());
                it = m_have.erase(before);
            }
        }
        while (it != m_have.end() && it.key() <= end) {
            end = std::max(end, it.value());
            it = m_have.erase(it);
        }
        m_have.insert(start, end);
    }

    // Gives back to the disk what is far behind or far ahead of what plays
    void prune(qint64 pos)
    {
        const qint64 low = pos - keptBehind;
        const qint64 high = pos + m_ahead + keptBehind;
        QMap<qint64, qint64> kept;
        for (auto it = m_have.cbegin(); it != m_have.cend(); ++it) {
            const qint64 start = it.key();
            const qint64 end = it.value();
            if (end <= low || start >= high) {
                punch(start, end);
                continue;
            }
            const qint64 keepStart = std::max(start, low);
            const qint64 keepEnd = std::min(end, high);
            if (keepStart > start) {
                punch(start, keepStart);
            }
            if (keepEnd < end) {
                punch(keepEnd, end);
            }
            if (keepEnd > keepStart) {
                kept.insert(keepStart, keepEnd);
            }
        }
        m_have = kept;
    }

    void punch(qint64 start, qint64 end)
    {
        if (m_file && end > start) {
            fallocate(m_file->handle(), FALLOC_FL_PUNCH_HOLE | FALLOC_FL_KEEP_SIZE, start, end - start);
        }
    }

    Client *activeClient() const
    {
        return m_clients.isEmpty() ? nullptr : m_clients.last();
    }

    qint64 playPos() const
    {
        const Client *client = activeClient();
        return client && client->answered ? client->pos : m_lastPos;
    }

    void stopFetching()
    {
        if (m_reply) {
            QNetworkReply *reply = m_reply;
            m_reply = nullptr;
            reply->disconnect(this);
            reply->abort();
            reply->deleteLater();
        }
    }

    void startFetching(qint64 from)
    {
        stopFetching();
        QNetworkRequest request(m_remote);
        request.setRawHeader("Range", "bytes=" + QByteArray::number(from) + '-');
        request.setTransferTimeout(30000);
        m_reply = m_network->get(request);
        m_reply->setReadBufferSize(socketQueue);
        m_upPos = from;
        m_skip = 0;
        m_headersSeen = false;
        connect(m_reply, &QNetworkReply::metaDataChanged, this, &BufferWorker::readReply);
        connect(m_reply, &QNetworkReply::readyRead, this, &BufferWorker::readReply);
        connect(m_reply, &QNetworkReply::finished, this, &BufferWorker::replyFinished);
    }

    // Decides whether to fetch, from where, or to wait for the player to catch up
    void schedule()
    {
        if (m_id == 0 || !m_file) {
            return;
        }
        const qint64 pos = playPos();
        prune(pos);
        const qint64 need = coveredEnd(pos);
        if (m_total >= 0 && need >= m_total) {
            stopFetching();
            queueStatus();
            return;
        }
        if (m_reply) {
            // Fetching goes on when it continues what's fetched, or is just behind where the player jumped
            const bool continues = m_upPos == need || (m_upPos < pos && pos - m_upPos < nearJump && need == pos);
            if (!continues) {
                startFetching(need);
            }
        } else if (need - pos < m_ahead && !m_retryTimer->isActive()) {
            startFetching(need);
        }
        readReply();
        queueStatus();
    }

    bool seeHeaders()
    {
        if (m_headersSeen) {
            return true;
        }
        const int code = m_reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (code == 0) {
            return false;
        }
        m_headersSeen = true;
        if (code == 206) {
            const QByteArray range = m_reply->rawHeader("Content-Range");
            const qsizetype slash = range.lastIndexOf('/');
            if (slash >= 0) {
                bool ok = false;
                const qint64 total = range.mid(slash + 1).toLongLong(&ok);
                if (ok) {
                    m_total = total;
                }
            }
        } else if (code == 200) {
            // The server sent the whole file, not the part asked for
            m_total = m_reply->header(QNetworkRequest::ContentLengthHeader).toLongLong();
            m_skip = m_upPos;
            if (m_total <= 0) {
                m_total = -1;
            }
        }
        if (m_contentType.isEmpty()) {
            m_contentType = m_reply->header(QNetworkRequest::ContentTypeHeader).toByteArray();
        }
        if (m_total >= 0 && m_file) {
            m_file->resize(m_total);
        }
        answerWaiting();
        return true;
    }

    void readReply()
    {
        if (!m_reply || !seeHeaders()) {
            return;
        }
        QByteArray buffer;
        while (m_reply && m_reply->bytesAvailable() > 0) {
            const qint64 pos = playPos();
            if (coveredEnd(pos) - pos >= m_ahead && m_upPos >= pos) {
                break; // enough ahead; the server waits until the player catches up
            }
            buffer = m_reply->read(chunk);
            if (buffer.isEmpty()) {
                break;
            }
            if (m_skip > 0) {
                const qint64 drop = std::min<qint64>(m_skip, buffer.size());
                m_skip -= drop;
                buffer.remove(0, drop);
                if (buffer.isEmpty()) {
                    continue;
                }
            }
            const qint64 written = pwrite(m_file->handle(), buffer.constData(), buffer.size(), m_upPos);
            if (written <= 0) {
                qWarning() << "Plank Stream: can't write the buffer file";
                stopFetching();
                break;
            }
            addCovered(m_upPos, m_upPos + written);
            m_upPos += written;
            m_retries = 0;
            sendToClients();
        }
        queueStatus();
    }

    void replyFinished()
    {
        QNetworkReply *reply = m_reply;
        if (!reply) {
            return;
        }
        // What is left in it still counts, unless enough is fetched; then it is asked for again later
        readReply();
        if (m_reply != reply) {
            return;
        }
        const bool failed = reply->error() != QNetworkReply::NoError;
        const bool unread = reply->bytesAvailable() > 0;
        m_reply = nullptr;
        reply->deleteLater();
        if (failed && !unread) {
            qWarning() << "Plank Stream: fetching from the server stopped:" << reply->errorString();
            if (++m_retries > 10) {
                return;
            }
            m_retryTimer->start(1000);
            return;
        }
        schedule();
    }

    void onNewConnection()
    {
        while (QTcpSocket *socket = m_server->nextPendingConnection()) {
            auto *client = new Client;
            client->socket = socket;
            m_clients.append(client);
            connect(socket, &QTcpSocket::readyRead, this, [this, client] {
                readRequest(client);
            });
            connect(socket, &QTcpSocket::bytesWritten, this, [this, client] {
                send(client);
            });
            connect(socket, &QTcpSocket::disconnected, this, [this, client] {
                dropClient(client);
            });
        }
    }

    void dropClient(Client *client)
    {
        if (!m_clients.contains(client)) {
            return;
        }
        if (client->answered && client == activeClient()) {
            m_lastPos = client->pos;
        }
        m_clients.removeOne(client);
        client->socket->disconnect(this);
        client->socket->deleteLater();
        delete client;
        queueStatus();
    }

    void readRequest(Client *client)
    {
        if (client->answered) {
            client->socket->readAll();
            return;
        }
        client->request += client->socket->readAll();
        if (!client->request.contains("\r\n\r\n")) {
            if (client->request.size() > 16384) {
                client->socket->abort();
            }
            return;
        }
        const QList<QByteArray> lines = client->request.split('\n');
        const QList<QByteArray> first = lines.value(0).trimmed().split(' ');
        const QByteArray path = first.value(1);
        if (first.value(0) != "GET" || path != "/stream/" + QByteArray::number(m_id)) {
            client->socket->write("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
            client->socket->disconnectFromHost();
            return;
        }
        for (const QByteArray &line : lines) {
            if (line.toLower().startsWith("range:")) {
                const QByteArray value = line.mid(6).trimmed();
                if (value.startsWith("bytes=")) {
                    const QList<QByteArray> ends = value.mid(6).split('-');
                    client->wantsRange = true;
                    client->pos = ends.value(0).toLongLong();
                    const QByteArray last = ends.value(1).trimmed();
                    client->last = last.isEmpty() ? -1 : last.toLongLong();
                }
            }
        }
        // The newest request is what plays now
        m_clients.removeOne(client);
        m_clients.append(client);
        if (m_total >= 0) {
            answer(client);
        }
        schedule();
    }

    void answerWaiting()
    {
        for (Client *client : std::as_const(m_clients)) {
            if (!client->answered && client->request.contains("\r\n\r\n")) {
                answer(client);
            }
        }
    }

    void answer(Client *client)
    {
        client->answered = true;
        const QByteArray type = m_contentType.isEmpty() ? QByteArrayLiteral("application/octet-stream") : m_contentType;
        if (client->pos >= m_total) {
            client->socket->write("HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */" + QByteArray::number(m_total)
                                  + "\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
            client->socket->disconnectFromHost();
            return;
        }
        if (client->last < 0 || client->last >= m_total) {
            client->last = m_total - 1;
        }
        QByteArray head;
        if (client->wantsRange) {
            head = "HTTP/1.1 206 Partial Content\r\nContent-Range: bytes " + QByteArray::number(client->pos) + '-' + QByteArray::number(client->last) + '/'
                + QByteArray::number(m_total) + "\r\n";
        } else {
            head = "HTTP/1.1 200 OK\r\n";
        }
        head += "Content-Type: " + type + "\r\nContent-Length: " + QByteArray::number(client->last - client->pos + 1)
            + "\r\nAccept-Ranges: bytes\r\nConnection: close\r\n\r\n";
        client->socket->write(head);
        send(client);
    }

    void sendToClients()
    {
        for (Client *client : std::as_const(m_clients)) {
            send(client);
        }
    }

    void send(Client *client)
    {
        if (!client->answered || !m_file || !m_clients.contains(client)) {
            return;
        }
        bool moved = false;
        while (client->pos <= client->last && client->socket->bytesToWrite() < socketQueue) {
            const qint64 available = std::min(coveredEnd(client->pos), client->last + 1) - client->pos;
            if (available <= 0) {
                break;
            }
            QByteArray data(std::min(available, chunk), Qt::Uninitialized);
            const qint64 got = pread(m_file->handle(), data.data(), data.size(), client->pos);
            if (got <= 0) {
                break;
            }
            client->socket->write(data.constData(), got);
            client->pos += got;
            moved = true;
        }
        if (client->pos > client->last && client->socket->bytesToWrite() == 0) {
            client->socket->disconnectFromHost();
        }
        if (moved && client == activeClient()) {
            // The player took some; fetch on
            QMetaObject::invokeMethod(this, &BufferWorker::schedule, Qt::QueuedConnection);
        }
        queueStatus();
    }

    void queueStatus()
    {
        if (!m_statusTimer->isActive()) {
            m_statusTimer->start();
        }
    }

    void sendStatus()
    {
        if (m_id == 0) {
            return;
        }
        const qint64 pos = playPos();
        const qint64 end = coveredEnd(pos);
        const Client *client = activeClient();
        const bool starving = client && client->answered && client->pos <= client->last && end <= client->pos && client->socket->bytesToWrite() == 0;
        Q_EMIT status(m_id, end - pos, m_total >= 0 && end >= m_total, starving, m_total);
    }

    QNetworkAccessManager *m_network = nullptr;
    QTcpServer *m_server = nullptr;
    QTimer *m_statusTimer = nullptr;
    QTimer *m_retryTimer = nullptr;
    QList<Client *> m_clients;
    std::unique_ptr<QTemporaryFile> m_file;
    QMap<qint64, qint64> m_have; // fetched parts, start to end
    QPointer<QNetworkReply> m_reply;
    QUrl m_remote;
    QByteArray m_contentType;
    quint64 m_id = 0;
    qint64 m_ahead = 0;
    qint64 m_total = -1;
    qint64 m_upPos = 0;
    qint64 m_skip = 0;
    qint64 m_lastPos = 0;
    int m_retries = 0;
    bool m_headersSeen = false;
};

StreamBuffer::StreamBuffer(QObject *parent)
    : QObject(parent)
{
    m_worker = new BufferWorker;
    m_worker->moveToThread(&m_thread);
    connect(&m_thread, &QThread::finished, m_worker, &QObject::deleteLater);
    connect(m_worker, &BufferWorker::status, this, &StreamBuffer::onStatus);
    m_thread.setObjectName(u"StreamBuffer"_s);
    m_thread.start();
    QMetaObject::invokeMethod(
        m_worker,
        [worker = m_worker] {
            return worker->start();
        },
        Qt::BlockingQueuedConnection,
        &m_port);
}

StreamBuffer::~StreamBuffer()
{
    QMetaObject::invokeMethod(m_worker, &BufferWorker::close, Qt::BlockingQueuedConnection);
    m_thread.quit();
    m_thread.wait();
}

QUrl StreamBuffer::proxy(const QUrl &remote, int seconds)
{
    if (m_port == 0 || remote.isEmpty()) {
        return remote;
    }
    const QUrl local(u"http://127.0.0.1:%1/stream/%2"_s.arg(m_port).arg(m_id));
    if (m_id != 0 && remote == m_remote) {
        if (seconds != m_seconds) {
            m_seconds = seconds;
            updateAhead();
        }
        return local;
    }
    ++m_id;
    m_remote = remote;
    m_seconds = seconds;
    m_total = -1;
    m_bytesAhead = 0;
    m_atEnd = false;
    m_starving = false;
    m_duration = 0;
    Q_EMIT durationChanged();
    Q_EMIT statusChanged();
    const qint64 ahead = std::clamp<qint64>(qint64(seconds * guessedBytesPerSecond), 8 << 20, qint64(4) << 30);
    QMetaObject::invokeMethod(m_worker, [worker = m_worker, id = m_id, remote, ahead] {
        worker->open(id, remote, ahead);
    });
    return QUrl(u"http://127.0.0.1:%1/stream/%2"_s.arg(m_port).arg(m_id));
}

void StreamBuffer::stop()
{
    if (m_remote.isEmpty()) {
        return;
    }
    m_remote.clear();
    QMetaObject::invokeMethod(m_worker, &BufferWorker::close);
}

bool StreamBuffer::hasSeconds(double seconds) const
{
    return m_atEnd || secondsAhead() >= seconds;
}

qint64 StreamBuffer::duration() const
{
    return m_duration;
}

void StreamBuffer::setDuration(qint64 duration)
{
    if (duration == m_duration) {
        return;
    }
    m_duration = duration;
    Q_EMIT durationChanged();
    updateAhead();
    Q_EMIT statusChanged();
}

double StreamBuffer::bytesPerSecond() const
{
    if (m_total > 0 && m_duration > 0) {
        return std::max(1.0, m_total / (m_duration / 1000.0));
    }
    return guessedBytesPerSecond;
}

void StreamBuffer::updateAhead()
{
    if (m_remote.isEmpty()) {
        return;
    }
    const qint64 ahead = std::clamp<qint64>(qint64(m_seconds * bytesPerSecond()), 8 << 20, qint64(4) << 30);
    QMetaObject::invokeMethod(m_worker, [worker = m_worker, ahead] {
        worker->setAhead(ahead);
    });
}

double StreamBuffer::secondsAhead() const
{
    return m_bytesAhead / bytesPerSecond();
}

bool StreamBuffer::atEnd() const
{
    return m_atEnd;
}

bool StreamBuffer::starving() const
{
    return m_starving;
}

void StreamBuffer::onStatus(quint64 id, qint64 bytesAhead, bool atEnd, bool starving, qint64 total)
{
    if (id != m_id || m_remote.isEmpty()) {
        return;
    }
    const bool totalChanged = total != m_total;
    m_total = total;
    m_bytesAhead = bytesAhead;
    m_atEnd = atEnd;
    m_starving = starving;
    if (totalChanged) {
        updateAhead();
    }
    Q_EMIT statusChanged();
}

#include "streambuffer.moc"
