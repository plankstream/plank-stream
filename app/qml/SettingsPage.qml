// SPDX-FileCopyrightText: 2026 Devin Lin <devin@kde.org>
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

import org.kde.kirigami as Kirigami
import org.kde.bigscreen.ui as BigscreenUI

BigscreenUI.ScrollablePage {
    id: root

    readonly property T.ApplicationWindow window: T.ApplicationWindow.window

    background: BigscreenUI.AmbientBackground {}

    ColumnLayout {
        spacing: Kirigami.Units.smallSpacing

        BigscreenUI.KeyNavigationGroup.orientation: Qt.Vertical

        BigscreenUI.Label {
            Layout.bottomMargin: Kirigami.Units.largeSpacing
            text: i18nc("@title", "Media Server")
            type: BigscreenUI.Label.Section
        }

        BigscreenUI.ButtonDelegate {
            id: serverDelegate

            focus: true
            text: Jellyfin.signedIn ? (Jellyfin.serverName || Jellyfin.server) : i18n("Connect to a media server")
            description: Jellyfin.signedIn
                ? i18nc("@info server type, user name and address", "Jellyfin · Signed in as %1 · %2", Jellyfin.userName, Jellyfin.server)
                : i18n("Play the films, series and music on your Jellyfin server")
            icon.name: "network-server-symbolic"

            onClicked: root.window.connectServer()
        }

        BigscreenUI.ButtonDelegate {
            id: signOutDelegate

            visible: Jellyfin.signedIn
            text: i18n("Sign out")
            description: i18n("Forget the sign-in on this device")
            icon.name: "system-log-out"

            onClicked: signOutDialog.open()
        }

        BigscreenUI.Label {
            Layout.topMargin: Kirigami.Units.gridUnit
            Layout.bottomMargin: Kirigami.Units.largeSpacing
            text: i18nc("@title", "General")
            type: BigscreenUI.Label.Section
        }

        BigscreenUI.ColorSchemeDelegate {
            id: colorSchemeDelegate
        }

        BigscreenUI.SwitchDelegate {
            id: showLibraryDelegate

            text: i18n("Show Library")
            description: i18n("The Library tab plays videos and music stored on this computer")
            icon.name: "folder-videos"
            checked: AppSettings.showLibrary

            onToggled: AppSettings.showLibrary = checked
        }

        BigscreenUI.SwitchDelegate {
            id: showFavoritesDelegate

            text: i18n("Show Favorites")
            description: i18n("A row of the media server's favorites on Home. Add them from a card's menu (C key).")
            icon.name: "favorite"
            checked: AppSettings.showFavorites

            onToggled: AppSettings.showFavorites = checked
        }

        BigscreenUI.ComboBoxDelegate {
            id: startTabDelegate

            readonly property var choices: [
                { text: i18nc("@item:inlistbox the tab the app opens on", "Last tab used"), value: "last" },
                { text: i18nc("@item:inlistbox the tab the app opens on", "Home"), value: "home" },
                ...(AppSettings.showLibrary ? [{ text: i18nc("@item:inlistbox the tab the app opens on", "Library"), value: "library" }] : []),
                { text: i18nc("@item:inlistbox the tab the app opens on", "Media Server"), value: "mediaServer" }
            ]

            text: i18n("Start on")
            icon.name: "go-home"
            model: choices
            textRole: "text"
            valueRole: "value"
            // A hidden Library opens on Home instead
            currentIndex: {
                const index = choices.findIndex(choice => choice.value === AppSettings.startTab);
                return index >= 0 ? index : choices.findIndex(choice => choice.value === "home");
            }

            onActivated: index => AppSettings.startTab = choices[index].value
        }

        BigscreenUI.ComboBoxDelegate {
            id: screenSaverDelegate

            readonly property var minutes: [0, 1, 5, 10]

            text: i18n("Screen saver")
            icon.name: "preferences-desktop-screensaver"
            model: minutes.map(m => m === 0 ? i18nc("@item:inlistbox screen saver", "Off")
                                            : i18ncp("@item:inlistbox screen saver starts after", "After %1 minute", "After %1 minutes", m))
            currentIndex: Math.max(0, minutes.indexOf(AppSettings.screenSaverMinutes))

            onActivated: index => AppSettings.screenSaverMinutes = minutes[index]
        }

        BigscreenUI.ButtonDelegate {
            id: previewScreenSaverDelegate

            visible: AppSettings.screenSaverMinutes > 0
            text: i18n("Preview the screen saver")
            description: i18n("While music plays, the album art shows after 30 seconds instead. Any button puts it away.")
            icon.name: "media-playback-start"

            onClicked: root.window.startScreenSaver()
        }

        BigscreenUI.SwitchDelegate {
            id: confirmQuitDelegate

            text: i18n("Ask before closing")
            description: i18n("Pressing Back on the tabs asks before closing Plank Stream. Off closes it right away.")
            icon.name: "application-exit"
            checked: AppSettings.confirmQuit

            onToggled: AppSettings.confirmQuit = checked
        }

        BigscreenUI.AboutDelegate {}

        BigscreenUI.Label {
            Layout.topMargin: Kirigami.Units.gridUnit
            Layout.bottomMargin: Kirigami.Units.largeSpacing
            text: i18nc("@title", "History")
            type: BigscreenUI.Label.Section
        }

        BigscreenUI.SwitchDelegate {
            id: saveHistoryDelegate

            text: i18n("Save watch history")
            icon.name: "view-history"
            checked: History.saving

            onToggled: History.saving = checked
        }

        BigscreenUI.ButtonDelegate {
            id: clearHistoryDelegate

            enabled: History.count > 0
            text: i18n("Clear watch history")
            icon.name: "edit-clear-history"

            onClicked: clearHistoryDialog.open()
        }
    }

    BigscreenUI.Dialog {
        id: signOutDialog

        title: i18n("Sign out of %1?", Jellyfin.serverName || Jellyfin.server)
        standardButtons: T.Dialog.Ok | T.Dialog.Cancel
        openFocusItem: standardButton(T.Dialog.Cancel)

        onAccepted: Jellyfin.signOut()
        onClosed: serverDelegate.forceActiveFocus()

        ColumnLayout {
            anchors.left: parent.left
            anchors.right: parent.right

            BigscreenUI.Label {
                Layout.fillWidth: true
                text: i18n("You'll need the password to connect again. Your watch history on this device is kept.")
                wrapMode: Text.Wrap
            }
        }

        Component.onCompleted: {
            const signOutButton = standardButton(T.Dialog.Ok);
            signOutButton.text = i18n("Sign out");
            signOutButton.icon.name = "system-log-out";
        }
    }

    BigscreenUI.Dialog {
        id: clearHistoryDialog

        title: i18n("Clear watch history?")
        standardButtons: T.Dialog.Ok | T.Dialog.Cancel
        openFocusItem: standardButton(T.Dialog.Cancel)

        onAccepted: History.clear()
        onClosed: (clearHistoryDelegate.enabled ? clearHistoryDelegate : saveHistoryDelegate).forceActiveFocus()

        ColumnLayout {
            anchors.left: parent.left
            anchors.right: parent.right

            BigscreenUI.Label {
                Layout.fillWidth: true
                text: i18n("Your recently watched media and playback positions will be cleared.")
                wrapMode: Text.Wrap
            }
        }

        Component.onCompleted: {
            const clearButton = standardButton(T.Dialog.Ok);
            clearButton.text = i18n("Clear");
            clearButton.icon.name = "edit-clear-history";
        }
    }
}
