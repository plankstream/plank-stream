// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick

import org.kde.kirigami as Kirigami

// How a card of a ServerRowModel moves when its row changes: put inside the card. A card going fades and
// lifts out of the way, the cards after it slide over, and a new card fades in once there's room.
Item {
    id: root

    required property Item card
    required property ServerRowModel rows
    required property string itemId

    visible: false

    // When cards before it leave or arrive, the card takes its new place in the row at once, which keeps
    // the row's idea of where each card is right, and its picture slides over from where it was
    readonly property Translate slide: Translate {}
    property real __shownX: 0
    // Cards just made, as when scrolling, first settle where the row puts them
    property bool __placed: false

    Component.onCompleted: {
        card.transform = [slide];
        if (rows.arriving.includes(itemId)) {
            card.opacity = 0;
            arriving.start();
        }
    }

    // Goes with the card, which can leave before it runs
    Timer {
        running: true
        interval: 0
        onTriggered: {
            root.__shownX = root.card.x;
            root.__placed = true;
        }
    }

    Connections {
        target: root.card
        function onXChanged(): void {
            const x = root.card.x;
            if (root.__placed && root.rows.animating && root.__shownX !== x) {
                root.slide.x += root.__shownX - x;
                sliding.restart();
            }
            root.__shownX = x;
        }
    }

    readonly property bool leaving: rows.leaving.includes(itemId)
    onLeavingChanged: {
        if (leaving) {
            arriving.stop();
            going.start();
        }
    }

    ParallelAnimation {
        id: going
        NumberAnimation { target: root.card; property: "opacity"; to: 0; duration: Kirigami.Units.veryLongDuration; easing.type: Easing.InCubic }
        NumberAnimation { target: root.slide; property: "y"; to: -Kirigami.Units.gridUnit * 3; duration: Kirigami.Units.veryLongDuration; easing.type: Easing.InCubic }
    }

    SequentialAnimation {
        id: arriving
        PauseAnimation { duration: Kirigami.Units.veryLongDuration }
        NumberAnimation { target: root.card; property: "opacity"; to: 1; duration: Kirigami.Units.veryLongDuration; easing.type: Easing.OutCubic }
    }

    NumberAnimation {
        id: sliding
        target: root.slide
        property: "x"
        to: 0
        duration: Kirigami.Units.veryLongDuration
        easing.type: Easing.OutCubic
    }
}
