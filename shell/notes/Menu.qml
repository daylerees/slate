// Notes' right-click menu: DesktopMenu's look and items (../DesktopMenu.qml), drawn inside Notes'
// window (Notes is a program of its own, and can't open Slate's). Items are { label, icon, run },
// { separator: true } between groups, danger: true for what removes, submenu: [items] for a
// menu beside it. Opened with openAt(x, y, items), its corner on the pointer, kept inside the
// window. A press outside it, Escape or choosing something closes it. By keyboard: Up and Down,
// Enter or Space, Right into a submenu and Left back out.
import QtQuick

Item {
    id: menu
    anchors.fill: parent
    visible: false
    z: 100
    property var items: []
    property var subItems: []
    property int sub: -1                 // the row whose submenu is open
    property int pick: -1                // the row the keyboard is on
    property int subPick: -1
    property Item returnFocus: null

    function openAt(x, y, list) {
        returnFocus = menu.Window.activeFocusItem;
        items = list; sub = -1; subItems = []; pick = -1; subPick = -1;
        card.x = Math.max(8, Math.min(x, width - card.width - 8));
        card.y = Math.max(8, Math.min(y, height - card.implicitHeight - 8));
        visible = true;
        keys.forceActiveFocus();
    }
    function close() {
        visible = false; sub = -1;
        if (returnFocus) returnFocus.forceActiveFocus();
    }
    function choose(it) {
        if (!it || it.separator) return;
        if (it.submenu) { openSub(items.indexOf(it)); return; }
        Theme.playSound("click");
        close();
        if (it.run) it.run();
    }
    function openSub(i) {
        sub = i; subItems = items[i].submenu || []; subPick = -1;
    }
    function step(list, at, by) {
        for (let n = 1; n <= list.length; n++) {
            const j = (at + by * n + list.length * 2) % list.length;
            if (!list[j].separator) return j;
        }
        return at;
    }

    // (a press anywhere else closes it, and goes no further)
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: menu.close(); property bool keyboardExempt: true }   // (Escape closes it)

    Item {
        id: keys
        Keys.onPressed: e => {
            const inSub = menu.sub >= 0 && menu.subPick >= 0;
            if (e.key === Qt.Key_Escape) { if (menu.sub >= 0) { menu.sub = -1; menu.subPick = -1; } else menu.close(); }
            else if (e.key === Qt.Key_Down || e.key === Qt.Key_Up) {
                const by = e.key === Qt.Key_Down ? 1 : -1;
                if (inSub) menu.subPick = menu.step(menu.subItems, menu.subPick, by);
                else menu.pick = menu.step(menu.items, menu.pick < 0 ? (by > 0 ? -1 : 0) : menu.pick, by);
            } else if (e.key === Qt.Key_Right && !inSub && menu.pick >= 0 && menu.items[menu.pick].submenu) {
                menu.openSub(menu.pick); menu.subPick = menu.step(menu.subItems, -1, 1);
            } else if (e.key === Qt.Key_Left && menu.sub >= 0) { menu.sub = -1; menu.subPick = -1; }
            else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) {
                if (inSub) menu.choose(menu.subItems[menu.subPick]);
                else if (menu.pick >= 0) {
                    const it = menu.items[menu.pick];
                    if (it.submenu) { menu.openSub(menu.pick); menu.subPick = menu.step(menu.subItems, -1, 1); }
                    else menu.choose(it);
                }
            }
            e.accepted = true;
        }
    }

    component Card: Rectangle {
        id: c
        property var list: []
        property int lit: -1
        property int openRow: -1
        signal chose(var it, int i)
        signal pointed(int i)
        width: 230
        implicitHeight: col.implicitHeight + 16
        height: implicitHeight
        radius: Theme.corner(12)
        color: Theme.base
        border.width: 1; border.color: Theme.ring
        Accessible.role: Accessible.PopupMenu
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; property bool keyboardExempt: true }     // (a press on its padding stays in it)
        Column {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 8 }
            spacing: 1
            Repeater {
                model: c.list
                delegate: Item {
                    id: row
                    required property var modelData
                    required property int index
                    width: col.width
                    height: modelData.separator ? 9 : 30
                    Accessible.role: modelData.separator ? Accessible.Separator : Accessible.MenuItem
                    Accessible.name: modelData.label || ""
                    Rectangle {
                        visible: !!row.modelData.separator
                        anchors.centerIn: parent
                        width: parent.width - 16; height: 1
                        color: Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, 0.1)
                    }
                    Rectangle {
                        visible: !row.modelData.separator
                        anchors.fill: parent
                        radius: Theme.corner(7)
                        // (the muted hover, at once with the pointer or the keyboard)
                        color: rowHover.hovered || c.lit === row.index || c.openRow === row.index
                            ? (row.modelData.danger ? Theme.hoverDanger : Theme.hover) : "transparent"
                        Text {
                            id: ic
                            anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                            text: row.modelData.icon ? Theme.glyph(row.modelData.icon) : ""
                            color: Theme.dim
                            font.family: Theme.iconFont; font.pixelSize: 16
                        }
                        Text {
                            anchors { left: parent.left; leftMargin: 36; right: arrow.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                            text: row.modelData.label || ""
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: row.modelData.danger ? Theme.danger : Theme.text
                            font.family: Theme.font; font.pixelSize: Theme.textSize(13); font.weight: Font.Medium
                        }
                        Text {
                            id: arrow
                            visible: !!row.modelData.submenu
                            anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                            text: Theme.glyph(0xEA61)
                            color: c.openRow === row.index ? Theme.text : Theme.dim
                            font.family: Theme.iconFont; font.pixelSize: 15
                        }
                        HoverHandler { id: rowHover; onHoveredChanged: if (hovered) c.pointed(row.index) }
                        // (by keyboard: Up, Down and Enter, from the menu's own keyboard)
                        TapHandler { cursorShape: Qt.ArrowCursor; onTapped: c.chose(row.modelData, row.index); property bool keyboardExempt: true }
                    }
                }
            }
        }
    }

    Card {
        id: card
        list: menu.items
        lit: menu.pick
        openRow: menu.sub
        onChose: (it, i) => menu.choose(it)
        onPointed: i => { menu.pick = -1; if (menu.items[i].submenu) menu.openSub(i); else if (menu.sub >= 0 && menu.sub !== i) { menu.sub = -1; } }
    }
    Card {
        id: subCard
        visible: menu.sub >= 0
        list: menu.subItems
        lit: menu.subPick
        // (beside the row it came from; on the left when there's no room on the right)
        x: card.x + card.width + 4 + width > menu.width ? card.x - width - 4 : card.x + card.width + 4
        y: Math.max(8, Math.min(card.y + 8 + (menu.sub >= 0 ? menu.sub * 31 : 0), menu.height - implicitHeight - 8))
        onChose: (it, i) => menu.choose(it)
        onPointed: i => menu.subPick = -1
    }
}
