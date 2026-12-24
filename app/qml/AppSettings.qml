// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

pragma Singleton

import QtCore

// Choices about the app itself, kept between runs
Settings {
    category: "General"

    // Whether the Library tab for files on this computer is shown, for devices that only play from a media server
    property bool showLibrary: true
}
