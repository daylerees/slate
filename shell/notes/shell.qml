//@ pragma AppId slate-notes
// Notes: Slate's notes and todo lists, an app of its own. It runs on its own, not inside Slate
// (Slate restarting, or not running at all, leaves it open), with its own app id (slate-notes:
// data/slate-notes.desktop and assets/icon/notes-*.png give it its name and icon in the
// launcher, the dock and the switcher). It draws in Slate's look from the theme file Slate keeps
// (Theme.qml). Started by `slate notes`, which brings it forward instead when it's open:
//   qs -p <slate>/notes ipc call notes raise | close | state
import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    NotesWindow { id: notesWindow; visible: true }
    // (closing the window, from Hyprland too, ends Notes once what you've written is saved)
    Connections { target: notesWindow; function onVisibleChanged() { if (!notesWindow.visible) notesWindow.closeWindow(); } }

    IpcHandler {
        target: "notes"
        // Brought forward and given the keyboard (a second launch)
        function raise(): void {
            Quickshell.execDetached(["hyprctl", "dispatch", `function() hl.dispatch(hl.dsp.focus({ window = "class:^(slate-notes)$" })) end`]);
        }
        // (what you've written is saved first)
        function close(): void { notesWindow.closeWindow(); }
        // (the tests: what's showing, as JSON)
        function state(): string {
            const st = notesWindow.store;
            return JSON.stringify({ shown: notesWindow.visible, width: notesWindow.width, height: notesWindow.height,
                                    accent: "" + Theme.accent, window: "" + Theme.window, rounded: Theme.corner(10) > 0,
                                    textScale: Theme.textScale, animScale: Theme.animScale, glass: Theme.glass, text: "" + Theme.text,
                                    sounds: Theme.testSounds,
                                    root: st.root, ready: st.ready, watching: st.watching, items: st.items.map(i => i.path), rows: st.rows.map(i => i.path),
                                    current: st.current, selected: st.selected, draft: st.draft, dirty: st.dirty, saving: st.saving,
                                    conflict: st.conflict, reading: st.reading, list: st.currentIsList, todo: notesWindow.todoItems, left: notesWindow.todoLeft,
                                    hideDone: !!st.hideDone[st.current], counts: st.items.filter(i => i.list).map(i => i.path + ":" + i.left), blocks: notesWindow.readerBlocks, message: st.message, found: st.found.map(i => i.path),
                                    renaming: notesWindow.renaming, asking: notesWindow.asking ? notesWindow.asking.title : "",
                                    choosingFolder: notesWindow.choosingFolder, menu: notesWindow.menuShown,
                                    focus: notesWindow.focusName(), active: notesWindow.hasKeyboard,
                                    unreachable: notesWindow.unreachable() });
        }
        // (the tests: what a person would do, without the pointer)
        function open(path: string): void { notesWindow.store.open(path); }
        function select(path: string): void { notesWindow.store.selected = path; }
        function type(text: string): void { notesWindow.store.edit(text); }
        function search(text: string): void { notesWindow.searchFor(text); }
        function useFolder(path: string): void { notesWindow.store.chooseFolder(path); }
        function tick(line: int): void { notesWindow.store.tick(line); }
        // (the tests: the menu for a row, the folder browser, the question, as a person opens them)
        function menu(path: string): void { notesWindow.menuFor(notesWindow.store.items.find(i => i.path === path) || null, 300, 200); }
        function chooseFolder(): void { notesWindow.openFolderBrowser(); }
        function ask(path: string): void { notesWindow.askToTrash(notesWindow.store.items.find(i => i.path === path) || null); }
    }
}
