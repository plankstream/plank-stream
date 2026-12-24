// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick
import QtQuick.Templates as T

import org.kde.bigscreen.ui as BigscreenUI
import org.kde.plank.player

// A film or episode from the media server, with what it's about and how long it runs, before it plays
DetailsPage {
    id: root

    // The item as the list it was opened from had it; the server's full word on it follows
    required property var item
    // What plays after it, such as the rest of a season, or nothing for the server to choose
    property var queue: []

    readonly property T.ApplicationWindow window: T.ApplicationWindow.window

    property var __full: item
    readonly property url address: Jellyfin.itemUrl(item)

    readonly property bool played: Jellyfin.playedRevision >= 0 && Jellyfin.isPlayed(__full)
    // Where it was left in ms, here or on another device
    readonly property real position: Jellyfin.playedRevision >= 0 && !played ? Math.max(0, Jellyfin.serverPosition(address)) : 0
    readonly property real duration: (__full.RunTimeTicks ?? 0) / 10000
    readonly property bool resumable: position > 0 && duration > 0

    function reload(): void {
        Jellyfin.details(item.Id, (error, found) => {
            if (found) {
                root.__full = found;
            }
        });
    }

    function __runtime(milliseconds: real): string {
        const minutes = Math.round(milliseconds / 60000);
        if (minutes < 60) {
            return i18ncp("@info running time", "%1 min", "%1 min", minutes);
        }
        return minutes % 60 === 0
            ? i18nc("@info running time in hours", "%1 h", Math.floor(minutes / 60))
            : i18nc("@info running time in hours and minutes", "%1 h %2 min", Math.floor(minutes / 60), minutes % 60);
    }

    // The time of day, kept up to date for when it would end
    property date __now: new Date()
    Timer {
        interval: 30000
        repeat: true
        running: root.visible
        triggeredOnStart: true
        onTriggered: root.__now = new Date()
    }

    readonly property string endsAt: duration > 0
        ? new Date(__now.getTime() + duration - position).toLocaleTimeString(Qt.locale(), Locale.ShortFormat)
        : ""

    source: {
        // A series' backdrop suits an episode better than its still, which is often dark or blurred
        if (__full.Type === "Episode" && __full.ParentBackdropItemId) {
            return Jellyfin.imageUrl(__full.ParentBackdropItemId, "Backdrop", 1080);
        }
        if (__full.BackdropImageTags?.length > 0) {
            return Jellyfin.imageUrl(__full.Id, "Backdrop", 1080);
        }
        return Jellyfin.wideImage(__full, 1080);
    }

    overline: {
        if (__full.Type === "Episode") {
            const where = __full.ParentIndexNumber !== undefined && __full.IndexNumber !== undefined
                ? i18nc("@info season and episode numbers", "Season %1, Episode %2", __full.ParentIndexNumber, __full.IndexNumber)
                : "";
            return [__full.SeriesName ?? "", where].filter(part => part.length > 0).join("  ·  ");
        }
        return (__full.Genres ?? []).slice(0, 3).join(", ");
    }

    title: __full.Name ?? ""

    metadata: {
        const parts = [];
        if (__full.ProductionYear) {
            parts.push(String(__full.ProductionYear));
        }
        if (duration > 0) {
            parts.push(resumable ? MediaFiles.formatRemaining(position, duration) : __runtime(duration));
        }
        if (__full.CommunityRating > 0) {
            parts.push(i18nc("@info rating out of 10", "★ %1", __full.CommunityRating.toFixed(1)));
        }
        if (endsAt.length > 0) {
            parts.push(i18nc("@info time of day the video ends", "Ends at %1", endsAt));
        }
        return parts;
    }

    badges: {
        const list = [];
        if (__full.OfficialRating) {
            list.push(__full.OfficialRating);
        }
        const video = (__full.MediaStreams ?? []).find(stream => stream.Type === "Video");
        if (video) {
            if (video.Width >= 3200 || video.Height >= 2000) {
                list.push(i18nc("@info video resolution", "4K"));
            } else if (video.Height >= 700 || video.Width >= 1260) {
                list.push(i18nc("@info video resolution", "HD"));
            }
            if ((video.VideoRangeType ?? "").startsWith("DOVI")) {
                list.push(i18nc("@info video format", "Dolby Vision"));
            } else if (video.VideoRange === "HDR") {
                list.push(i18nc("@info video format", "HDR"));
            }
        }
        return list;
    }

    description: __full.Overview ?? ""

    Component.onCompleted: reload()

    // Left alone when it opens, it plays after a few seconds; any key, move or touch stops that
    property int countdown: 5
    property bool __counting: false
    // Only the first time it's shown, not on coming back from the player
    property bool __offered: false

    function __stopCountdown(): void {
        __counting = false;
        countdownTimer.stop();
    }

    T.StackView.onStatusChanged: {
        if (T.StackView.status === T.StackView.Active && !__offered) {
            __offered = true;
            // Once the focus has settled on Play, so that doesn't count as a key
            Qt.callLater(() => {
                root.__counting = true;
                countdownTimer.start();
            });
        } else if (T.StackView.status !== T.StackView.Active) {
            __stopCountdown();
        }
    }

    Timer {
        id: countdownTimer
        interval: 1000
        repeat: true
        onTriggered: {
            if (--root.countdown <= 0) {
                root.__stopCountdown();
                root.window.play(root.address, root.queue);
            }
        }
    }

    Connections {
        target: root.window
        enabled: root.__counting
        function onActiveFocusItemChanged(): void {
            root.__stopCountdown();
        }
    }

    HoverHandler {
        enabled: root.__counting
        onPointChanged: root.__stopCountdown()
    }

    Keys.priority: Keys.BeforeItem
    Keys.onPressed: event => root.__stopCountdown()

    Connections {
        target: Jellyfin
        // Played here or elsewhere since, so it may resume somewhere else now
        function onPlaybackChanged(): void {
            root.reload();
        }
    }

    BigscreenUI.Button {
        focus: true
        text: root.__counting
            ? (root.resumable ? i18nc("@action:button seconds until it plays", "Resume in %1", root.countdown)
                              : i18nc("@action:button seconds until it plays", "Play in %1", root.countdown))
            : (root.resumable ? i18n("Resume") : i18n("Play"))
        icon.name: "media-playback-start"
        onClicked: {
            root.__stopCountdown();
            root.window.play(root.address, root.queue);
        }
    }
    BigscreenUI.Button {
        visible: root.resumable
        text: i18n("Start over")
        icon.name: "media-playlist-repeat"
        onClicked: root.window.playFromStart(root.address, root.queue)
    }
    BigscreenUI.Button {
        visible: Jellyfin.canMarkWatched(root.__full)
        text: root.played ? i18n("Mark as unwatched") : i18n("Mark as watched")
        icon.name: root.played ? "edit-undo" : "checkmark"
        onClicked: Jellyfin.setPlayed(root.__full, !root.played, null)
    }
    BigscreenUI.Button {
        visible: root.__full.Type === "Episode" && (root.__full.SeriesId ?? "").length > 0
        text: i18n("Go to series")
        icon.name: "view-media-playlist"
        onClicked: root.window.browseServer(root.__full.SeriesId, root.__full.SeriesName ?? "", Jellyfin.serverName || i18n("Media Server"))
    }
}
