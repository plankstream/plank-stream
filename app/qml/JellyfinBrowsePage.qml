// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick
import QtQuick.Templates as T

import org.kde.bigscreen.ui as BigscreenUI
import org.kde.plank.player

// A folder, series or season on a Jellyfin server, opened over the tabs
BigscreenUI.Page {
    id: root

    property string parentId
    property string heading
    property string subheading

    header: null
    background: BigscreenUI.AmbientBackground {}

    BigscreenUI.BackHandler.enabled: visible
    BigscreenUI.BackHandler.onActivated: T.StackView.view.pop()

    T.StackView.onActivated: grid.focusContent()

    JellyfinGrid {
        id: grid

        anchors.fill: parent
        focus: true
        parentId: root.parentId
        heading: root.heading
        subheading: root.subheading
    }
}
