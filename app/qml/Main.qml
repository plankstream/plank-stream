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
            queue: queue && queue.length > 0 ? queue : [url]
        }));
    }

    // Plays from the beginning, not where it was left
    function playFromStart(url: url): void {
        pageStack.push(playerPage, {
            source: url,
            queue: [url],
            startOver: true
        });
    }

    // Shows the library at the folder
    function browse(folder: url): void {
        libraryPage.openFolder(folder);
        navigationBar.currentIndex = pageActions.indexOf(libraryAction);
        showPage(libraryPage);
        libraryPage.focusContent();
    }

    // Shows the Media Server tab
    function browseMediaServer(): void {
        navigationBar.currentIndex = pageActions.indexOf(mediaServerAction);
        showPage(mediaServerPage);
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

    readonly property list<T.Action> __actions: [
        Kirigami.Action {
            id: homeAction
            text: i18n("Home")
            icon.name: "go-home"
            onTriggered: root.showPage(homePage)
        },
        Kirigami.Action {
            id: libraryAction
            text: i18n("Library")
            icon.name: "folder-videos"
            onTriggered: root.showPage(libraryPage)
        },
        Kirigami.Action {
            id: mediaServerAction
            text: i18n("Media Server")
            icon.name: "network-server-symbolic"
            onTriggered: root.showPage(mediaServerPage)
        },
        Kirigami.Action {
            id: settingsAction
            text: i18n("Settings")
            icon.name: "settings-configure"
            onTriggered: root.showPage(settingsPage)
        }
    ]

    // The Library tab, for files on this computer, can be hidden in the settings
    readonly property list<T.Action> pageActions: AppSettings.showLibrary
        ? [homeAction, libraryAction, mediaServerAction, settingsAction]
        : [homeAction, mediaServerAction, settingsAction]

    // Keep the tab of the shown page selected when the Library tab comes or goes
    onPageActionsChanged: {
        const page = [homePage, libraryPage, mediaServerPage, settingsPage].find(item => item.visible) ?? settingsPage;
        const action = page === homePage ? homeAction : page === libraryPage ? libraryAction : page === mediaServerPage ? mediaServerAction : settingsAction;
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
        id: mediaServerSignInPage
        MediaServerSignInPage {}
    }

    Component {
        id: jellyfinBrowsePage
        JellyfinBrowsePage {}
    }

    Component {
        id: jellyfinSearchPage
        JellyfinSearchPage {}
    }

    Component.onCompleted: {
        // Play media immediately if given initial URL
        if (initialUrl.toString().length > 0) {
            play(initialUrl, [initialUrl]);
        }
    }
}
