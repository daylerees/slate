pragma Singleton
// Notes' look: Slate's, as Slate last noted it in ~/.cache/slate/app-theme.json (Config.appTheme),
// watched, so Notes follows the theme as it changes (light or dark, the wallpaper's tint, the
// accent, glass, rounded corners, animations, text size). Notes runs on its own, without Slate's
// Config (which starts processes and changes Hyprland's settings as it loads), so this gives it
// the same names Config does for what it draws with: corner(), ms(), hover, accentFor()…
// Until the file is read (or if Slate has never run), Slate's dark defaults.

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    // Slate's folder: the one Notes' own (notes/) is in, for Slate's fonts and sounds
    readonly property string slateDir: Quickshell.shellPath("").replace(/\/+$/, "").replace(/\/notes$/, "")
    readonly property bool testMode: Quickshell.env("SLATE_TEST") === "1"

    // ---- What Slate noted --------------------------------------------------------------------
    property var t: ({})
    readonly property var c: t.colors || ({})
    function col(name, fallback) {
        const v = c[name];
        return typeof v === "string" && /^#[0-9a-f]{6,8}$/i.test(v) ? v : fallback;
    }
    FileView {
        path: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/slate/app-theme.json"
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { try { const v = JSON.parse(text()); if (v && typeof v === "object") root.t = v; } catch (e) {} }
    }

    // ---- Colors, by what they're for (Config.palette's names) ------------------------------
    readonly property color window: col("window", "#0f1216")          // the window's own background (see-through with glass)
    readonly property color base: col("base", "#0f1216")
    readonly property color well: col("well", "#151920")              // the content pane
    readonly property color card: col("card", "#1d222a")
    readonly property color control: col("control", "#2a313c")        // buttons, fields
    readonly property color controlHover: col("controlHover", "#323a46")
    readonly property color popup: col("popup", "#1d222a")
    readonly property color divider: col("divider", "#262c35")
    readonly property color ring: col("ring", "#3a424e")
    readonly property color text: col("text", "#eef1f5")
    readonly property color dim: col("dim", "#8b94a3")
    readonly property color faintText: col("faint", "#4f5866")
    readonly property color accent: col("accent", "#8fb3e8")
    readonly property color accentLit: col("accentLit", "#a9c4ed")
    readonly property color accentText: col("accentText", "#12151a")
    readonly property color hover: col("hover", "#388fb3e8")
    readonly property color hoverDanger: col("hoverDanger", "#38f28b8b")
    readonly property color danger: col("danger", "#f28b8b")
    readonly property color shadow: col("shadow", "#66000000")
    readonly property color pageColour: col("notes", "#8fb3e8")      // Notes' own color (Colorful), else the accent
    // A whisper of the text color, for flat fills (Settings' `faint`)
    readonly property color faint: Qt.rgba(text.r, text.g, text.b, 0.06)
    function accentFor(hovered) { return hovered ? accentLit : accent; }
    function hoverOn(fill) { return fill.a > 0.99 ? Qt.tint(base, hover) : hover; }

    readonly property bool light: !!t.light
    readonly property bool glass: !!t.glass
    readonly property bool colourful: !!t.colourful

    // ---- Shapes, motion and words ------------------------------------------------------------
    function corner(radius) { return t.rounded === false ? 0 : radius; }
    readonly property real animScale: typeof t.animScale === "number" ? t.animScale : 1
    readonly property bool animate: animScale > 0
    function ms(v) { return Math.round(Number(v) * animScale); }
    readonly property real textScale: typeof t.textScale === "number" ? t.textScale : 1
    function textSize(px) { return Math.round(Number(px) * textScale); }   // (Config.text)
    readonly property string font: t.font || "Geist"
    FontLoader { id: iconLoader; source: "file://" + root.slateDir + "/fonts/tabler.ttf" }
    readonly property string iconFont: iconLoader.name || "tabler-icons"
    function glyph(code) { return String.fromCodePoint(code); }

    // ---- Sounds: Slate's own files, at the volumes set in Settings → Sound -------------------
    // (Slate's Config.playSound, for a program without it: each sound loaded once, so it plays
    // without delay. The tests' Notes never plays one: it notes the name, as Slate does)
    property var testSounds: []
    property var effects: ({})
    // (Qt Multimedia is optional, as in Slate: without it, no sound, nothing else missing)
    function effect(name) {
        if (name in effects) return effects[name];
        let e = null;
        try {
            e = Qt.createQmlObject("import QtMultimedia; SoundEffect { source: "
                + JSON.stringify("file://" + root.slateDir + "/sounds/" + name + ".wav") + " }", root, "sound-" + name);
        } catch (err) { e = null; }
        effects[name] = e;
        return e;
    }
    function playSound(name) {
        const v = Number((t.sounds || {})[name]) || 0;
        if (v <= 0) return;
        if (testMode) { testSounds = testSounds.concat([name]).slice(-20); return; }
        const e = effect(name);
        if (e) { e.volume = Math.min(1, v); e.play(); }
    }
    // Loaded as Notes opens, so the first click is on time
    Component.onCompleted: if (!testMode) { effect("click"); effect("attention"); }
}
