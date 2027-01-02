// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "mpvplayer.h"

#include <MpvQt/mpvcontroller.h>
#include <MpvQt/mpvqt_version.h>

#include <QElapsedTimer>
#include <QLocale>
#include <QMediaPlayer>
#include <QSize>
#include <QThread>

using namespace Qt::StringLiterals;

MpvPlayer::MpvPlayer(QQuickItem *parent)
    : MpvAbstractItem(parent)
{
    // Nothing plays until asked, as with Qt's player; and mpv stays open between files
    setProperty(u"idle"_s, u"yes"_s);
    setProperty(u"pause"_s, true);
    setProperty(u"keep-open"_s, u"no"_s);
    setProperty(u"hwdec"_s, u"auto-safe"_s);
    // Interlaced video, as many TV channels and DVDs are, is made into whole pictures; the rest is left alone
    setProperty(u"deinterlace"_s, u"auto"_s);
    setProperty(u"ytdl"_s, false);
    setProperty(u"input-default-bindings"_s, false);
    setProperty(u"audio-display"_s, u"no"_s);
    // Sound goes by way of the desktop's sound server, never taking the HDMI sound for itself
    setProperty(u"ao"_s, u"pipewire,pulse"_s);
    // The film's own subtitles and sound, in the order the file has them, as the page picks the language
    setProperty(u"sid"_s, u"no"_s);
    // For finding out why something doesn't play: PLANK_STREAM_MPV_LOG=/path/to/file writes mpv's log there
    if (const QString logFile = qEnvironmentVariable("PLANK_STREAM_MPV_LOG"); !logFile.isEmpty()) {
        setProperty(u"log-file"_s, logFile);
        setProperty(u"msg-level"_s, u"all=v"_s);
    }

    observeProperty(u"time-pos"_s, MPV_FORMAT_DOUBLE);
    observeProperty(u"duration"_s, MPV_FORMAT_DOUBLE);
    observeProperty(u"pause"_s, MPV_FORMAT_FLAG);
    observeProperty(u"seekable"_s, MPV_FORMAT_FLAG);
    observeProperty(u"paused-for-cache"_s, MPV_FORMAT_FLAG);
    observeProperty(u"speed"_s, MPV_FORMAT_DOUBLE);
    observeProperty(u"track-list"_s, MPV_FORMAT_NODE);

    connect(mpvController(), &MpvController::propertyChanged, this, &MpvPlayer::onPropertyChanged, Qt::QueuedConnection);
    connect(mpvController(), &MpvController::fileLoaded, this, &MpvPlayer::onFileLoaded, Qt::QueuedConnection);
    connect(mpvController(), &MpvController::endFile, this, &MpvPlayer::onEndFile, Qt::QueuedConnection);
#if MPVQT_VERSION >= 0x010201
    // Older MpvQt, as in Leap 16, doesn't tell this: the video then stays "loaded", which looks the same
    connect(
        mpvController(),
        &MpvController::playbackRestart,
        this,
        [this] {
            if (m_status == QMediaPlayer::LoadedMedia || m_status == QMediaPlayer::BufferingMedia) {
                setStatus(QMediaPlayer::BufferedMedia);
            }
        },
        Qt::QueuedConnection);
#endif

    // A file loaded before the picture can be drawn would play without it
    connect(this, &MpvAbstractItem::ready, this, [this] {
        m_ready = true;
        if (m_loadPending) {
            load();
        }
    });
}

void MpvPlayer::load()
{
    m_loadPending = !m_ready;
    if (m_ready && !m_source.isEmpty()) {
        command({u"loadfile"_s, m_source.isLocalFile() ? m_source.toLocalFile() : m_source.toString(QUrl::FullyEncoded)});
    }
}

QUrl MpvPlayer::source() const
{
    return m_source;
}

void MpvPlayer::setSource(const QUrl &source)
{
    if (source == m_source) {
        return;
    }
    m_source = source;
    Q_EMIT sourceChanged();

    // As Qt's player: a new source starts stopped, from the beginning
    m_hasPlayed = false;
    setPaused(true);
    m_position = 0;
    m_duration = 0;
    m_seekable = false;
    m_stalled = false;
    m_audio.clear();
    m_subtitles.clear();
    m_activeAudio = -1;
    m_activeSubtitle = -1;
    m_hasVideo = false;
    m_metaData.clear();
    if (m_error != 0) {
        m_error = 0;
        m_errorString.clear();
        Q_EMIT errorChanged();
    }
    Q_EMIT positionChanged();
    Q_EMIT durationChanged();
    Q_EMIT seekableChanged();
    Q_EMIT tracksChanged();

    if (source.isEmpty()) {
        command({u"stop"_s});
        setStatus(QMediaPlayer::NoMedia);
        return;
    }
    setStatus(QMediaPlayer::LoadingMedia);
    load();
}

qint64 MpvPlayer::position() const
{
    return m_position;
}

qint64 MpvPlayer::duration() const
{
    return m_duration;
}

bool MpvPlayer::playing() const
{
    return m_playing;
}

int MpvPlayer::mediaStatus() const
{
    return m_status;
}

int MpvPlayer::error() const
{
    return m_error;
}

QString MpvPlayer::errorString() const
{
    return m_errorString;
}

bool MpvPlayer::seekable() const
{
    return m_seekable;
}

bool MpvPlayer::hasVideo() const
{
    return m_hasVideo;
}

bool MpvPlayer::hasAudio() const
{
    return !m_audio.isEmpty();
}

QMediaMetaData MpvPlayer::metaData() const
{
    return m_metaData;
}

QList<QMediaMetaData> MpvPlayer::audioTracks() const
{
    QList<QMediaMetaData> tracks;
    for (const Track &track : m_audio) {
        tracks.append(track.metaData);
    }
    return tracks;
}

QList<QMediaMetaData> MpvPlayer::subtitleTracks() const
{
    QList<QMediaMetaData> tracks;
    for (const Track &track : m_subtitles) {
        tracks.append(track.metaData);
    }
    return tracks;
}

int MpvPlayer::activeAudioTrack() const
{
    return m_activeAudio;
}

void MpvPlayer::setActiveAudioTrack(int index)
{
    if (index < 0 || index >= m_audio.size() || index == m_activeAudio) {
        return;
    }
    m_activeAudio = index;
    setProperty(u"aid"_s, m_audio[index].id);
    Q_EMIT tracksChanged();
}

int MpvPlayer::activeSubtitleTrack() const
{
    return m_activeSubtitle;
}

void MpvPlayer::setActiveSubtitleTrack(int index)
{
    if (index >= m_subtitles.size() || index == m_activeSubtitle) {
        return;
    }
    m_activeSubtitle = index < 0 ? -1 : index;
    if (m_activeSubtitle < 0) {
        setProperty(u"sid"_s, u"no"_s);
    } else {
        setProperty(u"sid"_s, m_subtitles[index].id);
    }
    Q_EMIT tracksChanged();
}

qreal MpvPlayer::playbackRate() const
{
    return m_rate;
}

void MpvPlayer::setPlaybackRate(qreal rate)
{
    if (rate <= 0 || qFuzzyCompare(rate, m_rate)) {
        return;
    }
    m_rate = rate;
    setProperty(u"speed"_s, rate);
    Q_EMIT playbackRateChanged();
}

int MpvPlayer::fillMode() const
{
    return m_fillMode;
}

void MpvPlayer::setFillMode(int mode)
{
    if (mode == m_fillMode) {
        return;
    }
    m_fillMode = mode;
    // Stretch fills the screen out of shape; crop fills it in shape, cutting off the edges
    setProperty(u"keepaspect"_s, mode != Qt::IgnoreAspectRatio);
    setProperty(u"panscan"_s, mode == Qt::KeepAspectRatioByExpanding ? 1.0 : 0.0);
    Q_EMIT fillModeChanged();
}

QString MpvPlayer::passthrough() const
{
    return m_passthrough;
}

void MpvPlayer::setPassthrough(const QString &codecs)
{
    if (codecs == m_passthrough) {
        return;
    }
    m_passthrough = codecs;
    setProperty(u"audio-spdif"_s, codecs);
    // Surround sound in other formats, such as Dolby Digital Plus or DTS, is made into Dolby Digital
    // 5.1 on the way, as a TV passing sound to a soundbar over ARC often takes no other; stereo stays
    // as it is
    const bool encode = codecs.split(u',').contains(u"ac3"_s);
    setProperty(u"af"_s, encode ? u"lavcac3enc"_s : QString());
    updateSilence();
    Q_EMIT passthroughChanged();
}

void MpvPlayer::play()
{
    if (m_source.isEmpty()) {
        return;
    }
    if (m_status == QMediaPlayer::EndOfMedia) {
        // Played again after its end, as Qt's player does
        setStatus(QMediaPlayer::LoadingMedia);
        load();
    }
    setPaused(false);
}

void MpvPlayer::pause()
{
    setPaused(true);
}

void MpvPlayer::stop()
{
    setPaused(true);
    setPosition(0);
}

void MpvPlayer::setPosition(qint64 position)
{
    if (m_status == QMediaPlayer::NoMedia || m_status == QMediaPlayer::LoadingMedia || m_status == QMediaPlayer::InvalidMedia) {
        return;
    }
    position = std::max<qint64>(0, position);
    command({u"seek"_s, QString::number(position / 1000.0, 'f', 3), u"absolute"_s});
    // Shown at once, as mpv tells the new position only once it's there
    m_position = position;
    Q_EMIT positionChanged();
}

void MpvPlayer::setPaused(bool paused)
{
    m_paused = paused;
    if (!paused) {
        // The silence stops and lets go of the sound before the film's sound goes on
        updateSilence();
    }
    setProperty(u"pause"_s, paused);
    setPlaying(!paused && m_status != QMediaPlayer::NoMedia && m_status != QMediaPlayer::InvalidMedia && m_status != QMediaPlayer::EndOfMedia);
    updateSilence();
}

void MpvPlayer::setPlaying(bool playing)
{
    if (playing != m_playing) {
        m_playing = playing;
        // Silence is for a pause; not before the film's sound has started
        m_hasPlayed = m_hasPlayed || playing;
        Q_EMIT playingChanged();
    }
}

// A soundbar loses the Dolby signal when the sound stops, such as while paused, and pops now and then
// until it comes back; zeros sent in its place don't count. Silent Dolby frames go meanwhile instead,
// from a second player with no picture. The two never send sound at once, as the sound server can't
// take two Dolby streams together: the film's sound is let go of first, and taken back only once the
// silence has let go of it.
void MpvPlayer::updateSilence()
{
    bool wanted = !m_passthrough.isEmpty() && m_hasPlayed && !m_playing && m_paused
        && (m_status == QMediaPlayer::LoadedMedia || m_status == QMediaPlayer::BufferedMedia || m_status == QMediaPlayer::StalledMedia
            || m_status == QMediaPlayer::BufferingMedia);
    if (wanted && !m_silencePlaying) {
        // Only in place of Dolby sound: stereo goes as it is, and a soundbar takes its pause quietly
        wanted = getProperty(u"audio-out-params/format"_s).toString().startsWith(u"spdif");
    }
    if (wanted == m_silencePlaying) {
        return;
    }
    if (!m_silence) {
        m_silence = new MpvController(this);
        m_silence->init();
        m_silence->setProperty(u"vo"_s, u"null"_s);
        m_silence->setProperty(u"ao"_s, u"pipewire,pulse"_s);
        m_silence->setProperty(u"idle"_s, u"yes"_s);
        m_silence->setProperty(u"ytdl"_s, false);
        m_silence->setProperty(u"audio-spdif"_s, u"ac3"_s);
        m_silence->setProperty(u"af"_s, u"lavcac3enc"_s);
        m_silence->setProperty(u"audio-channels"_s, u"5.1"_s);
        m_silence->setProperty(u"loop-file"_s, u"inf"_s);
    }
    m_silencePlaying = wanted;
    if (wanted) {
        // The film's sound goes nowhere meanwhile, keeping its place, so it needn't be read again
        setProperty(u"ao"_s, u"null"_s);
        command({u"ao-reload"_s});
        waitForSoundClosed(mpvController());
        m_silence->command(QStringList{u"loadfile"_s, u"av://lavfi:anullsrc=channel_layout=5.1:sample_rate=48000"_s});
    } else {
        m_silence->command(QStringList{u"stop"_s});
        waitForSoundClosed(m_silence);
        setProperty(u"ao"_s, u"pipewire,pulse"_s);
        command({u"ao-reload"_s});
    }
}

void MpvPlayer::waitForSoundClosed(MpvController *player)
{
    // A moment at most: mpv closes its sound output on its own thread soon after being told
    QElapsedTimer timer;
    timer.start();
    const auto open = [player] {
        const QString ao = player->getProperty(u"current-ao"_s).toString();
        return ao == u"pipewire" || ao == u"pulse";
    };
    while (open() && timer.elapsed() < 500) {
        QThread::msleep(10);
    }
}

void MpvPlayer::setStatus(int status)
{
    if (status != m_status) {
        m_status = status;
        updateSilence();
        Q_EMIT mediaStatusChanged();
    }
}

void MpvPlayer::onPropertyChanged(const QString &property, const QVariant &value)
{
    if (property == u"time-pos") {
        if (!value.isValid() || m_status == QMediaPlayer::EndOfMedia) {
            return;
        }
        const qint64 position = qRound64(value.toDouble() * 1000);
        if (position != m_position) {
            m_position = position;
            Q_EMIT positionChanged();
        }
    } else if (property == u"duration") {
        const qint64 duration = value.isValid() ? qRound64(value.toDouble() * 1000) : 0;
        if (duration != m_duration) {
            m_duration = duration;
            Q_EMIT durationChanged();
        }
    } else if (property == u"pause") {
        // Also paused by mpv itself, such as at the end. A change told late, after another, is passed
        // over: mpv is asked where it is now
        Q_UNUSED(value)
        m_paused = getProperty(u"pause"_s).toBool();
        setPlaying(!m_paused && m_status != QMediaPlayer::NoMedia && m_status != QMediaPlayer::InvalidMedia && m_status != QMediaPlayer::EndOfMedia);
        updateSilence();
    } else if (property == u"seekable") {
        if (value.toBool() != m_seekable) {
            m_seekable = value.toBool();
            Q_EMIT seekableChanged();
        }
    } else if (property == u"paused-for-cache") {
        m_stalled = value.toBool();
        if (m_stalled && m_status == QMediaPlayer::BufferedMedia) {
            setStatus(QMediaPlayer::StalledMedia);
        } else if (!m_stalled && m_status == QMediaPlayer::StalledMedia) {
            setStatus(QMediaPlayer::BufferedMedia);
        }
    } else if (property == u"speed") {
        if (value.isValid() && !qFuzzyCompare(value.toDouble(), m_rate)) {
            m_rate = value.toDouble();
            Q_EMIT playbackRateChanged();
        }
    } else if (property == u"track-list") {
        if (m_status != QMediaPlayer::LoadingMedia && m_status != QMediaPlayer::NoMedia) {
            readTracks(value.toList());
        }
    }
}

void MpvPlayer::onFileLoaded()
{
    // What's known of the file comes before the page hears it loaded, as it picks tracks and the
    // refresh rate from them then
    readTracks(getProperty(u"track-list"_s).toList());
    const QVariant duration = getProperty(u"duration"_s);
    m_duration = duration.isValid() ? qRound64(duration.toDouble() * 1000) : 0;
    Q_EMIT durationChanged();
    m_seekable = getProperty(u"seekable"_s).toBool();
    Q_EMIT seekableChanged();
    const QVariantMap tags = getProperty(u"metadata"_s).toMap();
    for (auto it = tags.cbegin(); it != tags.cend(); ++it) {
        const QString key = it.key().toLower();
        if (key == u"title") {
            m_metaData.insert(QMediaMetaData::Title, it.value().toString());
        } else if (key == u"artist") {
            m_metaData.insert(QMediaMetaData::ContributingArtist, it.value().toString());
        } else if (key == u"album_artist") {
            m_metaData.insert(QMediaMetaData::AlbumArtist, it.value().toString());
        }
    }
    Q_EMIT tracksChanged();
    setStatus(QMediaPlayer::LoadedMedia);
    setPlaying(!m_paused);
}

void MpvPlayer::onEndFile(const QString &reason)
{
    if (reason == u"eof") {
        m_position = m_duration;
        Q_EMIT positionChanged();
        setStatus(QMediaPlayer::EndOfMedia);
        setPlaying(false);
    } else if (reason == u"error") {
        m_error = QMediaPlayer::ResourceError;
        m_errorString = tr("The video couldn't be opened");
        Q_EMIT errorChanged();
        setStatus(QMediaPlayer::InvalidMedia);
        setPlaying(false);
    }
    // Stopped for the next file: that one says how it goes
}

void MpvPlayer::readTracks(const QVariantList &tracks)
{
    m_audio.clear();
    m_subtitles.clear();
    m_activeAudio = -1;
    m_activeSubtitle = -1;
    m_hasVideo = false;
    m_metaData.remove(QMediaMetaData::Resolution);
    m_metaData.remove(QMediaMetaData::VideoFrameRate);

    for (const QVariant &item : tracks) {
        const QVariantMap track = item.toMap();
        const QString type = track[u"type"_s].toString();
        const bool selected = track[u"selected"_s].toBool();
        QMediaMetaData metaData;
        const QString title = track[u"title"_s].toString();
        if (!title.isEmpty()) {
            metaData.insert(QMediaMetaData::Title, title);
        }
        const QString language = track[u"lang"_s].toString();
        if (!language.isEmpty()) {
            const QLocale::Language known = QLocale::codeToLanguage(language);
            if (known != QLocale::AnyLanguage) {
                metaData.insert(QMediaMetaData::Language, QVariant::fromValue(known));
            }
        }
        if (type == u"audio") {
            if (selected) {
                m_activeAudio = m_audio.size();
            }
            m_audio.append({track[u"id"_s].toInt(), metaData});
        } else if (type == u"sub") {
            if (selected) {
                m_activeSubtitle = m_subtitles.size();
            }
            m_subtitles.append({track[u"id"_s].toInt(), metaData});
        } else if (type == u"video" && selected && !track[u"albumart"_s].toBool()) {
            m_hasVideo = true;
            const QSize size(track[u"demux-w"_s].toInt(), track[u"demux-h"_s].toInt());
            if (size.isValid() && !size.isEmpty()) {
                m_metaData.insert(QMediaMetaData::Resolution, size);
            }
            const double fps = track[u"demux-fps"_s].toDouble();
            if (fps > 0) {
                m_metaData.insert(QMediaMetaData::VideoFrameRate, fps);
            }
        }
    }
    Q_EMIT tracksChanged();
}
