// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick
import QtQuick.Effects

// The user's own pictures, one after another in a random order. Each fills the screen over a blurred
// copy of itself and slowly zooms and pans while it shows, then fades into the next, so nothing stays
// still long enough to burn in.
Item {
    id: root

    // Picture addresses, in the order to show them
    property var pictures: []
    property bool running: visible
    // How long each picture shows, in milliseconds
    property int showTime: 15000

    property int __next: 0
    // Which of the two layers is in front; the other loads the next picture
    property bool __firstInFront: true

    function advance(): void {
        if (pictures.length === 0) {
            return;
        }
        const back = __firstInFront ? second : first;
        back.source = pictures[__next % pictures.length];
        __next++;
        // Swapped once the picture has loaded, so a slow one doesn't fade in empty
        back.swapWhenReady = true;
    }

    Rectangle {
        anchors.fill: parent
        color: "black"
    }

    component PictureLayer: Item {
        id: layer

        property alias source: picture.source
        property bool swapWhenReady: false
        // Each showing zooms in or out, and drifts a different way
        property real zoomFrom: 1
        property real zoomTo: 1.1
        property real driftX: 0
        property real driftY: 0
        readonly property bool ready: picture.status === Image.Ready

        function start(): void {
            const zoomIn = Math.random() < 0.5;
            zoomFrom = zoomIn ? 1.0 : 1.12;
            zoomTo = zoomIn ? 1.12 : 1.0;
            driftX = (Math.random() - 0.5) * root.width * 0.06;
            driftY = (Math.random() - 0.5) * root.height * 0.06;
            motion.restart();
        }

        anchors.fill: parent
        opacity: 0
        visible: opacity > 0

        Behavior on opacity {
            NumberAnimation { duration: 2500; easing.type: Easing.InOutQuad }
        }

        onReadyChanged: {
            if (ready && swapWhenReady) {
                swapWhenReady = false;
                start();
                root.__firstInFront = layer === first;
            }
        }

        // The picture again, small, cropped to fill the screen, blurred and darkened, behind the picture
        Image {
            id: backdrop

            anchors.fill: parent
            asynchronous: true
            fillMode: Image.PreserveAspectCrop
            autoTransform: true
            source: picture.source
            sourceSize.width: 320
            cache: false
            visible: false
        }
        MultiEffect {
            anchors.fill: parent
            source: backdrop
            blurEnabled: true
            blur: 1.0
            blurMax: 48
            brightness: -0.3
            scale: 1.1
            visible: layer.ready && backdrop.status === Image.Ready
        }

        Image {
            id: picture

            anchors.fill: parent
            asynchronous: true
            fillMode: Image.PreserveAspectFit
            autoTransform: true
            sourceSize.width: root.width
            sourceSize.height: root.height
            cache: false

            transform: [
                Scale {
                    id: zoom
                    origin.x: picture.width / 2
                    origin.y: picture.height / 2
                },
                Translate {
                    id: drift
                }
            ]
        }

        ParallelAnimation {
            id: motion
            NumberAnimation { target: zoom; properties: "xScale,yScale"; from: layer.zoomFrom; to: layer.zoomTo; duration: root.showTime + 2500 }
            NumberAnimation { target: drift; property: "x"; from: -layer.driftX; to: layer.driftX; duration: root.showTime + 2500 }
            NumberAnimation { target: drift; property: "y"; from: -layer.driftY; to: layer.driftY; duration: root.showTime + 2500 }
        }
    }

    PictureLayer {
        id: first
        opacity: root.__firstInFront && ready ? 1 : 0
    }
    PictureLayer {
        id: second
        opacity: !root.__firstInFront && ready ? 1 : 0
    }

    Timer {
        interval: root.showTime
        repeat: true
        running: root.running && root.pictures.length > 1
        onTriggered: root.advance()
    }

    Component.onCompleted: {
        // The first picture goes in the front layer at once
        if (pictures.length > 0) {
            first.source = pictures[0];
            __next = 1;
            first.swapWhenReady = true;
        }
    }
}
