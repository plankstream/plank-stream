// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "mediacontrols.h"

#include <QCryptographicHash>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QGuiApplication>
#include <QUrlQuery>

namespace
{
const QString objectPath = QStringLiteral("/org/mpris/MediaPlayer2");
const QString playerInterface = QStringLiteral("org.mpris.MediaPlayer2.Player");
}

MediaControls::MediaControls(QObject *parent)
    : QObject(parent)
{
    new MprisRootAdaptor(this);
    new MprisPlayerAdaptor(this);

    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected() || !bus.registerObject(objectPath, this)) {
        return;
    }
    // A second copy of the app takes a name of its own, as MPRIS asks
    const QString name = QStringLiteral("org.mpris.MediaPlayer2.plankstream");
    if (bus.registerService(name)) {
        m_service = name;
    } else {
        const QString instance = name + QStringLiteral(".instance") + QString::number(QCoreApplication::applicationPid());
        if (bus.registerService(instance)) {
            m_service = instance;
        }
    }
}

MediaControls::~MediaControls()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!m_service.isEmpty()) {
        bus.unregisterService(m_service);
    }
    bus.unregisterObject(objectPath);
}

void MediaControls::setStatus(const QString &status)
{
    if (m_status == status) {
        return;
    }
    m_status = status;
    Q_EMIT statusChanged();
    announcePlayer({QStringLiteral("PlaybackStatus")});
}

void MediaControls::setTitle(const QString &title)
{
    if (m_title == title) {
        return;
    }
    m_title = title;
    Q_EMIT metadataChanged();
    announcePlayer({QStringLiteral("Metadata")});
}

void MediaControls::setArtist(const QString &artist)
{
    if (m_artist == artist) {
        return;
    }
    m_artist = artist;
    Q_EMIT metadataChanged();
    announcePlayer({QStringLiteral("Metadata")});
}

void MediaControls::setArtUrl(const QUrl &url)
{
    if (m_artUrl == url) {
        return;
    }
    m_artUrl = url;
    Q_EMIT metadataChanged();
    announcePlayer({QStringLiteral("Metadata")});
}

void MediaControls::setSource(const QUrl &source)
{
    if (m_source == source) {
        return;
    }
    m_source = source;
    Q_EMIT metadataChanged();
    announcePlayer({QStringLiteral("Metadata")});
}

void MediaControls::setLength(qint64 length)
{
    if (m_length == length) {
        return;
    }
    m_length = length;
    Q_EMIT metadataChanged();
    announcePlayer({QStringLiteral("Metadata")});
}

void MediaControls::setCanGoNext(bool can)
{
    if (m_canGoNext == can) {
        return;
    }
    m_canGoNext = can;
    Q_EMIT capabilitiesChanged();
    announcePlayer({QStringLiteral("CanGoNext")});
}

void MediaControls::setCanGoPrevious(bool can)
{
    if (m_canGoPrevious == can) {
        return;
    }
    m_canGoPrevious = can;
    Q_EMIT capabilitiesChanged();
    announcePlayer({QStringLiteral("CanGoPrevious")});
}

void MediaControls::setCanSeek(bool can)
{
    if (m_canSeek == can) {
        return;
    }
    m_canSeek = can;
    Q_EMIT capabilitiesChanged();
    announcePlayer({QStringLiteral("CanSeek")});
}

QDBusObjectPath MediaControls::trackId() const
{
    if (m_source.isEmpty()) {
        return QDBusObjectPath(QStringLiteral("/org/mpris/MediaPlayer2/TrackList/NoTrack"));
    }
    const QByteArray hash = QCryptographicHash::hash(m_source.toEncoded(), QCryptographicHash::Sha1).toHex();
    return QDBusObjectPath(QStringLiteral("/io/github/plankstream/track/t") + QString::fromLatin1(hash));
}

QVariantMap MediaControls::metadata() const
{
    QVariantMap map;
    map.insert(QStringLiteral("mpris:trackid"), QVariant::fromValue(trackId()));
    if (m_length > 0) {
        map.insert(QStringLiteral("mpris:length"), qlonglong(m_length * 1000));
    }
    if (!m_title.isEmpty()) {
        map.insert(QStringLiteral("xesam:title"), m_title);
    }
    if (!m_artist.isEmpty()) {
        map.insert(QStringLiteral("xesam:artist"), QStringList{m_artist});
    }
    // Only pictures the desktop can open itself; the app's own image:// addresses mean nothing elsewhere
    const QString scheme = m_artUrl.scheme();
    if (scheme == QLatin1String("file") || scheme == QLatin1String("http") || scheme == QLatin1String("https")) {
        // Without a media server's sign-in, which every app on the bus would see; its pictures load without one
        QUrl art = m_artUrl;
        QUrlQuery query(art);
        query.removeAllQueryItems(QStringLiteral("ApiKey"));
        query.removeAllQueryItems(QStringLiteral("api_key"));
        art.setQuery(query);
        map.insert(QStringLiteral("mpris:artUrl"), art.toString());
    }
    return map;
}

void MediaControls::seeked(qint64 position)
{
    m_position = position;
    Q_EMIT positionChanged();
    Q_EMIT seekedOnBus(qlonglong(position * 1000));
}

void MediaControls::announcePlayer(const QStringList &names)
{
    MprisPlayerAdaptor *adaptor = findChild<MprisPlayerAdaptor *>();
    QVariantMap changed;
    for (const QString &name : names) {
        changed.insert(name, adaptor->property(name.toLatin1().constData()));
    }
    announce(playerInterface, changed);
}

void MediaControls::announce(const QString &interface, const QVariantMap &changed)
{
    if (m_service.isEmpty()) {
        return;
    }
    QDBusMessage signal = QDBusMessage::createSignal(objectPath, QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("PropertiesChanged"));
    signal << interface << changed << QStringList();
    QDBusConnection::sessionBus().send(signal);
}

MprisRootAdaptor::MprisRootAdaptor(MediaControls *controls)
    : QDBusAbstractAdaptor(controls)
    , m_controls(controls)
{
}

QString MprisRootAdaptor::identity() const
{
    return QGuiApplication::applicationDisplayName();
}

QString MprisRootAdaptor::desktopEntry() const
{
    return QGuiApplication::desktopFileName();
}

void MprisRootAdaptor::Raise()
{
    Q_EMIT m_controls->raiseRequested();
}

void MprisRootAdaptor::Quit()
{
    Q_EMIT m_controls->quitRequested();
}

MprisPlayerAdaptor::MprisPlayerAdaptor(MediaControls *controls)
    : QDBusAbstractAdaptor(controls)
    , m_controls(controls)
{
    connect(controls, &MediaControls::seekedOnBus, this, &MprisPlayerAdaptor::Seeked);
}

void MprisPlayerAdaptor::Play()
{
    Q_EMIT m_controls->playRequested();
}

void MprisPlayerAdaptor::Pause()
{
    Q_EMIT m_controls->pauseRequested();
}

void MprisPlayerAdaptor::PlayPause()
{
    Q_EMIT m_controls->playPauseRequested();
}

void MprisPlayerAdaptor::Stop()
{
    Q_EMIT m_controls->stopRequested();
}

void MprisPlayerAdaptor::Next()
{
    if (m_controls->canGoNext()) {
        Q_EMIT m_controls->nextRequested();
    }
}

void MprisPlayerAdaptor::Previous()
{
    if (m_controls->canGoPrevious()) {
        Q_EMIT m_controls->previousRequested();
    }
}

void MprisPlayerAdaptor::Seek(qlonglong offset)
{
    if (m_controls->canSeek()) {
        Q_EMIT m_controls->seekRequested(offset / 1000);
    }
}

void MprisPlayerAdaptor::SetPosition(const QDBusObjectPath &trackId, qlonglong position)
{
    // Ignored when it's for something that no longer plays, as MPRIS asks
    if (!m_controls->canSeek() || trackId != m_controls->trackId() || position < 0 || position > m_controls->length() * 1000) {
        return;
    }
    Q_EMIT m_controls->positionRequested(position / 1000);
}

void MprisPlayerAdaptor::OpenUri(const QString &uri)
{
    Q_UNUSED(uri)
}
