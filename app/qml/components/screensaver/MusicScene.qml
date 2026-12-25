// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick
import QtQuick.Effects

import org.kde.kirigami as Kirigami

// While music plays: the album art drifting over a dim, blurred copy of itself, and the song at the
// bottom middle, nudged now and then so neither stays on the same pixels
Item {
    id: root

    property url cover
    property string title
    property string artist
    property bool running: visible

    Rectangle {
        anchors.fill: parent
        color: "black"
    }

    Image {
        id: backdrop

        anchors.fill: parent
        source: root.cover
        fillMode: Image.PreserveAspectCrop
        sourceSize.width: 256
        sourceSize.height: 256
        visible: false
    }
    MultiEffect {
        anchors.fill: parent
        source: backdrop
        visible: backdrop.status === Image.Ready
        blurEnabled: true
        blur: 1
        blurMax: 64
        brightness: -0.45
        saturation: 0.2
    }

    Drifter {
        width: art.width
        height: art.height
        period: 24
        reach: 0.85
        running: root.running

        Image {
            id: art

            width: Math.round(root.height * 0.42)
            height: width
            source: root.cover
            sourceSize.width: width
            sourceSize.height: height
            fillMode: Image.PreserveAspectFit
            visible: status === Image.Ready
        }

        Kirigami.Icon {
            anchors.fill: parent
            visible: art.status !== Image.Ready
            source: "audio-x-generic"
            color: "white"
            opacity: 0.5
        }
    }

    // The song, at the bottom middle, moved a little every minute
    Column {
        id: caption

        property real nudge: 0

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.horizontalCenterOffset: nudge
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Math.round(root.height * 0.07) + Math.abs(nudge) / 3
        width: Math.min(implicitWidth, root.width * 0.8)
        spacing: Kirigami.Units.smallSpacing

        Behavior on nudge {
            NumberAnimation { duration: 8000; easing.type: Easing.InOutSine }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(implicitWidth, root.width * 0.8)
            text: root.title
            color: "white"
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter
            font.pixelSize: Math.round(root.height * 0.04)
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(implicitWidth, root.width * 0.8)
            visible: root.artist.length > 0
            text: root.artist
            color: "white"
            opacity: 0.7
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter
            font.pixelSize: Math.round(root.height * 0.03)
        }

        Timer {
            interval: 60000
            repeat: true
            running: root.running
            onTriggered: caption.nudge = (Math.random() - 0.5) * root.width * 0.1
        }
    }
}
