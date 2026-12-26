// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#pragma once

#include <QDBusAbstractAdaptor>
#include <QDBusObjectPath>
#include <QObject>
#include <QQmlEngine>
#include <QUrl>
#include <QVariantMap>

// Offers what plays to the desktop's media controls (MPRIS), so media keys, KDE Connect, the panel's
// media player and other apps can see it and play, pause or skip it. It's on the session bus while it
// exists, so the player page makes one while it's open.
class MediaControls : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    // "Playing", "Paused" or "Stopped"
    Q_PROPERTY(QString status MEMBER m_status WRITE setStatus NOTIFY statusChanged)
    Q_PROPERTY(QString title MEMBER m_title WRITE setTitle NOTIFY metadataChanged)
    Q_PROPERTY(QString artist MEMBER m_artist WRITE setArtist NOTIFY metadataChanged)
    Q_PROPERTY(QUrl artUrl MEMBER m_artUrl WRITE setArtUrl NOTIFY metadataChanged)
    // What plays, as an id for the desktop
    Q_PROPERTY(QUrl source MEMBER m_source WRITE setSource NOTIFY metadataChanged)
    // Length and where playback is, in milliseconds
    Q_PROPERTY(qint64 length MEMBER m_length WRITE setLength NOTIFY metadataChanged)
    Q_PROPERTY(qint64 position MEMBER m_position NOTIFY positionChanged)
    Q_PROPERTY(bool canGoNext MEMBER m_canGoNext WRITE setCanGoNext NOTIFY capabilitiesChanged)
    Q_PROPERTY(bool canGoPrevious MEMBER m_canGoPrevious WRITE setCanGoPrevious NOTIFY capabilitiesChanged)
    Q_PROPERTY(bool canSeek MEMBER m_canSeek WRITE setCanSeek NOTIFY capabilitiesChanged)

public:
    explicit MediaControls(QObject *parent = nullptr);
    ~MediaControls() override;

    void setStatus(const QString &status);
    void setTitle(const QString &title);
    void setArtist(const QString &artist);
    void setArtUrl(const QUrl &url);
    void setSource(const QUrl &source);
    void setLength(qint64 length);
    void setCanGoNext(bool can);
    void setCanGoPrevious(bool can);
    void setCanSeek(bool can);

    // For the adaptors
    QString status() const { return m_status; }
    qint64 position() const { return m_position; }
    qint64 length() const { return m_length; }
    bool canGoNext() const { return m_canGoNext; }
    bool canGoPrevious() const { return m_canGoPrevious; }
    bool canSeek() const { return m_canSeek; }
    QVariantMap metadata() const;
    QDBusObjectPath trackId() const;

    // Tells the desktop playback jumped, as it works out the position between jumps by itself
    Q_INVOKABLE void seeked(qint64 position);

Q_SIGNALS:
    void statusChanged();
    void metadataChanged();
    void positionChanged();
    void capabilitiesChanged();

    // What the desktop asks for
    void playRequested();
    void pauseRequested();
    void playPauseRequested();
    void stopRequested();
    void nextRequested();
    void previousRequested();
    // By an offset, or to a place, in milliseconds
    void seekRequested(qint64 offset);
    void positionRequested(qint64 position);
    void raiseRequested();
    void quitRequested();

    // For the adaptors
    void seekedOnBus(qlonglong position);

private:
    void announce(const QString &interface, const QVariantMap &changed);
    void announcePlayer(const QStringList &names);

    QString m_status = QStringLiteral("Stopped");
    QString m_title;
    QString m_artist;
    QUrl m_artUrl;
    QUrl m_source;
    qint64 m_length = 0;
    qint64 m_position = 0;
    bool m_canGoNext = false;
    bool m_canGoPrevious = false;
    bool m_canSeek = false;
    QString m_service;
};

// org.mpris.MediaPlayer2
class MprisRootAdaptor : public QDBusAbstractAdaptor
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.mpris.MediaPlayer2")
    Q_PROPERTY(bool CanQuit READ canQuit)
    Q_PROPERTY(bool CanRaise READ canRaise)
    Q_PROPERTY(bool HasTrackList READ hasTrackList)
    Q_PROPERTY(QString Identity READ identity)
    Q_PROPERTY(QString DesktopEntry READ desktopEntry)
    Q_PROPERTY(QStringList SupportedUriSchemes READ supportedUriSchemes)
    Q_PROPERTY(QStringList SupportedMimeTypes READ supportedMimeTypes)

public:
    explicit MprisRootAdaptor(MediaControls *controls);

    bool canQuit() const { return true; }
    bool canRaise() const { return true; }
    bool hasTrackList() const { return false; }
    QString identity() const;
    QString desktopEntry() const;
    QStringList supportedUriSchemes() const { return {}; }
    QStringList supportedMimeTypes() const { return {}; }

public Q_SLOTS:
    void Raise();
    void Quit();

private:
    MediaControls *m_controls;
};

// org.mpris.MediaPlayer2.Player
class MprisPlayerAdaptor : public QDBusAbstractAdaptor
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.mpris.MediaPlayer2.Player")
    Q_PROPERTY(QString PlaybackStatus READ playbackStatus)
    Q_PROPERTY(QString LoopStatus READ loopStatus)
    Q_PROPERTY(double Rate READ rate)
    Q_PROPERTY(bool Shuffle READ shuffle)
    Q_PROPERTY(QVariantMap Metadata READ metadata)
    Q_PROPERTY(double Volume READ volume)
    Q_PROPERTY(qlonglong Position READ position)
    Q_PROPERTY(double MinimumRate READ rate)
    Q_PROPERTY(double MaximumRate READ rate)
    Q_PROPERTY(bool CanGoNext READ canGoNext)
    Q_PROPERTY(bool CanGoPrevious READ canGoPrevious)
    Q_PROPERTY(bool CanPlay READ canControl)
    Q_PROPERTY(bool CanPause READ canControl)
    Q_PROPERTY(bool CanSeek READ canSeek)
    Q_PROPERTY(bool CanControl READ canControl)

public:
    explicit MprisPlayerAdaptor(MediaControls *controls);

    QString playbackStatus() const { return m_controls->status(); }
    QString loopStatus() const { return QStringLiteral("None"); }
    double rate() const { return 1.0; }
    bool shuffle() const { return false; }
    QVariantMap metadata() const { return m_controls->metadata(); }
    double volume() const { return 1.0; }
    qlonglong position() const { return m_controls->position() * 1000; }
    bool canGoNext() const { return m_controls->canGoNext(); }
    bool canGoPrevious() const { return m_controls->canGoPrevious(); }
    bool canSeek() const { return m_controls->canSeek(); }
    bool canControl() const { return true; }

public Q_SLOTS:
    void Play();
    void Pause();
    void PlayPause();
    void Stop();
    void Next();
    void Previous();
    void Seek(qlonglong offset);
    void SetPosition(const QDBusObjectPath &trackId, qlonglong position);
    void OpenUri(const QString &uri);

Q_SIGNALS:
    void Seeked(qlonglong position);

private:
    MediaControls *m_controls;
};
