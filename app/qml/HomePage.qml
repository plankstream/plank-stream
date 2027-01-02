// SPDX-FileCopyrightText: 2026 Devin Lin <devin@kde.org>
// SPDX-License-Identifier: GPL-2.0-or-later

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import QtCore

import org.kde.kirigami as Kirigami
import org.kde.bigscreen.ui as BigscreenUI

BigscreenUI.Page {
    id: root

    readonly property T.ApplicationWindow window: T.ApplicationWindow.window

    readonly property var places: [
        { name: i18n("Videos"), icon: "folder-videos", url: StandardPaths.writableLocation(StandardPaths.MoviesLocation) },
        { name: i18n("Music"), icon: "folder-music", url: StandardPaths.writableLocation(StandardPaths.MusicLocation) },
        { name: i18n("Downloads"), icon: "folder-download", url: StandardPaths.writableLocation(StandardPaths.DownloadLocation) },
        { name: i18nc("@item the home folder", "Home"), icon: "user-home", url: StandardPaths.writableLocation(StandardPaths.HomeLocation) }
    ]

    readonly property real cardScale: Math.max(0.6, Math.min(1, width / 1600))

    readonly property var featured: History.lastUnfinished ?? null

    // From the media server, on every device: left part way, next episodes, watched lately
    property var serverResume: []
    property var serverNextUp: []
    property var serverRecent: []
    property var serverFavorites: []

    // The rows of them change one card at a time when they refresh, so the screen doesn't jump
    ServerRowModel { id: resumeRows }
    ServerRowModel { id: nextUpRows }
    ServerRowModel { id: recentRows }
    ServerRowModel { id: favoriteRows }
    ServerRowModel { id: channelRows }
    // The favorite channels, in their order, for changing channel through them while watching
    property var favoriteChannels: []

    // What the media server says was left part way comes first, as it is the same on every device
    readonly property var serverFeatured: Jellyfin.signedIn && serverResume.length > 0 ? serverResume[0] : null

    // Animated, cards that go fade out of the way and the rest slide over
    function reloadServer(animated: bool): void {
        if (!Jellyfin.signedIn) {
            serverResume = [];
            serverNextUp = [];
            serverRecent = [];
            serverFavorites = [];
            favoriteChannels = [];
            channelRows.clear();
            resumeRows.clear();
            nextUpRows.clear();
            recentRows.clear();
            favoriteRows.clear();
            return;
        }
        if (AppSettings.showFavorites) {
            Jellyfin.favorites((error, items) => {
                if (error.length === 0) {
                    root.serverFavorites = items;
                    favoriteRows.update(items, animated);
                }
            });
        } else {
            serverFavorites = [];
            favoriteRows.clear();
        }
        if (Jellyfin.liveTvAvailable) {
            Jellyfin.favoriteChannels((error, items) => {
                if (error.length === 0) {
                    root.favoriteChannels = items;
                    channelRows.update(items, animated);
                }
            });
        } else {
            favoriteChannels = [];
            channelRows.clear();
        }
        Jellyfin.continueWatching((error, items) => {
            if (error.length === 0) {
                root.serverResume = items;
                resumeRows.update(items, animated);
            }
        });
        Jellyfin.nextUp((error, items) => {
            if (error.length === 0) {
                root.serverNextUp = items;
                nextUpRows.update(items, animated);
            }
        });
        Jellyfin.recentlyWatched((error, items) => {
            if (error.length === 0) {
                root.serverRecent = items;
                recentRows.update(items, animated);
            }
        });
    }

    // After marking something watched or a favorite, the rows catch up once nothing has been done for a
    // few seconds, so what was marked slides out of the way rather than the screen changing under the remote
    IdleRefresh {
        id: idleRefresh
        blocked: serverMenu.visible || !root.visible
        onTriggered: root.reloadServer(true)
    }

    HoverHandler {
        onPointChanged: idleRefresh.activity()
    }

    // The heading and details of a server item on a card or the banner
    function serverText(item: var): string {
        return item.SeriesName || item.Name || "";
    }

    function serverSubtitle(item: var): string {
        const parts = [];
        if (item.Type === "Episode") {
            parts.push(item.ParentIndexNumber !== undefined && item.IndexNumber !== undefined
                ? i18nc("@info season and episode numbers, episode name", "S%1E%2 · %3", item.ParentIndexNumber, item.IndexNumber, item.Name)
                : item.Name);
        }
        const position = (item.UserData?.PlaybackPositionTicks ?? 0) / 10000;
        const duration = (item.RunTimeTicks ?? 0) / 10000;
        if (position > 0 && duration > 0) {
            parts.push(MediaFiles.formatRemaining(position, duration));
        } else if (duration > 0 && item.Type !== "Episode") {
            parts.push(MediaFiles.formatTime(duration));
        }
        return parts.join(" · ");
    }

    function serverProgress(item: var): real {
        const played = item.UserData?.PlayedPercentage ?? 0;
        return played > 0 ? played / 100 : -1;
    }

    // Puts the focus back in the page: on the row it was in, or on the banner's first button
    function focusContent(): void {
        (rails.currentItem ?? rails).forceActiveFocus();
        if (!Window.activeFocusItem?.activeFocusOnTab) {
            rails.currentIndex = 0;
            resumeButton.forceActiveFocus();
        }
    }

    Component.onCompleted: reloadServer(false)
    onVisibleChanged: {
        if (visible) {
            reloadServer(true);
        }
    }

    Connections {
        target: Jellyfin
        function onSignedInChanged(): void {
            root.reloadServer(false);
        }
        function onLiveTvAvailableChanged(): void {
            root.reloadServer(false);
        }
        function onPlaybackChanged(): void {
            root.reloadServer(true);
        }
        // What is left part way and the next episodes change with it
        function onWatchedChanged(): void {
            idleRefresh.request();
        }
        function onFavoritesChanged(): void {
            idleRefresh.request();
        }
    }

    Connections {
        target: AppSettings
        function onShowFavoritesChanged(): void {
            root.reloadServer(false);
        }
    }

    // Takes a channel off the favorites; the row catches up once nothing has been pressed for a moment
    function unfavoriteChannel(channel: var): void {
        const name = channel.Name;
        Jellyfin.setFavorite(channel, false, failure => {
            if (failure.length > 0) {
                toast.show(failure, "dialog-error-symbolic");
            } else {
                toast.show(i18nc("@info channel name", "%1 is no longer a favorite", name), "non-starred-symbolic");
            }
        });
    }

    // Folders, series and albums open as a page, films and episodes their details; the rest plays
    function openServer(item: var): void {
        if (item.Type === "MusicAlbum") {
            window.playAlbum(item);
            return;
        }
        if (Jellyfin.isFolder(item)) {
            const title = item.Type === "Season" && item.SeriesName
                ? i18nc("@title series name and season name", "%1 · %2", item.SeriesName, item.Name)
                : Jellyfin.itemTitle(item);
            window.browseServer(item.Id, title, i18n("Favorites"));
        } else if (Jellyfin.isAudioItem(item)) {
            window.play(Jellyfin.itemUrl(item), []);
        } else {
            window.showServerDetails(item, []);
        }
    }

    readonly property url backdropSource: {
        if (rails.currentIndex > 0) {
            return rails.currentItem?.currentItem?.source ?? "";
        }
        if (serverFeatured) {
            return Jellyfin.wideImage(serverFeatured, 1080);
        }
        return featured ? MediaFiles.thumbnail(featured.url) : "";
    }

    function metadataFor(entry: historyEntry): list<string> {
        const suffix = MediaFiles.suffix(entry.url).toUpperCase();
        if (entry.finished || entry.position <= 0) {
            return [MediaFiles.formatTime(entry.duration), suffix].filter(part => part.length > 0);
        }
        return [MediaFiles.formatRemaining(entry.position, entry.duration), suffix].filter(part => part.length > 0);
    }

    function openDetails(entry: historyEntry, rail: string): void {
        window.pageStack.push(detailsPage, { entry: entry, rail: rail });
    }

    background: BigscreenUI.BackdropImage {
        useAmbientFallback: true
        source: root.backdropSource
    }

    BigscreenUI.RailView {
        id: rails

        anchors.fill: parent
        anchors.topMargin: root.contentMargins.top - topMargin
        bottomMargin: root.contentMargins.bottom
        focus: true

        FocusScope {
            implicitHeight: hero.implicitHeight + (codecsNotice.visible ? codecsNotice.implicitHeight + Kirigami.Units.largeSpacing : 0)

            // Under the banner while common formats are missing, until they're added
            BigscreenUI.Label {
                id: codecsNotice

                x: root.contentMargins.left
                y: hero.implicitHeight + Kirigami.Units.largeSpacing
                width: hero.width
                visible: Codecs.missing.length > 0
                wrapMode: Text.Wrap
                opacity: 0.8
                text: Codecs.installCommand().length > 0
                    ? i18n("Some videos won't play on this computer: %1 can't be played. Add them by running %2 in a terminal, or with BigScreen-Clean.",
                           Codecs.missingText, Codecs.installCommand())
                    : i18n("Some videos won't play on this computer: %1 can't be played. Add your distribution's full FFmpeg to play them.",
                           Codecs.missingText)
            }

            BigscreenUI.HeroBanner {
                id: hero

                x: root.contentMargins.left
                width: Math.min(parent.width - root.contentMargins.left - root.contentMargins.right,
                                Math.max(Math.round(parent.width * 0.55), Kirigami.Units.gridUnit * 24))

                overline: root.serverFeatured || root.featured ? i18n("Continue watching") : i18n("Welcome")
                title: root.serverFeatured ? root.serverText(root.serverFeatured) : (root.featured ? root.featured.title : i18n("Play your media"))
                metadata: root.serverFeatured ? [root.serverSubtitle(root.serverFeatured)].filter(part => part.length > 0)
                                              : (root.featured ? root.metadataFor(root.featured) : [])

                BigscreenUI.Button {
                    id: resumeButton
                    focus: true
                    text: root.serverFeatured || root.featured ? i18n("Resume") : (AppSettings.showLibrary ? i18n("Browse videos") : i18n("Browse media server"))
                    icon.name: root.serverFeatured || root.featured ? "media-playback-start" : (AppSettings.showLibrary ? "folder-videos" : "network-server-symbolic")
                    onClicked: {
                        if (root.serverFeatured) {
                            root.window.play(Jellyfin.itemUrl(root.serverFeatured), []);
                        } else if (root.featured) {
                            root.window.play(root.featured.url, []);
                        } else if (AppSettings.showLibrary) {
                            root.window.browse(root.places[0].url);
                        } else {
                            root.window.browseMediaServer();
                        }
                    }
                }
                BigscreenUI.Button {
                    // Without the Library there is nothing to browse for music here
                    visible: root.serverFeatured || root.featured || AppSettings.showLibrary
                    text: root.serverFeatured || root.featured ? i18n("Start over") : i18n("Browse music")
                    icon.name: root.serverFeatured || root.featured ? "media-playlist-repeat" : "folder-music"
                    onClicked: {
                        if (root.serverFeatured) {
                            root.window.playFromStart(Jellyfin.itemUrl(root.serverFeatured), []);
                        } else if (root.featured) {
                            root.window.playFromStart(root.featured.url, []);
                        } else {
                            root.window.browse(root.places[1].url);
                        }
                    }
                }
            }
        }

        ServerRail {
            title: i18n("Favorites")
            visible: count > 0
            rows: favoriteRows
            delegate: BigscreenUI.MediaCard {
                id: favoriteCard

                required property string itemId
                readonly property var modelData: favoriteRows.itemFor(itemId)

                CardMotion {
                    card: favoriteCard
                    rows: favoriteRows
                    itemId: favoriteCard.itemId
                }

                artworkWidth: Math.round(Kirigami.Units.gridUnit * 10 * root.cardScale)
                artworkHeight: Math.round(artworkWidth * 3 / 2)
                source: Jellyfin.posterImage(modelData, Math.round(artworkHeight * 1.5))
                placeholderIconName: Jellyfin.isAudioItem(modelData) || modelData.Type?.startsWith("Music") ? "audio-x-generic" : "video-x-generic"
                // Episodes and seasons go by their series, with the episode or season under it
                readonly property bool inSeries: (modelData.Type === "Episode" || modelData.Type === "Season") && !!modelData.SeriesName
                text: inSeries ? modelData.SeriesName : (modelData.Name ?? "")
                subtitle: inSeries ? Jellyfin.itemTitle(modelData)
                                   : (modelData.ProductionYear ? String(modelData.ProductionYear) : "")
                watched: Jellyfin.playedRevision >= 0 && Jellyfin.canMarkWatched(modelData) && Jellyfin.isPlayed(modelData)

                onClicked: root.openServer(modelData)
                onPressAndHold: serverMenu.show(modelData, favoriteCard)
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Menu || event.key === Qt.Key_Info || event.key === Qt.Key_C) {
                        serverMenu.show(modelData, favoriteCard);
                        event.accepted = true;
                    }
                }
            }
        }

        ServerRail {
            title: i18n("Favorite channels")
            visible: count > 0
            rows: channelRows
            delegate: BigscreenUI.MediaCard {
                id: channelCard

                required property string itemId
                readonly property var modelData: channelRows.itemFor(itemId)
                readonly property var program: modelData.CurrentProgram ?? null

                CardMotion {
                    card: channelCard
                    rows: channelRows
                    itemId: channelCard.itemId
                }

                artworkWidth: Math.round(Kirigami.Units.gridUnit * 14 * root.cardScale)
                artworkHeight: artworkWidth * 9 / 16
                // Logos are as often white as dark, so they sit whole on a middle grey rather than filling the card
                artworkColor: "#8e9297"
                placeholderIconName: logo.status === Image.Ready ? "" : "video-television"
                text: modelData.Name ?? ""
                subtitle: program ? (program.Name ?? "") : ""

                Image {
                    id: logo
                    anchors.fill: parent
                    anchors.margins: Math.round(parent.height * 0.15)
                    asynchronous: true
                    fillMode: Image.PreserveAspectFit
                    sourceSize.height: Kirigami.Units.gridUnit * 8
                    source: channelCard.modelData.ImageTags?.Primary ? Jellyfin.imageUrl(channelCard.modelData.Id, "Primary", Kirigami.Units.gridUnit * 8) : ""
                }

                onClicked: root.window.watchChannel(modelData, root.favoriteChannels)
                // Menu, Info, C (keyboards without a Menu key) or a long press: no longer a favorite
                onPressAndHold: root.unfavoriteChannel(modelData)
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Menu || event.key === Qt.Key_MenuKB || event.key === Qt.Key_Info || event.key === Qt.Key_C) {
                        root.unfavoriteChannel(modelData);
                        event.accepted = true;
                    }
                }
            }
        }

        ServerRail {
            title: i18n("Continue watching")
            visible: count > 0
            rows: resumeRows
            delegate: ServerCard {
                rows: resumeRows
                wide: true
                scale: root.cardScale
                progress: root.serverProgress(modelData)
            }
        }

        ServerRail {
            title: i18n("Next up")
            visible: count > 0
            rows: nextUpRows
            delegate: ServerCard {
                rows: nextUpRows
                wide: true
                scale: root.cardScale
            }
        }

        BigscreenUI.ContentRail {
            id: continueRail
            // Beside the media server's rows, these are only what was played here
            title: Jellyfin.signedIn ? i18n("Continue on this computer") : i18n("Continue watching")
            model: HistoryFilterModel {
                sourceModel: History
                filter: HistoryFilterModel.Unfinished
                // The media server's own rows show its items
                localOnly: Jellyfin.signedIn
            }
            delegate: BigscreenUI.MediaCard {
                required property historyEntry entry

                artworkWidth: Math.round(Kirigami.Units.gridUnit * 20 * root.cardScale)
                artworkHeight: artworkWidth * 9 / 16
                source: MediaFiles.thumbnail(entry.url)
                placeholderIconName: MediaFiles.iconName(entry.url)
                text: entry.title
                subtitle: MediaFiles.formatRemaining(entry.position, entry.duration)
                progress: entry.progress

                onClicked: root.window.play(entry.url, [])
                onPressAndHold: root.openDetails(entry, continueRail.title)
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Menu || event.key === Qt.Key_Info || event.key === Qt.Key_C) {
                        root.openDetails(entry, continueRail.title);
                        event.accepted = true;
                    }
                }
            }
        }

        BigscreenUI.ContentRail {
            id: recentRail
            title: Jellyfin.signedIn ? i18n("Played on this computer") : i18n("Recently played")
            model: HistoryFilterModel {
                sourceModel: History
                filter: HistoryFilterModel.Finished
                localOnly: Jellyfin.signedIn
            }
            delegate: BigscreenUI.MediaCard {
                required property historyEntry entry

                artworkWidth: Math.round(Kirigami.Units.gridUnit * 16 * root.cardScale)
                artworkHeight: artworkWidth * 9 / 16
                source: MediaFiles.thumbnail(entry.url)
                placeholderIconName: MediaFiles.iconName(entry.url)
                text: entry.title
                subtitle: MediaFiles.formatTime(entry.duration)
                watched: true

                onClicked: root.window.play(entry.url, [])
                // Clicking plays, so Menu, Info, C or a long press shows more about it
                onPressAndHold: root.openDetails(entry, recentRail.title)
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Menu || event.key === Qt.Key_Info || event.key === Qt.Key_C) {
                        root.openDetails(entry, recentRail.title);
                        event.accepted = true;
                    }
                }
            }
        }

        ServerRail {
            title: i18n("Recently watched")
            visible: count > 0
            rows: recentRows
            delegate: ServerCard {
                rows: recentRows
                wide: false
                scale: root.cardScale
                watched: true
            }
        }

        BigscreenUI.ContentRail {
            title: i18n("Folders")
            // Folders on this computer open in the Library, which can be hidden
            visible: AppSettings.showLibrary
            model: AppSettings.showLibrary ? root.places : []
            delegate: BigscreenUI.MediaCard {
                required property var modelData

                artworkWidth: Math.round(Kirigami.Units.gridUnit * 14 * root.cardScale)
                artworkHeight: artworkWidth * 9 / 16
                placeholderIconName: modelData.icon
                text: modelData.name

                onClicked: root.window.browse(modelData.url)
            }
        }
    }

    // A card for an item from the media server, which plays it
    component ServerCard: BigscreenUI.MediaCard {
        id: serverCard

        required property string itemId
        property ServerRowModel rows
        readonly property var modelData: rows.itemFor(itemId)

        CardMotion {
            card: serverCard
            rows: serverCard.rows
            itemId: serverCard.itemId
        }
        property bool wide: true
        property real scale: 1

        artworkWidth: Math.round(Kirigami.Units.gridUnit * (wide ? 20 : 16) * scale)
        artworkHeight: artworkWidth * 9 / 16
        source: Jellyfin.wideImage(modelData, Math.round(artworkHeight * 1.5))
        placeholderIconName: "video-x-generic"
        text: root.serverText(modelData)
        subtitle: root.serverSubtitle(modelData)

        onClicked: root.window.play(Jellyfin.itemUrl(modelData), [])
        // Menu, Info, C (keyboards without a Menu key) or a long press for more, such as marking it watched
        onPressAndHold: serverMenu.show(modelData, serverCard)
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Menu || event.key === Qt.Key_Info || event.key === Qt.Key_C) {
                serverMenu.show(modelData, serverCard);
                event.accepted = true;
            }
        }
    }

    BigscreenUI.Toast {
        id: toast
    }

    ServerItemMenu {
        id: serverMenu
        onOpenRequested: item => Jellyfin.isFolder(item) ? root.openServer(item) : root.window.play(Jellyfin.itemUrl(item), [])
        onDetailsRequested: item => root.window.showServerDetails(item, [])
    }

    Component {
        id: detailsPage

        DetailsPage {
            id: details

            required property historyEntry entry
            required property string rail

            readonly property bool resumable: entry.position > 0 && !entry.finished

            source: MediaFiles.thumbnail(entry.url)
            overline: rail
            title: entry.title
            metadata: root.metadataFor(entry)
            description: MediaFiles.displayPath(entry.url)

            BigscreenUI.Button {
                focus: true
                text: details.resumable ? i18n("Resume") : i18n("Play")
                icon.name: "media-playback-start"
                onClicked: root.window.play(details.entry.url, [])
            }
            BigscreenUI.Button {
                visible: details.resumable
                text: i18n("Start over")
                icon.name: "media-playlist-repeat"
                onClicked: root.window.playFromStart(details.entry.url, [])
            }
            BigscreenUI.Button {
                text: i18n("Remove from history")
                icon.name: "edit-delete-remove"
                onClicked: {
                    History.remove(details.entry.url);
                    root.window.pageStack.pop();
                }
            }
        }
    }
}
