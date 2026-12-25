// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

import org.kde.kirigami as Kirigami
import org.kde.bigscreen.ui as BigscreenUI
import org.kde.plank.player

// Searching the media server by name, with what matches in a row for each kind, opened over the tabs
BigscreenUI.Page {
    id: root

    readonly property T.ApplicationWindow window: T.ApplicationWindow.window

    readonly property real cardScale: Math.max(0.6, Math.min(1, width / 1600))

    property var movies: []
    property var shows: []
    property var episodes: []
    property var artists: []
    property var albums: []
    property var songs: []

    property int __pending: 0
    // Answers to an earlier search are left out
    property int __serial: 0
    property string __searched: ""

    readonly property bool found: movies.length + shows.length + episodes.length + artists.length + albums.length + songs.length > 0

    function search(): void {
        const term = field.text.trim();
        const serial = ++__serial;
        __searched = term;
        if (term.length === 0) {
            movies = shows = episodes = artists = albums = songs = [];
            __pending = 0;
            return;
        }
        const kinds = [
            ["Movie", items => root.movies = items],
            ["Series", items => root.shows = items],
            ["Episode", items => root.episodes = items],
            ["MusicArtist", items => root.artists = items],
            ["MusicAlbum", items => root.albums = items],
            ["Audio", items => root.songs = items]
        ];
        __pending = kinds.length;
        for (const [type, assign] of kinds) {
            Jellyfin.search(term, type, (error, items) => {
                if (serial !== root.__serial) {
                    return;
                }
                assign(items);
                root.__pending--;
            });
        }
    }

    // Folders, series and albums open as a page; the rest plays, songs one after another
    function open(item: var, list: var): void {
        if (!Jellyfin.isFolder(item) && !Jellyfin.isAudioItem(item)) {
            window.showServerDetails(item, []);
            return;
        }
        play(item, list);
    }

    function play(item: var, list: var): void {
        if (item.Type === "MusicAlbum") {
            window.playAlbum(item);
            return;
        }
        if (Jellyfin.isFolder(item)) {
            const title = item.Type === "Season" && item.SeriesName
                ? i18nc("@title series name and season name", "%1 · %2", item.SeriesName, item.Name)
                : Jellyfin.itemTitle(item);
            window.browseServer(item.Id, title, i18nc("@title where a page was opened from", "Search"));
        } else if (Jellyfin.isAudioItem(item)) {
            window.play(Jellyfin.itemUrl(item), list.map(song => Jellyfin.itemUrl(song)));
        } else {
            window.play(Jellyfin.itemUrl(item), []);
        }
    }

    function heading(item: var): string {
        return item.Type === "Episode" ? (item.SeriesName || item.Name || "") : (item.Name ?? "");
    }

    function subtitle(item: var): string {
        switch (item.Type) {
        case "Episode":
            return item.ParentIndexNumber !== undefined && item.IndexNumber !== undefined
                ? i18nc("@info season and episode numbers, episode name", "S%1E%2 · %3", item.ParentIndexNumber, item.IndexNumber, item.Name)
                : item.Name;
        case "MusicAlbum":
            return item.AlbumArtist || (item.ProductionYear ? String(item.ProductionYear) : "");
        case "Audio":
            return [item.AlbumArtist || (item.Artists ?? [])[0] || "", item.Album || ""].filter(part => part.length > 0).join(" · ");
        case "MusicArtist":
            return "";
        default:
            return item.ProductionYear ? String(item.ProductionYear) : "";
        }
    }

    header: null
    background: BigscreenUI.BackdropImage {
        useAmbientFallback: true
        // The picture of the card in focus
        source: rails.activeFocus ? (rails.currentItem?.currentItem?.source ?? "") : ""
    }

    BigscreenUI.BackHandler.enabled: visible
    BigscreenUI.BackHandler.onActivated: {
        // Back from the results goes to the search field first
        if (rails.activeFocus) {
            field.forceActiveFocus();
        } else {
            T.StackView.view.pop();
        }
    }

    T.StackView.onActivated: {
        if (!rails.activeFocus) {
            field.forceActiveFocus();
        }
    }

    // Searches once typing pauses
    Timer {
        id: searchTimer
        interval: 400
        onTriggered: root.search()
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.topMargin: root.contentMargins.top
        spacing: Kirigami.Units.gridUnit

        BigscreenUI.TextField {
            id: field

            Layout.fillWidth: true
            Layout.leftMargin: root.contentMargins.left
            Layout.rightMargin: root.contentMargins.right
            Layout.maximumWidth: Kirigami.Units.gridUnit * 40 + root.contentMargins.left + root.contentMargins.right

            placeholderText: Jellyfin.serverName ? i18nc("@info:placeholder server name", "Search %1", Jellyfin.serverName) : i18n("Search the media server")
            inputMethodHints: Qt.ImhNoPredictiveText

            onTextEdited: searchTimer.restart()
            onAccepted: {
                searchTimer.stop();
                if (text.trim() !== root.__searched) {
                    root.search();
                }
                if (root.found) {
                    rails.forceActiveFocus();
                }
            }
            Keys.onDownPressed: event => {
                if (root.found) {
                    rails.forceActiveFocus();
                } else {
                    event.accepted = false;
                }
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            BigscreenUI.RailView {
                id: rails

                anchors.fill: parent
                topMargin: Kirigami.Units.largeSpacing
                bottomMargin: root.contentMargins.bottom
                visible: root.found

                // Up from the first row, which the rows leave alone, goes back to the search field
                Keys.priority: Keys.AfterItem
                Keys.onUpPressed: field.forceActiveFocus()

                BigscreenUI.ContentRail {
                    title: i18n("Movies")
                    model: root.movies
                    delegate: ItemCard { list: root.movies }
                }
                BigscreenUI.ContentRail {
                    title: i18n("Shows")
                    model: root.shows
                    delegate: ItemCard { list: root.shows }
                }
                BigscreenUI.ContentRail {
                    title: i18n("Episodes")
                    model: root.episodes
                    delegate: ItemCard {
                        list: root.episodes
                        aspectRatio: 16 / 9
                        widthUnits: 16
                    }
                }
                BigscreenUI.ContentRail {
                    title: i18n("Artists")
                    model: root.artists
                    delegate: ItemCard {
                        list: root.artists
                        aspectRatio: 1
                        widthUnits: 10
                    }
                }
                BigscreenUI.ContentRail {
                    title: i18n("Albums")
                    model: root.albums
                    delegate: ItemCard {
                        list: root.albums
                        aspectRatio: 1
                        widthUnits: 10
                    }
                }
                BigscreenUI.ContentRail {
                    title: i18n("Songs")
                    model: root.songs
                    delegate: ItemCard {
                        list: root.songs
                        aspectRatio: 1
                        widthUnits: 9
                    }
                }
            }

            BigscreenUI.BusyIndicator {
                anchors.centerIn: parent
                running: root.__pending > 0 && !root.found
                visible: running
            }

            BigscreenUI.PlaceholderMessage {
                anchors.centerIn: parent
                width: Math.min(parent.width - Kirigami.Units.gridUnit * 4, implicitWidth)
                visible: !root.found && root.__pending === 0

                iconName: "edit-find"
                text: root.__searched.length > 0 ? i18n("Nothing called “%1”", root.__searched) : i18n("Search for films, shows, episodes and music")
                explanation: root.__searched.length > 0 ? i18n("Try fewer letters or another word.") : ""
            }
        }
    }

    ServerItemMenu {
        id: menu
        onOpenRequested: item => root.play(item, [item])
        onDetailsRequested: item => root.window.showServerDetails(item, [])
    }

    // A card for a result: a poster, a square or a wide picture
    component ItemCard: BigscreenUI.MediaCard {
        id: itemCard

        required property var modelData
        property var list: []
        property real aspectRatio: 2 / 3
        property real widthUnits: 10

        artworkWidth: Math.round(Kirigami.Units.gridUnit * widthUnits * root.cardScale)
        artworkHeight: Math.round(artworkWidth / aspectRatio)
        source: aspectRatio > 1 ? Jellyfin.wideImage(modelData, Math.round(artworkHeight * 1.5))
              : (aspectRatio === 1 ? Jellyfin.itemImage(modelData, Math.round(artworkHeight * 1.5))
                                   : Jellyfin.posterImage(modelData, Math.round(artworkHeight * 1.5)))
        placeholderIconName: modelData.Type === "MusicArtist" ? "view-media-artist"
                           : (Jellyfin.isAudioItem(modelData) || modelData.Type === "MusicAlbum" ? "media-album-cover" : "video-x-generic")
        text: root.heading(modelData)
        subtitle: root.subtitle(modelData)
        watched: Jellyfin.canMarkWatched(modelData) && Jellyfin.playedRevision >= 0 && Jellyfin.isPlayed(modelData)

        onClicked: root.open(modelData, list)
        // Menu, Info, C (keyboards without a Menu key) or a long press for more
        onPressAndHold: menu.show(modelData, itemCard)
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Menu || event.key === Qt.Key_Info || event.key === Qt.Key_C) {
                menu.show(modelData, itemCard);
                event.accepted = true;
            }
        }
    }
}
