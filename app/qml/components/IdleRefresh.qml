// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick
import QtQuick.Window

// Refreshing once nothing has been done for a few seconds, so a row doesn't change under the remote right
// after something in it was marked. Keys and focus moves count; the page calls activity() for the mouse.
Item {
    id: root

    visible: false

    // While true, such as with a menu open or the page hidden, it waits on
    property bool blocked: false
    property int delay: 5000
    property bool __wanted: false

    signal triggered()

    function request(): void {
        __wanted = true;
        timer.restart();
    }

    function activity(): void {
        if (__wanted) {
            timer.restart();
        }
    }

    Timer {
        id: timer
        interval: root.delay
        onTriggered: {
            if (root.blocked) {
                restart();
                return;
            }
            root.__wanted = false;
            root.triggered();
        }
    }

    Connections {
        target: root.Window.window
        enabled: root.__wanted
        function onActiveFocusItemChanged(): void {
            timer.restart();
        }
    }
}
