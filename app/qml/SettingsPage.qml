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

        BigscreenUI.ComboBoxDelegate {
            id: bufferDelegate

            readonly property var seconds: [0, 10, 30, 60]

            visible: Jellyfin.signedIn
            text: i18n("Buffer ahead")
            icon.name: "media-playback-start"
            model: seconds.map(s => s === 0 ? i18nc("@item:inlistbox buffer ahead", "Off")
                                            : i18ncp("@item:inlistbox buffer ahead", "%1 second", "%1 seconds", s))
            currentIndex: Math.max(0, seconds.indexOf(AppSettings.bufferSeconds))

            onActivated: index => AppSettings.bufferSeconds = seconds[index]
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
                { text: i18nc("@item:inlistbox the tab the app opens on", "Media Server"), value: "mediaServer" },
                ...(Jellyfin.liveTvAvailable ? [{ text: i18nc("@item:inlistbox the tab the app opens on", "Live TV"), value: "liveTv" }] : [])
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
            descriptionItem.text: PlankSaverWatch.running && AppSettings.screenSaverMinutes > 0
                                  ? i18nc("%1 is the choice, such as After 5 minutes",
                                          "%1. PlankSaver is the screen saver on this TV, so this only shows what's playing while music plays.", displayText)
                                  : displayText

            onActivated: index => AppSettings.screenSaverMinutes = minutes[index]
        }

        BigscreenUI.ComboBoxDelegate {
            id: screenSaverShowsDelegate

            readonly property var choices: [
                { value: "scenes", text: i18nc("@item:inlistbox screen saver shows", "Animated scenes") },
                { value: "pictures", text: i18nc("@item:inlistbox screen saver shows", "Your pictures") },
                { value: "both", text: i18nc("@item:inlistbox screen saver shows", "Both, taking turns") }
            ]
            readonly property string folder: decodeURIComponent(PictureFolder.picturesFolder.toString().replace(/^file:\/\//, ""))

            visible: AppSettings.screenSaverMinutes > 0 && !PlankSaverWatch.running
            text: i18n("Screen saver shows")
            icon.name: "folder-pictures"
            model: choices
            textRole: "text"
            valueRole: "value"
            currentIndex: Math.max(0, choices.findIndex(choice => choice.value === AppSettings.screenSaverShows))
            descriptionItem.text: {
                if (AppSettings.screenSaverShows === "scenes") {
                    return i18n("To see your own pictures, put them in %1 and choose Your pictures.", folder);
                }
                const screenSaver = root.window?.screenSaver;
                if (!screenSaver) {
                    return "";
                }
                if (screenSaver.findingPictures && screenSaver.foundPictures.length === 0) {
                    return i18n("Looking for pictures in %1…", folder);
                }
                if (screenSaver.foundPictures.length === 0) {
                    return i18n("No pictures in %1 yet, so the animated scenes show. Put pictures there, in folders too if you like.", folder);
                }
                return i18np("%2 picture in %3 and its folders. Add or remove pictures there at any time.",
                             "%2 pictures in %3 and its folders. Add or remove pictures there at any time.",
                             screenSaver.foundPictures.length, screenSaver.foundPictures.length, folder);
            }

            onActivated: index => AppSettings.screenSaverShows = choices[index].value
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
            id: matchFrameRateDelegate

            visible: FrameRate.available || AppSettings.matchFrameRate
            text: i18n("Match the video's frame rate")
            description: i18n("Switches the TV to the video's rate, such as 24 Hz for films, for smooth camera pans. The picture goes black for a moment at each switch.")
            icon.name: "video-display"
            checked: AppSettings.matchFrameRate

            onToggled: AppSettings.matchFrameRate = checked
        }

        BigscreenUI.SwitchDelegate {
            id: passthroughDelegate

            // Only when the TV says it takes such sound, which it passes on to a soundbar or receiver
            visible: Passthrough.available && (Passthrough.codecs.length > 0 || AppSettings.passthrough)
            text: i18n("Surround sound to a soundbar or receiver")
            description: Passthrough.codecs.length > 0
                ? i18n("Sends %1 sound untouched over HDMI, for the soundbar or receiver to play in surround; other surround sound is made into Dolby Digital 5.1 on the way. Volume is then set on the soundbar or receiver.", Passthrough.codecsText)
                : i18n("The TV doesn't say it takes surround sound right now.")
            icon.name: "audio-speakers-symbolic"
            checked: AppSettings.passthrough

            onToggled: {
                AppSettings.passthrough = checked;
                Passthrough.setOutputEnabled(checked);
            }
        }

        BigscreenUI.SwitchDelegate {
            id: confirmQuitDelegate

            text: i18n("Ask before closing")
            description: i18n("Pressing Back on the tabs asks before closing Plank Stream. Off closes it right away.")
            icon.name: "application-exit"
            checked: AppSettings.confirmQuit

            onToggled: AppSettings.confirmQuit = checked
        }

        BigscreenUI.SwitchDelegate {
            id: keepMusicPlayingDelegate

            text: i18n("Keep music playing when I leave")
            description: i18n("Music goes on while you use Home or another app. Videos always pause.")
            icon.name: "media-playback-start"
            checked: AppSettings.keepMusicPlaying

            onToggled: AppSettings.keepMusicPlaying = checked
        }

        BigscreenUI.ComboBoxDelegate {
            id: languageDelegate

            // The system's language first, then each language there's a translation for
            readonly property var choices: [{ code: "", name: i18nc("@item:inlistbox language", "System language") }].concat(Translations.languages)

            text: i18n("Language")
            icon.name: "preferences-desktop-locale"
            model: choices
            textRole: "name"
            valueRole: "code"
            currentIndex: Math.max(0, choices.findIndex(choice => choice.code === Translations.language))
            descriptionItem.text: i18n("To add a language, put its translation (such as de.po) in %1 and restart Plank Stream.", Translations.folder)

            onActivated: index => Translations.language = choices[index].code
        }

        BigscreenUI.ButtonDelegate {
            id: restartDelegate

            visible: Translations.restartNeeded
            text: i18n("Restart to change the language")
            icon.name: "view-refresh"

            onClicked: Translations.restart()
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
