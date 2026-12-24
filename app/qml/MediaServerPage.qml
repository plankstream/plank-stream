// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T

import org.kde.kirigami as Kirigami
import org.kde.bigscreen.ui as BigscreenUI
import org.kde.plank.player

// The Media Server tab: the libraries on the connected server, then what was added lately
BigscreenUI.Page {
    id: root

    readonly property T.ApplicationWindow window: T.ApplicationWindow.window

    readonly property real cardScale: Math.max(0.6, Math.min(1, width / 1600))

    property var libraries: []
    property var latestShows: []
    property var latestMovies: []
    property var latestMusic: []
    property bool loading: false
    property string error: ""

    background: BigscreenUI.BackdropImage {
        useAmbientFallback: true
        // The picture of the card in focus
        source: Jellyfin.signedIn && loader.item ? (loader.item.currentItem?.currentItem?.source ?? "") : ""
    }

    function focusContent(): void {
        loader.item?.forceActiveFocus();
    }

    // The latest of every library of a kind, one after another
    function __latestOf(kind: string, assign: var): void {
        const ids = libraries.filter(library => library.CollectionType === kind).map(library => library.Id);
        const lists = [];
        let left = ids.length;
        if (left === 0) {
            assign([]);
        }
        ids.forEach((id, index) => Jellyfin.latest(id, (failure, items) => {
            lists[index] = items;
            if (--left === 0) {
                assign([].concat(...lists));
            }
        }));
    }

    function reload(refreshing: bool): void {
        if (!Jellyfin.signedIn) {
            libraries = [];
            latestShows = [];
            latestMovies = [];
            latestMusic = [];
            return;
        }
        loading = !refreshing;
        Jellyfin.libraries((failure, items) => {
            loading = false;
            if (refreshing && failure.length > 0) {
                return;
            }
            error = failure;
            libraries = items;
            __latestOf("tvshows", found => root.latestShows = found);
            __latestOf("movies", found => root.latestMovies = found);
            __latestOf("music", found => root.latestMusic = found);
        });
    }

    // Folders, series and seasons open as a page; the rest plays
    function open(item: var): void {
        if (Jellyfin.isFolder(item)) {
            const title = item.Type === "Season" && item.SeriesName
                ? i18nc("@title series name and season name", "%1 · %2", item.SeriesName, item.Name)
                : Jellyfin.itemTitle(item);
            window.browseServer(item.Id, title, Jellyfin.serverName || i18n("Media Server"));
        } else {
            window.play(Jellyfin.itemUrl(item), []);
        }
    }

    function heading(item: var): string {
        return item.SeriesName || item.Name || "";
    }

    function subtitle(item: var): string {
        if (item.Type === "Episode") {
            return item.ParentIndexNumber !== undefined && item.IndexNumber !== undefined
                ? i18nc("@info season and episode numbers, episode name", "S%1E%2 · %3", item.ParentIndexNumber, item.IndexNumber, item.Name)
                : item.Name;
        }
        if (item.Type === "Season") {
            return item.Name;
        }
        if (item.Type === "MusicAlbum") {
            return item.AlbumArtist || (item.ProductionYear ? String(item.ProductionYear) : "");
        }
        return item.ProductionYear ? String(item.ProductionYear) : "";
    }

    Component.onCompleted: reload(false)
    onVisibleChanged: {
        if (visible && libraries.length > 0) {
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
    }

    // Ctrl+F, or a remote's search button
    Shortcut {
        sequences: [StandardKey.Find, "Search"]
        enabled: root.visible && Jellyfin.signedIn
        onActivated: root.window.searchServer()
    }

    Loader {
        id: loader

        anchors.fill: parent
        focus: true
        sourceComponent: !Jellyfin.signedIn ? notConnectedComponent
                       : (root.libraries.length > 0 ? railsComponent
                       : (root.loading ? loadingComponent : problemComponent))
    }

    // A card for an item from the server, as a poster, a square or a wide picture
    component ItemCard: BigscreenUI.MediaCard {
        id: itemCard

        required property var modelData
        // Libraries have no menu
        property bool hasMenu: true
        property real aspectRatio: 2 / 3
        property real widthUnits: 10

        artworkWidth: Math.round(Kirigami.Units.gridUnit * widthUnits * root.cardScale)
        artworkHeight: Math.round(artworkWidth / aspectRatio)
        source: aspectRatio > 1 ? Jellyfin.wideImage(modelData, Math.round(artworkHeight * 1.5))
                                : Jellyfin.posterImage(modelData, Math.round(artworkHeight * 1.5))
        placeholderIconName: Jellyfin.isAudioItem(modelData) || modelData.Type === "MusicAlbum" ? "media-album-cover" : "video-x-generic"
        text: root.heading(modelData)
        subtitle: root.subtitle(modelData)
        // A mark set here shows at once, without loading the rows again and losing the place
        watched: Jellyfin.playedRevision >= 0 && Jellyfin.isPlayed(modelData)

        onClicked: root.open(modelData)
        // Menu, Info, C (keyboards without a Menu key) or a long press for more, such as marking it watched
        onPressAndHold: if (hasMenu) menu.show(modelData, itemCard)
        Keys.onPressed: event => {
            if (hasMenu && (event.key === Qt.Key_Menu || event.key === Qt.Key_Info || event.key === Qt.Key_C)) {
                menu.show(modelData, itemCard);
                event.accepted = true;
            }
        }
    }

    ServerItemMenu {
        id: menu
        onOpenRequested: item => root.open(item)
    }

    Component {
        id: railsComponent

        BigscreenUI.RailView {
            id: rails

            topMargin: Kirigami.Units.gridUnit
            bottomMargin: root.contentMargins.bottom
            focus: true

            // Searching the server comes first, as a button to keep the rows below quick to reach
            FocusScope {
                implicitHeight: searchButton.implicitHeight

                BigscreenUI.Button {
                    id: searchButton
                    x: root.contentMargins.left
                    focus: true
                    text: i18n("Search")
                    icon.name: "edit-find"
                    onClicked: root.window.searchServer()
                }
            }

            BigscreenUI.ContentRail {
                title: Jellyfin.serverName ? i18nc("@title server name", "Libraries on %1", Jellyfin.serverName) : i18n("Libraries")
                model: root.libraries
                delegate: ItemCard {
                    aspectRatio: 16 / 9
                    widthUnits: 16
                    placeholderIconName: "folder-videos"
                    text: modelData.Name
                    subtitle: ""
                    watched: false
                    hasMenu: false
                    source: Jellyfin.itemImage(modelData, Math.round(artworkHeight * 1.5))
                }
            }

            BigscreenUI.ContentRail {
                title: i18n("Latest Shows")
                visible: count > 0
                model: root.latestShows
                delegate: ItemCard {}
            }

            BigscreenUI.ContentRail {
                title: i18n("Latest Movies")
                visible: count > 0
                model: root.latestMovies
                delegate: ItemCard {}
            }

            BigscreenUI.ContentRail {
                title: i18n("Latest Music")
                visible: count > 0
                model: root.latestMusic
                delegate: ItemCard {
                    aspectRatio: 1
                    widthUnits: 11
                    watched: false
                }
            }
        }
    }

    Component {
        id: loadingComponent

        Item {
            BigscreenUI.BusyIndicator {
                anchors.centerIn: parent
                running: true
            }
        }
    }

    Component {
        id: problemComponent

        FocusScope {
            BigscreenUI.PlaceholderMessage {
                anchors.centerIn: parent
                width: Math.min(parent.width - Kirigami.Units.gridUnit * 4, implicitWidth)
                focus: true

                iconName: root.error.length > 0 ? "dialog-error-symbolic" : "folder-open"
                text: root.error.length > 0 ? i18n("Can't load the libraries") : i18n("No libraries on this server")
                explanation: root.error
                helpfulAction: Kirigami.Action {
                    text: i18n("Try again")
                    icon.name: "view-refresh"
                    onTriggered: root.reload(false)
                }
            }
        }
    }

    Component {
        id: notConnectedComponent

        FocusScope {
            BigscreenUI.PlaceholderMessage {
                anchors.centerIn: parent
                width: Math.min(parent.width - Kirigami.Units.gridUnit * 4, implicitWidth)
                focus: true

                iconName: "network-server-symbolic"
                text: i18n("No media server connected")
                explanation: i18n("Connect to your Jellyfin server to play its films, series and music. You can also do this in Settings.")
                helpfulAction: Kirigami.Action {
                    text: i18n("Connect")
                    icon.name: "network-connect"
                    onTriggered: root.window.connectServer()
                }
            }
        }
    }
}
