// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick

import org.kde.bigscreen.ui as BigscreenUI

// A row of a ServerRowModel's cards. The rows view takes out and puts back every row whenever a row's
// number of cards changes, which moves the focus and the view about; this tells it only whether the row
// has cards, so cards leaving or arriving change nothing around the row.
FocusScope {
    id: root

    required property ServerRowModel rows

    property alias title: rail.title
    property alias delegate: rail.delegate
    property alias currentItem: rail.currentItem
    readonly property int count: rail.count > 0 ? 1 : 0

    implicitHeight: rail.implicitHeight

    BigscreenUI.ContentRail {
        id: rail
        anchors.left: parent.left
        anchors.right: parent.right
        focus: true
        model: root.rows.model
    }
}
