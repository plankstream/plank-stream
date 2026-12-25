// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick

import org.kde.plank.player

// Covers the app after a while with nothing pressed: the album art while music plays, otherwise
// animated scenes taking turns. Any key, click or touch puts it away without acting on the page.
Item {
    id: root

    // "scenes" or "music"
    property string mode: "scenes"
    property url cover
    property string title
    property string artist
    readonly property bool shown: opacity > 0
    // Which scene shows, for a preview of one
    property alias scene: scenes.current

    function show(newMode: string): void {
        mode = newMode;
        if (mode === "scenes") {
            scenes.current = Math.floor(Math.random() * scenes.count);
        }
        ActivityMonitor.asleep = true;
    }

    function hide(): void {
        ActivityMonitor.asleep = false;
    }

    visible: opacity > 0
    opacity: 0

    // Fades in slowly, and out quickly when woken
    states: State {
        name: "asleep"
        when: ActivityMonitor.asleep
        PropertyChanges { root.opacity: 1 }
    }
    transitions: [
        Transition { to: "asleep"; NumberAnimation { property: "opacity"; duration: 1500 } },
        Transition { from: "asleep"; NumberAnimation { property: "opacity"; duration: 300 } }
    ]

    // Catches pointer input while shown (keys are caught by the activity monitor)
    MouseArea {
        anchors.fill: parent
        hoverEnabled: false
        onPressed: root.hide()
    }

    Item {
        id: scenes

        property int current: 0
        readonly property int count: 3

        anchors.fill: parent
        visible: root.mode === "scenes"

        Timer {
            interval: 40000
            repeat: true
            running: root.visible && root.mode === "scenes"
            onTriggered: scenes.current = (scenes.current + 1) % scenes.count
        }

        Repeater {
            model: [plankStreamScene, tumbleweedScene, bigscreenScene]

            Loader {
                required property var modelData
                required property int index

                anchors.fill: parent
                active: root.visible && root.mode === "scenes" && (opacity > 0 || scenes.current === index)
                opacity: scenes.current === index ? 1 : 0
                sourceComponent: modelData

                Behavior on opacity {
                    NumberAnimation { duration: 2500 }
                }
            }
        }
    }

    Loader {
        anchors.fill: parent
        active: root.visible && root.mode === "music"
        sourceComponent: MusicScene {
            cover: root.cover
            title: root.title
            artist: root.artist
        }
    }

    Component { id: plankStreamScene; PlankStreamScene {} }
    Component { id: tumbleweedScene; TumbleweedScene {} }
    Component { id: bigscreenScene; BigscreenScene {} }
}
