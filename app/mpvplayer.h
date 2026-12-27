// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#pragma once

#include <MpvQt/mpvabstractitem.h>

#include <QList>
#include <QMediaMetaData>
#include <QQmlEngine>
#include <QUrl>

class MpvController;

// A video player on libmpv, with the properties and functions of Qt's MediaPlayer that the player
// page uses, so either can play. It's used to send Dolby sound untouched to a soundbar or receiver,
// which Qt's player can't, and it's the picture too, in place of a VideoOutput.
class MpvPlayer : public MpvAbstractItem
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QUrl source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(qint64 position READ position NOTIFY positionChanged)
    Q_PROPERTY(qint64 duration READ duration NOTIFY durationChanged)
    Q_PROPERTY(bool playing READ playing NOTIFY playingChanged)
    Q_PROPERTY(int mediaStatus READ mediaStatus NOTIFY mediaStatusChanged)
    Q_PROPERTY(int error READ error NOTIFY errorChanged)
    Q_PROPERTY(QString errorString READ errorString NOTIFY errorChanged)
    Q_PROPERTY(bool seekable READ seekable NOTIFY seekableChanged)
    Q_PROPERTY(bool hasVideo READ hasVideo NOTIFY tracksChanged)
    Q_PROPERTY(bool hasAudio READ hasAudio NOTIFY tracksChanged)
    Q_PROPERTY(QMediaMetaData metaData READ metaData NOTIFY tracksChanged)
    Q_PROPERTY(QList<QMediaMetaData> audioTracks READ audioTracks NOTIFY tracksChanged)
    Q_PROPERTY(QList<QMediaMetaData> subtitleTracks READ subtitleTracks NOTIFY tracksChanged)
    Q_PROPERTY(int activeAudioTrack READ activeAudioTrack WRITE setActiveAudioTrack NOTIFY tracksChanged)
    Q_PROPERTY(int activeSubtitleTrack READ activeSubtitleTrack WRITE setActiveSubtitleTrack NOTIFY tracksChanged)
    Q_PROPERTY(qreal playbackRate READ playbackRate WRITE setPlaybackRate NOTIFY playbackRateChanged)
    // As VideoOutput's fillMode: Stretch, PreserveAspectFit or PreserveAspectCrop
    Q_PROPERTY(int fillMode READ fillMode WRITE setFillMode NOTIFY fillModeChanged)
    // The sound formats sent untouched, in mpv's names, such as "ac3,eac3"
    Q_PROPERTY(QString passthrough READ passthrough WRITE setPassthrough NOTIFY passthroughChanged)

public:
    explicit MpvPlayer(QQuickItem *parent = nullptr);

    QUrl source() const;
    void setSource(const QUrl &source);
    qint64 position() const;
    qint64 duration() const;
    bool playing() const;
    int mediaStatus() const;
    int error() const;
    QString errorString() const;
    bool seekable() const;
    bool hasVideo() const;
    bool hasAudio() const;
    QMediaMetaData metaData() const;
    QList<QMediaMetaData> audioTracks() const;
    QList<QMediaMetaData> subtitleTracks() const;
    int activeAudioTrack() const;
    void setActiveAudioTrack(int index);
    int activeSubtitleTrack() const;
    void setActiveSubtitleTrack(int index);
    qreal playbackRate() const;
    void setPlaybackRate(qreal rate);
    int fillMode() const;
    void setFillMode(int mode);
    QString passthrough() const;
    void setPassthrough(const QString &codecs);

    Q_INVOKABLE void play();
    Q_INVOKABLE void pause();
    Q_INVOKABLE void stop();
    Q_INVOKABLE void setPosition(qint64 position);

Q_SIGNALS:
    void sourceChanged();
    void positionChanged();
    void durationChanged();
    void playingChanged();
    void mediaStatusChanged();
    void errorChanged();
    void seekableChanged();
    void tracksChanged();
    void playbackRateChanged();
    void fillModeChanged();
    void passthroughChanged();

private:
    void load();
    void onPropertyChanged(const QString &property, const QVariant &value);
    void onFileLoaded();
    void onEndFile(const QString &reason);
    void readTracks(const QVariantList &tracks);
    void setStatus(int status);
    void setPaused(bool paused);
    void setPlaying(bool playing);
    void updateSilence();
    static void waitForSoundClosed(MpvController *player);

    struct Track {
        int id;
        QMediaMetaData metaData;
    };

    QUrl m_source;
    bool m_ready = false;
    bool m_loadPending = false;
    qint64 m_position = 0;
    qint64 m_duration = 0;
    bool m_paused = true;
    bool m_playing = false;
    bool m_seekable = false;
    bool m_stalled = false;
    int m_status = 0;
    int m_error = 0;
    QString m_errorString;
    QMediaMetaData m_metaData;
    QList<Track> m_audio;
    QList<Track> m_subtitles;
    int m_activeAudio = -1;
    int m_activeSubtitle = -1;
    bool m_hasVideo = false;
    qreal m_rate = 1;
    int m_fillMode = 1;
    QString m_passthrough;
    MpvController *m_silence = nullptr;
    bool m_silencePlaying = false;
    bool m_hasPlayed = false;
};
