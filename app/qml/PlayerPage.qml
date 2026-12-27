// SPDX-FileCopyrightText: 2021 Aditya Mehra <aix.m@outlook.com>
// SPDX-FileCopyrightText: 2026 Devin Lin <devin@kde.org>
//
// SPDX-License-Identifier: GPL-2.0-or-later

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import QtMultimedia

import org.kde.kirigami as Kirigami
import org.kde.bigscreen.ui as BigscreenUI
import org.kde.plank.player

BigscreenUI.Page {
    id: root

    property url source

    property var queue: [source]

    // Start the first item from the beginning
    property bool startOver: false

    // Addresses are compared decoded, as the same one can be written with or without escapes,
    // such as the titles in media server addresses
    function __sameUrl(a: var, b: var): bool {
        const decode = text => {
            try {
                return decodeURIComponent(text);
            } catch (e) {
                return text;
            }
        };
        return decode(String(a)) === decode(String(b));
    }

    readonly property int queueIndex: queue.findIndex(url => __sameUrl(url, source))
    readonly property bool hasPrevious: playsOn && queueIndex > 0
    readonly property bool hasNext: nextSource.toString().length > 0

    // Episodes and music play on through the queue; films from the media server stop at their end
    property bool playsOn: true

    // The episode after this one from the media server, when the queue has nothing after it
    property url serverNext

    // What plays after this: the next in the queue, or the next episode of a series
    readonly property url nextSource: !playsOn ? "" : (queueIndex >= 0 && queueIndex < queue.length - 1 ? queue[queueIndex + 1] : serverNext)

    // Toward the end of a video, what plays next shows with a countdown, unless it was cancelled:
    // from the start of the end credits when the media server knows them, otherwise for the last 30 seconds
    readonly property real remaining: player.duration - player.position
    readonly property int upNextTime: 30000
    property real creditsStart: -1
    readonly property real upNextStart: creditsStart > 0 && creditsStart < player.duration ? creditsStart : player.duration - upNextTime
    property bool __upNextCancelled: false
    readonly property bool upNextShown: hasNext && loaded && !failed && !audioOnly && !__upNextCancelled
                                        && player.duration > upNextTime * 2 && remaining > 0 && player.position >= upNextStart
                                        && player.mediaStatus !== MediaPlayer.EndOfMedia

    onRemainingChanged: {
        // Going back before the end brings the countdown back
        if (__upNextCancelled && player.position < upNextStart) {
            __upNextCancelled = false;
        }
    }

    readonly property bool loaded: player.mediaStatus !== MediaPlayer.NoMedia && player.mediaStatus !== MediaPlayer.LoadingMedia
    readonly property bool failed: player.error !== MediaPlayer.NoError || player.mediaStatus === MediaPlayer.InvalidMedia
    readonly property bool audioOnly: loaded && !player.hasVideo
    readonly property bool playing: player.playing
    // The album art: from the file, or for a song from the server, the server's picture
    readonly property url cover: Jellyfin.isItemUrl(source) ? __serverCover : MediaFiles.thumbnail(source)
    property url __serverCover
    property string __serverArtist
    onSourceChanged: __fetchCover()
    function __fetchCover(): void {
        __serverCover = "";
        __serverArtist = "";
        if (!Jellyfin.isItemUrl(source) || !Jellyfin.isAudioUrl(source)) {
            return;
        }
        const asked = source;
        Jellyfin.songCover(asked, 1080, (cover, artist) => {
            if (root.__sameUrl(asked, root.source)) {
                root.__serverCover = cover;
                root.__serverArtist = artist;
            }
        });
    }

    // Items from a media server have their title from the server, which is better than one in the file
    readonly property string mediaTitle: Jellyfin.isItemUrl(source) ? MediaFiles.title(source) : (player.metaData.stringValue(MediaMetaData.Title) || MediaFiles.title(source))
    readonly property string artist: player.metaData.stringValue(MediaMetaData.ContributingArtist) || player.metaData.stringValue(MediaMetaData.AlbumArtist) || __serverArtist

    // Whether playback picked up from where it was left
    property bool __resumed: false

    // Whether the window is closing, waiting for a media server to note where playback stopped
    property bool __closing: false

    // Closes anyway when the media server doesn't answer
    Timer {
        id: quitTimer
        interval: 3000
        onTriggered: Qt.quit()
    }

    // Seeking with Left and Right, or a remote's rewind and fast forward: a press jumps 10 seconds at once,
    // and holding moves a preview along the seek bar, faster the longer it's held, to jump there on letting go
    readonly property int seekStep: 10000
    property real __scrubTarget: -1
    property real __holdStart: 0
    property real __lastSeekKey: 0
    readonly property bool scrubbing: __scrubTarget >= 0

    // Only while watching or on the seek bar, so the arrows still move between buttons and in menus
    readonly property bool seekKeysEnabled: {
        const item = T.ApplicationWindow.window?.activeFocusItem ?? null;
        if (!visible || failed || !item || optionsDrawer.opened || upNext.activeFocus) {
            return false;
        }
        let inOverlay = false;
        for (let parent = item; parent; parent = parent.parent) {
            if (parent === overlay) {
                inOverlay = true;
                break;
            }
        }
        return inOverlay && (!overlay.shown || item instanceof T.Slider);
    }

    function __clampPosition(position: real): real {
        return Math.max(0, Math.min(player.duration > 0 ? player.duration - 1000 : position, position));
    }

    // With music, one press of Right or Left skips to the next or previous song, and holding still scrubs:
    // the skip waits for the key to be let go, as only then is it known it wasn't held
    property int __pendingSkip: 0
    property bool __hideControlsOnPlay: false
    property bool __seekKeyDown: false
    readonly property bool __skipsSongs: audioOnly && queue.length > 1

    function skipBack(): void {
        if (player.position > 5000 || !hasPrevious) {
            player.setPosition(0);
        } else {
            playAt(queueIndex - 1, false);
        }
    }

    function seekKeyReleased(): void {
        const direction = __pendingSkip;
        __pendingSkip = 0;
        __seekKeyDown = false;
        if (direction > 0 && hasNext) {
            __hideControlsOnPlay = true;
            playNext(false);
        } else if (direction < 0) {
            __hideControlsOnPlay = player.position <= 5000 && hasPrevious;
            skipBack();
        } else if (direction > 0) {
            player.setPosition(__clampPosition(player.position + seekStep));
        }
    }

    Keys.onReleased: event => {
        if ((event.key === Qt.Key_Right || event.key === Qt.Key_Left) && !event.isAutoRepeat && __seekKeyDown) {
            seekKeyReleased();
        }
    }

    function seekKey(direction: int): void {
        const now = Date.now();
        if (__skipsSongs && !scrubbing && (!__seekKeyDown || now - __lastSeekKey > 1000)) {
            // A first press with music: skip on letting go, unless it's held
            __seekKeyDown = true;
            __pendingSkip = direction;
            __holdStart = now;
            __lastSeekKey = now;
            return;
        }
        if (__skipsSongs && __pendingSkip !== 0) {
            // Still held, so scrub instead of skipping
            __pendingSkip = 0;
            __holdStart = now;
            __lastSeekKey = now;
        }
        // A key repeats about every 30 ms once held, so a longer gap is a new press
        if (now - __lastSeekKey > 300) {
            __holdStart = now;
            __scrubTarget = -1;
            player.setPosition(__clampPosition(player.position + direction * seekStep));
        } else {
            // Seconds of video per second held: 30, then 90 after 2 seconds, then 5 minutes after 5
            const held = now - __holdStart;
            const rate = held < 2000 ? 30 : (held < 5000 ? 90 : 300);
            const start = __scrubTarget >= 0 ? __scrubTarget : player.position;
            __scrubTarget = __clampPosition(start + direction * rate * (now - __lastSeekKey));
        }
        __lastSeekKey = now;
        seekRelease.restart();
        overlay.show();
        // On the seek bar, more presses go on seeking, and down reaches the buttons
        __seekBar()?.forceActiveFocus();
    }

    // The overlay's seek bar, found among its children
    function __seekBar(): Item {
        const find = item => {
            if (item instanceof T.Slider) {
                return item;
            }
            for (const child of item.children) {
                const found = find(child);
                if (found) {
                    return found;
                }
            }
            return null;
        };
        return find(overlay);
    }

    // No key arrived for a moment, so it was let go
    Timer {
        id: seekRelease
        interval: 250
        onTriggered: {
            if (root.scrubbing) {
                player.setPosition(root.__scrubTarget);
                root.__scrubTarget = -1;
            }
            // A held key with music was let go after scrubbing
            if (root.__seekKeyDown && root.__pendingSkip === 0) {
                root.__seekKeyDown = false;
            }
        }
    }

    // The time of day, for the clock and when the video ends, while the controls show
    property date __now: new Date()

    Timer {
        interval: 1000
        repeat: true
        running: root.visible && overlay.shown
        triggeredOnStart: true
        onTriggered: root.__now = new Date()
    }

    function __clockText(time: date): string {
        return time.toLocaleTimeString(Qt.locale(), Locale.ShortFormat);
    }

    // When it ends if played on from where it is, at its speed
    readonly property string endsAt: {
        if (player.duration <= 0) {
            return "";
        }
        const left = Math.max(0, player.duration - overlay.position) / Math.max(0.1, player.playbackRate);
        return __clockText(new Date(__now.getTime() + left));
    }

    // Plays an item of the queue; finished counts the one playing as watched, as when skipping its credits
    function playAt(index: int, finished: bool): void {
        __finished = finished;
        saveProgress();
        Jellyfin.reportStopped(source, currentPosition(), player.duration);
        __finished = false;
        startOver = false;
        serverNext = "";
        creditsStart = -1;
        playsOn = true;
        __upNextCancelled = false;
        source = queue[index];
    }

    // Plays what comes next, adding the next episode from the media server to the queue
    function playNext(finished: bool): void {
        if (queueIndex >= 0 && queueIndex < queue.length - 1) {
            playAt(queueIndex + 1, finished);
        } else if (serverNext.toString().length > 0) {
            queue = queue.concat([serverNext]);
            playAt(queue.length - 1, finished);
        }
    }

    property bool __finished: false

    // Where playback is, with the end counted as the whole length
    function currentPosition(): real {
        return __finished || player.mediaStatus === MediaPlayer.EndOfMedia ? player.duration : player.position;
    }

    function saveProgress(): void {
        if (player.duration > 0) {
            const position = currentPosition();
            History.update(source, mediaTitle, position, player.duration);
            // Tell a media server too, for its Continue watching on other devices
            Jellyfin.reportProgress(source, position, !player.playing);
        }
    }

    function close(): void {
        saveProgress();
        Jellyfin.reportStopped(source, currentPosition(), player.duration);
        T.StackView.view.pop();
    }

    Component.onCompleted: {
        __fetchCover();
        player.play();
    }

    Connections {
        target: root.T.ApplicationWindow.window
        function onClosing(close: var): void {
            root.saveProgress();
            if (!Jellyfin.isItemUrl(root.source) || root.__closing) {
                return;
            }
            // A media server saves where it was left only when told playback stopped, so wait for it to answer
            root.__closing = true;
            close.accepted = false;
            player.pause();
            const quit = () => Qt.quit();
            Jellyfin.reportStopped(root.source, root.currentPosition(), player.duration, quit);
            quitTimer.start();
        }
    }

    BigscreenUI.BackHandler.enabled: visible
    BigscreenUI.BackHandler.onActivated: {
        // Cancel the countdown to what plays next, hide the controls, then leave the player
        if (upNext.activeFocus) {
            upNext.cancel();
        } else if (overlay.shown && player.playing) {
            overlay.hide();
        } else {
            root.close();
        }
    }

    background: Rectangle { color: "black" }

    // While something plays: a video keeps the screen on, music only keeps the computer awake
    PowerInhibitor {
        keepScreenOn: player.playing && !root.audioOnly
        keepAwake: player.playing && root.audioOnly
        reason: root.audioOnly ? i18n("Playing music") : i18n("Playing a video")
    }

    // Pause on leaving for Home or another app, so two things don't play at once. Music can keep playing
    // when Settings says so. Waits a moment, as the window can lose focus for an instant, such as for a
    // notice; and only pauses what played, so coming back doesn't start anything by itself
    readonly property bool __windowActive: T.ApplicationWindow.window?.active ?? true
    Timer {
        id: leaveTimer
        interval: 1500
        running: !root.__windowActive && root.playing && !root.__closing
                 && !(root.audioOnly && AppSettings.keepMusicPlaying)
        onTriggered: player.pause()
    }

    // The desktop's media controls: media keys, KDE Connect, and apps that pause others
    MediaControls {
        id: mediaControls

        // Seeking moves the position more than playing does, so a jump is told to the desktop
        property real __lastPosition: 0

        status: root.playing ? "Playing" : (root.loaded && !root.failed ? "Paused" : "Stopped")
        title: root.mediaTitle
        artist: root.artist
        artUrl: root.cover
        source: root.source
        length: Math.max(0, player.duration)
        position: player.position
        canGoNext: root.hasNext
        canGoPrevious: true
        canSeek: player.seekable

        onPlayRequested: if (!root.playing) root.togglePlaying()
        onPauseRequested: player.pause()
        onPlayPauseRequested: root.togglePlaying()
        onStopRequested: player.pause()
        onNextRequested: root.playNext(false)
        onPreviousRequested: root.skipBack()
        onSeekRequested: offset => player.setPosition(root.__clampPosition(player.position + offset))
        onPositionRequested: position => player.setPosition(root.__clampPosition(position))
        onRaiseRequested: root.T.ApplicationWindow.window?.requestActivate()
        onQuitRequested: root.T.ApplicationWindow.window?.close()
    }
    Connections {
        target: root.player
        function onPositionChanged(): void {
            const position = player.position;
            const step = position - mediaControls.__lastPosition;
            mediaControls.__lastPosition = position;
            if (step < 0 || step > 2000) {
                mediaControls.seeked(position);
            }
        }
    }

    // Qt's player, or with surround sound to a soundbar on, libmpv's, which sends it untouched.
    // Given when the page opens and kept, so a change in Settings counts from the next time
    property bool useMpv: false
    readonly property QtObject player: __createPlayer()
    // What shows the picture, and its fill mode
    readonly property Item picture: player instanceof Item ? player : videoOutput

    // Played through the buffer for a media server's videos
    readonly property url __playSource: __buffered ? StreamBuffer.proxy(__remoteSource, AppSettings.bufferSeconds) : __remoteSource

    function __createPlayer(): QtObject {
        if (useMpv) {
            const component = Qt.createComponent("org.kde.plank.player", "MpvPlayer", Component.PreferSynchronous);
            const mpv = component.status === Component.Ready ? component.createObject(videoArea, { passthrough: Passthrough.codecs }) : null;
            if (mpv) {
                mpv.anchors.fill = videoArea;
                mpv.visible = Qt.binding(() => !root.audioOnly);
                mpv.source = Qt.binding(() => root.__playSource);
                // The sound output may have been changed since Settings let it take surround sound
                Passthrough.setOutputEnabled(true);
                return mpv;
            }
            console.warn("Plank Stream: the libmpv player couldn't start:", component.errorString());
        }
        return qtPlayer.createObject(root);
    }

    Component {
        id: qtPlayer

        MediaPlayer {
            source: root.__playSource
            videoOutput: videoOutput
            audioOutput: AudioOutput {}
        }
    }

    Connections {
        target: root.player

        function onSourceChanged(): void {
            root.__resumed = false;
            root.__waiting = false;
            root.__matchingRate = false;
            if (!root.__buffered) {
                StreamBuffer.stop();
            }
            root.player.play();
        }

        // Pausing and playing again save where it is, and tell a media server at once
        function onPlayingChanged(): void {
            if (root.__resumed) {
                root.saveProgress();
            }
            // The controls show while the next song loads; after a skip by key, put them away again
            // so the next press skips too
            if (root.playing && root.__hideControlsOnPlay) {
                root.__hideControlsOnPlay = false;
                Qt.callLater(() => overlay.hide());
            }
        }

        function onMediaStatusChanged(): void {
            if (root.player.mediaStatus === MediaPlayer.LoadedMedia && !root.__resumed) {
                root.__resumed = true;

                // Load saved settings for media
                const settings = PlaybackSettings.load(root.source);
                root.player.playbackRate = settings.playbackRate;
                root.picture.fillMode = settings.fillMode;
                if (settings.audioTrack >= 0 && settings.audioTrack < root.player.audioTracks.length) {
                    root.player.activeAudioTrack = settings.audioTrack;
                }
                if (settings.subtitleTrack >= -1 && settings.subtitleTrack < root.player.subtitleTracks.length) {
                    root.player.activeSubtitleTrack = settings.subtitleTrack;
                }

                // Tracks not picked here start in the user's language, rather than whatever the file has first
                const pickedAudio = settings.audioTrack !== undefined;
                const pickedSubtitle = settings.subtitleTrack !== undefined;
                if (!pickedAudio || !pickedSubtitle) {
                    const playing = root.source.toString();
                    Jellyfin.trackChoice(root.source, choice => {
                        if (root.source.toString() !== playing) {
                            return;
                        }
                        if (!pickedAudio && choice.audio !== undefined && choice.audio < root.player.audioTracks.length && choice.audio !== root.player.activeAudioTrack) {
                            root.player.activeAudioTrack = choice.audio;
                        }
                        if (!pickedSubtitle && choice.subtitle !== undefined && choice.subtitle < root.player.subtitleTracks.length) {
                            root.player.activeSubtitleTrack = choice.subtitle;
                        }
                    });
                }

                // A media server knows where it was left on any device, so it comes first for its items
                const serverPosition = Jellyfin.serverPosition(root.source);
                const position = root.startOver ? 0 : (serverPosition >= 0 ? serverPosition : History.resumePosition(root.source));
                // Not worth resuming right at the start
                const resuming = position > 10000 && root.player.seekable;
                if (resuming) {
                    root.player.setPosition(position);
                    toast.show(i18n("Resuming from %1", MediaFiles.formatTime(position)), "media-playback-start");
                }
                Jellyfin.reportStarted(root.source, resuming ? position : 0, false);
                root.__matchFrameRate();
                root.__waitForBuffer();

                // Where the credits start, and a series plays on into its next episode, wherever it was started
                const playing = root.source.toString();
                Jellyfin.videoEnd(root.source, (next, credits, playsOn) => {
                    if (root.source.toString() !== playing) {
                        return;
                    }
                    root.creditsStart = credits;
                    root.playsOn = playsOn;
                    if (root.queueIndex === root.queue.length - 1) {
                        root.serverNext = next;
                    }
                });
            } else if (root.player.mediaStatus === MediaPlayer.EndOfMedia) {
                if (root.hasNext && !root.__upNextCancelled) {
                    root.playNext(true);
                } else {
                    root.close();
                }
            }
        }
    }

    // A media server's video is read ahead, so a busy server doesn't pause the picture. Playing waits
    // until some is fetched, at the start and whenever what was fetched runs out
    readonly property url __remoteSource: Jellyfin.isItemUrl(source) ? Jellyfin.streamUrl(source) : source
    readonly property bool __buffered: AppSettings.bufferSeconds > 0 && Jellyfin.isItemUrl(source) && !Jellyfin.isAudioUrl(source)
    readonly property real __startSeconds: Math.min(10, AppSettings.bufferSeconds)
    property bool __waiting: false

    // The screen's refresh rate is switched to match the video; playing waits for the TV meanwhile
    property bool __matchingRate: false

    function __matchFrameRate(): void {
        const fps = player.metaData.value(MediaMetaData.VideoFrameRate);
        const screen = T.ApplicationWindow.window?.screen?.name ?? "";
        if (!AppSettings.matchFrameRate || !player.hasVideo || !(fps > 0) || screen.length === 0) {
            FrameRate.restore();
            return;
        }
        __matchingRate = true;
        player.pause();
        FrameRate.match(screen, fps);
    }

    // Play pressed while waiting for the buffer or the TV plays at once
    function togglePlaying(): void {
        if (player.playing) {
            player.pause();
        } else {
            __waiting = false;
            __matchingRate = false;
            player.play();
        }
    }

    function __playWhenReady(): void {
        if (!__waiting && !__matchingRate) {
            player.play();
        }
    }

    Connections {
        target: FrameRate

        function onReady(): void {
            if (root.__matchingRate) {
                root.__matchingRate = false;
                root.__playWhenReady();
            }
        }
    }

    function __waitForBuffer(): void {
        if (!__buffered || StreamBuffer.hasSeconds(__startSeconds)) {
            return;
        }
        __waiting = true;
        player.pause();
    }

    Binding {
        target: StreamBuffer
        property: "duration"
        value: player.duration
        when: root.__buffered && player.duration > 0
    }

    Connections {
        target: StreamBuffer
        enabled: root.__buffered

        function onStatusChanged(): void {
            if (root.__waiting) {
                if (StreamBuffer.hasSeconds(root.__startSeconds)) {
                    root.__waiting = false;
                    root.__playWhenReady();
                }
            } else if (StreamBuffer.starving && player.playing && root.__resumed) {
                root.__waitForBuffer();
            }
        }
    }

    Component.onDestruction: {
        StreamBuffer.stop();
        FrameRate.restore();
    }

    // Save progress every 10 seconds
    Timer {
        interval: 10000
        repeat: true
        running: player.playing
        onTriggered: root.saveProgress()
    }

    VideoOutput {
        id: videoOutput

        anchors.fill: parent
        fillMode: VideoOutput.PreserveAspectFit
        visible: !root.audioOnly && !(root.player instanceof Item)
    }

    // Where libmpv's player shows its picture
    Item {
        id: videoArea

        anchors.fill: parent
    }

    // Audio files show their cover art
    Loader {
        anchors.fill: parent
        active: root.audioOnly
        opacity: status === Loader.Ready ? 1 : 0

        Behavior on opacity {
            NumberAnimation {
                duration: Kirigami.Units.veryLongDuration
            }
        }

        sourceComponent: Item {
            AudioBackground {
                anchors.fill: parent
                source: root.cover
            }

            AudioCover {
                anchors.fill: parent
                source: root.cover
                playing: player.playing
                title: root.artist.length > 0 ? i18nc("@info song title and artist", "%1 — %2", root.mediaTitle, root.artist) : root.mediaTitle
                titleVisible: !overlay.shown
            }
        }
    }

    Item {
        anchors.fill: parent

        // Tapping the picture shows or hides the controls
        TapHandler {
            onTapped: overlay.shown ? overlay.hide() : overlay.show()
            onDoubleTapped: root.togglePlaying()
        }
    }

    BigscreenUI.PlaceholderMessage {
        id: errorMessage

        anchors.centerIn: parent
        width: Math.min(parent.width - root.contentMargins.left - root.contentMargins.right, implicitWidth)
        visible: root.failed

        Kirigami.Theme.colorSet: Kirigami.Theme.Complementary
        Kirigami.Theme.inherit: false

        iconName: "dialog-error-symbolic"
        text: i18n("This file can't be played")
        explanation: {
            const reason = player.errorString.length > 0 ? player.errorString : MediaFiles.displayPath(root.source);
            if (Codecs.missing.length === 0) {
                return reason;
            }
            // Likely why: the computer lacks a common format
            const command = Codecs.installCommand();
            return command.length > 0
                ? i18n("%1\n\nThis computer can't play %2. Add them by running %3 in a terminal.", reason, Codecs.missingText, command)
                : i18n("%1\n\nThis computer can't play %2.", reason, Codecs.missingText);
        }
        helpfulAction: Kirigami.Action {
            text: root.hasNext ? i18n("Play next") : i18n("Go back")
            icon.name: root.hasNext ? "media-skip-forward" : "go-previous"
            onTriggered: root.hasNext ? root.playNext(false) : root.close()
        }
        onVisibleChanged: if (visible) forceActiveFocus()
    }

    BigscreenUI.PlayerOverlay {
        id: overlay

        anchors.fill: parent
        focus: true
        visible: !root.failed

        Kirigami.Theme.colorSet: Kirigami.Theme.Complementary
        Kirigami.Theme.inherit: false

        // Media server items say the series, season and episode in their title instead
        overline: root.queue.length > 1 && !Jellyfin.isItemUrl(root.source) ? i18nc("@info position in the play queue", "%1 of %2", root.queueIndex + 1, root.queue.length) : ""
        title: root.mediaTitle
        metadata: {
            const parts = [];
            if (root.artist.length > 0) {
                parts.push(root.artist);
            }
            if (root.endsAt.length > 0) {
                parts.push(i18nc("@info time of day the video ends", "Ends at %1", root.endsAt));
            }
            const resolution = player.metaData.value(MediaMetaData.Resolution);
            if (resolution && resolution.height > 0) {
                parts.push(i18nc("@info video height, such as 1080p", "%1p", resolution.height));
            }
            const suffix = MediaFiles.suffix(root.source).toUpperCase();
            if (suffix.length > 0) {
                parts.push(suffix);
            }
            if (player.playbackRate !== 1) {
                parts.push(i18nc("@info playback speed", "%1×", player.playbackRate));
            }
            return parts;
        }

        // A held seek key shows where it will jump to
        position: root.scrubbing ? root.__scrubTarget : player.position
        duration: player.duration
        playing: player.playing
        busy: !root.failed && (root.__waiting || root.__matchingRate || player.mediaStatus === MediaPlayer.LoadingMedia || player.mediaStatus === MediaPlayer.BufferingMedia || player.mediaStatus === MediaPlayer.StalledMedia)
        hasPrevious: root.hasPrevious
        hasNext: root.hasNext

        onPlayPauseRequested: root.togglePlaying()
        onSeekRequested: position => player.setPosition(position)
        onPreviousRequested: root.skipBack()
        onNextRequested: root.playNext(false)

        actions: [
            Kirigami.Action {
                text: i18n("Audio track")
                icon.name: "audio-volume-high"
                visible: player.audioTracks.length > 1
                onTriggered: optionsDrawer.openSection(PlaybackOptionsDrawer.AudioTrack)
            },
            Kirigami.Action {
                text: i18n("Subtitles")
                icon.name: "media-view-subtitles-symbolic"
                visible: player.subtitleTracks.length > 0
                onTriggered: optionsDrawer.openSection(PlaybackOptionsDrawer.Subtitles)
            },
            Kirigami.Action {
                text: i18n("Playback speed")
                icon.name: "speedometer"
                onTriggered: optionsDrawer.openSection(PlaybackOptionsDrawer.Speed)
            },
            Kirigami.Action {
                text: i18n("Picture")
                icon.name: "zoom-fit-best"
                visible: !root.audioOnly
                onTriggered: optionsDrawer.openSection(PlaybackOptionsDrawer.Picture)
            }
        ]
    }

    PlaybackOptionsDrawer {
        id: optionsDrawer
        player: root.player
        // Choices are kept for the item, not the address it streams from, which has the sign-in in it
        source: root.source
        videoOutput: root.picture
    }

    // A clock in the corner while the controls show
    BigscreenUI.Label {
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: root.contentMargins.top
        anchors.rightMargin: root.contentMargins.right
        visible: opacity > 0 && !root.failed
        opacity: overlay.shown ? 1 : 0
        text: root.__clockText(root.__now)
        font.pixelSize: Kirigami.Units.gridUnit * 2
        font.weight: Font.Light
        font.features: ({ "tnum": 1 })

        Kirigami.Theme.colorSet: Kirigami.Theme.Complementary
        Kirigami.Theme.inherit: false

        Behavior on opacity {
            NumberAnimation {
                duration: Kirigami.Units.veryLongDuration
            }
        }
    }

    UpNextCard {
        id: upNext

        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: root.contentMargins.right
        // Above the seek bar and buttons while the controls show
        anchors.bottomMargin: overlay.shown ? Math.round(parent.height * 0.3) : root.contentMargins.bottom
        width: Math.min(Kirigami.Units.gridUnit * 26, parent.width * 0.45)

        shown: root.upNextShown
        source: root.nextSource
        timeLeft: root.remaining
        // Takes the focus only while the controls are hidden, so it doesn't interrupt seeking
        takeFocus: !overlay.shown

        onPlayRequested: root.playNext(true)
        onCancelRequested: root.__upNextCancelled = true
        onFocusReleased: overlay.forceActiveFocus()
        onControlsRequested: overlay.show()
    }

    // How much is fetched while playing waits for it
    Rectangle {
        anchors.centerIn: parent
        visible: root.__waiting
        width: bufferingLabel.implicitWidth + Kirigami.Units.gridUnit * 2
        height: bufferingLabel.implicitHeight + Kirigami.Units.gridUnit
        radius: Kirigami.Units.cornerRadius
        color: Qt.rgba(0, 0, 0, 0.6)

        BigscreenUI.Label {
            id: bufferingLabel

            anchors.centerIn: parent
            color: "white"
            text: i18nc("@info seconds of video fetched so far, of how many", "Buffering… %1 of %2 seconds",
                        Math.min(Math.floor(StreamBuffer.secondsAhead), root.__startSeconds), root.__startSeconds)
        }
    }

    BigscreenUI.Toast {
        id: toast
    }

    Shortcut {
        sequences: ["Media Play", "Toggle Media Play/Pause"]
        enabled: root.visible
        onActivated: root.togglePlaying()
    }
    Shortcut {
        sequences: ["Right", "Media Fast Forward"]
        enabled: root.seekKeysEnabled
        autoRepeat: true
        onActivated: root.seekKey(1)
    }
    Shortcut {
        sequences: ["Left", "Media Rewind"]
        enabled: root.seekKeysEnabled
        autoRepeat: true
        onActivated: root.seekKey(-1)
    }
    Shortcut {
        sequence: "Media Pause"
        enabled: root.visible
        onActivated: player.pause()
    }
    Shortcut {
        sequence: "Media Stop"
        enabled: root.visible
        onActivated: root.close()
    }
    Shortcut {
        sequence: "Media Next"
        enabled: root.visible && root.hasNext
        onActivated: root.playNext(false)
    }
    Shortcut {
        sequence: "Media Previous"
        enabled: root.visible && root.hasPrevious
        onActivated: root.skipBack()
    }
}
