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

    // The saved address, taken apart for the boxes: scheme, host (with any path after it) and port
    readonly property var saved: splitAddress(Jellyfin.server)

    // Emitted after signing in, before the page closes
    signal connected()

    // "https://name:8920/jellyfin" → { scheme: "https", host: "name/jellyfin", port: "8920" }
    // A part that isn't there is left empty
    function splitAddress(text: string): var {
        const match = /^\s*(?:(https?):\/\/)?(\[[^\]]*\]|[^\/:]*)(?::(\d*))?(\/.*)?$/i.exec(text ?? "");
        if (!match) {
            return { scheme: "", host: text.trim(), port: "" };
        }
        return {
            scheme: (match[1] ?? "").toLowerCase(),
            host: (match[2] ?? "") + (match[4] ?? "").replace(/\/+$/, ""),
            port: match[3] ?? ""
        };
    }

    // The address from the boxes; a scheme or port typed into the address box wins over the other boxes
    function address(): string {
        const typed = splitAddress(serverField.text);
        if (typed.host.length === 0) {
            return "";
        }
        const scheme = typed.scheme || schemeBox.currentValue;
        const port = typed.port || portField.text.trim();
        const slash = typed.host.indexOf("/");
        const name = slash < 0 ? typed.host : typed.host.slice(0, slash);
        const path = slash < 0 ? "" : typed.host.slice(slash);
        return scheme + "://" + name + (port.length > 0 ? ":" + port : "") + path;
    }

    function submit(): void {
        if (busy) {
            return;
        }
        busy = true;
        error = "";
        Jellyfin.signIn(address(), userField.text, passwordField.text, failure => {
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
                text: i18n("Play the films, series and music on your Jellyfin server. Use the address you open it with in a web browser: Jellyfin listens on port 8096 unless it was changed.")
                color: Kirigami.Theme.disabledTextColor
                wrapMode: Text.Wrap
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.largeSpacing

                BigscreenUI.KeyNavigationGroup.orientation: Qt.Horizontal

                BigscreenUI.ComboBoxDelegate {
                    id: schemeBox

                    Layout.preferredWidth: Kirigami.Units.gridUnit * 7
                    Layout.preferredHeight: serverField.implicitHeight
                    // Only the dialog shows the name; the box shows the choice
                    text: i18n("Connection type")
                    textItem.visible: false
                    model: ["http", "https"]
                    currentIndex: root.saved.scheme === "https" ? 1 : 0
                    smallDescription: false
                    descriptionItem.color: Kirigami.Theme.textColor
                    trailingPadding: Kirigami.Units.smallSpacing
                    trailing: Kirigami.Icon {
                        source: "arrow-down"
                        implicitWidth: Kirigami.Units.iconSizes.small
                        implicitHeight: Kirigami.Units.iconSizes.small
                    }
                }
                BigscreenUI.TextField {
                    id: serverField

                    Layout.fillWidth: true
                    focus: true
                    text: root.saved.host
                    placeholderText: i18n("Server IP address or name")
                    inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                    onAccepted: portField.forceActiveFocus()
                }
                BigscreenUI.TextField {
                    id: portField

                    Layout.preferredWidth: Kirigami.Units.gridUnit * 6
                    // A saved address without a port keeps it empty: the scheme's own port
                    text: Jellyfin.server.length > 0 ? root.saved.port : "8096"
                    placeholderText: i18n("Port")
                    Accessible.name: i18n("Port")
                    inputMethodHints: Qt.ImhDigitsOnly
                    validator: RegularExpressionValidator { regularExpression: /\d{0,5}/ }
                    onAccepted: userField.forceActiveFocus()
                }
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
