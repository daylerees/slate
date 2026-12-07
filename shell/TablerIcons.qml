// Every icon in Slate's icon font, by name (data/tabler-icons.json: [[codepoint in hex, name,
// "tag tag …"], …], made by tools/make-tabler-index.py), for the icon dropdowns: Settings → Menu Bar's
// Control Center icon, and the arranging panel's (BarEditor.qml).
// A big file (450 KB): read the first time it's wanted (want()), not at every start.

pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root
    property var list: []                        // [{ code, name, tags, words }]
    property bool wanted: false
    property int reads: 0                        // (the tests: how many times it was parsed)
    // (the tests: whether something asked for it while Slate was starting, which it never should:
    // the arranging panel's hidden pickers once read it at every start. Asked for later, a picker
    // shown, is as it should be, whatever ran before)
    property bool started: false
    property bool wantedAtStart: false
    function want() { if (!wanted && !started) wantedAtStart = true; wanted = true; }
    FileView {
        path: root.wanted ? Quickshell.shellPath("data/tabler-icons.json") : ""
        blockLoading: true
        onLoaded: {
            try {
                root.list = JSON.parse(text()).map(r => ({ code: parseInt(r[0], 16), name: r[1], tags: r[2].split(" ").filter(t => t !== ""),
                                                           words: r[1] + " " + r[2] }));
                root.reads++;
            } catch (e) {}
        }
    }
    // An icon's name in words ("rocket", "settings-filled" → "Settings, filled"), for screen readers
    // and the picker's hint; "" when it isn't known (the list isn't read yet)
    function nameOf(code) {
        const i = list.find(x => x.code === code);
        return i ? label(i) : "";
    }
    function label(i) {
        const filled = i.name.endsWith("-filled");
        const base = (filled ? i.name.slice(0, -7) : i.name).replace(/-/g, " ");
        return base.charAt(0).toUpperCase() + base.slice(1) + (filled ? ", filled" : "");
    }
    // Every icon as a dropdown's choices (DropdownSetting, the arranging panel's): { value: its
    // codepoint in hex, as the settings keep it, label: its name, icon: the glyph }. Made once
    readonly property var options: list.map(i => ({ value: i.code.toString(16), label: label(i), icon: i.code }))
    // What's typed, as those choices, best first (a dropdown's `search`)
    readonly property var optionByCode: { const m = {}; for (const o of options) m[o.icon] = o; return m; }
    // `first`: a choice of the dropdown's own (Slate's own), listed first when what's typed matches
    // it: its label, or "default" and "mark"
    function findOptions(text, first) {
        const found = search(text, 300).map(i => optionByCode[i.code]);
        if (!first) return found;
        const words = String(text || "").toLowerCase().split(/[\s-]+/).filter(w => w !== "");
        const own = (String(first.label) + " default mark").toLowerCase();
        return words.length > 0 && words.every(w => own.indexOf(w) >= 0) ? [first].concat(found) : found;
    }
    // The icons with every word typed in their name or search words, best first (at most `limit`):
    // the name itself, then a whole word of the name, a whole tag, the start of a word of the
    // name or of a tag, and last anywhere inside one ("cog" finds the -cog icons and the settings
    // cog before "incognito")
    function search(text, limit) {
        const words = String(text || "").toLowerCase().split(/[\s-]+/).filter(w => w !== "");
        if (words.length === 0) return [];
        const scored = [];
        for (const i of list) {
            const nameWords = i.name.split("-"), tags = i.tags;
            let total = 0;
            for (const w of words) {
                const s = i.name === w ? 6 : nameWords.includes(w) ? 5 : tags.includes(w) ? 4
                    : nameWords.some(n => n.startsWith(w)) ? 3 : tags.some(t => t.startsWith(w)) ? 2
                    : i.words.indexOf(w) >= 0 ? 1 : 0;
                if (s === 0) { total = 0; break; }
                total += s;
            }
            if (total > 0) scored.push({ i: i, s: total });
        }
        scored.sort((a, b) => (b.s - a.s) || (a.i.name.length - b.i.name.length) || (a.i.name < b.i.name ? -1 : 1));
        return scored.slice(0, limit || 400).map(x => x.i);
    }
}
