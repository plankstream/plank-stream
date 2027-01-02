// SPDX-FileCopyrightText: 2021 Aditya Mehra <aix.m@outlook.com>
// SPDX-FileCopyrightText: 2026 Devin Lin <devin@kde.org>
//
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

import org.kde.kirigami as Kirigami
import org.kde.bigscreen.ui as BigscreenUI

BigscreenUI.ApplicationWindow {
    id: root

    // The screen saver, for Settings to tell what it found
    readonly property alias screenSaver: screenSaver

    required property url initialUrl

    width: 1280
    height: 720
    minimumWidth: 500
    minimumHeight: 500
    visible: true
    title: i18n("Plank Stream")

    function play(url: url, queue: var): void {
        // A media server item may have been played on another device since, so ask where it was left first
        Jellyfin.refreshPosition(url, () => pageStack.push(playerPage, {
            source: url,
            queue: queue && queue.length > 0 ? queue : [url],
            useMpv: AppSettings.passthrough && Passthrough.available
        }));
    }

    // Plays from the beginning, not where it was left
    function playFromStart(url: url, queue: var): void {
        pageStack.push(playerPage, {
            source: url,
            queue: queue && queue.length > 0 ? queue : [url],
            startOver: true,
            useMpv: AppSettings.passthrough && Passthrough.available
        });
    }

    // Plays every song of an album from the media server, from the first
    function playAlbum(item: var): void {
        Jellyfin.albumSongs(item.Id, (error, songs) => {
            if (songs.length > 0) {
                playFromStart(songs[0], songs);
            } else {
                browseServer(item.Id, Jellyfin.itemTitle(item), Jellyfin.serverName || i18n("Media Server"));
            }
        });
    }

    // Shows the library at the folder
    function browse(folder: url): void {
        libraryPage.openFolder(folder);
        showTab("library");
        libraryPage.focusContent();
    }

    // Shows the Media Server tab
    function browseMediaServer(): void {
        showTab("mediaServer");
        mediaServerPage.focusContent();
    }

    // Opens a folder, series or season from a Jellyfin server over the tabs
    function browseServer(parentId: string, heading: string, subheading: string): void {
        pageStack.push(jellyfinBrowsePage, {
            parentId: parentId,
            heading: heading,
            subheading: subheading
        });
    }

    // Shows a film or episode from the media server, with a Play or Resume button, before it plays
    function showServerDetails(item: var, queue: var): void {
        pageStack.push(jellyfinDetailsPage, {
            item: item,
            queue: queue ?? []
        });
    }

    // Shows the Live TV tab
    function browseLiveTv(): void {
        Jellyfin.checkLiveTv();
        if (Jellyfin.liveTvAvailable) {
            showTab("liveTv");
            liveTvPage.focusContent();
        }
    }

    // Watches a Live TV channel; Up and Down go through the channels given
    function watchChannel(channel: var, channels: var): void {
        pageStack.push(liveTvPlayerPage, {
            channels: channels && channels.length > 0 ? channels : [channel],
            startChannel: channel
        });
    }

    // Opens searching the media server over the tabs
    function searchServer(): void {
        if (Jellyfin.signedIn) {
            pageStack.push(jellyfinSearchPage);
        }
    }

    // Opens the page for connecting to a media server
    function connectServer(): void {
        pageStack.push(mediaServerSignInPage);
    }

    // Shows a tab by name, selects it in the navigation bar, and remembers it for opening on it next time
    function showTab(name: string): void {
        const tabs = {
            home: [homePage, homeAction],
            library: [libraryPage, libraryAction],
            mediaServer: [mediaServerPage, mediaServerAction],
            liveTv: [liveTvPage, liveTvAction]
        };
        let [page, action] = tabs[name] ?? tabs.home;
        if (pageActions.indexOf(action) < 0) {
            [page, action] = tabs.home;
            name = "home";
        }
        navigationBar.currentIndex = pageActions.indexOf(action);
        showPage(page);
        AppSettings.lastTab = name;
    }

    readonly property list<T.Action> __actions: [
        Kirigami.Action {
            id: homeAction
            text: i18n("Home")
            icon.name: "go-home"
            onTriggered: root.showTab("home")
        },
        Kirigami.Action {
            id: libraryAction
            text: i18n("Library")
            icon.name: "folder-videos"
            onTriggered: root.showTab("library")
        },
        Kirigami.Action {
            id: mediaServerAction
            text: i18n("Media Server")
            icon.name: "network-server-symbolic"
            onTriggered: root.showTab("mediaServer")
        },
        Kirigami.Action {
            id: liveTvAction
            text: i18n("Live TV")
            icon.name: "video-television"
            onTriggered: root.showTab("liveTv")
        },
        Kirigami.Action {
            id: settingsAction
            text: i18n("Settings")
            icon.name: "settings-configure"
            onTriggered: root.showPage(settingsPage)
        }
    ]

    // The Library tab, for files on this computer, can be hidden in the settings; the Live TV tab is there
    // when the media server has channels
    readonly property list<T.Action> pageActions: [homeAction, libraryAction, mediaServerAction, liveTvAction, settingsAction]
        .filter(action => (action !== libraryAction || AppSettings.showLibrary) && (action !== liveTvAction || Jellyfin.liveTvAvailable))

    // Keep the tab of the shown page selected when the Library tab comes or goes
    onPageActionsChanged: {
        // The page shown is the active one, as pages never shown still count as visible; none is active
        // yet while starting, which opens on Home
        const page = [homePage, libraryPage, mediaServerPage, liveTvPage, settingsPage].find(item => item.T.StackView.status === T.StackView.Active) ?? homePage;
        const action = page === homePage ? homeAction : page === libraryPage ? libraryAction : page === mediaServerPage ? mediaServerAction
                     : page === liveTvPage ? liveTvAction : settingsAction;
        const index = pageActions.indexOf(action);
        if (index >= 0) {
            navigationBar.currentIndex = index;
        } else {
            navigationBar.currentIndex = 0;
            showPage(homePage);
        }
    }

    readonly property list<Item> pages: [
        HomePage {
            id: homePage
        },
        LibraryPage {
            id: libraryPage
        },
        MediaServerPage {
            id: mediaServerPage
        },
        LiveTvPage {
            id: liveTvPage
        },
        SettingsPage {
            id: settingsPage
        }
    ]

    initialPage: homePage

    navigationBar: BigscreenUI.NavigationBar {
        id: navigationBar

        actions: root.pageActions

        leading: RowLayout {
            spacing: Kirigami.Units.largeSpacing * 2

            Kirigami.Icon {
                implicitWidth: Kirigami.Units.iconSizes.medium
                implicitHeight: Kirigami.Units.iconSizes.medium
                source: "qrc:/io.github.plankstream.PlankStream.svg"
            }
            BigscreenUI.Label {
                text: i18n("Plank Stream")
                type: BigscreenUI.Label.Heading
                font.weight: Font.Light
            }
        }
    }

    Component {
        id: playerPage
        PlayerPage {}
    }

    Component {
        id: liveTvPlayerPage
        LiveTvPlayerPage {}
    }

    Component {
        id: mediaServerSignInPage
        MediaServerSignInPage {}
    }

    Component {
        id: jellyfinBrowsePage
        JellyfinBrowsePage {}
    }

    Component {
        id: jellyfinDetailsPage
        JellyfinDetailsPage {}
    }

    Component {
        id: jellyfinSearchPage
        JellyfinSearchPage {}
    }

    // The screen saver: the album art while music plays, otherwise animated scenes or pictures; never over a video.
    // While PlankSaver runs, it is the TV's screen saver, so only the music screen is left here.
    function startScreenSaver(): void {
        const page = pageStack.currentItem;
        const player = page && page.audioOnly !== undefined ? page : null;
        const music = player?.playing && player.audioOnly;
        if ((player?.playing && !player.audioOnly) || (!music && PlankSaverWatch.running)) {
            idleTimer.restart();
            return;
        }
        screenSaver.show(music ? "music" : "scenes");
    }

    Timer {
        id: idleTimer

        readonly property var player: root.pageStack.currentItem && root.pageStack.currentItem.audioOnly !== undefined ? root.pageStack.currentItem : null

        interval: player?.playing && player.audioOnly ? 30000 : Math.max(1, AppSettings.screenSaverMinutes) * 60000
        running: AppSettings.screenSaverMinutes > 0 && !screenSaver.shown
        onTriggered: root.startScreenSaver()
    }
    Connections {
        target: ActivityMonitor
        function onActivity(): void {
            idleTimer.restart();
        }
    }

    // When the remote's keys reach nothing that can use them, the focus was lost: put it back on the page shown
    Connections {
        target: ActivityMonitor
        function onFocusLost(): void {
            root.restoreFocus();
        }
    }

    function restoreFocus(): void {
        if (pageStack.depth > 1) {
            pageStack.currentItem?.forceActiveFocus();
            return;
        }
        const page = [homePage, libraryPage, mediaServerPage, liveTvPage, settingsPage].find(item => item.T.StackView.status === T.StackView.Active) ?? homePage;
        if (page.focusContent) {
            page.focusContent();
        } else {
            page.forceActiveFocus();
        }
    }

    ScreenSaver {
        id: screenSaver

        readonly property var player: idleTimer.player

        parent: root.contentItem
        anchors.fill: parent
        z: 1000
        cover: player ? player.cover : ""
        title: player ? player.mediaTitle : ""
        artist: player ? player.artist : ""
    }

    // While the album art shows for music that plays, the screen stays on; it drifts, so nothing burns in.
    // Paused music, or the animated scenes, let the screen turn off as usual.
    PowerInhibitor {
        keepScreenOn: screenSaver.shown && screenSaver.mode === "music" && screenSaver.player?.playing === true
        reason: i18n("Showing the album art")
    }

    // Back on the tab bar: ask first, or close at once when the setting turns the question off
    quitDialog: AppSettings.confirmQuit ? askQuitDialog : quitAtOnce

    BigscreenUI.QuitDialog {
        id: askQuitDialog
    }
    T.Popup {
        id: quitAtOnce
        onAboutToShow: Qt.quit()
    }

    // After Plank Stream itself is updated, it starts again as the new version, but never cuts off what
    // plays: with no player open, once nobody has pressed anything for a moment; with one, once it has
    // been paused while away from the app for a while
    property double __lastActivity: Date.now()
    property double __awayPausedSince: 0
    Connections {
        target: ActivityMonitor
        function onActivity(): void {
            root.__lastActivity = Date.now();
        }
    }
    Timer {
        interval: 5000
        repeat: true
        running: AppUpdate.updated
        onTriggered: {
            const player = root.pageStack.find(item => item.audioOnly !== undefined);
            const now = Date.now();
            if (!player) {
                if (now - root.__lastActivity >= 15000) {
                    AppUpdate.restart();
                }
            } else if (player.playing || root.active) {
                root.__awayPausedSince = 0;
            } else if (root.__awayPausedSince === 0) {
                root.__awayPausedSince = now;
            } else if (now - root.__awayPausedSince >= 10 * 60000) {
                AppUpdate.restart();
            }
        }
    }

    BigscreenUI.Toast {
        id: updatedToast
    }

    Component.onCompleted: {
        // Open on the tab chosen in the settings, or the one used last; after an update, on the one it was on
        const start = AppUpdate.restarted || AppSettings.startTab === "last" ? AppSettings.lastTab : AppSettings.startTab;
        if (AppUpdate.restarted) {
            updatedToast.show(i18n("Plank Stream was updated"), "update-none");
        }
        showTab(start);
        if (start === "mediaServer") {
            mediaServerPage.focusContent();
        } else if (start === "library") {
            libraryPage.focusContent();
        } else if (start === "liveTv") {
            liveTvPage.focusContent();
        }
        // Tuners can be added or removed on the server at any time
        Jellyfin.checkLiveTv();

        // Play media immediately if given initial URL
        if (initialUrl.toString().length > 0) {
            play(initialUrl, [initialUrl]);
        }
    }
}
