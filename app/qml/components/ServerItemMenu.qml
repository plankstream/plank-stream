// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T

import org.kde.kirigami as Kirigami
import org.kde.bigscreen.ui as BigscreenUI
import org.kde.plank.player

// What can be done with an item from the media server, from its card's Menu key or a long press
BigscreenUI.Dialog {
    id: root

    property var item: null
    // The card it was opened from, which has the focus back afterwards
    property Item card: null

    // Play it, or open it for a series or season
    signal openRequested(var item)
    // Show a film or episode's details
    signal detailsRequested(var item)

    property string __choice: ""
    property string __error: ""

    readonly property bool __played: item ? (Jellyfin.playedRevision >= 0 && Jellyfin.isPlayed(item)) : false

    function show(forItem: var, fromCard: Item): void {
        item = forItem;
        card = fromCard;
        __error = "";
        open();
    }

    title: item ? Jellyfin.fullTitle(item) : ""
    openFocusItem: actions
    footer: null

    onAboutToShow: {
        __choice = "";
        actions.currentIndex = 0;
    }
    onClosed: {
        card?.forceActiveFocus();
        const chosen = item;
        if (__choice === "open") {
            openRequested(chosen);
        } else if (__choice === "details") {
            detailsRequested(chosen);
        } else if (__choice === "songs") {
            T.ApplicationWindow.window?.browseServer(chosen.Id, Jellyfin.itemTitle(chosen), Jellyfin.serverName || i18n("Media Server"));
        }
        // Done once the focus is back on the card, so lists that refresh keep the place
        else if (__choice === "favorite") {
            Jellyfin.setFavorite(chosen, !Jellyfin.isFavorite(chosen), error => {
                if (error.length > 0) {
                    root.__error = error;
                    root.item = chosen;
                    root.__choice = "";
                    root.open();
                }
            });
        } else if (__choice === "watched") {
            Jellyfin.setPlayed(chosen, !__played, error => {
                if (error.length > 0) {
                    root.__error = error;
                    root.item = chosen;
                    root.__choice = "";
                    root.open();
                }
            });
        }
    }

    ColumnLayout {
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Kirigami.Units.smallSpacing

        BigscreenUI.Label {
            Layout.fillWidth: true
            visible: root.__error.length > 0
            text: i18n("Couldn't save that on the server: %1", root.__error)
            color: Kirigami.Theme.negativeTextColor
            wrapMode: Text.Wrap
        }

        ListView {
            id: actions

            Layout.fillWidth: true
            implicitHeight: contentHeight
            interactive: false
            spacing: Kirigami.Units.smallSpacing
            keyNavigationEnabled: true

            model: {
                if (!root.item) {
                    return [];
                }
                const album = root.item.Type === "MusicAlbum";
                const folder = Jellyfin.isFolder(root.item) && !album;
                const list = [{
                    key: "open",
                    text: album ? i18n("Play album") : (folder ? i18n("Open") : i18n("Play")),
                    icon: folder ? "folder-open" : "media-playback-start"
                }];
                if (album) {
                    list.push({ key: "songs", text: i18n("Show songs"), icon: "view-media-playlist" });
                }
                if (!folder && !Jellyfin.isAudioItem(root.item)) {
                    list.push({ key: "details", text: i18n("Details"), icon: "documentinfo" });
                }
                if (Jellyfin.canMarkWatched(root.item)) {
                    list.push(root.__played
                        ? { key: "watched", text: i18n("Mark as unwatched"), icon: "edit-undo",
                            description: "" }
                        : { key: "watched", text: i18n("Mark as watched"), icon: "checkmark",
                            description: folder ? i18n("Every episode, on every device") : i18n("On every device") });
                }
                if (Jellyfin.favoriteRevision >= 0 && Jellyfin.isFavorite(root.item)) {
                    list.push({ key: "favorite", text: i18n("Remove from favorites"), icon: "non-starred-symbolic" });
                } else {
                    list.push({ key: "favorite", text: i18n("Add to favorites"), icon: "starred-symbolic" });
                }
                return list;
            }

            delegate: BigscreenUI.ButtonDelegate {
                required property var modelData

                width: ListView.view.width
                text: modelData.text
                description: modelData.description ?? ""
                icon.name: modelData.icon

                onClicked: {
                    root.__choice = modelData.key;
                    root.close();
                }
            }
        }
    }
}
