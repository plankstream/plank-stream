// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick

import org.kde.kirigami as Kirigami

// openSUSE Tumbleweed green, with soft lights rising and the system's logo drifting
Item {
    id: root

    property bool running: visible

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: "#0c322c" }
            GradientStop { position: 0.55; color: "#173f4f" }
            GradientStop { position: 1; color: "#35b9ab" }
        }
    }

    // Lights rising slowly, each at its own pace and size
    Repeater {
        model: 22

        Rectangle {
            id: light

            required property int index
            readonly property real size: root.height * (0.02 + Math.random() * 0.07)
            readonly property real startX: Math.random() * root.width

            width: size
            height: size
            radius: size / 2
            color: index % 3 === 0 ? "#73ba25" : (index % 3 === 1 ? "#35b9ab" : "#c0f080")
            opacity: 0.12 + Math.random() * 0.25
            x: startX

            NumberAnimation on y {
                from: root.height + light.size
                to: -light.size
                duration: 14000 + Math.random() * 22000
                loops: Animation.Infinite
                running: root.running
            }
            SequentialAnimation on x {
                loops: Animation.Infinite
                running: root.running
                NumberAnimation { from: light.startX; to: light.startX + root.width * 0.04; duration: 4000 + light.index * 200; easing.type: Easing.InOutSine }
                NumberAnimation { from: light.startX + root.width * 0.04; to: light.startX; duration: 4000 + light.index * 200; easing.type: Easing.InOutSine }
            }
        }
    }

    Drifter {
        width: Math.max(logo.width, title.implicitWidth)
        height: logo.height + title.height + Kirigami.Units.gridUnit
        reach: 0.8
        running: root.running

        Kirigami.Icon {
            id: logo
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.round(root.height * 0.24)
            height: width
            source: "distributor-logo-Tumbleweed"
            fallback: "qrc:/screensaver-art/tumbleweed.svg"
        }
        Text {
            id: title
            anchors.top: logo.bottom
            anchors.topMargin: Kirigami.Units.gridUnit
            anchors.horizontalCenter: parent.horizontalCenter
            text: "openSUSE Tumbleweed"
            color: "white"
            opacity: 0.9
            font.pixelSize: Math.round(root.height * 0.05)
            font.weight: Font.Light
        }
    }
}
