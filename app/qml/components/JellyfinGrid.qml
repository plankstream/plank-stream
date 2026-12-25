// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

import org.kde.kirigami as Kirigami
import org.kde.bigscreen.ui as BigscreenUI
import org.kde.plank.player

// A grid of the libraries on a Jellyfin server, or of the items in one of them; folders open, the rest play
FocusScope {
    id: root

    // The folder to show, or "" for the libraries
    property string parentId
    property string heading
    property string subheading

    readonly property T.ApplicationWindow window: T.ApplicationWindow.window

    property var items: []
    property bool loading: false
    property string error: ""

    // Loads the items again; quietly keeps the current ones and place when only refreshing
    function reload(refreshing: bool): void {
        if (!Jellyfin.signedIn) {
            items = [];
            return;
        }
        loading = !refreshing;
        error = "";
        const index = grid.currentIndex;
        const hadFocus = grid.activeFocus;
        const done = (failure, result) => {
            loading = false;
            if (refreshing && failure.length > 0) {
                return;
            }
            const keepFocus = hadFocus || grid.activeFocus;
            error = failure;
            items = result;
            if (refreshing) {
                grid.currentIndex = Math.min(index, grid.count - 1);
                grid.positionViewAtIndex(grid.currentIndex, GridView.Contain);
                if (keepFocus) {
                    grid.currentItem?.forceActiveFocus();
                }
            } else if (grid.activeFocus || root.activeFocus) {
                root.focusContent();
            }
        };
        if (parentId.length === 0) {
            Jellyfin.libraries(done);
        } else {
            Jellyfin.items(parentId, done);
        }
    }

    function focusContent(): void {
        if (grid.count > 0) {
            grid.currentIndex = Math.max(grid.currentIndex, 0);
            grid.currentItem?.forceActiveFocus();
        } else if (!loading) {
            message.forceActiveFocus();
        } else {
            grid.forceActiveFocus();
        }
    }

    // Posters for films and series, squares for music, wide pictures for the rest
    readonly property real aspectRatio: {
        const ratios = items.map(item => item.PrimaryImageAspectRatio).filter(ratio => ratio > 0).sort();
        if (ratios.length === 0) {
            return parentId.length === 0 ? 16 / 9 : 2 / 3;
        }
        const middle = ratios[Math.floor(ratios.length / 2)];
        return middle < 0.85 ? 2 / 3 : (middle < 1.3 ? 1 : 16 / 9);
    }

    function playableUrls(): var {
        return items.filter(item => !Jellyfin.isFolder(item)).map(item => Jellyfin.itemUrl(item));
    }

    function subtitleFor(item: var): string {
        if (Jellyfin.isFolder(item)) {
            // Series and seasons say how much is left to watch
            const unwatched = item.UserData?.UnplayedItemCount ?? 0;
            if ((item.Type === "Series" || item.Type === "Season") && (item.UserData?.Played || unwatched > 0)) {
                const left = unwatched > 0 ? i18ncp("@info episodes not watched yet", "%1 unwatched", "%1 unwatched", unwatched) : i18n("Watched");
                return item.Type === "Series" && item.ProductionYear ? i18nc("@info year and what is left to watch", "%1 · %2", item.ProductionYear, left) : left;
            }
            if (item.Type === "Series" && item.ProductionYear) {
                return String(item.ProductionYear);
            }
            return item.ChildCount > 0 ? i18ncp("@info number of items in a folder", "%1 item", "%1 items", item.ChildCount) : "";
        }
        const parts = [];
        if (item.ProductionYear && item.Type !== "Episode") {
            parts.push(String(item.ProductionYear));
        }
        if (item.RunTimeTicks > 0) {
            parts.push(MediaFiles.formatTime(item.RunTimeTicks / 10000));
        }
        return parts.join(" · ");
    }

    // Folders open as a page, films and episodes their details; the rest plays
    function open(item: var): void {
        if (!Jellyfin.isFolder(item) && !Jellyfin.isAudioItem(item)) {
            window.showServerDetails(item, playableUrls());
            return;
        }
        play(item);
    }

    function play(item: var): void {
        if (item.Type === "MusicAlbum") {
            window.playAlbum(item);
            return;
        }
        if (Jellyfin.isFolder(item)) {
            window.browseServer(item.Id, Jellyfin.itemTitle(item), heading);
        } else {
            window.play(Jellyfin.itemUrl(item), playableUrls());
        }
    }

    Component.onCompleted: reload(false)

    // Watched marks and progress change on other devices too, so refresh when shown again
    onVisibleChanged: {
        if (visible && items.length > 0) {
            reload(true);
        }
    }

    Connections {
        target: Jellyfin
        function onSignedInChanged(): void {
            root.reload(false);
        }
        function onPlaybackChanged(): void {
            root.reload(true);
        }
        // Series and seasons count what is left, so get them again
        function onWatchedChanged(): void {
            root.reload(true);
        }
    }

    ServerItemMenu {
        id: menu
        onOpenRequested: item => root.play(item)
        onDetailsRequested: item => root.window.showServerDetails(item, root.playableUrls())
    }

    BigscreenUI.MediaGrid {
        id: grid

        anchors.fill: parent
        model: root.items
        focus: true
        artworkAspectRatio: root.aspectRatio
        minimumCardWidth: Kirigami.Units.gridUnit * (root.aspectRatio < 1 ? 9 : (root.aspectRatio < 1.3 ? 11 : 15))

        // The heading only shows where this is, so up from the top row goes on to the tabs
        header: Item {
            width: grid.width - grid.leftMargin - grid.rightMargin - grid.columnSpacing
            height: headerLayout.implicitHeight + Kirigami.Units.gridUnit * 2

            RowLayout {
                id: headerLayout

                anchors.left: parent.left
                anchors.right: parent.right
                spacing: Kirigami.Units.gridUnit

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing

                    BigscreenUI.Label {
                        Layout.fillWidth: true
                        text: root.heading
                        type: BigscreenUI.Label.Heading
                        elide: Text.ElideRight
                    }
                    BigscreenUI.Label {
                        Layout.fillWidth: true
                        visible: text.length > 0
                        text: root.subheading
                        color: Kirigami.Theme.disabledTextColor
                        elide: Text.ElideRight
                    }
                }
            }
        }

        delegate: BigscreenUI.MediaCard {
            id: card

            required property var modelData
            readonly property bool folder: Jellyfin.isFolder(modelData)
            readonly property url itemUrl: Jellyfin.itemUrl(modelData)

            artworkWidth: GridView.view.cardWidth
            artworkHeight: GridView.view.artworkHeight

            source: Jellyfin.itemImage(modelData, Math.round(artworkHeight * 1.5))
            placeholderIconName: folder ? "folder-videos" : (Jellyfin.isAudioItem(modelData) ? "audio-x-generic" : "video-x-generic")
            text: Jellyfin.itemTitle(modelData)
            subtitle: root.subtitleFor(modelData)
            // The server knows what was watched on every device
            progress: {
                if (folder || (Jellyfin.playedRevision >= 0 && Jellyfin.markedHere(modelData))) {
                    return -1;
                }
                const played = modelData.UserData?.PlayedPercentage ?? 0;
                return played > 0 ? played / 100 : -1;
            }
            // Series and seasons count as watched when every episode is
            watched: Jellyfin.playedRevision >= 0 && Jellyfin.isPlayed(modelData)

            onClicked: root.open(modelData)
            // Menu, Info, C (keyboards without a Menu key) or a long press for more, such as marking it watched
            onPressAndHold: menu.show(modelData, card)
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Menu || event.key === Qt.Key_Info || event.key === Qt.Key_C) {
                    menu.show(modelData, card);
                    event.accepted = true;
                }
            }
        }
    }

    BigscreenUI.BusyIndicator {
        anchors.centerIn: parent
        running: root.loading && grid.count === 0
        visible: running
    }

    Item {
        anchors.fill: parent
        anchors.topMargin: grid.topMargin + (grid.headerItem?.height ?? 0)
        visible: !root.loading && grid.count === 0

        BigscreenUI.PlaceholderMessage {
            id: message

            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.max(0, (parent.height - height) / 2)
            width: Math.min(parent.width - Kirigami.Units.gridUnit * 4, implicitWidth)

            iconName: root.error.length > 0 ? "dialog-error-symbolic" : "folder-open"
            text: root.error.length > 0 ? i18n("Can't load this from the server") : i18n("Nothing to play here")
            explanation: root.error
            helpfulAction: Kirigami.Action {
                text: i18n("Try again")
                icon.name: "view-refresh"
                visible: root.error.length > 0
                onTriggered: root.reload(false)
            }

        }
    }
}
