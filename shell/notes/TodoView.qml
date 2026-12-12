// A todo list: a note of checkboxes, shown as a checklist you work in. Each item is a box and its
// words, typed straight into; Enter (there, or in Add an item) adds it and leaves the keyboard in
// Add an item for the next, Backspace on an empty one takes it away,
// Alt+Up and Alt+Down (or dragging its grip) move it, Ctrl+Enter or its box ticks it. Its headings
// show as labels. Everything is written back as the Markdown it was ("- [ ] milk", "- [x] bread"),
// a line you haven't changed exactly as it was, so any editor can read it.
//
// The list is read by notes.py todo; the rows are a ListModel changed in place (never rebuilt
// while you type, or the item you're in would lose the keyboard). Rebuilt only when the note
// changes from outside (another app, Use theirs).
import QtQuick

Flickable {
    id: view
    property var store
    property bool hideDone: false
    readonly property int remaining: { changes; let n = 0; for (let i = 0; i < rows.count; i++) { const r = rows.get(i); if (r.item && !r.done) n++; } return n; }
    readonly property int total: { changes; let n = 0; for (let i = 0; i < rows.count; i++) if (rows.get(i).item) n++; return n; }
    property int changes: 0                  // (bumped on every change, so left and total recount)
    contentWidth: width
    contentHeight: col.implicitHeight + 24
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    // ---- The note as rows ----------------------------------------------------------------------
    ListModel { id: rows }
    property string eol: "\n"
    property bool endsWithEol: true
    property string lastText: "\u0000"       // what this view last wrote or read (not reread when it comes back)
    property int nextUid: 1
    readonly property string draft: store ? store.draft : ""
    onDraftChanged: if (visible && draft !== lastText) load(draft)
    onVisibleChanged: if (visible && draft !== lastText) load(draft)
    function load(text) {
        const from = text;
        lastText = text;
        store.runArgs(["todo"], (code, out) => {
            if (code !== 0 || from !== view.lastText) return;
            let t = null;
            try { t = JSON.parse(out); } catch (e) { return; }
            view.eol = t.eol || "\n";
            view.endsWithEol = from.endsWith(view.eol) || from === "";
            rows.clear();
            for (const l of t.lines)
                rows.append({ item: !!l.item, raw: l.raw || "", indent: l.indent || "", marker: l.marker || "-",
                              done: !!l.done, text: l.text || "", edited: false, uid: view.nextUid++ });
            view.changes++;
        }, text);
    }
    // Written back: each line as it was, or for an item that's changed, as Markdown
    function serialize() {
        const out = [];
        for (let i = 0; i < rows.count; i++) {
            const r = rows.get(i);
            out.push(!r.item || !r.edited ? r.raw : r.indent + r.marker + " [" + (r.done ? "x" : " ") + "] " + r.text);
        }
        return out.join(eol) + (endsWithEol && out.length ? eol : "");
    }
    function commit() {
        const t = serialize();
        lastText = t;
        changes++;
        store.edit(t);
    }
    function set(i, role, v) { rows.setProperty(i, role, v); rows.setProperty(i, "edited", true); commit(); }

    // ---- What you do ---------------------------------------------------------------------------
    function itemIndexes() { const out = []; for (let i = 0; i < rows.count; i++) if (rows.get(i).item && !(hideDone && rows.get(i).done)) out.push(i); return out; }
    function tick(i) { set(i, "done", !rows.get(i).done); }
    // A new item below row i (or at the end with i = -1), its words to type: focused once it's drawn
    property int focusUid: -1
    property int focusAt: -1                 // (where in its words: -1 for the end)
    function addAfter(i, words, keepKeyboard) {
        const like = i >= 0 ? rows.get(i) : null;
        const at = i >= 0 ? i + 1 : lastItemRow() + 1;
        const marker = like && /^[-*+]$/.test(like.marker) ? like.marker : "-";
        const uid = nextUid++;
        rows.insert(at, { item: true, raw: "", indent: like ? like.indent : "", marker: marker, done: false,
                          text: words || "", edited: true, uid: uid });
        // (the keyboard to it, unless it's staying where it is: Add an item)
        if (!keepKeyboard) { focusUid = uid; focusAt = 0; }
        commit();
        return uid;
    }
    function lastItemRow() { for (let i = rows.count - 1; i >= 0; i--) if (rows.get(i).item) return i; return rows.count - 1; }
    // Removed (Backspace or Delete on an empty item); the keyboard to the one before. The last
    // item stays, emptied, so the note is still a list
    function remove(i) {
        const items = itemIndexes();
        if (items.length <= 1) { if (rows.get(i).text !== "") set(i, "text", ""); return; }
        const k = items.indexOf(i);
        const to = k > 0 ? items[k - 1] : items[k + 1];
        focusUid = rows.get(to).uid; focusAt = -1;
        rows.remove(i);
        commit();
    }
    // Moved up or down past the next item (Alt+Up / Alt+Down), the keyboard staying with it
    function shift(i, by) {
        const items = itemIndexes(), k = items.indexOf(i);
        const j = items[k + by];
        if (j === undefined) return;
        rows.move(i, j, 1);
        commit();
    }
    function moveTo(i, j) { if (i !== j && j >= 0 && j < rows.count) { rows.move(i, j, 1); commit(); } }
    // The first item (a new list, once it's named: you type straight into it)
    function focusFirst() { const items = itemIndexes(); if (items.length) focusRow(items[0], -1); else addField.forceActiveFocus(); }
    function focusRow(i, at) { if (i >= 0 && i < rows.count) { focusUid = rows.get(i).uid; focusAt = at === undefined ? -1 : at; } }

    Column {
        id: col
        width: view.width - 8
        spacing: 2
        Repeater {
            id: rep
            model: rows
            delegate: Item {
                id: row
                required property int index
                required property bool item
                required property string raw
                required property string indent
                required property bool done
                required property string text
                required property int uid
                readonly property bool heading: !item && /^\s{0,3}#{1,6}\s+\S/.test(raw)
                readonly property bool shown: item ? !(view.hideDone && done) : heading
                visible: shown
                width: col.width
                height: !shown ? 0 : heading ? headText.implicitHeight + 14 : Math.max(field.implicitHeight + 12, 34)
                readonly property real depth: Math.min(4, Math.floor(indent.replace(/\t/g, "  ").length / 2))

                // A heading: a label over the items below it
                Text {
                    id: headText
                    visible: row.heading
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: 4 }
                    text: row.raw.replace(/^\s*#+\s*/, "").replace(/\s+#+\s*$/, "")
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: Theme.dim
                    font.family: Theme.font; font.pixelSize: Theme.textSize(12); font.weight: Font.Medium
                }

                Rectangle {
                    id: itemRow
                    visible: row.item
                    anchors.fill: parent
                    anchors.leftMargin: row.depth * 24
                    radius: Theme.corner(8)
                    color: "transparent"
                    HoverFill { hovered: rowHover.hovered || dragArea.drag.active; radius: itemRow.radius }
                    HoverHandler { id: rowHover }

                    // Its grip: drag it up or down to move the item
                    Text {
                        id: grip
                        anchors { left: parent.left; leftMargin: 2; verticalCenter: box.verticalCenter }
                        text: Theme.glyph(0xEC01)
                        color: Theme.dim
                        opacity: rowHover.hovered || dragArea.drag.active ? 1 : 0
                        font.family: Theme.iconFont; font.pixelSize: 14
                        MouseArea {
                            id: dragArea
                            property bool keyboardExempt: true      // (a drag: Alt+Up and Alt+Down move it by keyboard)
                            anchors { fill: parent; margins: -4 }
                            cursorShape: Qt.SizeVerCursor
                            property real startY: 0
                            drag.target: null
                            onPressed: ev => startY = mapToItem(col, 0, ev.y).y
                            onReleased: ev => {
                                const y = mapToItem(col, 0, ev.y).y;
                                if (Math.abs(y - startY) < 6) return;
                                // (the row under where it was let go)
                                let to = row.index;
                                for (let i = 0; i < rep.count; i++) {
                                    const it = rep.itemAt(i);
                                    if (it && it.visible && y >= it.y && y < it.y + it.height) { to = i; break; }
                                }
                                if (y < 0) to = 0;
                                if (y >= col.height) to = rows.count - 1;
                                view.moveTo(row.index, to);
                            }
                        }
                    }
                    // Its box: ticked, or not
                    Rectangle {
                        id: box
                        x: 22; y: 8
                        width: 18; height: 18
                        radius: Theme.corner(5)
                        color: row.done ? Theme.accentFor(boxHover.hovered) : "transparent"
                        border.width: row.done ? 0 : 1.5
                        border.color: Theme.dim
                        HoverFill { hovered: boxHover.hovered && !row.done; radius: parent.radius }
                        Text {
                            anchors.centerIn: parent
                            visible: row.done
                            text: Theme.glyph(0xEA5E)
                            color: Theme.accentText
                            font.family: Theme.iconFont; font.pixelSize: 14
                        }
                        HoverHandler { id: boxHover }
                        ClickTap { onTapped: view.tick(row.index) }
                        activeFocusOnTab: row.item && row.shown
                        Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { view.tick(row.index); e.accepted = true; } }
                        Accessible.role: Accessible.CheckBox
                        Accessible.checkable: true
                        Accessible.checked: row.done
                        Accessible.name: row.text || "Empty item"
                        Accessible.onToggleAction: view.tick(row.index)
                        Accessible.onPressAction: view.tick(row.index)
                        FocusRing { round: 7 }
                    }
                    // Its words, typed straight into
                    TextInput {
                        id: field
                        anchors { left: box.right; leftMargin: 10; right: parent.right; rightMargin: 8; top: parent.top; topMargin: 7 }
                        text: row.text
                        wrapMode: TextInput.Wrap
                        color: Theme.text
                        opacity: row.done ? 0.55 : 1
                        font.family: Theme.font; font.pixelSize: Theme.textSize(14)
                        font.strikeout: row.done
                        selectionColor: Theme.accent; selectedTextColor: Theme.accentText
                        selectByMouse: true
                        activeFocusOnTab: row.item && row.shown
                        Accessible.role: Accessible.EditableText
                        Accessible.name: (row.done ? "Done: " : "") + (row.text || "Empty item")
                        onTextEdited: { rows.setProperty(row.index, "text", text); rows.setProperty(row.index, "edited", true); view.commit(); }
                        Text {
                            visible: field.text === ""
                            text: "Something to do"
                            color: Theme.dim
                            font: field.font
                        }
                        Keys.onPressed: e => {
                            const i = row.index;
                            const items = view.itemIndexes(), k = items.indexOf(i);
                            if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && (e.modifiers & Qt.ControlModifier)) view.tick(i);
                            // Enter: this item's done, and the keyboard goes to Add an item for the next
                            else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) addField.forceActiveFocus();
                            else if ((e.key === Qt.Key_Backspace && cursorPosition === 0 && selectedText === "" && text === "") ||
                                     (e.key === Qt.Key_Delete && text === "")) view.remove(i);
                            else if (e.key === Qt.Key_Up && (e.modifiers & Qt.AltModifier)) view.shift(i, -1);
                            else if (e.key === Qt.Key_Down && (e.modifiers & Qt.AltModifier)) view.shift(i, 1);
                            else if (e.key === Qt.Key_Up && k > 0) view.focusRow(items[k - 1], cursorPosition);
                            else if (e.key === Qt.Key_Down && k < items.length - 1) view.focusRow(items[k + 1], cursorPosition);
                            else if (e.key === Qt.Key_Down) addField.forceActiveFocus();
                            else if (e.key === Qt.Key_Escape && view.host) view.host.toSidebar();
                            else if (e.modifiers & Qt.ControlModifier && view.host && view.host.shortcut(e)) {}
                            else return;
                            e.accepted = true;
                        }
                    }
                    // (asked to have the keyboard: a new item, the one moved to, the one left after removing)
                    Connections {
                        target: view
                        function onFocusUidChanged() { row.takeFocus(); }
                    }
                    Component.onCompleted: row.takeFocus()
                }
                function takeFocus() {
                    if (view.focusUid !== uid) return;
                    field.forceActiveFocus();
                    field.cursorPosition = view.focusAt < 0 ? field.text.length : Math.min(view.focusAt, field.text.length);
                    view.focusUid = -1;
                    // (in sight)
                    const y = row.mapToItem(col, 0, 0).y;
                    if (y < view.contentY) view.contentY = y;
                    else if (y + row.height > view.contentY + view.height) view.contentY = y + row.height - view.height;
                }
            }
        }

        // Add an item, at the end: Enter adds it and stays here for the next
        Item {
            width: col.width
            height: 40
            Text {
                id: plus
                x: 24; anchors.verticalCenter: parent.verticalCenter
                text: Theme.glyph(0xEB0B)
                color: Theme.dim
                font.family: Theme.iconFont; font.pixelSize: 16
            }
            TextInput {
                id: addField
                anchors { left: plus.right; leftMargin: 12; right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                color: Theme.text
                font.family: Theme.font; font.pixelSize: Theme.textSize(14)
                selectionColor: Theme.accent; selectedTextColor: Theme.accentText
                activeFocusOnTab: true
                Accessible.role: Accessible.EditableText
                Accessible.name: "Add an item"
                Text { visible: addField.text === ""; text: "Add an item"; color: Theme.dim; font: addField.font }
                Keys.onPressed: e => {
                    if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && addField.text.trim() !== "") {
                        view.addAfter(-1, addField.text.trim(), true);   // (the keyboard stays here, for the next)
                        addField.text = "";
                        e.accepted = true;
                    } else if (e.key === Qt.Key_Escape && view.host) {
                        view.host.toSidebar();
                        e.accepted = true;
                    } else if (e.key === Qt.Key_Up) {
                        const items = view.itemIndexes();
                        if (items.length) view.focusRow(items[items.length - 1], 0);
                        e.accepted = true;
                    } else if (e.modifiers & Qt.ControlModifier && view.host && view.host.shortcut(e)) e.accepted = true;
                }
            }
        }
    }
    property var host: null                  // (the window: its shortcuts work from the items too)
    // (the tests: the items as shown, "x milk" / "- bread")
    function itemsText() { const out = []; for (let i = 0; i < rows.count; i++) { const r = rows.get(i); if (r.item) out.push((r.done ? "x " : "- ") + r.text); } return out; }
    readonly property alias addInput: addField
}
