// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

import QtQuick
import QtQuick.Window

import org.kde.kirigami as Kirigami

// The items of a row from the media server, kept as a list of ids that changes one card at a time, so
// cards leave, move and arrive with an animation instead of the row starting over and the screen jumping.
// Show it with a ServerRail; its cards use a CardMotion.
Item {
    id: root

    visible: false

    readonly property ListModel model: ListModel {}
    readonly property int count: model.count

    property var __itemsById: ({})
    // Goes up when the items change, so cards showing them update
    property int revision: 0

    // Whether changes animate now: true for refreshes, false for a row filling at first
    property bool animating: false
    // Cards fading out of the way before the row closes up, and cards fading in where they arrived
    property var leaving: []
    property var arriving: []
    property var __pending: null

    // The item a card shows
    function itemFor(id: string): var {
        return revision >= 0 ? (__itemsById[id] ?? { Id: id }) : { Id: id };
    }

    function clear(): void {
        leaveTimer.stop();
        __pending = null;
        leaving = [];
        model.clear();
    }

    // Changes the row to the items given. Animated, the cards going first fade and lift out of the way,
    // then the row closes up behind them.
    function update(items: var, animated: bool): void {
        for (const item of items) {
            __itemsById[item.Id] = item;
        }
        revision++;
        animating = animated;
        const ids = items.map(item => item.Id);
        const gone = [];
        for (let i = 0; i < model.count; ++i) {
            if (!ids.includes(model.get(i).itemId)) {
                gone.push(model.get(i).itemId);
            }
        }
        if (animated && gone.length > 0) {
            __handOverFocus(ids);
            leaving = gone;
            __pending = items;
            leaveTimer.restart();
        } else {
            leaveTimer.stop();
            __pending = null;
            leaving = [];
            __apply(items);
        }
    }

    Timer {
        id: leaveTimer
        interval: Kirigami.Units.veryLongDuration
        onTriggered: {
            const items = root.__pending;
            root.__pending = null;
            if (items) {
                root.__apply(items);
            }
            root.leaving = [];
        }
    }

    Timer {
        id: arriveTimer
        interval: Kirigami.Units.veryLongDuration * 3
        onTriggered: root.arriving = []
    }

    // A card in focus that leaves first hands the focus to the card that will take its place, the next one
    // staying (or the one before), so the focus never drops out of the row. It's handed over as a mouse
    // would, which the row takes as no reason to scroll, so the next card just slides into the gap.
    function __handOverFocus(ids: var): void {
        let card = null;
        for (let item = root.Window.window?.activeFocusItem ?? null; item; item = item.parent) {
            if (item.itemId !== undefined && item.ListView.view?.model === model) {
                card = item;
                break;
            }
        }
        if (!card || ids.includes(card.itemId)) {
            return;
        }
        const view = card.ListView.view;
        const from = view.currentIndex;
        let heir = -1;
        for (let i = from + 1; i < model.count && heir < 0; ++i) {
            if (ids.includes(model.get(i).itemId)) {
                heir = i;
            }
        }
        for (let i = from - 1; i >= 0 && heir < 0; --i) {
            if (ids.includes(model.get(i).itemId)) {
                heir = i;
            }
        }
        if (heir >= 0) {
            view.positionViewAtIndex(heir, ListView.Contain);
            view.itemAtIndex(heir)?.forceActiveFocus(Qt.MouseFocusReason);
        }
    }

    // Removes those gone, moves those whose place changed, adds new ones
    function __apply(items: var): void {
        const ids = items.map(item => item.Id);
        __handOverFocus(ids);
        for (let i = model.count - 1; i >= 0; --i) {
            if (!ids.includes(model.get(i).itemId)) {
                model.remove(i);
            }
        }
        for (let i = 0; i < ids.length; ++i) {
            if (i < model.count && model.get(i).itemId === ids[i]) {
                continue;
            }
            let at = -1;
            for (let j = i + 1; j < model.count; ++j) {
                if (model.get(j).itemId === ids[i]) {
                    at = j;
                    break;
                }
            }
            if (at > i) {
                model.move(at, i, 1);
            } else {
                if (animating) {
                    arriving = arriving.concat([ids[i]]);
                    arriveTimer.restart();
                }
                model.insert(i, { itemId: ids[i] });
            }
        }
    }
}
