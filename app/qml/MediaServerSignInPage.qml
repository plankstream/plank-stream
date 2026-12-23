// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

import org.kde.kirigami as Kirigami
import org.kde.bigscreen.ui as BigscreenUI
import org.kde.plank.player

// Connecting to a media server, opened from the settings or the Media Server tab
BigscreenUI.Page {
    id: root

    property bool busy: false
    property string error: ""

    // Emitted after signing in, before the page closes
    signal connected()

    function submit(): void {
        if (busy) {
            return;
        }
        busy = true;
        error = "";
        Jellyfin.signIn(serverField.text, userField.text, passwordField.text, failure => {
            root.busy = false;
            root.error = failure;
            if (failure.length === 0) {
                passwordField.text = "";
                root.connected();
                root.T.StackView.view.pop();
            }
        });
    }

    header: null
    background: BigscreenUI.AmbientBackground {}

    BigscreenUI.BackHandler.enabled: visible
    BigscreenUI.BackHandler.onActivated: T.StackView.view.pop()

    T.StackView.onActivated: serverField.forceActiveFocus()

    Flickable {
        anchors.fill: parent
        contentHeight: Math.max(height, column.implicitHeight + Kirigami.Units.gridUnit * 4)
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        ColumnLayout {
            id: column

            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.max(Kirigami.Units.gridUnit * 2, (parent.height - implicitHeight) / 2)
            width: Math.min(root.width - Kirigami.Units.gridUnit * 4, Kirigami.Units.gridUnit * 32)
            spacing: Kirigami.Units.largeSpacing

            BigscreenUI.KeyNavigationGroup.orientation: Qt.Vertical

            BigscreenUI.Label {
                Layout.fillWidth: true
                text: i18n("Connect to a media server")
                type: BigscreenUI.Label.Heading
                wrapMode: Text.Wrap
            }
            BigscreenUI.Label {
                Layout.fillWidth: true
                Layout.bottomMargin: Kirigami.Units.largeSpacing
                text: i18n("Play the films, series and music on your Jellyfin server. The address is the one you open it with in a web browser.")
                color: Kirigami.Theme.disabledTextColor
                wrapMode: Text.Wrap
            }

            BigscreenUI.TextField {
                id: serverField

                Layout.fillWidth: true
                focus: true
                text: Jellyfin.server
                placeholderText: i18n("Server address, such as 192.168.1.10:8096")
                inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                onAccepted: userField.forceActiveFocus()
            }
            BigscreenUI.TextField {
                id: userField

                Layout.fillWidth: true
                text: Jellyfin.userName
                placeholderText: i18n("User name")
                inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                onAccepted: passwordField.forceActiveFocus()
            }
            BigscreenUI.TextField {
                id: passwordField

                Layout.fillWidth: true
                placeholderText: i18n("Password")
                echoMode: TextInput.Password
                inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                onAccepted: root.submit()
            }

            RowLayout {
                Layout.topMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.gridUnit

                BigscreenUI.Button {
                    text: root.busy ? i18n("Connecting…") : i18n("Connect")
                    icon.name: "go-next"
                    enabled: !root.busy && serverField.text.trim().length > 0 && userField.text.trim().length > 0
                    onClicked: root.submit()
                }
                BigscreenUI.BusyIndicator {
                    running: root.busy
                    visible: running
                }
            }

            BigscreenUI.Label {
                Layout.fillWidth: true
                visible: root.error.length > 0
                text: root.error
                color: Kirigami.Theme.negativeTextColor
                wrapMode: Text.Wrap
            }
        }
    }
}
