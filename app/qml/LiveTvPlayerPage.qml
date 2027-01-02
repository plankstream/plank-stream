// SPDX-FileCopyrightText: 2027 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import QtMultimedia

import org.kde.kirigami as Kirigami
import org.kde.bigscreen.ui as BigscreenUI
import org.kde.plank.player

// Watching a Live TV channel: Up and Down, or the remote's channel keys, change channel through the
// list it was started from. There's no seeking, as nothing is kept: pausing and playing again goes
// back to what's on now.
BigscreenUI.Page {
    id: root

    // The channels to go through, in the order of the list, and the one to start on
    property var channels: []
    property var startChannel: null

    property var channel: null
    readonly property int channelIndex: channel ? channels.findIndex(item => item.Id === channel.Id) : -1

    // What the rest of the app looks for in a player: Home's screen saver waits while it plays
    readonly property bool audioOnly: false
    readonly property bool playing: player.playing
    readonly property url cover: ""
    readonly property string mediaTitle: channel?.Name ?? ""
    readonly property string artist: program?.Name ?? ""

    // What's on now, when the server has a guide
    readonly property var program: channel?.CurrentProgram ?? null

    // The address playing, and a stream the server opened for it, to close when done
    property url __address
    property string __liveStreamId: ""
    property bool __opening: false
    property string __error: ""
    // Stopped on leaving the app, to start again on coming back
    property bool __stoppedAway: false
    // Whether the channel's picture has come; until then the screen stays black, rather than showing
    // the last picture of the channel before
    property bool __pictureShown: false

    readonly property bool failed: __error.length > 0 || player.error !== MediaPlayer.NoError || player.mediaStatus === MediaPlayer.InvalidMedia
    readonly property bool busy: !failed && (__opening || tuneTimer.running || player.mediaStatus === MediaPlayer.LoadingMedia
                                             || player.mediaStatus === MediaPlayer.BufferingMedia || player.mediaStatus === MediaPlayer.StalledMedia)

    // libmpv's player when it's there, as it turns interlaced channels into whole pictures and takes
    // the best quality a channel offers; otherwise Qt's
    readonly property QtObject player: __createPlayer()

    function __createPlayer(): QtObject {
        const component = Qt.createComponent("org.kde.plank.player", "MpvPlayer", Component.PreferSynchronous);
        const passthrough = AppSettings.passthrough && Passthrough.available ? Passthrough.codecs : "";
        const mpv = component.status === Component.Ready ? component.createObject(videoArea, { passthrough: passthrough }) : null;
        if (mpv) {
            mpv.anchors.fill = videoArea;
            mpv.source = Qt.binding(() => root.__address);
            if (passthrough.length > 0) {
                Passthrough.setOutputEnabled(true);
            }
            return mpv;
        }
        return qtPlayer.createObject(root);
    }

    Component {
        id: qtPlayer

        MediaPlayer {
            source: root.__address
            videoOutput: videoOutput
            audioOutput: AudioOutput {}
        }
    }

    Connections {
        target: root.player
        // After the player has taken the new address, which starts paused
        function onSourceChanged(): void {
            Qt.callLater(() => {
                if (root.__address.toString().length > 0) {
                    root.player.play();
                }
            });
        }
        function onMediaStatusChanged(): void {
            const status = root.player.mediaStatus;
            if (status === MediaPlayer.LoadedMedia || status === MediaPlayer.BufferedMedia) {
                root.__pictureShown = root.__address.toString().length > 0;
            }
            // A live channel never ends, unless it stopped sending
            if (root.player.mediaStatus === MediaPlayer.EndOfMedia && root.__address.toString().length > 0) {
                root.__error = i18n("The channel stopped sending.");
            }
        }
    }

    // Changes to the channel a step away in the list, going round at the ends. The name shows at once;
    // the channel starts once the keys are let go for a moment, so going through several is quick
    function step(direction: int): void {
        if (channels.length === 0) {
            return;
        }
        const index = ((channelIndex < 0 ? 0 : channelIndex + direction) % channels.length + channels.length) % channels.length;
        __stop();
        channel = channels[index];
        info.show();
        tuneTimer.restart();
    }

    Timer {
        id: tuneTimer
        interval: 700
        onTriggered: root.tune()
    }

    // Starts the channel shown
    function tune(): void {
        tuneTimer.stop();
        __stop();
        if (!channel) {
            return;
        }
        AppSettings.lastChannel = channel.Id;
        __opening = true;
        startTimeout.restart();
        const asked = channel.Id;
        Jellyfin.liveStream(asked, (failure, address, liveStreamId) => {
            if (root.channel?.Id !== asked || !root.__opening) {
                Jellyfin.closeLiveStream(liveStreamId);
                return;
            }
            root.__opening = false;
            root.__liveStreamId = liveStreamId;
            if (failure.length > 0) {
                root.__error = failure;
                return;
            }
            root.__address = address;
        });
    }

    function __stop(): void {
        __pictureShown = false;
        __opening = false;
        __error = "";
        startTimeout.stop();
        __address = "";
        Jellyfin.closeLiveStream(__liveStreamId);
        __liveStreamId = "";
    }

    // A channel from a playlist can be gone, or just slow to answer: give up after a while
    Timer {
        id: startTimeout
        interval: 20000
        onTriggered: {
            if (root.busy && !root.player.playing) {
                root.__stop();
                root.__error = i18n("The channel didn't start. It may be off the air, or gone from the playlist.");
            }
        }
    }

    // Paused, playing again goes back to what's on now
    function togglePlaying(): void {
        if (player.playing) {
            player.pause();
        } else {
            tune();
        }
        info.show();
    }

    function toggleFavorite(): void {
        if (!channel) {
            return;
        }
        const favorite = !Jellyfin.isFavorite(channel);
        const name = channel.Name;
        Jellyfin.setFavorite(channel, favorite, failure => {
            if (failure.length > 0) {
                toast.show(failure, "dialog-error-symbolic");
            } else {
                toast.show(favorite ? i18nc("@info channel name", "%1 is a favorite", name) : i18nc("@info channel name", "%1 is no longer a favorite", name),
                           favorite ? "starred-symbolic" : "non-starred-symbolic");
            }
        });
    }

    function close(): void {
        __stop();
        T.StackView.view.pop();
    }

    Component.onCompleted: {
        channel = startChannel ?? channels[0] ?? null;
        info.show();
        tune();
    }

    Component.onDestruction: Jellyfin.closeLiveStream(__liveStreamId)

    Connections {
        target: root.T.ApplicationWindow.window
        function onClosing(): void {
            Jellyfin.closeLiveStream(root.__liveStreamId);
        }
    }

    BigscreenUI.BackHandler.enabled: visible
    BigscreenUI.BackHandler.onActivated: {
        // Hides what's on while the channel plays; while it loads, Back leaves
        if (info.shown && !root.failed && !root.busy && root.__pictureShown && player.playing) {
            info.hide();
        } else {
            root.close();
        }
    }

    // Stop on leaving for Home or another app, so two things don't play at once, and start again on coming
    // back. Waits a moment, as the window can lose focus for an instant, such as for a notice
    readonly property bool windowActive: T.ApplicationWindow.window?.active ?? true
    Timer {
        interval: 1500
        running: !root.windowActive && (root.playing || root.busy)
        onTriggered: {
            root.__stop();
            root.__stoppedAway = true;
        }
    }
    onWindowActiveChanged: {
        if (windowActive && __stoppedAway) {
            __stoppedAway = false;
            tune();
        }
    }

    PowerInhibitor {
        keepScreenOn: root.playing
        reason: i18n("Watching TV")
    }

    // The desktop's media controls: next and previous change channel
    MediaControls {
        status: root.playing ? "Playing" : (root.busy ? "Paused" : "Stopped")
        title: root.mediaTitle
        artist: root.artist
        source: root.channel ? Jellyfin.channelUrl(root.channel) : ""
        length: 0
        canGoNext: root.channels.length > 1
        canGoPrevious: root.channels.length > 1
        canSeek: false

        onPlayRequested: if (!root.playing) root.togglePlaying()
        onPauseRequested: root.player.pause()
        onPlayPauseRequested: root.togglePlaying()
        onStopRequested: root.player.pause()
        onNextRequested: root.step(1)
        onPreviousRequested: root.step(-1)
        onRaiseRequested: root.T.ApplicationWindow.window?.requestActivate()
        onQuitRequested: root.T.ApplicationWindow.window?.close()
    }

    background: Rectangle { color: "black" }

    VideoOutput {
        id: videoOutput
        anchors.fill: parent
        fillMode: VideoOutput.PreserveAspectFit
        visible: !(root.player instanceof Item) && root.__pictureShown
    }

    // Where libmpv's player shows its picture
    Item {
        id: videoArea
        anchors.fill: parent
        visible: root.__pictureShown
    }

    // Keys: Up and Down change channel, OK pauses or goes back to what's on now, Menu makes it a favorite,
    // and any other key shows what's on
    Item {
        id: keys

        anchors.fill: parent
        focus: true

        TapHandler {
            onTapped: info.shown ? info.hide() : info.show()
            onDoubleTapped: root.togglePlaying()
        }

        Keys.onPressed: event => {
            switch (event.key) {
            case Qt.Key_Up:
            case Qt.Key_PageUp:
            case Qt.Key_ChannelDown:
                root.step(-1);
                break;
            case Qt.Key_Down:
            case Qt.Key_PageDown:
            case Qt.Key_ChannelUp:
                root.step(1);
                break;
            case Qt.Key_Return:
            case Qt.Key_Enter:
            case Qt.Key_Select:
            case Qt.Key_Space:
                if (root.failed) {
                    root.tune();
                } else {
                    root.togglePlaying();
                }
                break;
            case Qt.Key_Menu:
            case Qt.Key_MenuKB:
            case Qt.Key_Info:
            case Qt.Key_C:
                root.toggleFavorite();
                info.show();
                break;
            case Qt.Key_Escape:
            case Qt.Key_Back:
                event.accepted = false;
                return;
            default:
                info.show();
                event.accepted = false;
                return;
            }
            event.accepted = true;
        }
    }

    // What's on: the channel and its show at the top, how to change channel at the bottom. It shows
    // on changing channel and on a key press, and goes after a few seconds while the channel plays
    Item {
        id: info

        property bool shown: true

        function show(): void {
            shown = true;
            hideTimer.restart();
        }
        function hide(): void {
            shown = false;
        }

        anchors.fill: parent
        opacity: shown || root.failed || root.busy || !root.playing ? 1 : 0
        visible: opacity > 0

        Behavior on opacity {
            NumberAnimation {
                duration: Kirigami.Units.veryLongDuration
            }
        }

        Timer {
            id: hideTimer
            interval: 5000
            onTriggered: info.shown = false
        }

        Kirigami.Theme.colorSet: Kirigami.Theme.Complementary
        Kirigami.Theme.inherit: false

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: Math.round(parent.height * 0.3)
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.rgba(0, 0, 0, 0.8) }
                GradientStop { position: 1; color: "transparent" }
            }
        }
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: Math.round(parent.height * 0.2)
            gradient: Gradient {
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.8) }
            }
        }

        RowLayout {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: root.contentMargins.left
            anchors.rightMargin: root.contentMargins.right
            anchors.topMargin: root.contentMargins.top
            spacing: Kirigami.Units.gridUnit

            Image {
                id: logo
                Layout.preferredWidth: Kirigami.Units.gridUnit * 6
                Layout.preferredHeight: Kirigami.Units.gridUnit * 3.5
                Layout.alignment: Qt.AlignTop
                visible: status === Image.Ready
                asynchronous: true
                fillMode: Image.PreserveAspectFit
                sourceSize.height: Kirigami.Units.gridUnit * 7
                source: root.channel?.ImageTags?.Primary ? Jellyfin.imageUrl(root.channel.Id, "Primary", Kirigami.Units.gridUnit * 7) : ""
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing

                BigscreenUI.Label {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    color: Kirigami.Theme.disabledTextColor
                    type: BigscreenUI.Label.Heading
                    text: {
                        const parts = [];
                        if (root.channel?.ChannelNumber) {
                            parts.push(i18nc("@info channel number", "Channel %1", root.channel.ChannelNumber));
                        }
                        if (root.channelIndex >= 0 && root.channels.length > 1) {
                            parts.push(i18nc("@info place in the list of channels", "%1 of %2", root.channelIndex + 1, root.channels.length));
                        }
                        if (root.channel && Jellyfin.favoriteRevision >= 0 && Jellyfin.isFavorite(root.channel)) {
                            parts.push(i18n("Favorite"));
                        }
                        return parts.join("  ·  ");
                    }
                }
                BigscreenUI.Label {
                    Layout.fillWidth: true
                    text: root.mediaTitle
                    font.pixelSize: Kirigami.Units.gridUnit * 2.2
                    font.weight: Font.Light
                    elide: Text.ElideRight
                }
                BigscreenUI.Label {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    type: BigscreenUI.Label.Heading
                    elide: Text.ElideRight
                    text: {
                        if (!root.program) {
                            return "";
                        }
                        const start = root.program.StartDate ? new Date(root.program.StartDate) : null;
                        const end = root.program.EndDate ? new Date(root.program.EndDate) : null;
                        return start && end
                            ? i18nc("@info show, start and end times", "%1  ·  %2 – %3", root.program.Name,
                                    start.toLocaleTimeString(Qt.locale(), Locale.ShortFormat), end.toLocaleTimeString(Qt.locale(), Locale.ShortFormat))
                            : (root.program.Name ?? "");
                    }
                }
            }

            BigscreenUI.Label {
                Layout.alignment: Qt.AlignTop
                text: clock.text
                font.pixelSize: Kirigami.Units.gridUnit * 2
                font.weight: Font.Light
                font.features: ({ "tnum": 1 })
            }
        }

        BigscreenUI.Label {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: root.contentMargins.bottom
            color: Kirigami.Theme.disabledTextColor
            type: BigscreenUI.Label.Heading
            text: !root.playing && !root.busy && !root.failed
                ? i18n("Paused  ·  OK goes back to what's on now")
                : i18n("▲ ▼ Change channel  ·  OK Pause  ·  Menu Favorite")
        }
    }

    // The time of day while the information shows
    QtObject {
        id: clock
        property string text: ""
    }
    Timer {
        interval: 1000
        repeat: true
        running: info.visible
        triggeredOnStart: true
        onTriggered: clock.text = new Date().toLocaleTimeString(Qt.locale(), Locale.ShortFormat)
    }

    BigscreenUI.BusyIndicator {
        anchors.centerIn: parent
        running: root.busy
        visible: running
    }

    BigscreenUI.PlaceholderMessage {
        anchors.centerIn: parent
        width: Math.min(parent.width - root.contentMargins.left - root.contentMargins.right, implicitWidth)
        visible: root.failed && !tuneTimer.running

        Kirigami.Theme.colorSet: Kirigami.Theme.Complementary
        Kirigami.Theme.inherit: false

        iconName: "dialog-error-symbolic"
        text: i18n("This channel isn't playing")
        explanation: {
            const reason = root.__error.length > 0 ? root.__error : root.player.errorString;
            return reason + "\n\n" + i18n("Press OK to try again, or Up and Down for another channel.");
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
        sequence: "Media Pause"
        enabled: root.visible
        onActivated: root.player.pause()
    }
    Shortcut {
        sequence: "Media Stop"
        enabled: root.visible
        onActivated: root.close()
    }
    Shortcut {
        sequence: "Media Next"
        enabled: root.visible
        onActivated: root.step(1)
    }
    Shortcut {
        sequence: "Media Previous"
        enabled: root.visible
        onActivated: root.step(-1)
    }
}
