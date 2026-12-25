// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick
import QtQuick.Shapes

import org.kde.kirigami as Kirigami

// Deep blue water, with the Plank Stream logo floating on slow waves
Item {
    id: root

    property bool running: visible

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: "#071a3d" }
            GradientStop { position: 0.6; color: "#0b2a6f" }
            GradientStop { position: 1; color: "#1d4ed8" }
        }
    }

    // Layers of waves, each twice the screen wide, sliding left forever
    Repeater {
        model: [
            { height: 0.30, amplitude: 0.035, color: "#2563eb", opacity: 0.35, seconds: 38 },
            { height: 0.22, amplitude: 0.025, color: "#3b82f6", opacity: 0.35, seconds: 27 },
            { height: 0.14, amplitude: 0.02, color: "#60a5fa", opacity: 0.30, seconds: 19 }
        ]

        Shape {
            id: wave

            required property var modelData

            readonly property real waveLength: root.width / 2
            readonly property real waveTop: root.height * (1 - modelData.height)
            readonly property real amplitude: root.height * modelData.amplitude

            width: root.width * 2
            height: root.height
            opacity: modelData.opacity
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                fillColor: wave.modelData.color
                strokeColor: "transparent"
                PathSvg {
                    path: {
                        let d = `M 0 ${root.height} L 0 ${wave.waveTop}`;
                        const steps = 64;
                        for (let i = 1; i <= steps; i++) {
                            const x = wave.width * i / steps;
                            d += ` L ${x} ${wave.waveTop + Math.sin(x / wave.waveLength * 2 * Math.PI) * wave.amplitude}`;
                        }
                        return d + ` L ${wave.width} ${root.height} Z`;
                    }
                }
            }

            NumberAnimation on x {
                from: 0
                to: -wave.waveLength * 2
                duration: wave.modelData.seconds * 1000
                loops: Animation.Infinite
                running: root.running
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
            width: Math.round(root.height * 0.22)
            height: width
            source: "io.github.plankstream.PlankStream"
            fallback: "qrc:/io.github.plankstream.PlankStream.svg"

            SequentialAnimation on y {
                loops: Animation.Infinite
                running: root.running
                NumberAnimation { from: 0; to: -root.height * 0.015; duration: 3000; easing.type: Easing.InOutSine }
                NumberAnimation { from: -root.height * 0.015; to: 0; duration: 3000; easing.type: Easing.InOutSine }
            }
        }
        Text {
            id: title
            anchors.top: logo.bottom
            anchors.topMargin: Kirigami.Units.gridUnit
            anchors.horizontalCenter: parent.horizontalCenter
            text: "Plank Stream"
            color: "white"
            opacity: 0.9
            font.pixelSize: Math.round(root.height * 0.05)
            font.weight: Font.Light
        }
    }
}
