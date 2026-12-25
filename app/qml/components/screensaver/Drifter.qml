// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick

// Moves its content slowly to a new place now and then, so nothing stays on the same pixels of the
// screen (burn-in on OLED and plasma TVs). Size it to its content; it moves within its parent.
Item {
    id: root

    // Seconds for each move; it is always moving, slowly
    property real period: 18
    // How far it may go from the middle, as a share of the room around it (1 = to the edges)
    property real reach: 1
    property bool running: visible

    // Starts in the middle, then wanders
    property bool __placed: false

    function __move(): void {
        const roomX = Math.max(0, (parent ? parent.width : 0) - width);
        const roomY = Math.max(0, (parent ? parent.height : 0) - height);
        x = roomX / 2 + (Math.random() - 0.5) * roomX * reach;
        y = roomY / 2 + (Math.random() - 0.5) * roomY * reach;
    }

    function __place(): void {
        if (__placed || !parent || parent.width <= 0 || width <= 0) {
            return;
        }
        x = (parent.width - width) / 2;
        y = (parent.height - height) / 2;
        __placed = true;
    }

    onWidthChanged: __place()
    onParentChanged: __place()
    Component.onCompleted: __place()
    Connections {
        target: root.parent
        function onWidthChanged(): void {
            root.__place();
        }
    }

    Behavior on x {
        enabled: root.__placed
        NumberAnimation { duration: root.period * 1000; easing.type: Easing.InOutSine }
    }
    Behavior on y {
        enabled: root.__placed
        NumberAnimation { duration: root.period * 1000; easing.type: Easing.InOutSine }
    }

    Timer {
        interval: root.period * 1000
        repeat: true
        running: root.running && root.__placed
        triggeredOnStart: true
        onTriggered: root.__move()
    }
}
