// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#pragma once

#include <QObject>
#include <QQmlEngine>
#include <QThread>
#include <QUrl>

class BufferWorker;

// Reads a media server's video ahead of what plays, so a short pause at the server, such as a busy
// hard disk, doesn't pause the picture. The player loads a local address instead of the server's;
// behind it, the video is fetched ahead into a temporary file in the cache folder, and parts long
// played are given back to the disk. Qt's player reads only a few seconds ahead and has no setting
// for more.
class StreamBuffer : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    // The length of what plays, in milliseconds, for working out how many bytes a second of it is
    Q_PROPERTY(qint64 duration READ duration WRITE setDuration NOTIFY durationChanged)
    // Seconds of video fetched ahead of what plays
    Q_PROPERTY(double secondsAhead READ secondsAhead NOTIFY statusChanged)
    // Whether everything up to the end is fetched
    Q_PROPERTY(bool atEnd READ atEnd NOTIFY statusChanged)
    // Whether the player is waiting for data that isn't fetched yet
    Q_PROPERTY(bool starving READ starving NOTIFY statusChanged)

public:
    explicit StreamBuffer(QObject *parent = nullptr);
    ~StreamBuffer() override;

    // The local address to play the server's address from, reading the given seconds ahead. The same
    // address with the same video goes on with what is fetched; another video starts afresh
    Q_INVOKABLE QUrl proxy(const QUrl &remote, int seconds);
    // Stops fetching and removes the temporary file
    Q_INVOKABLE void stop();
    // Whether the given seconds are fetched ahead, or everything to the end
    Q_INVOKABLE bool hasSeconds(double seconds) const;

    qint64 duration() const;
    void setDuration(qint64 duration);
    double secondsAhead() const;
    bool atEnd() const;
    bool starving() const;

Q_SIGNALS:
    void durationChanged();
    void statusChanged();

private:
    void onStatus(quint64 id, qint64 bytesAhead, bool atEnd, bool starving, qint64 total);
    double bytesPerSecond() const;
    void updateAhead();

    QThread m_thread;
    BufferWorker *m_worker = nullptr;
    quint16 m_port = 0;
    quint64 m_id = 0;
    QUrl m_remote;
    int m_seconds = 0;
    qint64 m_duration = 0;
    qint64 m_total = -1;
    qint64 m_bytesAhead = 0;
    bool m_atEnd = false;
    bool m_starving = false;
};
