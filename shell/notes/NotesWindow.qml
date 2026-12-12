// Notes' window: Slate's look for an app window (as Settings and Software have it). The sidebar,
// on the window's own background, has Notes' icon and name, a search, New note and New folder,
// your folders and notes as a tree (a folder opens and closes, a note opens in the editor), and
// where your Notes folder is, with Change…. The note you're writing is on the sunken pane beside
// it, saved a moment after you stop typing. Empty-space drags move the window.
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Hyprland

FloatingWindow {
    id: win
    title: "Notes"
    color: Theme.window

    // 960×640, or less on a small screen (Hyprland centres it at the size it asks for:
    // windowrules.lua). The screen you're on, in Qt's units (already at the Interface size)
    readonly property var fitScreen: {
        const m = Hyprland.focusedMonitor;
        return (m && Quickshell.screens.find(s => s.name === m.name)) || Quickshell.screens[0] || null;
    }
    function fitSize(scr) { return Qt.size(Math.min(960, scr.width * 0.9), Math.min(640, (scr.height - 60) * 0.9)); }
    implicitWidth: Math.round(fitScreen ? fitSize(fitScreen).width : 960)
    implicitHeight: Math.round(fitScreen ? fitSize(fitScreen).height : 640)
    minimumSize: Qt.size(Math.min(560, implicitWidth), Math.min(380, implicitHeight))
    // Narrow window (a small screen): a narrower sidebar
    readonly property bool compact: width < 760

    property alias store: store
    Store {
        id: store
        onMade: path => win.renaming = path
    }
    // Closing: what you've written is saved first (Ctrl+W, Ctrl+Q, the close button, `notes close`)
    property bool closing: false
    function closeWindow() { closing = true; store.saveNow(); if (!store.saving) Qt.quit(); }
    Connections { target: store; function onSavingChanged() { if (win.closing && !store.saving) Qt.quit(); } }

    property string renaming: ""          // the row whose name is being typed ("" for none)
    property var asking: null             // { title, body, button, run }: the question showing
    property bool choosingFolder: false

    // (the tests: whether the menu's open, what has the keyboard, and the search typed)
    readonly property bool menuShown: menu.visible
    readonly property bool hasKeyboard: body.Window.active
    readonly property int readerBlocks: reader.blocks.length
    readonly property var todoItems: { todo.changes; return todo.itemsText(); }
    readonly property int todoLeft: todo.remaining
    function focusName() {
        const f = body.Window.activeFocusItem;
        return !f ? "" : f === editor ? "editor" : f === reader ? "reader" : f === todo.addInput ? "add" : tree.activeFocus ? "tree" : f === search.input ? "search" : String(f.Accessible.name || f.objectName || "");
    }
    function searchFor(t) { search.text = t; }
    // (the tests: everything showing that takes a click but can't take the keyboard, a line each
    // saying what it is and where, as Settings' and the panels' checks do. A click is a tap
    // handler or a mouse area; it's reached when it, or something it's inside, is a stop for Tab.
    // Right-click ones are the menu key's; a drag or a catcher that needs no keyboard says so
    // (keyboardExempt))
    function unreachable() {
        const out = [];
        const kind = o => {
            const s = String(o);
            return /^(ClickTap|QQuickTapHandler)/.test(s) ? "click" : /^(ClickArea|QQuickMouseArea)/.test(s) ? "area" : "";
        };
        const reached = it => {
            for (let a = it; a; a = a.parent) if (a.activeFocusOnTab) return true;
            return false;
        };
        const walk = it => {
            for (const o of it.data || []) {
                const k = kind(o);
                if (k === "" || !o.enabled || o.keyboardExempt) continue;
                if (k === "click" && o.acceptedButtons === Qt.RightButton) continue;
                const owner = o.parent;
                if (owner && owner.enabled && !reached(k === "area" ? o : owner)) {
                    const p = owner.mapToItem(null, 0, 0);
                    out.push((owner.Accessible.name || owner.text || String(owner).split("(")[0]) + " @" + Math.round(p.x) + "," + Math.round(p.y));
                }
            }
            for (const c of it.children) if (c.visible) walk(c);
        };
        walk(body);
        return out;
    }
    // The window's shortcuts, wherever the keyboard is (the editor asks first: it keeps
    // Ctrl+letters for itself): Ctrl+W or Ctrl+Q closes, Ctrl+N a new note, Ctrl+Shift+N a new
    // folder, Ctrl+T a new todo list, Ctrl+F the search, Ctrl+S saves now, Ctrl+E writes or reads,
    // Ctrl+L to the sidebar. True when it was one
    function shortcut(e) {
        if (!(e.modifiers & Qt.ControlModifier)) return false;
        if (e.key === Qt.Key_W || e.key === Qt.Key_Q) win.closeWindow();
        else if (e.key === Qt.Key_N && (e.modifiers & Qt.ShiftModifier)) win.newFolder();
        else if (e.key === Qt.Key_N) win.newNote();
        else if (e.key === Qt.Key_T) win.newList();
        else if (e.key === Qt.Key_F) search.input.forceActiveFocus();
        else if (e.key === Qt.Key_S) store.saveNow();
        else if (e.key === Qt.Key_E) win.switchView();
        else if (e.key === Qt.Key_L) win.toSidebar();
        else return false;
        return true;
    }
    // The keyboard to the sidebar's list (Ctrl+L, or Escape from the note): the editor keeps Tab
    // for indenting, so this is the way out of it
    function toSidebar() { tree.forceActiveFocus(); if (tree.at < 0) tree.choose(0); }
    // Writing ⇄ reading (Ctrl+E, or Write | Read by the note's title), for every note; the keyboard follows
    function switchView() {
        if (store.current === "" || store.currentIsList) return;
        store.setReading(!store.reading);
        Qt.callLater(() => { if (store.reading) reader.forceActiveFocus(); else editor.forceActiveFocus(); });
    }
    function openFolderBrowser() { folderBrowser.dir = store.root; choosingFolder = true; }
    function newNote() { store.newNote(store.targetFolder()); }
    function newList() { store.newList(store.targetFolder()); }
    function newFolder() { store.newFolder(store.targetFolder()); }
    function askToTrash(it) {
        if (!it) return;
        const folder = it.kind === "folder";
        asking = {
            title: folder ? `Move "${it.name}" and everything in it to the Waste Basket?` : `Move "${it.name}" to the Waste Basket?`,
            body: "You can bring it back from the Waste Basket if you change your mind.",
            button: "Move to Waste Basket",
            run: () => store.trash(it.path)
        };
        Theme.playSound("attention");
    }
    function menuFor(it, x, y) {
        const here = !it ? "" : it.kind === "folder" ? it.path : store.folderOf(it.path);
        const list = [
            { label: "New note", icon: 0xEAA0, run: () => store.newNote(here) },
            { label: "New todo list", icon: 0xF074, run: () => store.newList(here) },
            { label: "New folder", icon: 0xEAAB, run: () => store.newFolder(here) }
        ];
        if (it) {
            const dests = store.foldersFor(it.path).map(f => ({ label: f.name, icon: f.path === "" ? 0xEAC1 : 0xEAAD, run: () => store.move(it.path, f.path) }));
            list.push({ separator: true },
                      { label: "Rename", icon: 0xEB04, run: () => win.renaming = it.path });
            if (dests.length > 0) list.push({ label: "Move to", icon: 0xF22F, submenu: dests });
            list.push({ separator: true },
                      { label: "Move to Waste Basket", icon: 0xEB41, danger: true, run: () => win.askToTrash(it) });
        }
        menu.openAt(x, y, list);
    }

    Item {
        id: body
        objectName: "window"
        anchors.fill: parent
        focus: true
        // Ctrl+W or Ctrl+Q closes it, Ctrl+N a new note, Ctrl+Shift+N a new folder, Ctrl+F the
        // search, Ctrl+S saves now
        Keys.onPressed: e => { if (win.shortcut(e)) e.accepted = true; }

        // ---- Sidebar ---------------------------------------------------------------------
        Item {
            id: sidebar
            width: win.compact ? 220 : 260
            anchors { top: parent.top; bottom: parent.bottom; left: parent.left }

            // Notes' icon beside its name; drag it to move the window
            Item {
                id: head
                anchors { top: parent.top; left: parent.left; right: parent.right; margins: 14 }
                height: headRow.implicitHeight
                Row {
                    id: headRow
                    leftPadding: 4; topPadding: 4; bottomPadding: 12
                    spacing: 10
                    Image {
                        anchors.verticalCenter: parent.verticalCenter
                        source: "file://" + Theme.slateDir + "/assets/icon/notes-128.png"
                        width: 40; height: 40
                        sourceSize: Qt.size(80, 80)
                        smooth: true; mipmap: true
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        Text { text: "Notes"; color: Theme.text; font.family: Theme.font; font.pixelSize: Theme.textSize(18); font.weight: Font.Medium }
                        Text { text: "Notes and todo lists"; color: Theme.dim; font.family: Theme.font; font.pixelSize: Theme.textSize(12) }
                    }
                }
                MouseArea { anchors.fill: parent; onPressed: win.startSystemMove(); property bool keyboardExempt: true }   // (moving the window: a drag)
            }

            SearchField {
                id: search
                anchors { top: head.bottom; left: parent.left; right: parent.right; leftMargin: 14; rightMargin: 14 }
                hint: "Search notes"
                onTextChanged: store.query = text
                onKeyPressed: e => {
                    if (e.key === Qt.Key_Escape) { if (text !== "") text = ""; else tree.forceActiveFocus(); e.accepted = true; }
                    else if (e.key === Qt.Key_Down) { tree.forceActiveFocus(); if (tree.at < 0) tree.choose(0); e.accepted = true; }
                }
            }

            Row {
                id: makeRow
                anchors { top: search.bottom; topMargin: 10; left: parent.left; leftMargin: 14 }
                // (three, in the sidebar's width: a little less room round their words)
                spacing: 6
                Button { label: "New note"; icon: 0xEAA0; pad: 20; onClicked: win.newNote() }
                Button { label: "New list"; icon: 0xF074; pad: 20; onClicked: win.newList() }
                Button { label: "New folder"; icon: 0xEAAB; compactLabel: true; pad: 18; onClicked: win.newFolder() }
            }

            // Your folders and notes (or, while searching, what was found)
            ListView {
                id: tree
                anchors { top: makeRow.bottom; topMargin: 10; bottom: footer.top; bottomMargin: 6; left: parent.left; right: parent.right; leftMargin: 14; rightMargin: 14 }
                clip: true
                spacing: 2
                boundsBehavior: Flickable.StopAtBounds
                readonly property bool searching: store.query.trim() !== ""
                model: searching ? store.found : store.rows
                activeFocusOnTab: true
                Accessible.role: searching ? Accessible.List : Accessible.Tree
                Accessible.name: searching ? "Notes found" : "Your notes"
                // The keyboard moves the chosen row: Up and Down, Right opens a folder (or goes into
                // it), Left closes it (or goes to the folder it's in), Enter opens, F2 renames,
                // Delete moves to the Waste Basket, the menu key opens the row's menu
                readonly property int at: { const m = model; for (let i = 0; i < m.length; i++) if (m[i].path === store.selected) return i; return -1; }
                function choose(i) {
                    const m = model;
                    if (i < 0 || i >= m.length) return;
                    store.selected = m[i].path;
                    positionViewAtIndex(i, ListView.Contain);
                }
                function activate(it) {
                    if (!it) return;
                    if (store.items.some(x => x.path === it.path && x.kind === "folder")) store.toggle(it.path);
                    else { store.open(it.path); Qt.callLater(() => { if (store.currentIsList) todo.addInput.forceActiveFocus(); else editor.forceActiveFocus(); }); }
                }
                onActiveFocusChanged: if (activeFocus && at < 0 && count > 0) choose(0)
                function itemOf(row) { return row ? store.items.find(x => x.path === row.path) || null : null; }
                Keys.onPressed: e => {
                    const m = model, it = at >= 0 ? m[at] : null;
                    const folder = it && it.kind === "folder";
                    if (e.key === Qt.Key_Down) choose(at < 0 ? 0 : at + 1);
                    else if (e.key === Qt.Key_Up) { if (at <= 0) search.input.forceActiveFocus(); else choose(at - 1); }
                    else if (e.key === Qt.Key_Home) choose(0);
                    else if (e.key === Qt.Key_End) choose(m.length - 1);
                    else if (e.key === Qt.Key_Right && folder) { if (!store.expanded[it.path]) store.toggle(it.path, true); else choose(at + 1); }
                    else if (e.key === Qt.Key_Left && it) {
                        if (folder && store.expanded[it.path]) store.toggle(it.path, false);
                        else { const up = store.folderOf(it.path); if (up !== "") store.selected = up; }
                    }
                    else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) activate(it);
                    else if (e.key === Qt.Key_F2 && it) win.renaming = it.path;
                    else if (e.key === Qt.Key_Delete && it) win.askToTrash(itemOf(it));
                    else if (e.key === Qt.Key_Menu || (e.key === Qt.Key_F10 && (e.modifiers & Qt.ShiftModifier))) {
                        const row = itemAtIndex(at);
                        const p = row ? row.mapToItem(body, 24, row.height) : tree.mapToItem(body, 24, 24);
                        win.menuFor(itemOf(it), p.x, p.y);
                    }
                    else return;
                    e.accepted = true;
                }
                // (a right-click below the rows: New note and New folder at the top level)
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: ev => { const p = tree.mapToItem(body, ev.position.x, ev.position.y); win.menuFor(null, p.x, p.y); }
                }

                delegate: Rectangle {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property bool folder: modelData.kind === "folder"
                    readonly property bool chosen: store.selected === modelData.path
                    readonly property bool isOpen: folder && !!store.expanded[modelData.path]
                    // (a todo list: its own icon, and how many are left)
                    readonly property var listItem: tree.searching ? store.items.find(x => x.path === modelData.path) : modelData
                    readonly property bool list: !!(listItem && listItem.list)
                    readonly property int remaining: list ? (listItem.left || 0) : 0
                    readonly property bool editing: win.renaming === modelData.path
                    readonly property int depth: tree.searching ? 0 : (modelData.depth || 0)
                    width: tree.width
                    height: tree.searching && modelData.snippet ? 46 : 32
                    radius: Theme.corner(8)
                    // The chosen row fades in; the muted hover is there at once (HoverFill)
                    color: chosen ? Theme.accent : Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0)
                    Behavior on color { ColorAnimation { duration: Theme.ms(100) } }
                    HoverFill { hovered: rowHover.hovered; gone: row.chosen; radius: row.radius }
                    readonly property color fg: chosen ? Theme.accentText : Theme.text
                    readonly property color fgDim: chosen ? Theme.accentText : Theme.dim
                    Accessible.role: tree.searching ? Accessible.ListItem : Accessible.TreeItem
                    Accessible.name: (folder ? "Folder " : list ? "Todo list " : "") + modelData.name + (list ? ", " + remaining + " left" : "")
                    Accessible.selected: chosen
                    Accessible.expanded: isOpen
                    Accessible.onPressAction: tree.activate(modelData)

                    Text {
                        id: chevron
                        visible: row.folder
                        x: 6 + row.depth * 16
                        anchors.verticalCenter: icon.verticalCenter
                        text: Theme.glyph(row.isOpen ? 0xEA5F : 0xEA61)
                        color: row.fgDim
                        font.family: Theme.iconFont; font.pixelSize: 14
                    }
                    Text {
                        id: icon
                        x: 24 + row.depth * 16
                        y: 8
                        text: Theme.glyph(row.folder ? (row.isOpen ? 0xFAF7 : 0xEAAD) : row.list ? 0xF074 : 0xEB6D)
                        color: row.chosen ? Theme.accentText : row.folder && Theme.colourful ? Theme.pageColour : Theme.dim
                        Behavior on color { ColorAnimation { duration: Theme.ms(100) } }
                        font.family: Theme.iconFont; font.pixelSize: 16
                    }
                    Text {
                        id: leftCount
                        visible: row.list && row.remaining > 0 && !row.editing
                        anchors { right: parent.right; rightMargin: 10; verticalCenter: icon.verticalCenter }
                        text: row.remaining
                        color: row.fgDim
                        font.family: Theme.font; font.pixelSize: Theme.textSize(12); font.weight: Font.Medium
                        Accessible.ignored: true
                    }
                    Text {
                        id: name
                        visible: !row.editing
                        anchors { left: icon.right; leftMargin: 8; right: leftCount.visible ? leftCount.left : parent.right; rightMargin: 8 }
                        y: 7
                        text: row.modelData.name
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: row.fg
                        Behavior on color { ColorAnimation { duration: Theme.ms(100) } }
                        font.family: Theme.font; font.pixelSize: Theme.textSize(13); font.weight: Font.Medium
                    }
                    Text {
                        visible: tree.searching && !!row.modelData.snippet
                        anchors { left: name.left; right: name.right; top: name.bottom; topMargin: 1 }
                        text: row.modelData.snippet || ""
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: row.fgDim
                        font.family: Theme.font; font.pixelSize: Theme.textSize(11)
                    }
                    // Its name, typed (New note and New folder start here, F2 and Rename too):
                    // Enter keeps it, Escape leaves it as it was
                    Rectangle {
                        visible: row.editing
                        anchors { left: icon.right; leftMargin: 4; right: parent.right; rightMargin: 4; verticalCenter: icon.verticalCenter }
                        height: 26; radius: Theme.corner(6)
                        color: Theme.base
                        border.width: 1; border.color: Theme.accent
                        TextInput {
                            id: nameInput
                            anchors { fill: parent; leftMargin: 6; rightMargin: 6 }
                            verticalAlignment: TextInput.AlignVCenter
                            color: Theme.text; font.family: Theme.font; font.pixelSize: Theme.textSize(13)
                            selectionColor: Theme.accent; selectedTextColor: Theme.accentText
                            clip: true
                            Accessible.role: Accessible.EditableText
                            Accessible.name: "Name"
                            property bool done: true
                            function begin() { done = false; text = row.modelData.name; selectAll(); forceActiveFocus(); }
                            function finish(keep) {
                                if (done) return;
                                done = true;
                                const t = text.trim();
                                win.renaming = "";
                                if (keep && t !== "" && t !== row.modelData.name) store.rename(row.modelData.path, t);
                                // (a list just named: on to its first item; anything else, back to the list)
                                if (row.modelData.path === store.current && store.currentIsList) todo.focusFirst();
                                else tree.forceActiveFocus();
                            }
                            Keys.onReturnPressed: finish(true)
                            Keys.onEnterPressed: finish(true)
                            Keys.onEscapePressed: finish(false)
                            onActiveFocusChanged: if (!activeFocus && row.editing) finish(true)
                        }
                    }
                    onEditingChanged: if (editing) nameInput.begin()
                    Component.onCompleted: if (editing) nameInput.begin()

                    HoverHandler { id: rowHover }
                    ClickTap {
                        hand: false
                        onTapped: {
                            store.selected = row.modelData.path;
                            tree.forceActiveFocus();
                            if (row.folder) store.toggle(row.modelData.path); else store.open(row.modelData.path);
                        }
                    }
                    TapHandler {
                        acceptedButtons: Qt.RightButton
                        onTapped: ev => {
                            store.selected = row.modelData.path;
                            const p = row.mapToItem(body, ev.position.x, ev.position.y);
                            win.menuFor(tree.itemOf(row.modelData), p.x, p.y);
                        }
                    }
                    FocusRing { visible: tree.activeFocus && row.chosen; round: 9 }
                }

                // Nothing found, or nothing at all yet
                Text {
                    anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: 12; leftMargin: 8; rightMargin: 8 }
                    visible: store.ready && tree.count === 0
                    wrapMode: Text.Wrap
                    text: tree.searching ? "No notes have those words." : "Nothing here yet. Notes and folders you make will show up here."
                    color: Theme.dim
                    font.family: Theme.font; font.pixelSize: Theme.textSize(12)
                }
            }

            // Where your notes are kept, and Change…
            Item {
                id: footer
                anchors { bottom: parent.bottom; left: parent.left; right: parent.right; margins: 14 }
                height: 34
                Text {
                    id: folderIcon
                    anchors { left: parent.left; leftMargin: 6; verticalCenter: parent.verticalCenter }
                    text: Theme.glyph(0xEAAD)
                    color: Theme.dim
                    font.family: Theme.iconFont; font.pixelSize: 15
                }
                Text {
                    anchors { left: folderIcon.right; leftMargin: 8; right: changeBtn.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    text: store.rootShown
                    textFormat: Text.PlainText
                    elide: Text.ElideMiddle
                    color: Theme.dim
                    font.family: Theme.font; font.pixelSize: Theme.textSize(12)
                }
                Button {
                    id: changeBtn
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    label: "Change…"
                    onClicked: win.openFolderBrowser()
                }
            }
        }

        // ---- Content -----------------------------------------------------------------------
        Rectangle {
            id: pane
            anchors { top: parent.top; bottom: parent.bottom; left: sidebar.right; right: parent.right }
            color: Theme.well
            // The empty space moves the window, as a title bar would
            MouseArea { anchors.fill: parent; onPressed: win.startSystemMove(); property bool keyboardExempt: true }   // (moving the window: a drag)

            // The note's title, and whether it's saved
            Item {
                id: noteHead
                anchors { top: parent.top; left: parent.left; right: parent.right }
                height: 66
                Text {
                    anchors { left: parent.left; leftMargin: 28; right: savedText.left; rightMargin: 12; verticalCenter: parent.verticalCenter; verticalCenterOffset: 3 }
                    visible: store.current !== ""
                    text: store.currentName
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: Theme.text
                    font.family: Theme.font; font.pixelSize: Theme.textSize(22); font.weight: Font.Medium
                    Accessible.role: Accessible.Heading
                    Accessible.name: text
                }
                Text {
                    id: savedText
                    anchors { right: store.currentIsList ? hideBtn.left : viewBtn.left; rightMargin: 12; verticalCenter: parent.verticalCenter; verticalCenterOffset: 3 }
                    visible: store.current !== "" && !store.loading
                    // (a list: how many are left first)
                    text: (store.currentIsList ? (todo.total === 0 ? "" : todo.remaining === 0 ? "All done · " : todo.remaining + " left · ") : "")
                          + (store.conflict ? "Not saved yet" : store.saving || store.dirty ? "Saving…" : "Saved")
                    color: Theme.dim
                    font.family: Theme.font; font.pixelSize: Theme.textSize(12)
                }
                // Write (its Markdown) | Read (the note drawn): one choice for every note
                // A list: Hide done (or Show done), remembered for each list
                Button {
                    id: hideBtn
                    visible: store.current !== "" && store.currentIsList
                    anchors { right: closeBtn.left; rightMargin: 10; verticalCenter: closeBtn.verticalCenter }
                    readonly property bool hiding: !!store.hideDone[store.current]
                    label: hiding ? "Show done" : "Hide done"
                    icon: hiding ? 0xEA9A : 0xECF0
                    onClicked: store.setHideDone(store.current, !hiding)
                }
                SegmentedChoice {
                    id: viewBtn
                    visible: store.current !== "" && !store.currentIsList
                    anchors { right: closeBtn.left; rightMargin: 10; verticalCenter: closeBtn.verticalCenter }
                    options: [{ value: false, label: "Write", icon: 0xEB04 }, { value: true, label: "Read", icon: 0xEA39 }]
                    value: store.readingChosen
                    onPicked: v => { if (v !== store.readingChosen) win.switchView(); }
                }
                IconButton {
                    id: closeBtn
                    icon: 0xEB55
                    name: "Close"
                    anchors { top: parent.top; right: parent.right; topMargin: 16; rightMargin: 16 }
                    onClicked: win.closeWindow()
                }
            }

            // Changed in another app while you were writing: you choose which to keep
            Rectangle {
                id: conflictBar
                visible: store.conflict
                anchors { top: noteHead.bottom; left: parent.left; right: parent.right; leftMargin: 22; rightMargin: 22 }
                height: visible ? 48 : 0
                radius: Theme.corner(10)
                color: Theme.card
                Accessible.role: Accessible.AlertMessage
                Accessible.name: conflictText.text
                Text {
                    id: conflictText
                    anchors { left: parent.left; leftMargin: 14; right: conflictButtons.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    text: "This note changed in another app while you were writing."
                    wrapMode: Text.Wrap
                    color: Theme.text
                    font.family: Theme.font; font.pixelSize: Theme.textSize(12)
                }
                Row {
                    id: conflictButtons
                    anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    spacing: 8
                    Button { label: "Use theirs"; onClicked: store.useTheirs() }
                    Button { label: "Keep mine"; primary: true; onClicked: store.keepMine() }
                }
            }

            // The note, as you write it
            Flickable {
                id: editorScroll
                visible: store.current !== "" && !store.reading && !store.currentIsList
                anchors { top: conflictBar.bottom; topMargin: conflictBar.visible ? 10 : 0; bottom: parent.bottom; left: parent.left; right: parent.right; leftMargin: 28; rightMargin: 20; bottomMargin: 16 }
                contentWidth: width
                contentHeight: editor.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                function follow(r) {
                    if (r.y < contentY) contentY = r.y;
                    else if (r.y + r.height > contentY + height) contentY = r.y + r.height - height;
                }
                TextEdit {
                    id: editor
                    width: editorScroll.width - 8
                    wrapMode: TextEdit.Wrap
                    textFormat: TextEdit.PlainText
                    color: Theme.text
                    selectionColor: Theme.accent; selectedTextColor: Theme.accentText
                    font.family: Theme.font; font.pixelSize: Theme.textSize(14)
                    selectByMouse: true
                    activeFocusOnTab: true
                    readOnly: store.loading
                    Accessible.role: Accessible.EditableText
                    Accessible.name: store.currentName
                    Accessible.multiLine: true
                    onCursorRectangleChanged: editorScroll.follow(cursorRectangle)
                    // Ctrl+B and Ctrl+I: the chosen words made bold or italic (in Markdown), or the marks put in to type between
                    function wrap(mark) {
                        const a = selectionStart, b = selectionEnd, words = selectedText;
                        remove(a, b);
                        insert(a, mark + words + mark);
                        if (words === "") cursorPosition = a + mark.length;
                        else select(a + mark.length, a + mark.length + words.length);
                    }
                    Keys.onPressed: e => {
                        if (!(e.modifiers & Qt.ControlModifier)) return;
                        if (e.key === Qt.Key_B) { wrap("**"); e.accepted = true; }
                        else if (e.key === Qt.Key_I) { wrap("*"); e.accepted = true; }
                        else if (win.shortcut(e)) e.accepted = true;
                    }
                    // (Tab indents here, as Markdown wants: Escape, or Ctrl+L, is the way out)
                    Keys.onEscapePressed: win.toSidebar()
                    onTextChanged: if (!store.loading && text !== store.draft) store.edit(text)
                    Connections {
                        target: store
                        function onDraftChanged() { if (editor.text !== store.draft) editor.text = store.draft; }
                    }
                    Text {
                        visible: editor.text === "" && !store.loading
                        text: "Write something…"
                        color: Theme.dim
                        font: editor.font
                    }
                }
            }

            // The note, read: its Markdown drawn (boxes ticked here change the note)
            Reader {
                id: reader
                visible: store.current !== "" && store.reading && !store.currentIsList
                anchors { top: conflictBar.bottom; topMargin: conflictBar.visible ? 10 : 0; bottom: parent.bottom; left: parent.left; right: parent.right; leftMargin: 28; rightMargin: 20; bottomMargin: 16 }
                text: store.draft
                onTicked: line => store.tick(line)
                activeFocusOnTab: true
                Accessible.role: Accessible.Document
                Accessible.name: store.currentName
                Keys.onPressed: e => {
                    if (e.key === Qt.Key_Down) { contentY = Math.min(Math.max(0, contentHeight - height), contentY + 40); e.accepted = true; }
                    else if (e.key === Qt.Key_Up) { contentY = Math.max(0, contentY - 40); e.accepted = true; }
                    else if (e.key === Qt.Key_PageDown || e.key === Qt.Key_Space) { contentY = Math.min(Math.max(0, contentHeight - height), contentY + height * 0.9); e.accepted = true; }
                    else if (e.key === Qt.Key_PageUp) { contentY = Math.max(0, contentY - height * 0.9); e.accepted = true; }
                    else if (e.key === Qt.Key_Escape) { win.toSidebar(); e.accepted = true; }
                }
            }

            // A todo list: the checklist, worked in
            TodoView {
                id: todo
                store: win.store
                host: win
                visible: store.current !== "" && store.currentIsList && !store.loading
                hideDone: !!store.hideDone[store.current]
                anchors { top: conflictBar.bottom; topMargin: conflictBar.visible ? 10 : 0; bottom: parent.bottom; left: parent.left; right: parent.right; leftMargin: 20; rightMargin: 20; bottomMargin: 16 }
            }

            // No note open: a gentle nudge
            Column {
                visible: store.current === "" && store.ready
                anchors.centerIn: parent
                width: Math.min(parent.width - 80, 360)
                spacing: 10
                readonly property bool any: store.items.some(i => i.kind === "note")
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Theme.glyph(0xEB6E)
                    color: Theme.colourful ? Theme.pageColour : Theme.dim
                    font.family: Theme.iconFont; font.pixelSize: 44
                }
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: parent.any ? "Choose a note" : "Nothing here yet"
                    color: Theme.text
                    font.family: Theme.font; font.pixelSize: Theme.textSize(17); font.weight: Font.Medium
                }
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    text: parent.any ? "Pick one on the left, or start a new one."
                                     : "Your notes and todo lists will show up here, saved as files in " + store.rootShown + "."
                    textFormat: Text.PlainText
                    color: Theme.dim
                    font.family: Theme.font; font.pixelSize: Theme.textSize(13)
                }
                Item { width: 1; height: 4 }
                Button { anchors.horizontalCenter: parent.horizontalCenter; label: "New note"; icon: 0xEAA0; primary: true; onClicked: win.newNote() }
            }

            // Something went wrong: what happened, kindly, until it's closed
            Rectangle {
                visible: store.message !== ""
                anchors { bottom: parent.bottom; left: parent.left; right: parent.right; margins: 18 }
                height: msgText.implicitHeight + 24
                radius: Theme.corner(10)
                color: Theme.card
                border.width: 1; border.color: Theme.ring
                Accessible.role: Accessible.AlertMessage
                Accessible.name: store.message
                Text {
                    id: msgIcon
                    anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                    text: Theme.glyph(0xEA05)
                    color: Theme.danger
                    font.family: Theme.iconFont; font.pixelSize: 16
                }
                Text {
                    id: msgText
                    anchors { left: msgIcon.right; leftMargin: 10; right: msgClose.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    text: store.message
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: Theme.text
                    font.family: Theme.font; font.pixelSize: Theme.textSize(12)
                }
                IconButton {
                    id: msgClose
                    icon: 0xEB55; name: "Close"
                    anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                    onClicked: store.message = ""
                }
            }
        }

        // ---- Choosing the Notes folder (Settings' wallpaper folder browser, in Notes) -----------
        Rectangle {
            id: folderBrowser
            visible: win.choosingFolder
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.35)
            z: 50
            property string dir: ""
            MouseArea { anchors.fill: parent; onPressed: win.choosingFolder = false; property bool keyboardExempt: true }   // (Escape, or Cancel)
            onVisibleChanged: if (visible) folderList.forceActiveFocus()
            Rectangle {
                anchors.centerIn: parent
                width: Math.min(parent.width - 60, 460); height: Math.min(parent.height - 60, 440)
                radius: Theme.corner(14)
                color: Theme.base
                border.width: 1; border.color: Theme.ring
                MouseArea { anchors.fill: parent; property bool keyboardExempt: true }   // (a press inside stays inside)
                Accessible.role: Accessible.Dialog
                Accessible.name: "Where your notes are kept"
                Column {
                    id: fbHead
                    anchors { top: parent.top; left: parent.left; right: parent.right; margins: 18 }
                    spacing: 6
                    Text { text: "Where your notes are kept"; color: Theme.text; font.family: Theme.font; font.pixelSize: Theme.textSize(16); font.weight: Font.Medium }
                    Text {
                        width: parent.width; wrapMode: Text.Wrap
                        text: "Notes shows the notes and folders in the folder you choose. Nothing is moved: your notes stay where they are."
                        color: Theme.dim; font.family: Theme.font; font.pixelSize: Theme.textSize(12)
                    }
                    Row {
                        spacing: 8
                        topPadding: 6
                        Button { icon: 0xEA25; label: "Up"; enabled: folderBrowser.dir !== "/"; onClicked: folderBrowser.dir = folderBrowser.dir.replace(/\/[^\/]*$/, "") || "/" }
                        Button { icon: 0xEAC1; label: "Home"; onClicked: folderBrowser.dir = store.home }
                    }
                    Text {
                        width: parent.width
                        text: folderBrowser.dir.indexOf(store.home) === 0 ? "~" + folderBrowser.dir.slice(store.home.length) : folderBrowser.dir
                        textFormat: Text.PlainText
                        elide: Text.ElideMiddle
                        color: Theme.text; font.family: Theme.font; font.pixelSize: Theme.textSize(13); font.weight: Font.Medium
                    }
                }
                ListView {
                    id: folderList
                    anchors { top: fbHead.bottom; topMargin: 8; bottom: fbButtons.top; bottomMargin: 10; left: parent.left; right: parent.right; leftMargin: 12; rightMargin: 12 }
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    activeFocusOnTab: true
                    Accessible.role: Accessible.List
                    Accessible.name: "Folders"
                    model: FolderListModel {
                        folder: win.choosingFolder && folderBrowser.dir !== "" ? "file://" + folderBrowser.dir : ""
                        showFiles: false
                        showHidden: false
                        showDotAndDotDot: false
                        sortField: FolderListModel.Name
                    }
                    // Up and Down choose, Enter or Right goes in, Left or Backspace goes up, Escape cancels
                    Keys.onPressed: e => {
                        if (e.key === Qt.Key_Down) currentIndex = Math.min(count - 1, currentIndex + 1);
                        else if (e.key === Qt.Key_Up) currentIndex = Math.max(0, currentIndex - 1);
                        else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Right) && currentItem) folderBrowser.dir = currentItem.path;
                        else if (e.key === Qt.Key_Left || e.key === Qt.Key_Backspace) folderBrowser.dir = folderBrowser.dir.replace(/\/[^\/]*$/, "") || "/";
                        else if (e.key === Qt.Key_Escape) win.choosingFolder = false;
                        else return;
                        e.accepted = true;
                    }
                    delegate: Item {
                        id: fRow
                        required property string fileName
                        required property string filePath
                        required property int index
                        readonly property string path: filePath
                        readonly property bool keyed: folderList.activeFocus && folderList.currentIndex === index
                        width: folderList.width; height: 30
                        HoverFill { hovered: fHover.hovered || fRow.keyed; radius: Theme.corner(7) }
                        Accessible.role: Accessible.ListItem
                        Accessible.name: fileName
                        Text {
                            id: fIcon
                            anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                            text: Theme.glyph(0xEAAD); color: Theme.dim
                            font.family: Theme.iconFont; font.pixelSize: 15
                        }
                        Text {
                            anchors { left: fIcon.right; leftMargin: 8; right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                            text: fRow.fileName; textFormat: Text.PlainText; elide: Text.ElideRight
                            color: Theme.text; font.family: Theme.font; font.pixelSize: Theme.textSize(13)
                        }
                        HoverHandler { id: fHover }
                        ClickTap { onTapped: folderBrowser.dir = fRow.filePath }
                    }
                }
                Row {
                    id: fbButtons
                    anchors { bottom: parent.bottom; right: parent.right; margins: 16 }
                    spacing: 8
                    Button { label: "Cancel"; onClicked: win.choosingFolder = false }
                    Button {
                        label: "Use this folder"; primary: true
                        enabled: folderBrowser.dir !== ""
                        onClicked: { win.choosingFolder = false; store.chooseFolder(folderBrowser.dir); }
                    }
                }
            }
        }

        // ---- A question (moving something to the Waste Basket): Slate's confirmation, in Notes ----
        Rectangle {
            id: question
            visible: win.asking !== null
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.35)
            z: 60
            MouseArea { anchors.fill: parent; onPressed: win.asking = null; property bool keyboardExempt: true }   // (Escape, or Cancel)
            onVisibleChanged: if (visible) confirmBtn.forceActiveFocus()
            Rectangle {
                anchors.centerIn: parent
                width: Math.min(parent.width - 60, 400)
                height: qCol.implicitHeight + 36
                radius: Theme.corner(14)
                color: Theme.base
                border.width: 1; border.color: Theme.ring
                MouseArea { anchors.fill: parent; property bool keyboardExempt: true }   // (a press inside stays inside)
                Accessible.role: Accessible.Dialog
                Accessible.name: win.asking ? win.asking.title : ""
                Column {
                    id: qCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 18 }
                    spacing: 8
                    Text {
                        width: parent.width; wrapMode: Text.Wrap
                        text: win.asking ? win.asking.title : ""
                        textFormat: Text.PlainText
                        color: Theme.text; font.family: Theme.font; font.pixelSize: Theme.textSize(15); font.weight: Font.Medium
                    }
                    Text {
                        width: parent.width; wrapMode: Text.Wrap
                        text: win.asking ? win.asking.body : ""
                        color: Theme.dim; font.family: Theme.font; font.pixelSize: Theme.textSize(12)
                    }
                    Item { width: 1; height: 6 }
                    Row {
                        anchors.right: parent.right
                        spacing: 8
                        Button { label: "Cancel"; onClicked: win.asking = null; Keys.onEscapePressed: win.asking = null }
                        Button {
                            id: confirmBtn
                            label: win.asking ? win.asking.button : ""
                            destructive: true
                            onClicked: { const a = win.asking; win.asking = null; if (a) a.run(); tree.forceActiveFocus(); }
                            Keys.onEscapePressed: win.asking = null
                        }
                    }
                }
            }
        }

        Menu { id: menu }
    }
}
