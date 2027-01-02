// SPDX-FileCopyrightText: 2027 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

import org.kde.kirigami as Kirigami
import org.kde.bigscreen.ui as BigscreenUI
import org.kde.plank.player

// The Live TV tab: the media server's channels, favorites first, with a field to find one by name.
// A playlist can have a thousand channels or more, so favorites and finding matter more than scrolling.
BigscreenUI.Page {
    id: root

    readonly property T.ApplicationWindow window: T.ApplicationWindow.window

    // Every channel, in the server's order
    property var channels: []
    property bool loading: false
    property string error: ""
    property double __loadedAt: 0

    // The channels shown: those whose name has what was typed, favorites first
    readonly property var shown: {
        Jellyfin.favoriteRevision;
        const words = field.text.trim().toLowerCase().split(/\s+/).filter(word => word.length > 0);
        const matches = words.length === 0 ? channels
            : channels.filter(channel => {
                const name = `${channel.ChannelNumber ?? ""} ${channel.Name ?? ""}`.toLowerCase();
                return words.every(word => name.includes(word));
            });
        return matches.filter(channel => Jellyfin.isFavorite(channel)).concat(matches.filter(channel => !Jellyfin.isFavorite(channel)));
    }

    // The channel watched last, when it's still there
    readonly property var lastChannel: AppSettings.lastChannel.length > 0 ? (channels.find(channel => channel.Id === AppSettings.lastChannel) ?? null) : null

    function reload(): void {
        if (!Jellyfin.signedIn) {
            channels = [];
            return;
        }
        loading = channels.length === 0;
        Jellyfin.liveTvChannels((failure, found) => {
            loading = false;
            error = failure;
            if (failure.length === 0 || channels.length === 0) {
                channels = found;
                __loadedAt = Date.now();
            }
            if (__focusWhenLoaded && field.activeFocus && field.text.length === 0 && list.count > 0) {
                list.forceActiveFocus();
            }
            __focusWhenLoaded = false;
        });
    }

    function focusContent(): void {
        if (list.count > 0) {
            list.forceActiveFocus();
        } else {
            // Until the channels are loaded; then the list takes it
            __focusWhenLoaded = true;
            field.forceActiveFocus();
        }
    }
    property bool __focusWhenLoaded: false

    // Puts the list on the channel watched last, as on coming back from watching it
    function __showLastChannel(): void {
        const index = shown.findIndex(channel => channel.Id === AppSettings.lastChannel);
        if (index >= 0) {
            list.currentIndex = index;
            list.positionViewAtIndex(index, ListView.Contain);
        }
    }

    function watch(channel: var): void {
        window.watchChannel(channel, shown);
    }

    function toggleFavorite(channel: var): void {
        const favorite = !Jellyfin.isFavorite(channel);
        const id = channel.Id;
        Jellyfin.setFavorite(channel, favorite, failure => {
            if (failure.length > 0) {
                toast.show(failure, "dialog-error-symbolic");
                return;
            }
            toast.show(favorite ? i18nc("@info channel name", "%1 is a favorite", channel.Name) : i18nc("@info channel name", "%1 is no longer a favorite", channel.Name),
                       favorite ? "starred-symbolic" : "non-starred-symbolic");
            // The channel moves, so keep the focus on it
            Qt.callLater(() => {
                const index = root.shown.findIndex(item => item.Id === id);
                if (index >= 0) {
                    list.currentIndex = index;
                }
            });
        });
    }

    // Loaded when first shown, and again when shown after a while, for what's on now and new channels.
    // Tabs count as visible before they're ever shown, so it goes by the tab being the one shown
    readonly property bool shownTab: T.StackView.status === T.StackView.Active
    onShownTabChanged: {
        if (shownTab && (channels.length === 0 || Date.now() - __loadedAt > 5 * 60000)) {
            reload();
        } else if (shownTab) {
            __showLastChannel();
        }
    }

    Connections {
        target: Jellyfin
        function onSignedInChanged(): void {
            root.channels = [];
            if (root.shownTab) {
                root.reload();
            }
        }
    }

    background: BigscreenUI.BackdropImage {
        useAmbientFallback: true
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.topMargin: root.contentMargins.top
        spacing: Kirigami.Units.largeSpacing

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: root.contentMargins.left
            Layout.rightMargin: root.contentMargins.right
            spacing: Kirigami.Units.gridUnit

            BigscreenUI.TextField {
                id: field

                Layout.fillWidth: true
                Layout.maximumWidth: Kirigami.Units.gridUnit * 30

                placeholderText: i18n("Find a channel")
                inputMethodHints: Qt.ImhNoPredictiveText

                onAccepted: root.focusContent()
                Keys.onDownPressed: event => {
                    if (backRow.visible) {
                        backRow.forceActiveFocus();
                    } else if (list.count > 0) {
                        list.forceActiveFocus();
                    } else {
                        event.accepted = false;
                    }
                }
                // A new search starts at the top of what it found
                onTextChanged: list.currentIndex = 0
            }

            Item {
                Layout.fillWidth: true
            }

            BigscreenUI.Label {
                visible: root.channels.length > 0
                color: Kirigami.Theme.disabledTextColor
                text: root.shown.length === root.channels.length
                    ? i18np("%1 channel", "%1 channels", root.channels.length)
                    : i18nc("@info channels found of all", "%1 of %2 channels", root.shown.length, root.channels.length)
            }
        }

        // Back to the channel watched last, above the list
        BigscreenUI.ButtonDelegate {
            id: backRow

            Layout.fillWidth: true
            Layout.leftMargin: root.contentMargins.left
            Layout.rightMargin: root.contentMargins.right
            visible: root.lastChannel !== null && field.text.trim().length === 0
            icon.name: "media-playback-start"
            text: root.lastChannel ? i18nc("@action channel name", "Back to %1", root.lastChannel.Name) : ""

            onClicked: root.watch(root.lastChannel)
            Keys.onUpPressed: field.forceActiveFocus()
            Keys.onDownPressed: event => {
                if (list.count > 0) {
                    list.forceActiveFocus();
                } else {
                    event.accepted = false;
                }
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            BigscreenUI.ListView {
                id: list

                anchors.fill: parent
                model: root.shown
                visible: count > 0
                focus: true

                // Up from the first row goes back above the list
                Keys.priority: Keys.AfterItem
                Keys.onUpPressed: backRow.visible ? backRow.forceActiveFocus() : field.forceActiveFocus()

                delegate: ChannelRow {}
            }

            BigscreenUI.BusyIndicator {
                anchors.centerIn: parent
                running: root.loading
                visible: running
            }

            BigscreenUI.PlaceholderMessage {
                anchors.centerIn: parent
                width: Math.min(parent.width - Kirigami.Units.gridUnit * 4, implicitWidth)
                visible: !root.loading && list.count === 0

                iconName: root.error.length > 0 ? "dialog-error-symbolic" : (root.channels.length > 0 ? "edit-find" : "video-television")
                text: root.error.length > 0 ? i18n("Couldn't load the channels")
                    : (root.channels.length > 0 ? i18n("No channel called “%1”", field.text.trim()) : i18n("No channels"))
                explanation: root.error.length > 0 ? root.error
                    : (root.channels.length > 0 ? i18n("Try fewer letters or another word.")
                                                : i18n("Add a tuner, such as an IPTV playlist, in the media server's dashboard under Live TV."))
                helpfulAction: root.error.length > 0 ? retryAction : null
            }
        }
    }

    BigscreenUI.Toast {
        id: toast
    }

    Kirigami.Action {
        id: retryAction
        text: i18n("Try again")
        icon.name: "view-refresh"
        onTriggered: root.reload()
    }

    // A channel: its logo, number and name, what's on now when the server has a guide, and a star for favorites
    component ChannelRow: BigscreenUI.ButtonDelegate {
        id: row

        required property var modelData
        required property int index

        readonly property var program: modelData.CurrentProgram ?? null

        width: ListView.view.rowWidth
        text: modelData.ChannelNumber ? i18nc("@item channel number and name", "%1  %2", modelData.ChannelNumber, modelData.Name) : (modelData.Name ?? "")
        description: {
            if (!program) {
                return "";
            }
            const end = program.EndDate ? new Date(program.EndDate) : null;
            return end ? i18nc("@info show on now, and when it ends", "%1 · until %2", program.Name, end.toLocaleTimeString(Qt.locale(), Locale.ShortFormat))
                       : (program.Name ?? "");
        }

        // Logos are as often white as dark, so they sit on a middle grey that shows both
        leading: Rectangle {
            implicitWidth: Kirigami.Units.gridUnit * 4
            implicitHeight: Kirigami.Units.gridUnit * 2.25
            radius: Kirigami.Units.cornerRadius
            color: "#8e9297"

            Image {
                id: logo
                anchors.fill: parent
                anchors.margins: Kirigami.Units.smallSpacing
                asynchronous: true
                fillMode: Image.PreserveAspectFit
                // A fixed size, as the row's size isn't known yet when the picture is first asked for
                sourceSize.height: Kirigami.Units.gridUnit * 5
                source: row.modelData.ImageTags?.Primary ? Jellyfin.imageUrl(row.modelData.Id, "Primary", Kirigami.Units.gridUnit * 5) : ""
            }
            Kirigami.Icon {
                anchors.centerIn: parent
                width: Kirigami.Units.iconSizes.medium
                height: width
                visible: logo.status !== Image.Ready
                source: "video-television"
                color: "#eff0f1"
                isMask: true
            }
        }

        trailing: Kirigami.Icon {
            implicitWidth: Kirigami.Units.iconSizes.smallMedium
            implicitHeight: implicitWidth
            source: "starred-symbolic"
            visible: Jellyfin.favoriteRevision >= 0 && Jellyfin.isFavorite(row.modelData)
        }

        onClicked: root.watch(modelData)
        // Menu, Info, C (keyboards without a Menu key) or a long press make it a favorite, or not
        onPressAndHold: root.toggleFavorite(modelData)
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Menu || event.key === Qt.Key_MenuKB || event.key === Qt.Key_Info || event.key === Qt.Key_C) {
                root.toggleFavorite(modelData);
                event.accepted = true;
            }
        }
    }
}
