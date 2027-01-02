// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

pragma Singleton

import QtCore

// Choices about the app itself, kept between runs
Settings {
    category: "General"

    // Whether the Library tab for files on this computer is shown, for devices that only play from a media server
    property bool showLibrary: true

    // Whether Home has a row of the media server's favorites, as a short list to choose from, such as for children
    property bool showFavorites: true

    // Minutes with nothing pressed before the screen saver shows; 0 for never. While music plays, the
    // album art shows after 30 seconds instead
    property int screenSaverMinutes: 5

    // What the screen saver shows when no music plays: "scenes" for the animated scenes, "pictures" for
    // the pictures in the Pictures folder, or "both" taking turns. Without pictures it shows the scenes
    property string screenSaverShows: "scenes"

    // Whether music keeps playing on going to Home or another app; videos always pause
    property bool keepMusicPlaying: false

    // Seconds of a media server's video read ahead of what plays, so a busy server doesn't pause the
    // picture; 0 for off. Playing waits for up to 10 seconds of it first
    property int bufferSeconds: 30

    // Whether the screen switches to a refresh rate that matches the video, such as 24 Hz for films;
    // the TV is black for a moment at each switch, so it's off at first
    property bool matchFrameRate: false

    // Whether Dolby and DTS sound goes untouched to a soundbar or receiver, through the libmpv player
    property bool passthrough: false

    // Whether Back on the tab bar asks before closing the app; off closes it at once
    property bool confirmQuit: true

    // The Live TV channel watched last, by its id on the media server, for going back to it
    property string lastChannel: ""

    // The tab the app opens on: "last" for the tab used last, or "home", "library", "mediaServer" or "liveTv"
    property string startTab: "home"
    // The tab used last, for opening on it; Settings isn't kept, as it's rarely where one wants to start
    property string lastTab: "home"
}
