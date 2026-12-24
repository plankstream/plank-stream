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
    // The latest of each kind are kept as lists of item ids that change one card at a time, so cards
    // leave, move and arrive with an animation instead of the rows starting over
    ListModel { id: latestShows }
    ListModel { id: latestMovies }
    ListModel { id: latestMusic }
    property var __itemsById: ({})
    property int __itemsRevision: 0

    // Cards fading out of the way before their row closes up, and cards fading in where they arrived
    property var __leaving: []
    property var __arriving: []
    property var __pendingSyncs: []

    Timer {
        id: leaveTimer
        interval: Kirigami.Units.veryLongDuration
        onTriggered: {
            const pending = root.__pendingSyncs;
            root.__pendingSyncs = [];
            for (const [model, items] of pending) {
                root.__apply(model, items);
            }
            root.__leaving = [];
        }
    }

    Timer {
        id: arriveTimer
        interval: Kirigami.Units.veryLongDuration * 3
        onTriggered: root.__arriving = []
    }

    // Changes a list to the items given. When rows refresh, the cards going first fade and lift out of the
    // way, then the row closes up behind them.
    function __sync(model: ListModel, items: var): void {
        for (const item of items) {
            __itemsById[item.Id] = item;
        }
        __itemsRevision++;
        const ids = items.map(item => item.Id);
        const gone = [];
        for (let i = 0; i < model.count; ++i) {
            if (!ids.includes(model.get(i).itemId)) {
                gone.push(model.get(i).itemId);
            }
        }
        if (__animateRows && gone.length > 0) {
            __handOverFocus(model, ids);
            __leaving = __leaving.concat(gone);
            __pendingSyncs = __pendingSyncs.concat([[model, items]]);
            leaveTimer.restart();
        } else {
            __apply(model, items);
        }
    }

    function __handOverFocus(model: ListModel, ids: var): void {

        // A card in focus that leaves first hands the focus to the card that will take its place, the next one
        // staying (or the one before), so the focus never drops out of the row. It's handed over as a mouse
        // would, which the row takes as no reason to scroll, so the next card just slides into the gap.
        let card = null;
        for (let item = root.window?.activeFocusItem ?? null; item; item = item.parent) {
            if (item.itemId !== undefined && item.ListView.view?.model === model) {
                card = item;
                break;
            }
        }
        if (card && !ids.includes(card.itemId)) {
            const view = card.ListView.view;
            const from = view.currentIndex;
            let heir = -1;
            for (let i = from + 1; i < model.count && heir < 0; ++i) {
                if (ids.includes(model.get(i).itemId)) {
                    heir = i;
                }
            }
            for (let i = from - 1; i >= 0 && heir < 0; --i) {
                if (ids.includes(model.get(i).itemId)) {
                    heir = i;
                }
            }
            if (heir >= 0) {
                view.positionViewAtIndex(heir, ListView.Contain);
                view.itemAtIndex(heir)?.forceActiveFocus(Qt.MouseFocusReason);
            }
        }
    }

    // Removes those gone, moves those whose place changed, adds new ones
    function __apply(model: ListModel, items: var): void {
        const ids = items.map(item => item.Id);
        __handOverFocus(model, ids);
        for (let i = model.count - 1; i >= 0; --i) {
            if (!ids.includes(model.get(i).itemId)) {
                model.remove(i);
            }
        }
        for (let i = 0; i < ids.length; ++i) {
            if (i < model.count && model.get(i).itemId === ids[i]) {
                continue;
            }
            let at = -1;
            for (let j = i + 1; j < model.count; ++j) {
                if (model.get(j).itemId === ids[i]) {
                    at = j;
                    break;
                }
            }
            if (at > i) {
                model.move(at, i, 1);
            } else {
                if (__animateRows) {
                    __arriving = __arriving.concat([ids[i]]);
                    arriveTimer.restart();
                }
                model.insert(i, { itemId: ids[i] });
            }
        }

    }

    // After marking something watched, the rows catch up once nothing has been done for a few seconds,
    // so what was marked slides out of the way rather than the row changing under the remote
    property bool __refreshWanted: false
    // Cards only animate when rows refresh, not when they first fill
    property bool __animateRows: false

    Timer {
        id: idleRefresh
        interval: 5000
        onTriggered: {
            if (menu.visible || !root.visible) {
                restart();
                return;
            }
            root.__refreshWanted = false;
            root.reload(true);
        }
    }

    function __activity(): void {
        if (__refreshWanted) {
            idleRefresh.restart();
        }
    }

    Connections {
        target: root.window
        function onActiveFocusItemChanged(): void {
            root.__activity();
        }
    }

    HoverHandler {
        onPointChanged: root.__activity()
    }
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
            latestShows.clear();
            latestMovies.clear();
            latestMusic.clear();
            return;
        }
        loading = !refreshing;
        __animateRows = refreshing;
        Jellyfin.libraries((failure, items) => {
            loading = false;
            if (refreshing && failure.length > 0) {
                return;
            }
            error = failure;
            libraries = items;
            __latestOf("tvshows", found => root.__sync(latestShows, found));
            __latestOf("movies", found => root.__sync(latestMovies, found));
            __latestOf("music", found => root.__sync(latestMusic, found));
        });
    }

    // Folders, series and seasons open as a page, films and episodes their details; the rest plays
    function open(item: var): void {
        if (!Jellyfin.isFolder(item) && !Jellyfin.isAudioItem(item)) {
            window.showServerDetails(item, []);
            return;
        }
        play(item);
    }

    function play(item: var): void {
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
        function onWatchedChanged(): void {
            root.__refreshWanted = true;
            idleRefresh.restart();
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

        // The server's item shown
        property var item: ({})
        // Libraries have no menu
        property bool hasMenu: true
        property real aspectRatio: 2 / 3
        property real widthUnits: 10

        artworkWidth: Math.round(Kirigami.Units.gridUnit * widthUnits * root.cardScale)
        artworkHeight: Math.round(artworkWidth / aspectRatio)
        source: aspectRatio > 1 ? Jellyfin.wideImage(item, Math.round(artworkHeight * 1.5))
                                : Jellyfin.posterImage(item, Math.round(artworkHeight * 1.5))
        placeholderIconName: Jellyfin.isAudioItem(item) || item.Type === "MusicAlbum" ? "media-album-cover" : "video-x-generic"
        text: root.heading(item)
        subtitle: root.subtitle(item)
        // A mark set here shows at once, without loading the rows again and losing the place
        watched: Jellyfin.playedRevision >= 0 && Jellyfin.isPlayed(item)

        onClicked: root.open(item)
        // Menu, Info, C (keyboards without a Menu key) or a long press for more, such as marking it watched
        onPressAndHold: if (hasMenu) menu.show(item, itemCard)
        Keys.onPressed: event => {
            if (hasMenu && (event.key === Qt.Key_Menu || event.key === Qt.Key_Info || event.key === Qt.Key_C)) {
                menu.show(item, itemCard);
                event.accepted = true;
            }
        }
    }

    ServerItemMenu {
        id: menu
        onOpenRequested: item => root.play(item)
        onDetailsRequested: item => root.window.showServerDetails(item, [])
    }

    // A Latest row. The rows view takes out and puts back every row whenever a row's number of cards
    // changes, which moves the focus and the view about; this tells it only whether the row has cards,
    // so cards leaving or arriving change nothing around the row.
    component LatestRail: FocusScope {
        property alias title: rail.title
        property alias model: rail.model
        property alias delegate: rail.delegate
        property alias currentItem: rail.currentItem
        readonly property int count: rail.count > 0 ? 1 : 0

        implicitHeight: rail.implicitHeight

        BigscreenUI.ContentRail {
            id: rail
            anchors.left: parent.left
            anchors.right: parent.right
            focus: true
        }
    }

    // A card in a Latest row, which holds item ids
    component LatestCard: ItemCard {
        id: latestCard

        required property string itemId
        item: root.__itemsRevision >= 0 ? (root.__itemsById[itemId] ?? { Id: itemId }) : { Id: itemId }

        // When cards before it leave or arrive, the card takes its new place in the row at once, which keeps
        // the row's idea of where each card is right, and its picture slides over from where it was
        property real __shownX: 0
        // Cards just made, as when scrolling, first settle where the row puts them
        property bool __placed: false
        Component.onCompleted: {
            // A new card fades in where it goes, once the others have made room
            if (root.__arriving.includes(itemId)) {
                opacity = 0;
                arriving.start();
            }
        }
        // Goes with the card, which can leave before it runs
        Timer {
            running: true
            interval: 0
            onTriggered: {
                latestCard.__shownX = latestCard.x;
                latestCard.__placed = true;
            }
        }
        // A card going fades and lifts out of the way
        readonly property bool leaving: root.__leaving.includes(itemId)
        onLeavingChanged: if (leaving) {
            arriving.stop();
            going.start();
        }
        ParallelAnimation {
            id: going
            NumberAnimation { target: latestCard; property: "opacity"; to: 0; duration: Kirigami.Units.veryLongDuration; easing.type: Easing.InCubic }
            NumberAnimation { target: slide; property: "y"; to: -Kirigami.Units.gridUnit * 3; duration: Kirigami.Units.veryLongDuration; easing.type: Easing.InCubic }
        }
        SequentialAnimation {
            id: arriving
            PauseAnimation { duration: Kirigami.Units.veryLongDuration }
            NumberAnimation { target: latestCard; property: "opacity"; to: 1; duration: Kirigami.Units.veryLongDuration; easing.type: Easing.OutCubic }
        }
        transform: Translate {
            id: slide
        }
        onXChanged: {
            if (__placed && root.__animateRows && __shownX !== x) {
                slide.x += __shownX - x;
                sliding.restart();
            }
            __shownX = x;
        }
        SequentialAnimation {
            id: sliding
            NumberAnimation { target: slide; property: "x"; to: 0; duration: Kirigami.Units.veryLongDuration; easing.type: Easing.OutCubic }
        }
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
                    required property var modelData
                    item: modelData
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

            LatestRail {
                title: i18n("Latest Shows")
                model: latestShows
                delegate: LatestCard {}
            }

            LatestRail {
                title: i18n("Latest Movies")
                model: latestMovies
                delegate: LatestCard {}
            }

            LatestRail {
                title: i18n("Latest Music")
                model: latestMusic
                delegate: LatestCard {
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
