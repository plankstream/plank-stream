// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T

import org.kde.kirigami as Kirigami
import org.kde.bigscreen.ui as BigscreenUI
import org.kde.plank.player

// The Media Server tab: the libraries on the connected server
BigscreenUI.Page {
    id: root

    readonly property T.ApplicationWindow window: T.ApplicationWindow.window

    background: BigscreenUI.AmbientBackground {}

    function focusContent(): void {
        if (Jellyfin.signedIn) {
            (loader.item as JellyfinGrid)?.focusContent();
        } else {
            loader.item?.forceActiveFocus();
        }
    }

    Loader {
        id: loader

        anchors.fill: parent
        focus: true
        sourceComponent: Jellyfin.signedIn ? librariesComponent : notConnectedComponent
    }

    Component {
        id: librariesComponent

        JellyfinGrid {
            focus: true
            heading: Jellyfin.serverName || i18n("Media Server")
            subheading: i18nc("@info user name and server address", "Signed in as %1 · %2", Jellyfin.userName, Jellyfin.server)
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
