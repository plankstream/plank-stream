// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami
import org.kde.bigscreen.ui as BigscreenUI
import org.kde.plank.player

// What plays next, shown toward the end of a video with a countdown, to play it now or cancel
FocusScope {
    id: root

    property bool shown: false
    property url source
    // Until it plays, in ms
    property real timeLeft: 0
    // Whether to take the focus when shown, so the remote's OK plays it now
    property bool takeFocus: true

    signal playRequested()
    signal cancelRequested()
    // The card no longer has a use for the focus it had
    signal focusReleased()
    // Up or down asks for the player's controls
    signal controlsRequested()

    function cancel(): void {
        cancelRequested();
    }

    function __grabFocus(): void {
        if (shown && takeFocus) {
            playButton.forceActiveFocus();
        }
    }

    implicitHeight: card.implicitHeight + Kirigami.Units.gridUnit * 2
    opacity: shown ? 1 : 0
    visible: opacity > 0
    enabled: shown

    Behavior on opacity {
        NumberAnimation {
            duration: Kirigami.Units.longDuration
        }
    }

    onShownChanged: {
        if (shown) {
            __grabFocus();
        } else if (activeFocus) {
            focusReleased();
        }
    }
    onTakeFocusChanged: __grabFocus()

    Keys.onUpPressed: controlsRequested()
    Keys.onDownPressed: controlsRequested()

    Kirigami.Theme.colorSet: Kirigami.Theme.Complementary
    Kirigami.Theme.inherit: false

    Rectangle {
        anchors.fill: parent
        radius: Kirigami.Units.largeSpacing
        color: Qt.rgba(0, 0, 0, 0.8)
        border.color: Qt.rgba(1, 1, 1, 0.15)
        border.width: 1
    }

    ColumnLayout {
        id: card

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Kirigami.Units.gridUnit
        y: Kirigami.Units.gridUnit
        spacing: Kirigami.Units.largeSpacing

        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.gridUnit

            Rectangle {
                Layout.preferredWidth: Kirigami.Units.gridUnit * 8
                Layout.preferredHeight: Layout.preferredWidth * 9 / 16
                radius: Kirigami.Units.smallSpacing
                color: Qt.rgba(1, 1, 1, 0.08)
                clip: true

                Image {
                    anchors.fill: parent
                    source: root.shown ? MediaFiles.thumbnail(root.source) : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing

                BigscreenUI.Label {
                    Layout.fillWidth: true
                    text: i18nc("@info:status what plays after this", "Up next")
                    type: BigscreenUI.Label.Small
                    color: Kirigami.Theme.disabledTextColor
                }
                BigscreenUI.Label {
                    Layout.fillWidth: true
                    text: MediaFiles.title(root.source)
                    type: BigscreenUI.Label.Heading
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }
                BigscreenUI.Label {
                    Layout.fillWidth: true
                    // Long credits count down in minutes and seconds
                    text: root.timeLeft >= 60000 ? i18nc("@info:status countdown in minutes and seconds", "Plays in %1", MediaFiles.formatTime(root.timeLeft))
                                                 : i18ncp("@info:status countdown", "Plays in %1 second", "Plays in %1 seconds", Math.max(0, Math.ceil(root.timeLeft / 1000)))
                    color: Kirigami.Theme.disabledTextColor
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.largeSpacing

            BigscreenUI.Button {
                id: playButton
                focus: true
                text: i18n("Play now")
                icon.name: "media-skip-forward"
                KeyNavigation.right: cancelButton
                onClicked: root.playRequested()
            }
            BigscreenUI.Button {
                id: cancelButton
                text: i18n("Cancel")
                icon.name: "dialog-cancel"
                KeyNavigation.left: playButton
                onClicked: root.cancel()
            }
            Item {
                Layout.fillWidth: true
            }
        }
    }
}
