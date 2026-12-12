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
    // (closing the window ends Notes)
    Connections { target: notesWindow; function onVisibleChanged() { if (!notesWindow.visible) Qt.quit(); } }

    IpcHandler {
        target: "notes"
        // Brought forward and given the keyboard (a second launch)
        function raise(): void {
            Quickshell.execDetached(["hyprctl", "dispatch", `function() hl.dispatch(hl.dsp.focus({ window = "class:^(slate-notes)$" })) end`]);
        }
        function close(): void { Qt.quit(); }
        // (the tests: what's showing, as JSON)
        function state(): string {
            return JSON.stringify({ shown: notesWindow.visible, width: notesWindow.width, height: notesWindow.height,
                                    accent: "" + Theme.accent, window: "" + Theme.window, rounded: Theme.corner(10) > 0,
                                    sounds: Theme.testSounds });
        }
    }
}
