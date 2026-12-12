// Notes' files, through scripts/notes.py (which refuses anything outside the Notes folder): the
// folder's tree, the note that's open, saving it a moment after you stop typing (and before
// anything else happens to it), and changes made in other apps, watched as they happen.
//
// Where the Notes folder is: ~/.config/slate/notes.json ({ "folder": … }; until you choose
// another, Notes in your Documents folder, as your system names it: ~/Documents/Notes). Which folders are open and the note you were on: ~/.local/state/slate/notes.json.
import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: store

    readonly property string home: Quickshell.env("HOME")
    readonly property string script: Theme.slateDir + "/scripts/notes.py"
    readonly property string configFile: (Quickshell.env("XDG_CONFIG_HOME") || home + "/.config") + "/slate/notes.json"
    readonly property string stateFile: (Quickshell.env("XDG_STATE_HOME") || home + "/.local/state") + "/slate/notes.json"

    // ---- The folder ----------------------------------------------------------------------------
    property string root: ""
    // Notes in your Documents folder (xdg-user-dir DOCUMENTS, which follows your language), else
    // ~/Documents/Notes. Worked out as Notes opens; "" until then
    property string defaultRoot: ""
    property bool configRead: false
    Process {
        running: true
        command: ["sh", "-c", 'd=$(xdg-user-dir DOCUMENTS 2>/dev/null); [ -n "$d" ] && [ "$d" != "$HOME" ] && echo "$d" || echo "$HOME/Documents"']
        stdout: StdioCollector {
            onStreamFinished: {
                const d = text.trim();
                store.defaultRoot = (d.indexOf("/") === 0 ? d : store.home + "/Documents").replace(/\/+$/, "") + "/Notes";
                store.begin();
            }
        }
    }
    // Once both are known: the folder you chose, or the default
    function begin() {
        if (!configRead || root !== "") return;
        if (config.folder !== "") useFolder(config.folder);
        else if (defaultRoot !== "") useFolder(defaultRoot);
    }
    readonly property string rootShown: root.indexOf(home + "/") === 0 ? "~" + root.slice(home.length) : root
    property bool ready: false            // the folder's there and its tree has been read
    property var items: []                // notes.py tree: { path, name, kind, depth, mtime }
    property var expanded: ({})           // folder path → true
    property string message: ""           // something that went wrong, in Slate's words ("" for none)

    // ---- The open note -------------------------------------------------------------------------
    property string current: ""           // its path, "" for none
    property string text: ""              // as it was last read or saved
    property string mtime: ""             // the file's, as last read or saved (for a change made elsewhere)
    property string draft: ""             // what's in the editor
    readonly property bool dirty: draft !== text
    property bool saving: false
    property bool conflict: false         // changed in another app while you have changes of your own
    property bool loading: false
    readonly property var currentItem: items.find(i => i.path === current) || null
    // A todo list (notes.py: a note of checkboxes), shown as a checklist: decided as it opens, so
    // a note can't turn into a list under you while you're writing it
    property bool currentIsList: false
    readonly property string currentName: currentItem ? currentItem.name : ""
    property string selected: ""          // the sidebar's chosen row (a note or a folder)
    readonly property var selectedItem: items.find(i => i.path === selected) || null

    // ---- Running notes.py ----------------------------------------------------------------------
    Component {
        id: jobMaker
        Process {
            id: job
            property var input: null
            property var then: null
            property int code: -1
            property bool exited: false
            property bool outDone: false
            property bool errDone: false
            stdinEnabled: input !== null
            stdout: StdioCollector { onStreamFinished: { job.outDone = true; job.finish(); } }
            stderr: StdioCollector { onStreamFinished: { job.errDone = true; job.finish(); } }
            onStarted: if (input !== null) { write(input); stdinEnabled = false; }
            onExited: c => { code = c; exited = true; finish(); }
            function finish() {
                if (!exited || !outDone || !errDone) return;
                const f = then; then = null;
                if (f) f(code, stdout.text, stderr.text.trim());
                destroy();
            }
        }
    }
    // notes.py <cmd> <root> <args…>, then then(code, out, err)
    function run(cmd, args, then, input) { runArgs([cmd, root].concat(args || []), then, input); }
    function runArgs(args, then, input) {
        const p = jobMaker.createObject(store, { command: [script].concat(args), input: input === undefined ? null : input, then: then });
        p.running = true;
    }
    // JSON from it, or a message in Slate's words (its own, or what to do next)
    function runJson(cmd, args, then, input) {
        run(cmd, args, (code, out, err) => {
            if (code !== 0) { if (code !== 3) store.message = err || "Notes couldn't do that."; if (then) then(null, code, out); return; }
            let v = null;
            try { v = JSON.parse(out); } catch (e) { store.message = "Notes couldn't read its folder's answer."; }
            if (then) then(v, code, out);
        }, input);
    }

    // ---- Settings and state ----------------------------------------------------------------------
    FileView {
        id: configView
        path: store.configFile
        blockLoading: true
        printErrors: false
        adapter: JsonAdapter { id: config; property string folder: "" }
        onLoaded: { store.configRead = true; store.begin(); }
        onLoadFailed: { store.configRead = true; store.begin(); }
    }
    FileView {
        id: stateView
        path: store.stateFile
        blockLoading: true
        printErrors: false
        adapter: JsonAdapter { id: state; property var expanded: ({}); property string last: ""; property bool reading: false; property var hideDone: ({}) }
        onLoaded: { store.expanded = state.expanded || {}; store.readingChosen = !!state.reading; store.hideDone = state.hideDone || {}; }
    }
    Timer { id: stateSave; interval: 500; onTriggered: { state.expanded = store.expanded; state.reading = store.readingChosen; state.hideDone = store.hideDone; state.last = store.current; stateView.writeAdapter(); } }

    // Another folder (Change… in the sidebar): saved, and everything read from there
    function chooseFolder(path) {
        path = String(path || "").replace(/\/+$/, "");
        if (path === "" || path === root) return;
        saveNow();
        config.folder = path === defaultRoot ? "" : path;
        configView.writeAdapter();
        expanded = {};
        current = ""; selected = ""; text = ""; draft = ""; mtime = "";
        useFolder(path);
        stateSave.restart();
    }
    function useFolder(path) {
        root = path;
        ready = false;
        watcher.running = false;
        // (only the latest folder counts: one chosen while another was still being read, the
        // first's answers came after and started the watcher on the wrong folder)
        const turn = ++folderTurn;
        // (made if it isn't there, private; one you already have is left as it is)
        runJson("ensure", [], v => {
            if (!v || turn !== folderTurn) return;
            refresh(() => {
                if (turn !== folderTurn) return;
                ready = true;
                watcher.command = [store.script, "watch", store.root];
                watcher.running = true;
                if (current === "" && state.last !== "" && items.some(i => i.path === state.last)) open(state.last);
            });
        });
    }
    property int folderTurn: 0
    property bool watching: false         // changes made elsewhere are being watched

    // ---- The tree ----------------------------------------------------------------------------------
    function refresh(then) {
        const from = root;
        runJson("tree", [], v => {
            if (!v || from !== root) return;          // (a tree of a folder no longer in use)
            items = v;
            // the open note: gone (removed or moved elsewhere), or changed in another app
            if (current !== "") {
                const it = items.find(i => i.path === current);
                if (!it) { if (!dirty) closeNote(); }
                else if (String(it.mtime) !== mtime && !saving) {
                    if (dirty) conflict = true;
                    else reload();
                }
            }
            if (then) then();
        });
    }
    // Changes made anywhere in the folder: Notes' own and other apps'
    Process {
        id: watcher
        // (set as it starts, for the folder in use then)
        // (once it's watching, the folder's read again: anything made while it was starting
        // would otherwise wait for the next change to show)
        stdout: SplitParser { onRead: line => { if (line === "ready") { store.watching = true; store.refresh(); } else if (line === "changed") store.refresh(); } }
        onRunningChanged: if (!running) store.watching = false
    }
    // The rows to show: everything whose folders are all open
    readonly property var rows: {
        const out = [];
        const shut = [];
        for (const it of items) {
            if (shut.some(p => it.path.indexOf(p + "/") === 0)) continue;
            out.push(it);
            if (it.kind === "folder" && !expanded[it.path]) shut.push(it.path);
        }
        return out;
    }
    function toggle(path, open) {
        const e = Object.assign({}, expanded);
        if (open === undefined ? !e[path] : open) e[path] = true; else delete e[path];
        expanded = e;
        stateSave.restart();
    }
    function folderOf(path) { const i = path.lastIndexOf("/"); return i < 0 ? "" : path.slice(0, i); }
    // Where something new goes: inside the chosen folder, or beside the chosen note
    function targetFolder() {
        const it = selectedItem;
        return !it ? "" : it.kind === "folder" ? it.path : folderOf(it.path);
    }
    // Every folder an item could move to (not itself or anything inside it), for "Move to"
    function foldersFor(path) {
        const out = [{ path: "", name: "Notes" }];
        for (const it of items) {
            if (it.kind !== "folder" || it.path === path || it.path.indexOf(path + "/") === 0) continue;
            out.push({ path: it.path, name: it.path.split("/").join(" › ") });
        }
        return out.filter(f => f.path !== folderOf(path));
    }

    // ---- The open note -----------------------------------------------------------------------------
    function open(path) {
        if (path === current) return;
        saveNow();
        current = path; selected = path;
        const it = items.find(i => i.path === path);
        currentIsList = !!(it && it.list);
        conflict = false;
        loading = true;
        text = ""; draft = "";
        reload();
        stateSave.restart();
    }
    function reload() {
        const path = current;
        const it = items.find(i => i.path === path);
        run("read", [path], (code, out, err) => {
            if (path !== current) return;
            loading = false;
            if (code !== 0) { message = err || "Notes couldn't open that note."; return; }
            text = out; draft = out;
            mtime = it ? String(it.mtime) : "";
            conflict = false;
        });
    }
    function closeNote() { current = ""; currentIsList = false; text = ""; draft = ""; mtime = ""; conflict = false; stateSave.restart(); }
    function edit(t) { draft = t; if (dirty && !conflict) saveSoon.restart(); }
    // A moment after you stop typing
    Timer { id: saveSoon; interval: 800; onTriggered: store.save() }
    // Now (switching notes, closing, Ctrl+S), unless it's waiting on you to choose
    function saveNow() { saveSoon.stop(); if (dirty && !conflict) save(); }
    function save(force) {
        if (current === "" || (!dirty && !force)) return;
        const path = current, body = draft;
        saving = true;
        runJson("write", [path, force ? "" : mtime], (v, code) => {
            saving = false;
            if (code === 3) { if (path === current) conflict = true; return; }
            if (!v) return;
            if (path === current) { text = body; mtime = String(v.mtime); conflict = false; if (dirty) saveSoon.restart(); }
        }, body);
    }
    // Changed in another app while you were writing: yours kept (written over theirs), or theirs
    function keepMine() { conflict = false; save(true); }
    function useTheirs() { conflict = false; reload(); }

    // ---- Making, renaming, moving, removing ---------------------------------------------------------
    function newNote(folder) {
        saveNow();
        runJson("new", [folder, "note", "Untitled"], v => {
            if (!v) return;
            if (folder !== "") toggle(folder, true);
            refresh(() => { open(v.path); store.made(v.path); });
        });
    }
    // A new todo list: a note with one empty item, opened as a checklist
    function newList(folder) {
        saveNow();
        runJson("new", [folder, "list", "Todo list"], v => {
            if (!v) return;
            if (folder !== "") toggle(folder, true);
            refresh(() => { open(v.path); store.made(v.path); });
        });
    }
    // Each list's Hide done, remembered
    property var hideDone: ({})
    function setHideDone(path, on) {
        const h = Object.assign({}, hideDone);
        if (on) h[path] = true; else delete h[path];
        hideDone = h;
        stateSave.restart();
    }
    function newFolder(folder) {
        runJson("new", [folder, "folder", "New folder"], v => {
            if (!v) return;
            if (folder !== "") toggle(folder, true);
            refresh(() => { selected = v.path; store.made(v.path); });
        });
    }
    signal made(string path)        // (something new: the sidebar asks for its name)
    function rename(path, title) {
        if (path === current) saveNow();
        runJson("rename", [path, title], v => { if (v) moved(path, v.path); });
    }
    function move(path, folder) {
        if (path === current) saveNow();
        runJson("move", [path, folder], v => { if (v) { if (folder !== "") toggle(folder, true); moved(path, v.path); } });
    }
    // A note or folder at a new path: what pointed at it (the open note, the chosen row, open folders) follows
    function moved(from, to) {
        const under = p => p === from || p.indexOf(from + "/") === 0;
        const swap = p => to + p.slice(from.length);
        if (current !== "" && under(current)) current = swap(current);
        if (selected !== "" && under(selected)) selected = swap(selected);
        const e = {};
        for (const k in expanded) e[under(k) ? swap(k) : k] = true;
        expanded = e;
        const h = {};
        for (const k in hideDone) h[under(k) ? swap(k) : k] = true;
        hideDone = h;
        stateSave.restart();
        refresh();
    }
    function trash(path) {
        saveNow();
        runJson("trash", [path], v => {
            if (!v) return;
            if (current !== "" && (current === path || current.indexOf(path + "/") === 0)) closeNote();
            if (selected === path) selected = "";
            refresh();
        });
    }

    // ---- Writing or reading -------------------------------------------------------------------------
    // One choice for every note (Write | Read, or Ctrl+E): it stays as you move between notes,
    // and next time Notes opens
    property bool readingChosen: false
    readonly property bool reading: current !== "" && readingChosen
    function setReading(on) {
        readingChosen = on;
        stateSave.restart();
    }
    // A box ticked in the reading view: that line of the note turned over, then saved as if typed
    function tick(line) {
        const path = current, from = draft;
        runArgs(["tick", String(line)], (code, out, err) => {
            if (code !== 0) { message = err || "Notes couldn't tick that."; return; }
            if (path === current && draft === from && out !== from) edit(out);
        }, from);
    }

    // ---- Search ------------------------------------------------------------------------------------
    property string query: ""
    property var found: []
    onQueryChanged: searchSoon.restart()
    Timer {
        id: searchSoon; interval: 200
        onTriggered: {
            const q = store.query.trim();
            if (q === "") { store.found = []; return; }
            store.runJson("search", [q], v => { if (v && store.query.trim() === q) store.found = v; });
        }
    }
}
