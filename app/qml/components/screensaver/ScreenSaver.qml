// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick

import org.kde.plank.player

// Covers the app after a while with nothing pressed: the album art while music plays, otherwise
// animated scenes or the user's own pictures taking turns. Any key, click or touch puts it away without acting on the page.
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

    // The pictures found in the Pictures folder last time it was looked through
    property var foundPictures: []
    // Whether the folder is being looked through
    property bool findingPictures: false
    // The pictures in a new random order for each showing
    property var pictureOrder: []

    function show(newMode: string): void {
        mode = newMode;
        if (mode === "scenes") {
            const shows = AppSettings.screenSaverShows;
            const pictures = shows !== "scenes" && foundPictures.length > 0;
            const list = [];
            if (shows !== "pictures" || !pictures) {
                list.push(plankStreamScene, bigscreenScene);
                // The openSUSE scene only where it's true
                if (OsRelease.openSuse) {
                    list.splice(1, 0, tumbleweedScene);
                }
            }
            if (pictures) {
                pictureOrder = shuffled(foundPictures);
                list.push(picturesScene);
            }
            scenes.list = list;
            scenes.current = Math.floor(Math.random() * list.length);
        }
        ActivityMonitor.asleep = true;
        // Looks again for next time, for pictures added or taken away since
        findPictures();
    }

    function hide(): void {
        ActivityMonitor.asleep = false;
    }

    function findPictures(): void {
        if (AppSettings.screenSaverShows === "scenes" || findingPictures) {
            return;
        }
        findingPictures = true;
        PictureFolder.list(PictureFolder.picturesFolder, found => {
            foundPictures = found;
            findingPictures = false;
        });
    }

    function shuffled(list: var): var {
        const copy = list.slice();
        for (let i = copy.length - 1; i > 0; i--) {
            const j = Math.floor(Math.random() * (i + 1));
            [copy[i], copy[j]] = [copy[j], copy[i]];
        }
        return copy;
    }

    Component.onCompleted: findPictures()

    Connections {
        target: AppSettings
        function onScreenSaverShowsChanged() { root.findPictures(); }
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
        // The scenes taking turns, chosen each time the screen saver shows
        property var list: OsRelease.openSuse ? [plankStreamScene, tumbleweedScene, bigscreenScene] : [plankStreamScene, bigscreenScene]
        readonly property int count: list.length

        anchors.fill: parent
        visible: root.mode === "scenes"

        Timer {
            // Pictures stay longer, for a few of them each turn
            interval: scenes.list[scenes.current] === picturesScene ? 90000 : 40000
            repeat: true
            running: root.visible && root.mode === "scenes"
            onTriggered: scenes.current = (scenes.current + 1) % scenes.count
        }

        Repeater {
            model: scenes.list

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
    Component {
        id: picturesScene
        PicturesScene {
            pictures: root.pictureOrder
        }
    }
}
