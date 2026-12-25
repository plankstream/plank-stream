// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick
import QtQuick.Effects

import org.kde.kirigami as Kirigami

// Plasma colours glowing and drifting behind the Plasma logo
Item {
    id: root

    property bool running: visible

    Rectangle {
        anchors.fill: parent
        color: "#10131c"
    }

    // Big soft glows, blurred together, each wandering on its own
    Item {
        id: glows

        anchors.fill: parent
        layer.enabled: true
        layer.effect: MultiEffect {
            blurEnabled: true
            blur: 1
            blurMax: 64
        }

        Repeater {
            model: ["#1d99f3", "#9b59b6", "#3daee9", "#da4453"]

            Drifter {
                required property string modelData
                required property int index

                width: root.height * (0.55 - index * 0.06)
                height: width
                period: 14 + index * 5
                reach: 1.1
                running: root.running

                Rectangle {
                    anchors.fill: parent
                    radius: width / 2
                    color: parent.modelData
                    opacity: 0.55
                }
            }
        }
    }

    Drifter {
        width: Math.max(logo.width, title.implicitWidth)
        height: logo.height + title.height + Kirigami.Units.gridUnit
        reach: 0.8
        period: 21
        running: root.running

        Kirigami.Icon {
            id: logo
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.round(root.height * 0.2)
            height: width
            source: "start-here-kde-plasma-symbolic"
            fallback: "qrc:/screensaver-art/bigscreen.svg"
            isMask: true
            color: "white"
        }
        Text {
            id: title
            anchors.top: logo.bottom
            anchors.topMargin: Kirigami.Units.gridUnit
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Plasma Bigscreen"
            color: "white"
            opacity: 0.9
            font.pixelSize: Math.round(root.height * 0.05)
            font.weight: Font.Light
        }
    }
}
