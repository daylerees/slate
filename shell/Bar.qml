// Slate's menu bar: workspaces, the focused window's title, tray, status, clock and power.
//
// Auto-hide (Settings → Menu Bar): while hidden the bar reserves no space, so windows use
// the whole screen; pushing the pointer against the bar's screen edge slides it in and moves
// the windows aside to make room, and it slides away again shortly after the pointer leaves
// (it stays while one of its panels is open). `slate ipc call bar reveal` shows it for a few
// seconds.

import QtQuick
import QtQuick.Shapes
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.UPower
import Quickshell.Services.Pipewire
import Quickshell.Services.SystemTray
import Quickshell.Networking
import Quickshell.Bluetooth

PanelWindow {
    id: bar

    // ---- Look --------------------------------------------------------------
    readonly property real barHeight: 40
    // Settings → Menu Bar → Style: Floating sits in from the screen's edges by floatGap all round,
    // rounded on every corner (with Rounded UI elements), with no corners flaring into the screen
    readonly property bool floating: Config.s.barStyle === "floating"
    readonly property real floatGap: floating ? 8 : 0
    // From the screen's edge to the bar's inner side: where what opens from the bar starts
    readonly property real edgeDepth: barHeight + floatGap
    readonly property real capsuleHeight: 27
    readonly property real capsuleRadius: 6
    readonly property real sidePadding: (barHeight - capsuleHeight) / 2   // space at the bar's ends: the same as above and below the buttons
    readonly property real gap: 6
    readonly property real cornerRadius: 12            // concave corners under the bar
    // Rounded screen corners (drawn by ScreenCorners.qml): a squircle (superellipse) shape
    readonly property real screenCornerRadius: 17
    readonly property real screenCornerShape: 3.0
    // (See-through with glass: Settings → Appearance → Glass)
    readonly property color barColor: Config.surface(Config.palette.base)
    // The menu bar's own background: with glass in dark mode, darker and less see-through
    // than other glass (a quarter of the way from Glass → Opacity to solid), so the bar reads as a steady
    // band whatever the wallpaper does behind it
    // (and clearer still by Settings → Menu Bar → Background opacity: Config.barGlassOpacity)
    readonly property color barBackground: !Config.barSeeThrough ? Config.palette.base
        : (c => Qt.rgba(c.r, c.g, c.b, Config.barGlassOpacityUsual + (1 - Config.barGlassOpacityUsual) * bar.arrangeLook))(Config.palette.glassBase)
    // In light mode a shade deeper than other fields, to stand out from the tinted bar
    readonly property color capsuleColor: Config.raised(Config.palette.capsule, Config.barSeeThrough)
    // On the bar itself, a container with an opacity chosen (Settings → Menu Bar → Glass) is
    // drawn solid, and the whole of it faded to that (Capsule, below; Settings' cards and the arranging panel's chips keep
    // capsuleColor as it is)
    readonly property color capsuleSolid: Config.frostedTile(Config.palette.capsule, Config.barSeeThrough)
    readonly property color textColor: Config.palette.text
    readonly property color dimTextColor: Config.palette.dim
    readonly property color dimColor: Config.palette.soft
    readonly property color accent: Config.accent
    readonly property color errorColor: Config.palette.danger
    // With glass: a translucent line in the dim text colour (light in dark mode, dark in light
    // mode, tinted toward the wallpaper), which stays visible whatever's behind the bar
    readonly property color separatorColor: Config.barSeeThrough ? withAlpha(dimColor, 0.35)
                                                           : Config.palette.quiet
    // The bar's own right-click menu, pointing at the bar from just off it where it was
    // clicked (x, y on the screen, in Slate's units). The test hook opens it this way too, so
    // tests and the docs' picture show the menu where a real right-click puts it
    function openMenuFrom(x, y) {
        const sw = bar.screen ? bar.screen.width : 0, sh = bar.screen ? bar.screen.height : 0;
        if (bar.side === "top") barMenu.openFrom(x, bar.edgeDepth, "top", 14);
        else if (bar.side === "bottom") barMenu.openFrom(x, sh - bar.edgeDepth, "bottom", 14);
        else if (bar.side === "left") barMenu.openFrom(bar.edgeDepth, y, "left", 14);
        else barMenu.openFrom(sw - bar.edgeDepth, y, "right", 14);
    }
    function withAlpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a); }
    readonly property string fontFamily: Config.s.fontFamily   // Settings → Appearance → Fonts
    readonly property real fontSize: 13              // Settings → Interface size scales it with everything else
    readonly property string iconFont: Config.iconFont
    readonly property int holdMs: 4000
    readonly property int slideMs: 500

    // Drop-down panels (Popouts.qml), set from shell.qml
    property var popouts: null
    property var notifs: null
    // Each screen has a bar; the primary one answers `slate ipc call bar …` and passes it
    // to the bar on the focused screen
    property bool primary: true
    Component.onCompleted: { Config.bars = Config.bars.concat([bar]); settledSide = side; }
    Component.onDestruction: { Config.bars = Config.bars.filter(b => b !== bar); if (screen) Config.setBarRect(screen.name, null); }
    // A panel is open from this bar (the panels go to whichever screen opened them)
    // (from the start of opening, so the bar is done changing before the panel slides)
    readonly property bool popoutHere: !!popouts && popouts.engaged && popouts.screen === bar.screen
    // What a thing would say on the bar with its text on (for the arranging panel's pool: a chip
    // carried from there is drawn as the thing will be when it lands)
    function exampleOf(id) { const t = left.things[id]; return id === "windowtitle" ? "Window" : t && !bar.vert ? (t.exampleLabel || "") : ""; }
    // (tests) A drag on the bar while it's being arranged, in the bar window's own coordinates:
    // press at one place, move to the next in steps, let go
    function testDrag(x0, y0, x1, y1) {
        const at = (x, y) => arranger.mapFromItem(null, x, y);
        let p = at(x0, y0);
        arranger.press(p.x, p.y);
        for (let i = 1; i <= 6; i++) { p = at(x0 + (x1 - x0) * i / 6, y0 + (y1 - y0) * i / 6); arranger.move(p.x, p.y); }
        arranger.release();
    }
    readonly property string clockText: clock.text
    readonly property real titleWidth: titleText.implicitWidth      // (tests) the window's title, written out in full
    // (worked out when a test asks: shell.qml's state)
    function scrollState() { return ({ at: Math.round(scroll), max: Math.round(scrollMax), handle: scrollGrip.visible }); }
    // What's in More, for its panel (Popouts.qml): a row each, in the order they left. The
    // tray is a row for each of its icons; the window's icon goes with its title
    // The window's icon and title just wait, out of sight, until there's room for them again:
    // not much use as a row in More
    readonly property var notInMore: ["windowicon", "windowtitle"]
    readonly property var inMore: overflowed.filter(id => !notInMore.includes(id))
    // ...by key: a thing's id, or "tray:<app's id>:<n>" for each tray icon (n counting an app's
    // icons, for one with two). The More panel's rows are made from these and only these, so a
    // value changing (a timer each second, the volume) updates its row (moreRow) rather than
    // making every row again. (Keyed by place in the tray once, a row kept its key when an app
    // before it quit, and went on to act on the next app along)
    function trayKeys() {
        const seen = {};
        return SystemTray.items.values.map(tr => {
            const id = String(tr.id || "");
            seen[id] = (seen[id] || 0) + 1;
            return "tray:" + id + ":" + seen[id];
        });
    }
    function moreKeys() {
        const keys = [];
        for (const id of inMore) {
            if (!BarLayout.barItem(id) || !left.things[id]) continue;
            if (id === "tray") { keys.push(...trayKeys()); continue; }
            keys.push(id);
        }
        return keys;
    }
    function moreRow(key) {
        if (key.startsWith("tray:")) {
            const tr = SystemTray.items.values[trayKeys().indexOf(key)];
            return tr ? { id: "tray", tray: tr, label: BarLayout.trayName(tr) || "App", icon: 0, image: String(tr.icon), value: "" } : null;
        }
        const it = BarLayout.barItem(key), t = left.things[key];
        if (!it || !t) return null;
        return { id: key, tray: null, label: it.label, icon: it.icon, image: "",
                 value: key === "workspaces" || key === "workspacename" ? Config.focusedWorkspaceLabel : (t.plain ? t.label : "") };
    }
    function moreRows() { return moreKeys().map(moreRow).filter(r => !!r); }
    // A row in More pressed, right-clicked or scrolled over: what the thing itself does on the bar
    function moreClick(row, right) {
        if (row.tray) {
            const it = row.tray;
            if ((right || it.onlyMenu || indicatorIds.includes(it.id)) && it.hasMenu) { if (popouts) popouts.close(); openTrayMenu(it.menu, moreBtn); }
            else { if (popouts) popouts.close(); it.activate(); }
            return;
        }
        const t = left.things[row.id];
        if (!t) return;
        if (row.id === "workspaces") { if (popouts) popouts.close(); Config.slateCall("overview", "toggle"); return; }
        if (right) t.rightClicked();
        else t.clicked();
        // One that opens a panel of its own has taken More's place by now; anything else (the
        // launcher, Nova, a switch) closes More, as clicking it on the bar would leave no panel
        if (popouts && popouts.current === "more") popouts.close();
    }
    function moreWheel(row, delta) { const t = left.things[row.id]; if (t && !row.tray) t.wheel(delta); }
    // (tests) Each thing on the line: where it is in the bar's window and whether it shows
    function lineState() {
        const out = {};
        for (const name in left.things) {
            const t = left.things[name], p = t.mapToItem(null, 0, 0);
            out[name] = { visible: t.visible, text: t.plain ? (t.slimText ? "" : t.drawnLabel) : name === "workspacename" ? wsNameText.text : "", opacity: t.opacity, x: Math.round(p.x), y: Math.round(p.y), w: Math.round(t.width), h: Math.round(t.height),
                          lit: t.lit, active: !!t.active, box: t.shell ? t.shell.index : -1, boxOpen: t.shell ? t.shell.openness : -1, parentVisible: t.parent ? t.parent.visible : false };
        }
        return out;
    }
    // ---- The things on the bar take the pointer across its whole depth -----------------------
    // Each thing (and each dot, and each of the tray's icons) is pressed and lit anywhere from
    // the screen's edge to the bar's inner edge above or below it, not only on the container
    // drawn in the middle (Reach, below), so it's easy to hit: flung against the screen's edge,
    // the pointer still lands on it. Only across: along the bar, the gaps between containers
    // are empty bar as ever. Not while the bar's being arranged, which goes by where things
    // are along the line alone. `reachOut`: how far that is past the containers, each side
    readonly property real reachOut: (barHeight - capsuleHeight) / 2
    // What's on the line at a point in the bar's window, going by where it is along the line
    // alone (anywhere across the bar counts as the line's middle): what a click there reaches
    function lineAt(w) {
        const p = left.mapFromItem(null, w.x, w.y);
        return bar.vert ? Qt.point(left.width / 2, p.y) : Qt.point(p.x, left.height / 2);
    }
    // (tests: the session has no pointer) A pretend pointer at x, y in the bar window's own
    // coordinates, lighting what it's over as the real one does; -1, -1: none
    property point testPointer: Qt.point(-1, -1)
    // (tests) The band of the bar itself in its window (less the room for the shadow and the
    // flared corners): where a pointer counts as on the bar
    // (worked out when a test asks: shell.qml's state)
    function band() { return ({ x: Math.round(content.x + bg.x), y: Math.round(content.y + bg.y), w: Math.round(bg.width), h: Math.round(bg.height) }); }
    // A press on the bar (PointHandler on the bar, and the tests' pretend one): the panel open
    // as it began closes as it ends, once what was pressed has had its say, if it's still the one
    // open (what was pressed didn't open another, or close it by its own button)
    property string panelAtPress: ""
    // (it also tells whatever is open over the desktop to close: the launcher, Nova, the menus
    // and the dock's Downloads and Waste Basket. Their click catchers leave the bar's place
    // free (Config.barRects), so the press reaches the bar and does what it does as well)
    function pressStarted() { Config.barPress(); panelAtPress = popouts && popouts.engaged ? popouts.current : ""; }
    function pressEnded() {
        const was = panelAtPress;
        panelAtPress = "";
        if (was !== "") Qt.callLater(() => { if (popouts && popouts.current === was) popouts.close(); });
    }
    // (the tests: the opacity of the container a thing on the bar is in, by the thing's name)
    // (...and whether the sheen on that container shows)
    function testCapGloss(name) {
        for (let p = left.things[name]; p; p = p.parent)
            if (p.fades !== undefined && p.over !== undefined)
                return p.children.some(c => c.amount !== undefined && c.hintFrom !== undefined && c.visible);
        return false;
    }
    function testCapOpacity(name) {
        for (let p = left.things[name]; p; p = p.parent) if (p.fades !== undefined && p.over !== undefined) return p.opacity;
        return -1;
    }
    function testPoint(x, y, what) {
        testPointer = what === "leave" ? Qt.point(-1, -1) : Qt.point(x, y);
        let name = "";
        for (const n in left.things) {
            const t = left.things[n];
            if (t.visible && t.reach.contains(t.reach.mapFromItem(null, x, y))) { name = n; break; }
        }
        const dot = name === "workspaces" ? wsRow.dotAt(x, y) : -1;
        if (what === "click") {
            pressStarted();                 // (as a real press on the bar does)
            if (name !== "") {
                barLabel.dismiss();         // (as a real press does: Reach)
                if (name === "workspaces") { if (dot >= 0) wsRow.go(dot); }
                else left.things[name].clicked();
            }
            pressEnded();
        }
        return { thing: name, dot: dot, lit: name === "workspaces" ? dot >= 0 && wsRow.litDot === dot : name !== "" && left.things[name].lit };
    }
    // ---- The label off the bar saying what the pointer's over (BarLabel.qml) ------------------
    // Every Reach under the pointer, and of those with something to say, the innermost (a
    // tray icon's, not the tray's; a dot's, not the dots')
    property var overReaches: []
    function reachHovered(r, on) {
        const has = overReaches.indexOf(r) >= 0;
        if (on && !has) overReaches = overReaches.concat([r]);
        else if (!on && has) overReaches = overReaches.filter(x => x !== r);
    }
    readonly property var tipSource: {
        let best = null, depth = -1;
        for (const r of overReaches) {
            if (!r || !r.visible || r.tip === "") continue;
            let d = 0;
            for (let p = r.parent; p; p = p.parent) d++;
            if (d > depth) { best = r; depth = d; }
        }
        return best;
    }
    // What a thing on the bar is called, as Edit layout calls it ("Wi-Fi", "Clock"). The
    // window's icon: its app's name. The title says itself, and the tray's icons and the dots
    // each have their own. A container's collapse button: what's behind it
    function thingTip(seg) {
        if (seg.isToggle) {
            const names = seg.shell ? seg.shell.cells.filter(c => c.wanted && !c.overflowed && !c.carried)
                .map(c => { const it = BarLayout.barItem(c.name); return it ? it.label : ""; }).filter(n => n !== "") : [];
            return Config.listText(names);
        }
        if (seg.tipText !== "") return seg.tipText;
        const n = seg.name;
        if (n === "" || n === "windowtitle" || n === "tray") return "";
        if (n === "windowicon") { const e = appTile.entry; if (e && e.name) return e.name; }
        const it = BarLayout.barItem(n);
        return it ? it.label : "";
    }
    // (for the label: a panel or menu from the bar is open)
    readonly property bool popoutsOpen: !!popouts && popouts.engaged
    readonly property bool menuOpen: trayMenuWin.visible || slateMenu.visible || barMenu.visible
    BarLabel { id: barLabel; bar: bar }
    property alias label: barLabel
    function outermost(item) {
        const box = item ? item.shell : null;
        // (tried shorter: the line's ends are off in the middle of the edge, nowhere near its corners)
        if (!box || previewShift > 0.5) return "";
        const shown = [];
        for (const c of left.children) if (c.visible && (bar.vert ? c.height : c.width) > 0.5) shown.push(c);
        if (shown.length === 0) return "";
        if (shown[0] === box && item.first) return "start";
        if (shown[shown.length - 1] === box && item.last) return "end";
        return "";
    }
    function openPopout(name, item) {
        if (!popouts) return;
        if (keyNav) stopKeys();                     // (a panel opened: the bar's selection ends)
        if (item.overflowed) item = moreBtn;        // (asked for from the More panel: it opens from More's place)
        const p = item.mapToItem(content, item.width / 2, item.height / 2);   // from the screen edge
        // (a button that isn't showing has no place to go by: the panel opens as it always did)
        popouts.toggle(name, p.x, p.y, bar.screen, item.visible ? outermost(item) : undefined);
        openedFrom = item;
        openedName = name;
    }
    // While its panel is open, the panel stays centred on the thing that opened it: a thing's
    // words change its width ("10 min" to "9 min", "Drink"), which moves it and its neighbours.
    // Asked for (Qt.callLater, once per frame) whenever a thing or a container moves or resizes
    function followOpened() {
        if (!popouts || !openedFrom || openedName === "" || popouts.screen !== bar.screen) return;
        if (popouts.current !== openedName && popouts.pending !== openedName) return;
        const item = openedFrom.overflowed ? moreBtn : openedFrom;
        if (!item.visible) return;
        const p = item.mapToItem(content, item.width / 2, item.height / 2);
        popouts.anchorX = p.x;
        popouts.anchorY = p.y;
    }
    // The thing whose panel is open (it shows pressed for as long as it is: Segment.active)
    property Item openedFrom: null
    property string openedName: ""
    // Pressed (the pointer held down on it, or its panel open): the accent, much darker, in
    // the hover's shape. Shown at once, as the hover is
    readonly property color pressFill: Qt.rgba(accent.r * 0.14, accent.g * 0.14, accent.b * 0.14, 1)
    // How far in from a container's edge the hover and pressed fills stop: inside the bright line
    // round it with glass (Gloss: 1 px, 2 in light mode, with its darker outer line), which they
    // covered; flush without glass, where there's no line
    readonly property real fillInset: Config.barSeeThrough ? (Config.s.lightMode ? 2 : 1) : 0
    readonly property real pressStrength: 1
    // With more than one screen, the bars on screens without focus are dimmed
    readonly property bool dimmed: Quickshell.screens.length > 1 && !!screen
        && !(Hyprland.focusedMonitor && Hyprland.focusedMonitor.name === screen.name)


    // ---- Window ------------------------------------------------------------
    // Which screen edge (Settings → Menu Bar → Position). Laid out for the top; at the bottom
    // the curves and corners flip, and on a side the groups stack top to bottom, the status
    // icons drop their text, the clock stacks and the window title is turned to run along it.
    // The edge it's on: the setting's, once it's slid out of sight at the old one (then it slides
    // in at the new), rather than Hyprland sliding the window across the screen
    // (bound to start with, so it starts on the right edge; on a change, put straight back,
    // before anything's drawn, until it's slid out: settledSide is where it was)
    property string side: Config.barEdge
    property string settledSide: ""
    property bool movingOut: false
    Connections {
        target: Config
        function onBarEdgeChanged() {
            if (bar.settledSide === "" || Config.barEdge === bar.settledSide) return;
            bar.side = bar.settledSide;
            bar.movingOut = true;
            barMove.restart();
        }
    }
    Timer {
        id: barMove
        interval: Config.ms(300) + 20
        // (in at the new edge, and shown there a moment even with auto-hide)
        onTriggered: { bar.side = Config.barEdge; bar.settledSide = bar.side; bar.movingOut = false; holdTimer.restart(); }
    }
    readonly property bool vert: side === "left" || side === "right"
    readonly property bool atBottom: side === "bottom"
    readonly property bool atRight: side === "right"
    readonly property real bgY: atBottom ? (floating ? 0 : cornerRadius) : floatGap      // where the bar's band starts
    readonly property real bgX: atRight ? (floating ? 0 : cornerRadius) : floatGap
    readonly property real thickness: barHeight + (floating ? floatGap : cornerRadius)
    // Room for the drop shadow beyond the bar (the window is this much bigger; it takes no input)
    readonly property real shadowPad: 18
    // Drop shadow while the pointer is on the bar or one of its panels is open. The pointer has
    // to stay a moment for it, and it lingers a moment after: at the bar's edge the pointer is
    // on and off it from one pixel to the next, and a pointer only passing over needn't set it off
    property bool settled: false
    Timer { id: settleIn; interval: 90; onTriggered: bar.settled = true }
    Timer { id: settleOut; interval: 260; onTriggered: bar.settled = false }
    // It fades in and out (with the band's flared corners, which cast it too), so it's seen to
    // come and go rather than snap: in with a gentle ease-out, which answers the pointer at once
    // (an ease-in-out lagged after the settling pause, and a sharp ease-out read as a snap), and
    // out a little slower and evenly
    // (Settings → Appearance → Menu bar → Shadow on hover: off, only an open panel brings it)
    readonly property bool shadowWanted: (settled && Config.s.barHoverShadow) || popoutHere
    property real shadow: shadowWanted ? 1 : 0
    Behavior on shadow { NumberAnimation { duration: Config.ms(bar.shadowWanted ? 260 : 360); easing.type: bar.shadowWanted ? Easing.OutQuad : Easing.InOutSine } }
    // Text along a side bar is turned to read top to bottom on the right, bottom to top on the left
    readonly property real textRotation: vert ? (atRight ? 90 : -90) : 0
    anchors { top: side !== "bottom"; bottom: side !== "top"; left: side !== "right"; right: side !== "left" }
    // (the stretched way: the screen's own length, never 0. A 0 means "stretch between the
    // anchors", and moving to another edge changes the anchors and the size one after the
    // other: Hyprland saw a 0 width on a window no longer anchored left and right, and dropped
    // Slate with a protocol error)
    implicitHeight: vert ? (screen ? screen.height : 1) : thickness + shadowPad
    implicitWidth: vert ? thickness + shadowPad : (screen ? screen.width : 1)
    color: "transparent"
    WlrLayershell.namespace: "slate-bar"
    // (back on the screen after it has been away, as a monitor in standby does: ScreenKeeper.qml)
    visible: barKeeper.ready
    ScreenKeeper { id: barKeeper; window: bar }
    // (above the dimming laid over the windows while the bar's being arranged: BarEditor.qml;
    // and above the wallpaper switcher, which covers the windows, seen but taking no clicks)
    WlrLayershell.layer: Config.barArranging || Config.wallpaperSwitching ? WlrLayer.Overlay : WlrLayer.Top
    exclusionMode: ExclusionMode.Normal
    // (floating: the gap again below it, so windows keep clear of it too)
    exclusiveZone: Math.round((edgeDepth + floatGap) * zoneReveal)
    mask: Config.wallpaperSwitching ? noInput : barInput
    readonly property Region barInput: Region { item: hitArea; Region { item: scrollGrip } }
    readonly property Region noInput: Region {}

    // ---- Auto-hide state ---------------------------------------------------
    property bool filled: false          // one window fills the workspace (from Hyprland)
    // The pointer is on the bar: on an empty part of it (hitArea, which also catches the thin
    // strip while the bar's hidden) or on anything in it. (hitArea alone went false over the
    // bar's own buttons, which take the hover themselves, and the bar's shadow vanished there)
    readonly property bool hovered: hover.hovered || overItems.hovered
    Timer { id: holdTimer; interval: bar.holdMs }        // shown after fill / workspace switch
    Timer { id: hoverTimer; interval: 700 }              // lingers a moment after the pointer leaves
    onHoveredChanged: {
        if (!hovered) hoverTimer.restart();
        if (hovered) { settleOut.stop(); if (!settled) settleIn.restart(); }
        else { settleIn.stop(); if (settled) settleOut.restart(); }
    }

    // Reserved space follows the "held" state; hover only slides the bar over the window
    // Auto-hide only applies when it's switched on in Settings
    readonly property bool autoHiding: Config.s.barAutoHide
    // Reserved space follows the bar: while auto-hiding, windows get the whole screen, and when
    // the bar slides in they're pushed aside to make room (and grow back when it leaves)
    property real zoneReveal: reveal
    property real reveal: !movingOut && (!autoHiding || holdTimer.running || hovered || hoverTimer.running || popoutHere || trayMenuWin.visible || Config.barArranging || Config.wallpaperSwitching) ? 1 : 0
    Behavior on zoneReveal { NumberAnimation { duration: Config.ms(bar.slideMs); easing.type: Easing.InOutCubic } }
    // (quicker out when it's moving to another edge)
    Behavior on reveal { NumberAnimation { duration: Config.ms(bar.movingOut ? 300 : bar.slideMs); easing.type: Easing.InOutCubic } }

    // Going into and out of being arranged (Config.barArranging), eased rather than switched:
    // 0 … 1, the outlines and grippers fading in and opening up, the background going solid,
    // the window's title fading to "Window" halfway (arrangeShown). What the line is fitted
    // by goes straight to where it's heading (gripTarget), so nothing's fitted twice. Through
    // Config.ms: at once with Animations off and in game mode
    property real arrangeLook: Config.barArranging ? 1 : 0
    Behavior on arrangeLook { NumberAnimation { duration: Config.ms(260); easing.type: Easing.InOutCubic } }
    readonly property bool arrangeShown: arrangeLook > 0.5
    // (what changes halfway fades out to it and back in after: 1 at either end)
    readonly property real arrangeSwap: Math.min(1, Math.abs(arrangeLook - 0.5) * 2)
    readonly property bool arrangeMoving: arrangeLook > 0 && arrangeLook < 1

    function setFilled(value) {
        if (value && !filled) holdTimer.restart();
        filled = value;
    }
    function revealNow() { if (autoHiding) holdTimer.restart(); }
    function openPanel(name) {
        const button = ({ control: flameBtn, spaces: spacesBtn, notifications: bellBtn, session: powerBtn, windowmode: wsMode,
                          volume: volSeg, wifi: wifiSeg, clipboard: clipSeg, screenshot: shotSeg, keyboard: kbSeg, bluetooth: btSeg, battery: batSeg, gamemode: gameSeg, calendar: clockCap, more: moreBtn,
                          drink: drinkSeg, focus: focusSeg })[name];
        if (name === "more" && popouts) popouts.moreBar = bar;
        if (button) openPopout(name, button);
    }
    // Tray apps with no "activate" of their own: Ayatana app indicators (Steam and others)
    // only have a menu, so clicking them shows it, as KDE does. Found by their D-Bus paths,
    // whose last part is the item's id. Only the main bar asks (every bar would get the same
    // answer); they all read it from Config
    readonly property var indicatorIds: Config.trayIndicatorIds
    Process {
        id: indicatorQuery
        // (gdbus, from glib, rather than busctl, which only systemd has. It answers
        // (<['name/path', …]>,))
        command: ["gdbus", "call", "--session", "--dest", "org.kde.StatusNotifierWatcher", "--object-path", "/StatusNotifierWatcher",
                  "--method", "org.freedesktop.DBus.Properties.Get", "org.kde.StatusNotifierWatcher", "RegisteredStatusNotifierItems"]
        stdout: StdioCollector {
            onStreamFinished: {
                Config.trayIndicatorIds = (text.match(/'[^']*'/g) || []).map(x => x.slice(1, -1))
                    .filter(x => x.includes("/org/ayatana/NotificationItem/")).map(x => x.split("/").pop());
            }
        }
    }
    Timer { id: indicatorLater; interval: 800; running: bar.primary; onTriggered: { indicatorQuery.running = false; indicatorQuery.running = true; } }
    Connections { target: SystemTray.items; enabled: bar.primary; function onValuesChanged() { indicatorLater.restart(); } }

    // App tray menus (TrayMenu.qml), opened from a tray icon at its centre on the bar's inner edge
    TrayMenu { id: trayMenuWin; bar: bar }
    readonly property alias trayMenu: trayMenuWin      // (the tests)
    // Where a menu opened from one of the bar's items points from: the item's centre on the
    // screen, moved out to the bar's inner edge, where the menu's pointer meets it
    function menuAnchor(item) {
        // The item's centre in the bar's window, then on the screen (the bar's window sits
        // against its edge of the screen)
        const p = item.mapToItem(bar.contentItem, item.width / 2, item.height / 2);
        const sw = bar.screen ? bar.screen.width : 0, sh = bar.screen ? bar.screen.height : 0;
        let x = p.x + (bar.side === "right" ? sw - bar.width : 0);
        let y = p.y + (bar.side === "bottom" ? sh - bar.height : 0);
        if (bar.side === "top") y = bar.edgeDepth;
        else if (bar.side === "bottom") y = sh - bar.edgeDepth;
        else if (bar.side === "left") x = bar.edgeDepth;
        else x = sw - bar.edgeDepth;
        return Qt.point(x, y);
    }
    function openTrayMenu(menu, item) {
        const at = menuAnchor(item);
        trayMenuWin.openFor(menu, at.x, at.y);
    }
    // The Slate button's right-click menu: quick access to useful things. Slate's one menu
    // (DesktopMenu.qml), pointing at the button from just off the bar, as the bar's own does
    function openSlateMenu(item) {
        if (bar.popouts) bar.popouts.close();
        const at = menuAnchor(item);
        slateMenu.openFrom(at.x, at.y, bar.side, 14);
    }
    DesktopMenu {
        id: slateMenu
        screen: bar.screen
        readonly property var call: args => () => Config.slateCall(...args)
        items: [
            { label: "Settings", icon: 0xEB20, run: call(["settings", "open"]) },
            { label: "Appearance", icon: 0xEB01, run: call(["settings", "page", "appearance"]) },
            { label: "Next wallpaper", icon: 0xEB0A, run: call(["wallpaper", "next"]) },
            { separator: true },
            // (ticked while on, as the menus' other switches are)
            { label: "Do Not Disturb", icon: bar.notifs && bar.notifs.quiet ? 0xEA5E : 0, run: () => { if (bar.notifs) bar.notifs.setQuiet(!bar.notifs.quiet); } },
            { label: "Night Light", icon: Config.s.nightLight ? 0xEA5E : 0, run: call(["nightlight", "toggle"]) },
            { label: "Glass", icon: Config.glass ? 0xEA5E : 0, run: () => Config.toggleGlass() },
            { separator: true },
            { label: Updates.available ? "Update to " + Updates.latest : "Check for updates", icon: 0xEA96, run: call(["settings", "page", "updates"]) },
            { label: "Restart Slate", icon: 0xEB13, run: () => Config.restartSlate() },
            { label: "Show the welcome", icon: 0xEF4C, run: call(["welcome", "open"]) },
            { separator: true },
            { label: "Session", icon: 0xEB0D, submenu: [
                { label: "Lock screen", icon: 0xEAE2, run: call(["lock", "lock"]) },
                { label: "Log out…", icon: 0xEBA8, run: call(["power", "confirm", "logout"]) }] },
            { label: "About Slate", icon: 0xEAC5, run: call(["settings", "page", "about"]) }
        ]
    }
    function focusedBar() { return Config.barFor(Config.focusedScreen) || bar; }

    // ---- The keyboard (Accessibility; Super+Alt+B, again to leave) ----
    // The bar takes the keyboard and a ring goes round its first thing; the arrow keys and Tab
    // move it along, Enter or Space presses, Escape leaves. One item holds the keyboard and
    // takes every key (keyHolder), so Escape always works: the selection is a property, never
    // Qt's focus on the thing itself (that went missing, and the bar kept the keyboard with
    // nothing to take a key). Opening a panel from it ends it: the panel has the keyboard.
    property bool keyNav: false
    property Item keySeg: null              // the thing the ring is round
    property string keyAt: ""               // (the tests: the name of the thing selected)
    property var keyPath: []                // (the tests: the names selected, in turn)
    onKeySegChanged: if (keySeg) { keyAt = keySeg.name; keyPath = keyPath.concat([keySeg.name]).slice(-20); }
    // (the tests: the Screenshot button, which is the recording's indicator while recording)
    // (worked out when a test asks: shell.qml's state)
    function shotState() { return ({ shown: shotSeg.wanted && shotSeg.visible, label: shotSeg.label, recording: shotSeg.iconCode === 0xF692 }); }
    WlrLayershell.keyboardFocus: keyNav ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    // The things a key can stop on, in the order they're drawn along the bar
    function keyStops() {
        const out = [];
        const walk = it => {
            for (const c of it.children) {
                if (!c.visible) continue;
                if (c.keyStop === true) out.push(c);
                else walk(c);
            }
        };
        walk(left);
        const at = c => { const p = c.mapToItem(bar.contentItem, 0, 0); return bar.vert ? p.y : p.x; };
        return out.sort((a, b) => at(a) - at(b));
    }
    // (if no key reaches it at all, the keyboard goes back to the apps by itself: never left
    // holding the keyboard with nothing coming in. Once keys arrive, there's no time limit)
    property bool keysHeard: false
    Timer { id: keysNeverCame; interval: 10000; onTriggered: if (bar.keyNav && !bar.keysHeard) bar.stopKeys() }
    function startKeys() {
        keyPath = [];
        keysHeard = false;
        keysNeverCame.restart();
        keyNav = true;
        keySeg = null;
        Qt.callLater(() => { keySeg = keyStops()[0] || null; keyHolder.forceActiveFocus(); });
    }
    function stopKeys() { keyNav = false; keySeg = null; }
    function toggleKeys() { if (keyNav) stopKeys(); else startKeys(); }
    // (a switch or a menu: nothing took the keyboard, so the bar takes it back a moment after)
    Timer {
        id: keysAgain; interval: 150
        onTriggered: {
            if (bar.keySeg && !(bar.popouts && bar.popouts.engaged)) {
                if (bar.popouts) bar.popouts.fromKeys = false;
                bar.keyNav = true; keyHolder.forceActiveFocus();
            } else bar.stopKeys();
        }
    }
    Item {
        id: keyHolder
        focus: bar.keyNav
        // (a screen reader: what the ring is round)
        Accessible.role: Accessible.Button
        Accessible.name: bar.keyNav && bar.keySeg ? (bar.keySeg.tip !== "" ? bar.keySeg.tip : Config.textOf(bar.keySeg)) : ""
        Accessible.onPressAction: if (bar.keySeg) bar.keySeg.clicked()
        Keys.onPressed: e => {
            bar.keysHeard = true;
            const seg = bar.keySeg;
            const back = e.key === Qt.Key_Left || e.key === Qt.Key_Up || e.key === Qt.Key_Backtab;
            const on = e.key === Qt.Key_Right || e.key === Qt.Key_Down || e.key === Qt.Key_Tab;
            const stops = bar.keyStops();
            if (back || on) {
                const i = stops.indexOf(seg);
                bar.keySeg = stops[Math.max(0, Math.min(stops.length - 1, i < 0 ? 0 : i + (on ? 1 : -1)))] || null;
            } else if (e.key === Qt.Key_Home || e.key === Qt.Key_End) {
                bar.keySeg = stops[e.key === Qt.Key_Home ? 0 : stops.length - 1] || null;
            } else if (seg && (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space)) {
                if (bar.popouts) bar.popouts.fromKeys = true;     // (its first control chosen as it opens)
                seg.clicked();
                // (the keyboard to whatever it opened: let go of only once that has asked for it)
                bar.keyNav = false;
                keysAgain.restart();
            } else if (seg && (e.key === Qt.Key_Menu || (e.key === Qt.Key_F10 && (e.modifiers & Qt.ShiftModifier)))) {
                bar.stopKeys();
                seg.rightClicked();
            } else if (e.key === Qt.Key_Escape) {
                bar.stopKeys();
            }
            // (every key is taken while the bar has the keyboard: none fall through to nothing)
            e.accepted = true;
        }
    }
    // (the window given the keyboard: the holder has it, whatever Qt's focus did meanwhile)
    readonly property bool windowActive: contentItem.Window.active
    onWindowActiveChanged: if (windowActive && keyNav) keyHolder.forceActiveFocus()
    IpcHandler {
        target: "bar"
        enabled: bar.primary
        // Hyprland's notes and requests are for the focused screen's bar
        function setFilled(value: bool): void { bar.focusedBar().setFilled(value); }
        function reveal(): void { bar.focusedBar().revealNow(); }
        // Arranging the bar (Settings → Menu Bar → Edit layout):  slate ipc call bar edit start | done
        // (done, with menu item priority up: back to the arranging, as its Back does. It's what
        // Escape runs while the bar's arranged)
        function edit(what: string): void {
            if (what !== "start" && BarLayout.barPrioritising) BarLayout.barPrioritising = false;
            else Config.barArranging = what === "start";
        }
        // Open (or close) one of the bar's panels under its button, e.g.
        //   slate ipc call bar panel control
        // names: control, spaces, notifications, session, volume, wifi, clipboard, screenshot,
        // keyboard, bluetooth, battery, gamemode, calendar, windowmode, drink, focus, more
        function panel(name: string): void { bar.focusedBar().openPanel(name); }
        // The whole arrangement, read and set as JSON (the assistant's bar_arrange; see
        // BarLayout.barArrangement / barArrange)
        function arrangement(): string { return JSON.stringify(BarLayout.barArrangement()); }
        function arrange(spec: string): void { BarLayout.barArrange(JSON.parse(spec)); }
    }

    // Takes pointer input: the bar while shown, a thin strip at the top edge while hidden
    Item {
        id: hitArea
        readonly property real depth: bar.reveal > 0.01 ? bar.edgeDepth : 2    // a thin strip at the edge while hidden (floating: the gap too)
        width: bar.vert ? depth : parent.width
        height: bar.vert ? parent.height : depth
        x: bar.vert && bar.atRight ? parent.width - width : 0
        y: !bar.vert && bar.atBottom ? parent.height - height : 0
        HoverHandler { id: hover }
        // Right-click an empty part of the bar, a flexible space or the active window: the
        // bar's own menu. (Things on the bar keep their own right-clicks)
        ClickTap {
            id: barRightClick
            acceptedButtons: Qt.RightButton
            enabled: !Config.barArranging
            onTapped: at => {
                const w = hitArea.mapToItem(null, at.position.x, at.position.y);
                // (by where it is along the line: the things on it take the pointer across the
                // bar's whole depth)
                const p = bar.lineAt(w);
                const under = left.childAt(p.x, p.y);
                if (under && under.isBox) {
                    const q = under.row.mapFromItem(left, p.x, p.y), cell = under.row.childAt(q.x, q.y);
                    if (cell !== winTitle && cell !== winIcon) return;
                }
                bar.openMenuFrom(w.x + bar.windowX, w.y + bar.windowY)
            }
        }
    }
    // Where the bar takes the pointer, in its screen's own coordinates, for Config.barRects
    readonly property rect inputRect: Qt.rect(windowX + hitArea.x, windowY + hitArea.y, hitArea.width, hitArea.height)
    onInputRectChanged: if (screen) Config.setBarRect(screen.name, inputRect)
    onScreenChanged: if (screen) Config.setBarRect(screen.name, inputRect)
    // (this window's corner within its screen: it sits against its edge)
    readonly property real windowX: bar.screen && bar.side === "right" ? bar.screen.width - bar.width : 0
    readonly property real windowY: bar.screen && bar.side === "bottom" ? bar.screen.height - bar.height : 0
    DesktopMenu {
        id: barMenu
        screen: bar.screen
        items: [
            { label: "Auto-hide", icon: Config.s.barAutoHide ? 0xEA5E : 0, run: () => Config.s.barAutoHide = !Config.s.barAutoHide },
            { label: "Position", icon: 0xF22F, submenu: Config.edgeMenu(Config.barEdge, e => Config.moveBar(e)) },
            { label: "Clock", icon: 0xEA70, submenu: Config.choiceMenu("barClockFormat", [["12h", "12-hour"], ["24h", "24-hour"]], "12h")
                .concat([{ separator: true }, Config.tickItem("Seconds", "barClockSeconds")]) },
            { label: "Edit layout", icon: 0xEB04, run: () => Config.barArranging = true },
            { separator: true },
            { label: "Menu Bar settings", icon: 0xEB20, run: () => Config.slateCall("settings", "page", "bar") }
        ]
    }
    property alias menu: barMenu
    // The workspace dots, for the test hook: how many are in view, the first, and the one in use
    // (and the tray: icons made and measured since Slate started, so a test can tell an icon
    // that was kept from one made again)
    property var trayTest: ({ made: 0, measured: 0 })
    // (worked out when a test asks: shell.qml's state)
    // (tests) The Control Center button's icon: 0 for Slate's mark, else the glyph drawn
    function controlIcon() { return flameBtn.chosen; }
    function dotsState() { return wsRow ? { shown: wsRow.shown, count: wsRow.count, first: wsRow.first,
                                              firstWanted: wsRow.firstWanted, active: wsRow.activeIndex, width: wsRow.width,
                                              names: wsRow.spaces.map(w => Config.workspaceLabelOf(w)),
                                              occupied: Hyprland.workspaces.values.filter(w => w.id > 0 && wsRow.occupied(w)).map(w => w.id) } : null; }
    // (and the bell's unread count beside it, "" for none)
    readonly property string bellText: bellBtn.label

    // ---- The active window's icon and title, cross-faded as the window changes -------------
    SequentialAnimation {
        id: titleSwap
        NumberAnimation { target: bar; property: "titleFade"; to: 0; duration: Config.ms(90); easing.type: Easing.InQuad }
        ScriptAction { script: if (!Config.isNova(ToplevelManager.activeToplevel)) bar.shownTop = ToplevelManager.activeToplevel }
        NumberAnimation { target: bar; property: "titleFade"; to: 1; duration: Config.ms(140); easing.type: Easing.OutQuad }
    }
    // The window whose icon and title the bar shows: the focused one, taken up at the middle of
    // the same cross-fade, so going from one window to another fades the old out and the new
    // in. (A window changing its own title just changes: some do every second.) Nova's window
    // isn't one of yours (Config.isNova): with it in front, the bar keeps the window it showed
    property var shownTop: null
    Connections {
        target: ToplevelManager
        Component.onCompleted: if (!Config.isNova(ToplevelManager.activeToplevel)) bar.shownTop = ToplevelManager.activeToplevel
        function onActiveToplevelChanged() {
            const t = ToplevelManager.activeToplevel;
            if (t !== bar.shownTop && !Config.isNova(t)) titleSwap.restart();
        }
    }

    // ---- Room along the line (the flexible spaces, and how long a title may be) ------------
    readonly property real lineFull: Math.max(0, (vert ? content.height : content.width) - 2 * sidePadding - 2 * floatGap)
    readonly property real lineLength: Math.max(0, lineFull - squeeze - lineFull * BarLayout.barPreview)
    // Tried shorter while it's arranged (BarLayout.barPreview, "Try it shorter"): the shorter line
    // sits in the middle of the edge, half of what it gives up at each end, gliding there
    property real previewShift: lineFull * BarLayout.barPreview / 2
    Behavior on previewShift { NumberAnimation { duration: Config.ms(240); easing.type: Easing.OutCubic } }
    // (tests: where the line's room starts and ends along the bar, and the bar's length)
    // (worked out when a test asks: shell.qml's state)
    function lineSpan() { return ({ preview: BarLayout.barPreview, start: sidePadding + previewShift,
                                      end: sidePadding + previewShift + lineLength, length: vert ? content.height : content.width }); }
    // (tests, and the arranging panel's narrow preview: the line made this much shorter)
    property real squeeze: 0

    // ---- Arranged, and too long to show whole: it scrolls ----------------------------------------
    // While the bar's arranged nothing is slimmed or tucked, everything has its text and every
    // container its gripper, so what's on it can be longer than the bar. The line then slides
    // along inside the bar: by the thick handle under it (only there when it's needed), by the
    // wheel over the bar, and by itself as something's carried to either end. From the
    // beginning each time arranging starts.
    readonly property real lineNatural: vert ? left.height : left.width
    readonly property real scrollMax: BarLayout.barShowAll ? Math.max(0, Math.ceil(lineNatural - lineLength)) : 0
    property real scroll: 0
    onScrollMaxChanged: scroll = Math.max(0, Math.min(scrollMax, scroll))
    function scrollBy(d) { scroll = Math.max(0, Math.min(scrollMax, scroll + d)); }
    Connections { target: BarLayout; function onBarShowAllChanged() { bar.scroll = 0; } }

    // ---- When it doesn't all fit: slimming (docs/ARCHITECTURE.md, "When the bar's contents don't fit") ----
    // The line gives up the cheapest things first, each only if it still doesn't fit after the
    // one before: the window's title goes (its icon stays; before that it has already
    // shortened, and the flexible spaces have closed up), then the text beside icons, longest
    // first, then the clock's date, then its seconds. Nothing's lost that a hover or a click
    // doesn't bring back. `gives` is what's been given up, in that order.
    //
    // Worked out by trying: with nothing given up, then one thing, then two…, laying the line
    // out afresh each time (all in one go, so none of it is drawn) until it fits. Something
    // given up comes back only when there'd be `slimMargin` to spare with it back, so a line
    // that only just fits doesn't have things coming and going. Not while the bar's being
    // arranged: everything's there then, to be picked up.
    property var gives: []
    // ...and when slimming isn't enough, things leave the bar for More, one at a time, in the
    // order they're least minded (BarLayout.barOverflowDefault; some stay whatever happens), and
    // come back in the reverse order. What's in More now, in that order:
    property var overflowed: []
    property bool fitting: false
    property bool slimTitle: false
    property int slimClock: 0                 // 1: no date; 2: no seconds either
    readonly property real slimMargin: 28
    readonly property real titleLeast: 44     // a title shorter than this isn't worth its room
    function slimPlan() {
        const plan = [];
        if (BarLayout.barShowAll) return plan;
        if (Config.s.barShowTitle && winTitle.shell && titleText.text !== "") plan.push("title");
        if (!vert) {
            const texts = [];
            for (const id in left.things) {
                const t = left.things[id];
                if (t.shell && t.wanted && t.plain && t.label !== "") texts.push({ id: id, w: t.labelLength });
            }
            texts.sort((a, b) => b.w - a.w || (a.id < b.id ? -1 : 1));
            for (const t of texts) plan.push("text:" + t.id);
        }
        if (clockCap.shell && clockCap.wanted) {
            if (Config.s.barClockDate) plan.push("clock:date");
            if (Config.s.barClockSeconds) plan.push("clock:seconds");
        }
        // ...then the containers set to collapse when needed tuck away, one at a time: the one
        // holding what's minded least first (BarLayout.barOverflowRank)
        const boxes = [];
        for (const c of left.children) {
            if (!c.isBox || c.collapse !== "needed" || c.cells.indexOf(moreBtn) >= 0) continue;     // (More is never tucked away)
            const shown = c.cells.filter(x => x.wanted);
            if (shown.length >= 2) boxes.push({ at: c.index, rank: Math.min(...shown.map(x => BarLayout.barOverflowRank(x.name))) });
        }
        boxes.sort((a, b) => a.rank - b.rank || a.at - b.at);
        for (const b of boxes) plan.push("tuck:" + b.at);
        // ...and then things leave for More (none from a collapsed container you've opened: it's
        // what you asked to see, and the rest make room for it)
        for (const id of BarLayout.barOverflowOrder) {
            const t = left.things[id];
            if (!t || !t.shell || BarLayout.barStays(id) || (t.shell.tuck && t.shell.expanded)) continue;
            if (id === "windowtitle" ? (Config.s.barShowTitle && titleText.text !== "") : t.wanted) plan.push("over:" + id);
        }
        return plan;
    }
    function slimApply(given) {
        slimTitle = given.indexOf("title") >= 0;
        slimClock = given.indexOf("clock:seconds") >= 0 ? 2 : given.indexOf("clock:date") >= 0 ? 1 : 0;
        overflowed = given.filter(g => g.indexOf("over:") === 0).map(g => g.slice(5));
        for (const id in left.things) {
            left.things[id].slimText = given.indexOf("text:" + id) >= 0;
            left.things[id].overflowed = given.indexOf("over:" + id) >= 0;
        }
        for (const c of left.children) if (c.isBox) c.needTuck = given.indexOf("tuck:" + c.index) >= 0;
        // (laid out now, not when the next frame is drawn: its length is about to be read)
        for (const c of left.children) if (c.isBox) c.relayout();
        left.forceLayout();
    }
    // How much too long the line is as it stands (below 0: that much to spare), allowing the
    // title, where it shows, the least room worth having
    // (by the lengths things will have once settled: a container opening or closing is eased)
    // (tests: a container's collapse button clicked, and which containers are open)
    function testOpenBox(at, open) { for (const c of left.children) if (c.isBox && c.index === at) { c.expanded = open; if (!open) return; } }
    function openBoxes() { const out = []; for (const c of left.children) if (c.isBox && c.tuck && c.expanded) out.push(c.index); return out; }
    function slimOver() {
        let sum = 0, n = 0;
        for (const c of left.children) {
            if (!c.visible) continue;
            if (c.isSpace) { n++; if (Config.barArranging) sum += spaceLeast; continue; }
            const len = c.isBox ? c.settledLength : (vert ? c.height : c.width);
            if (c.isBox || len > 0) { n++; sum += len; }
        }
        const title = winTitle.wanted && winTitle.shell && !winTitle.shell.tuck;
        return sum + gap * Math.max(0, n - 1) + (title ? titleLeast : 0) - lineLength;
    }
    function fit() {
        if (fitting) return;
        fitting = true;
        const plan = slimPlan();
        let fits = -1, roomy = -1;
        for (let k = 0; k <= plan.length && roomy < 0; k++) {
            slimApply(plan.slice(0, k));
            const over = slimOver();
            if (fits < 0 && over <= 0) fits = k;
            if (over <= -slimMargin) roomy = k;
        }
        if (fits < 0) fits = plan.length;
        if (roomy < 0) roomy = plan.length;
        // (as few as fit; one already given up stays so unless there's room to spare without it)
        const k = Math.max(fits, Math.min(roomy, gives.length));
        slimApply(plan.slice(0, k));
        gives = plan.slice(0, k);
        fitting = false;
        // (one that no longer collapses is closed, ready for the next time it does)
        for (const c of left.children) if (c.isBox && !c.tuck) c.expanded = false;
    }
    Timer { id: fitLater; interval: 40; onTriggered: bar.fit() }
    onLineLengthChanged: fitLater.restart()
    onLineFixedChanged: if (!fitting) fitLater.restart()
    Connections {
        target: Config
        function onBarArrangingChanged() { fitLater.restart(); }
    }
    Connections {
        target: BarLayout
        function onBarPreviewChanged() { fitLater.restart(); }
        function onBarOverflowOrderChanged() { fitLater.restart(); }
        function onBarStayChanged() { fitLater.restart(); }
    }

    // What's on the line besides the window's title: how much room the fixed things take
    // (the title's own container counted without the title), and how many things there are
    // (flexible spaces included). The line (a Grid) leaves a gap between every two things it
    // shows and passes over anything with no size; a flexible space always keeps a sliver of
    // size, so it always has its two. (The title's size isn't read here: how long it may be
    // depends on this)
    readonly property real lineOthers: {
        let sum = 0;
        for (const c of left.children)
            if (c.visible && !c.isSpace) sum += c.isBox && c.stretchyCell ? c.fixedLength : (vert ? c.height : c.width);
        return sum;
    }
    readonly property int lineOthersCount: {
        let n = 0;
        for (const c of left.children)
            if (c.visible && (c.isSpace || c.isBox || (vert ? c.height : c.width) > 0)) n++;
        return n;
    }
    readonly property int lineSpaces: { let n = 0; for (const c of left.children) if (c.isSpace && c.visible) n++; return n; }
    // While it's arranged a flexible space is kept wide enough to pick up, however little room
    // there is: so then the spaces take that much before the title has its room (and
    // slimming, tried shorter, counts them so: slimOver), or the line runs past its end
    readonly property real spaceLeast: 26
    readonly property real spacesLeast: Config.barArranging ? spaceLeast * lineSpaces : 0
    // What the title could have: everything the others don't need, a gap between each two
    readonly property real lineFixed: lineOthers + gap * Math.max(0, lineOthersCount - 1)
    // What each flexible space gets: an equal share of what's left once the title has its own
    readonly property real flex: {
        if (lineSpaces === 0) return 0;
        // (by the title's length as it's drawn, eased as it changes going into or out of
        // arranging, so the spaces either side ease with it)
        const title = winTitle.visible ? winTitle.length - winTitle.pad : 0;
        return Math.max(0, (lineLength - lineFixed - title) / lineSpaces);
    }
    // The cross-fade between the window's title and a description of what the pointer's over
    property real titleFade: 1

    // The scroll handle: thicker than Slate's usual scrollbar (sideways scrolling is harder to
    // do), in the accent, with no track. Just off the bar, on its inner side
    Item {
        id: scrollGrip
        // Only while the bar's being arranged, and only then has it any size: it's part of what
        // takes the pointer (the window's mask), and left its full size while out of sight it
        // swallowed every click in a strip just under the bar, where a floating window's title
        // sits when the window is pushed up against the bar
        // (and only once the bar has eased into arranging: measured while it eases, the line
        // ran over for a moment, and the handle flickered in and out under the bar)
        visible: Config.barArranging && bar.arrangeLook >= 1 && bar.scrollMax > 0
        readonly property real thick: 14                    // (its hit area: the handle's drawn slimmer within it)
        readonly property real travel: Math.max(1, bar.lineLength - handle.length)
        x: bar.vert ? (bar.atRight ? bar.width - bar.edgeDepth - thick - 2 : bar.edgeDepth + 2) : bar.sidePadding + bar.floatGap + bar.previewShift
        y: bar.vert ? bar.sidePadding + bar.floatGap + bar.previewShift : (bar.atBottom ? bar.height - bar.edgeDepth - thick - 2 : bar.edgeDepth + 2)
        width: !visible ? 0 : bar.vert ? thick : bar.lineLength
        height: !visible ? 0 : bar.vert ? bar.lineLength : thick
        Rectangle {
            id: handle
            readonly property real length: Math.max(64, bar.lineLength * bar.lineLength / Math.max(1, bar.lineNatural))
            readonly property real at: scrollGrip.travel * (bar.scrollMax > 0 ? bar.scroll / bar.scrollMax : 0)
            readonly property real across: gripHover.hovered || gripDrag.pressed ? 10 : 8
            x: bar.vert ? (scrollGrip.thick - across) / 2 : at
            y: bar.vert ? at : (scrollGrip.thick - across) / 2
            width: bar.vert ? across : length
            height: bar.vert ? length : across
            radius: Config.corner(across / 2)
            color: Config.accent
            opacity: gripHover.hovered || gripDrag.pressed ? 1 : 0.75
            Behavior on opacity { NumberAnimation { duration: Config.ms(100) } }
        }
        HoverHandler { id: gripHover }
        MouseArea {
            id: gripDrag
            anchors.fill: parent
            preventStealing: true
            property real grab: 0
            function to(m) {
                const a = (bar.vert ? m.y : m.x) - grab;
                bar.scroll = Math.max(0, Math.min(bar.scrollMax, a / scrollGrip.travel * bar.scrollMax));
            }
            onPressed: m => {
                const a = bar.vert ? m.y : m.x;
                // On the handle: keep the grab point; beside it: bring its middle here
                grab = a >= handle.at && a <= handle.at + handle.length ? a - handle.at : handle.length / 2;
                to(m);
            }
            onPositionChanged: m => { if (pressed) to(m); }
        }
    }

    // ---- Drawing -----------------------------------------------------------
    Item {
        id: content
        width: bar.vert ? bar.thickness : parent.width
        height: bar.vert ? parent.height : bar.thickness
        // Against the screen edge (the window's extra room, for the shadow, is on the inside)
        x: bar.vert && bar.atRight ? bar.shadowPad : 0
        y: !bar.vert && bar.atBottom ? bar.shadowPad : 0
        HoverHandler { id: overItems }
        // A press anywhere on the bar, any button, closes an open panel, unless what was pressed
        // opened a panel of its own (another, which has taken its place by then, or this one
        // closed by its own button): as a press anywhere else outside it does. Only watches: the
        // press still goes on to what's under it
        // (on top of everything on the bar: a press taken by a button under it is offered to
        // this first, as the label's watcher is, Reach)
        Item {
            anchors.fill: parent
            z: 1000
            PointHandler {
                acceptedButtons: Qt.AllButtons
                onActiveChanged: if (active) bar.pressStarted(); else bar.pressEnded()
            }
        }
        // Hides by sliding off its screen edge
        transform: Translate {
            x: bar.vert ? (bar.atRight ? 1 : -1) * bar.thickness * (1 - bar.reveal) : 0
            y: bar.vert ? 0 : (bar.atBottom ? 1 : -1) * bar.thickness * (1 - bar.reveal)
        }

        // The bar's shape (band and curved corners), casting a shadow on hover or while a panel
        // is open: Slate's own (Shadow.qml), following the band and its flared corners, with
        // the bar's shape cut out of it so nothing shows through with glass. The shape is the
        // whole strip (band and the corners' depth) less the desktop's rounded rectangle
        Item {
            anchors.fill: parent
            Shadow {
                readonly property real far: 8000
                readonly property real r: Config.s.roundedScreenCorners ? bar.cornerRadius : 0
                visible: Config.shadowsOn && opacity > 0.01 && !bar.floating
                opacity: bar.shadow
                // (kept fainter than where Hyprland starts blurring behind the bar, which is
                // lower when the bar's background is made clearer)
                // (only with the bar's blur on: without it there's nothing to keep under)
                strength: Config.barShadowShare
                radius: 0
                // Cast by the band's inner edge alone, as if it carried on past the screen's
                // sides, reaching the distance further away from it: the flared corners curve
                // down into the screen's sides, and a shadow cast by the whole shape wrapped round
                // their ends and curled back in. This way it tucks under the curves and fades
                // out where they meet the screen's edge (they still keep it from under themselves).
                // Moved by the distance the way every shadow is (Shadow.qml): only the part along
                // the edge's own way shows, a straight edge moved along itself looks the same
                castNormal: bar.vert ? Qt.point(bar.atRight ? -1 : 1, 0) : Qt.point(0, bar.atBottom ? -1 : 1)
                castLine: bar.vert ? (bar.atRight ? bar.bgX : bar.barHeight) : (bar.atBottom ? bar.bgY : bar.barHeight)
                holeRadius: r
                hole: bar.vert
                    ? (bar.atRight ? Qt.rect(-far, 0, far + bar.cornerRadius, height) : Qt.rect(bar.barHeight, 0, far, height))
                    : (bar.atBottom ? Qt.rect(0, -far, width, far + bar.cornerRadius) : Qt.rect(0, bar.barHeight, width, far))
            }
            Rectangle {
                id: bg
                // (floating: in from the screen's edges along it too, and rounded all round, a
                // little rounder than the containers on it: truly concentric, 12.5, read as much
                // rounder than them)
                width: bar.vert ? bar.barHeight : parent.width - 2 * bar.floatGap
                height: bar.vert ? parent.height - 2 * bar.floatGap : bar.barHeight
                x: bar.vert ? bar.bgX : bar.floatGap
                y: bar.vert ? bar.floatGap : bar.bgY
                readonly property real r: bar.floating ? Config.corner(bar.capsuleRadius + 2) : 0
                radius: r
                // (floating, with a panel at one of its ends: that end's inner corner squares off
                // as the panel slides out under it, so they meet as one shape (rounded, the bar
                // curved away and left a notch over the panel's corner), and rounds again as it
                // slides back. In step with the panel's own slide, Popouts' fade: squared at once,
                // the corner and its shadow showed before the panel had come out)
                readonly property real out: bar.floating && !!bar.popouts && bar.popouts.screen === bar.screen ? bar.popouts.fade : 0
                readonly property real rStart: bar.popouts && bar.popouts.atScreenStart ? r * (1 - out) : r
                readonly property real rEnd: bar.popouts && bar.popouts.atScreenEnd ? r * (1 - out) : r
                readonly property bool topBar: !bar.vert && !bar.atBottom
                topLeftRadius: bar.atBottom || bar.atRight ? rStart : r
                topRightRadius: bar.atBottom ? rEnd : bar.vert && !bar.atRight ? rStart : r
                bottomLeftRadius: topBar ? rStart : bar.atRight ? rEnd : r
                bottomRightRadius: topBar || (bar.vert && !bar.atRight) ? rEnd : r
                color: bar.barBackground
                // Floating: Slate's shadow all round it (the attached bar's is cast by its inner
                // edge alone, above)
                Shadow {
                    visible: bar.floating && Config.shadowsOn && opacity > 0.01
                    opacity: bar.shadow
                    strength: Config.barShadowShare
                    // (corner by corner, as the bar's: square over an end panel, so the bar's
                    // shadow and the panel's meet with no gap between them)
                    topLeftRadius: bg.topLeftRadius; topRightRadius: bg.topRightRadius
                    bottomLeftRadius: bg.bottomLeftRadius; bottomRightRadius: bg.bottomRightRadius
                }
                // Clicking an empty part of the bar closes any open panel
                // (by where it is along the line: above or below a thing is the thing)
                MouseArea {
                    anchors.fill: parent
                    onClicked: m => {
                        const p = bar.lineAt(mapToItem(null, m.x, m.y));
                        const c = left.childAt(p.x, p.y);
                        const onItem = left.contains(p) && c !== null && !c.isSpace && !c.isFixed;       // (a space, flexible or fixed, is empty bar)
                        if (!onItem && bar.popouts) bar.popouts.close();
                    }
                }
            }

            // Concave corners that flare from the bar into the screen edges
            Repeater {
                model: 2
                Item {
                    id: corner
                    required property int index
                    width: bar.cornerRadius; height: bar.cornerRadius
                    // At the bar's two ends, on its inner side; the shape is drawn for the top
                    // bar's left end and mirrored for the others
                    x: bar.vert ? (bar.atRight ? 0 : bar.barHeight) : (index === 0 ? 0 : parent.width - width)
                    y: bar.vert ? (index === 0 ? 0 : parent.height - height) : (bar.atBottom ? 0 : bar.barHeight)
                    visible: Config.s.roundedScreenCorners && !bar.floating
                    // A see-through bar with its blur off shows the wallpaper through it, being over
                    // the strip kept for it; its corners hang over where windows go, and showed the
                    // window under them instead, another colour. So they show the wallpaper too:
                    // their piece of it, drawn here under the bar's colour, as the band has it
                    readonly property bool wallBehind: Config.barSeeThrough && !Config.s.barBlur && Config.wallpaper !== ""
                    // (where it is on the screen: in the bar's window, and the window at its edge)
                    readonly property point onScreen: {
                        [bar.width, bar.height, x, y, bar.screen];
                        const p = corner.mapToItem(bar.contentItem, 0, 0);
                        return Qt.point(p.x + (bar.atRight && bar.screen ? bar.screen.width - bar.width : 0),
                                        p.y + (bar.atBottom && bar.screen ? bar.screen.height - bar.height : 0));
                    }
                    Item {
                        anchors.fill: parent
                        visible: corner.wallBehind
                        layer.enabled: visible
                        layer.effect: MultiEffect { maskEnabled: true; maskSource: cornerMask; maskThresholdMin: 0.5; maskSpreadAtMin: 1 }
                        WallpaperFill {
                            x: -corner.onScreen.x; y: -corner.onScreen.y
                            width: bar.screen ? bar.screen.width : 0
                            height: bar.screen ? bar.screen.height : 0
                            path: corner.wallBehind ? Config.wallpaper : ""
                            pixelRatio: bar.screen ? (bar.screen.devicePixelRatio || 1) : 1
                        }
                    }
                    Item {
                        id: cornerMask
                        anchors.fill: parent
                        visible: false
                        layer.enabled: corner.wallBehind
                        CornerShape { colour: "white"; at: corner.index }
                    }
                    CornerShape { colour: bar.barBackground; at: corner.index }
                }
            }
        }
        // (Rounded screen corners: ScreenCorners.qml draws all four, over the bar)

        // ---- The line of things along the bar ------------------------------
        // One line, in the order BarLayout.barLayout gives (Settings → Menu Bar): containers, the
        // window's title and flexible spaces, which share whatever room is left.
        // Everything on the bar is written out once below, as it always was; arrange() only
        // decides which of them are on the line and in what order, by handing each to the line
        // in turn (anything not in the arrangement waits, unseen, in `parked`). So the bar
        // looks exactly as it did: Slate's own arrangement is the old left group, the title,
        // one flexible space, and the old right group.
        Component { id: boxComp; Container {} }
        // Where something being dragged would land: one of these sits before each thing on the
        // line and in each container while the bar's being arranged, with no size (the line
        // passes over it) until it's the place aimed at, when it opens to the size of what's
        // carried and the rest part for it
        Component {
            id: slotComp
            Item {
                readonly property bool isSlot: true
                property int to: -1             // the thing on the line it's before (or the container it's in)
                property int slot: -1           // in a container: the item it's before; -1: on the line
                readonly property bool open: !!arranger.gap && arranger.gap.to === to && arranger.gap.slot === slot
                property real len: open ? arranger.gap.len : 0
                Behavior on len { NumberAnimation { duration: Config.ms(120); easing.type: Easing.OutCubic } }
                width: bar.vert ? (len > 0.5 ? bar.capsuleHeight : 0) : len
                height: bar.vert ? len : (len > 0.5 ? bar.capsuleHeight : 0)
                Rectangle {
                    anchors { fill: parent; margins: 2 }
                    visible: parent.len > 6
                    radius: Config.corner(Math.max(0, bar.capsuleRadius - 2))
                    color: Qt.rgba(bar.accent.r, bar.accent.g, bar.accent.b, 0.14)
                    Dashes { colour: Qt.rgba(bar.accent.r, bar.accent.g, bar.accent.b, 0.6) }
                }
            }
        }
        Component { id: sepComp; Separator {} }
        // A flexible space: nothing but room on the ordinary bar. While arranging, an outlined
        // gap wide enough to pick up, with arrows in it
        Component {
            id: flexSpace
            Item {
                id: sp
                readonly property bool isSpace: true
                property int index: -1
                property bool carried: false    // being dragged: off the line till it lands
                visible: !carried
                // (opening up to a size to pick up, and its outline fading in, as arranging starts)
                readonly property real len: Math.max(0.01, bar.spaceLeast * bar.arrangeLook, bar.flex)
                width: bar.vert ? (bar.arrangeLook > 0 ? bar.capsuleHeight : 1) : len
                height: bar.vert ? len : (bar.arrangeLook > 0 ? bar.capsuleHeight : 1)
                Rectangle {
                    visible: bar.arrangeLook > 0
                    opacity: bar.arrangeLook
                    anchors.fill: parent
                    radius: Config.corner(bar.capsuleRadius)
                    readonly property bool picked: BarLayout.barSelected === sp.index
                    color: picked ? Qt.rgba(bar.accent.r, bar.accent.g, bar.accent.b, 0.18) : "transparent"
                    PickDashes { picked: parent.picked }
                    Text {
                        anchors.centerIn: parent
                        text: Config.glyph(bar.vert ? 0xEB5B : 0xEB59)
                        color: bar.dimTextColor
                        font.family: bar.iconFont; font.pixelSize: 14
                    }
                }
            }
        }
        // A fixed space: room of a set size, whatever else is on the bar ("fixed:<n>px", or <n>% of
        // the screen's width, its height on a side bar). While arranging, outlined like the
        // flexible space, with its own icon. It counts as fixed room, like a container, so the
        // flexible spaces and the title share what's left
        Component {
            id: fixedSpace
            Item {
                id: fx
                readonly property bool isFixed: true
                property int index: -1
                property string spec: ""
                property bool carried: false    // being dragged: off the line till it lands
                visible: !carried
                readonly property var size: BarLayout.barFixed(spec) || { n: 0, unit: "px" }
                readonly property real screenLength: bar.screen ? (bar.vert ? bar.screen.height : bar.screen.width) : 0
                readonly property real len: Math.max(1, size.unit === "%" ? screenLength * size.n / 100 : size.n)
                width: bar.vert ? bar.capsuleHeight : len
                height: bar.vert ? len : bar.capsuleHeight
                Rectangle {
                    visible: bar.arrangeLook > 0
                    opacity: bar.arrangeLook
                    anchors.fill: parent
                    radius: Config.corner(bar.capsuleRadius)
                    readonly property bool picked: BarLayout.barSelected === fx.index
                    color: picked ? Qt.rgba(bar.accent.r, bar.accent.g, bar.accent.b, 0.18) : "transparent"
                    PickDashes { picked: parent.picked }
                    Text {
                        visible: fx.len >= 18
                        anchors.centerIn: parent
                        text: Config.glyph(bar.vert ? 0xEF55 : 0xEF54)
                        color: bar.dimTextColor
                        font.family: bar.iconFont; font.pixelSize: 14
                    }
                }
            }
        }
        BarLine {
            id: left
            opacity: bar.dimmed ? 0.4 : 1
            Behavior on opacity { NumberAnimation { duration: Config.ms(200) } }
            spacing: bar.gap
            horizontalItemAlignment: Grid.AlignHCenter
            verticalItemAlignment: Grid.AlignVCenter
            // (slid along by bar.scroll while the bar's arranged and too long to show whole)
            x: bar.vert ? bar.bgX + (bar.barHeight - bar.capsuleHeight) / 2 : bar.sidePadding + bar.floatGap + bar.previewShift - bar.scroll
            y: bar.vert ? bar.sidePadding + bar.floatGap + bar.previewShift - bar.scroll : bar.bgY + (bar.barHeight - bar.capsuleHeight) / 2

            // Everything that can go in a container, by its name in the arrangement
            readonly property var things: ({
                control: flameBtn, apps: appsBtn, spaces: spacesBtn, nova: novaBtn, windowmode: wsMode, workspaces: wsCap, workspacename: wsName,
                tray: trayCapsule, notifications: bellBtn, clipboard: clipSeg, screenshot: shotSeg, camera: camSeg, gamemode: gameSeg, drink: drinkSeg, focus: focusSeg,
                keyboard: kbSeg, bluetooth: btSeg, volume: volSeg, wifi: wifiSeg, battery: batSeg, clock: clockCap, power: powerBtn,
                windowicon: winIcon, windowtitle: winTitle, more: moreBtn })
            property var made: []              // the containers and flexible spaces made for this arrangement
            // Put the line in the order the arrangement gives: a container made for each of its
            // containers and handed its things, the title, a flexible space for each "space".
            // Things join the end of a line as they're handed over, so: everything off first
            // (anything the arrangement leaves out stays off, unseen), then each on in its turn
            // A moment after the change that asked for it, not in the same instant: something
            // that has just been switched back on (from the pool, by Defaults) and is moved to
            // another container before it has been drawn once keeps its room there and is never
            // drawn again
            function arrange() { placing.restart(); }
            property bool afresh: false
            Timer { id: placing; interval: 34; onTriggered: left.place() }
            // (shown again once the bar's own window has drawn two frames with them held, not
            // after a set time or the app's animation clock: under a heavy load, or while glass
            // remade the bar's window, those passed with nothing drawn, hidden and shown again
            // came to nothing, and a moved thing was still never drawn)
            QtObject {
                id: showing
                property int frames: 0
                property bool waiting: false
                function restart() { frames = 0; waiting = true; if (left.Window.window) left.Window.window.update(); }
                function release() { waiting = false; for (const name in left.things) left.things[name].held = false; arranger.shown(); }
            }
            Connections {
                target: left.Window.window
                enabled: showing.waiting
                function onFrameSwapped() { if (++showing.frames >= 2) showing.release(); else left.Window.window.update(); }
            }
            function place() {
                // Each thing goes straight from the container it was in to its new one, never by way
                // of somewhere unseen: one that went out of sight and came back in the same
                // instant was sometimes never drawn again. The old containers go once they're empty
                // And one that wasn't showing where it was (tucked away, say) and will show where
                // it's going stays unseen through the move, and shows a moment after it: shown and
                // moved in the same instant, it was never drawn either
                const old = made;
                arranger.laid();            // (a gap held open for a landing goes with the old places)
                // (so does one that was being carried, which is back on the line from here. And
                // all of them when the bar goes into or out of being arranged, or back to Slate's
                // own: should one ever have been left undrawn, that draws it again)
                for (const name in things) { const t = things[name]; t.name = name; t.held = afresh || t.carried || !t.visible || t.opacity < 1; t.carried = false; }
                // (where each one was: one that's showing and moves to another container is held a
                // moment after the move as well, as a drop into another container was sometimes left
                // with its room there and nothing drawn in it)
                const was = {};
                for (const name in things) was[name] = things[name].parent;
                afresh = false;
                showing.restart();
                // (each with its place in the arrangement, which is what a change is made by)
                let order = BarLayout.barLayout.map((entry, at) => ({ entry: entry, at: at }));
                // A left bar's title reads upwards, growing up from where it sits: where it's
                // followed by a flexible space (Slate's own arrangement), it goes after the
                // space instead, down by what comes next
                if (bar.vert && !bar.atRight) {
                    const t = order.findIndex(o => typeof o.entry !== "string" && o.entry.items.indexOf("windowtitle") >= 0);
                    if (t >= 0 && order[t + 1] && order[t + 1].entry === "space") { const o = order[t]; order[t] = order[t + 1]; order[t + 1] = o; }
                }
                const fresh = [];
                for (const o of order) {
                    const entry = o.entry;
                    fresh.push(slotComp.createObject(left, { to: o.at }));
                    if (entry === "space") fresh.push(flexSpace.createObject(left, { index: o.at }));
                    else if (BarLayout.barFixed(entry)) fresh.push(fixedSpace.createObject(left, { index: o.at, spec: entry }));
                    else {
                        const box = boxComp.createObject(left, { index: o.at, collapse: entry.collapse || "needed", tuckFrom: entry.tuckFrom || "end" });
                        if (entry.tuckIcon) box.tuckIcon = parseInt(entry.tuckIcon, 16) || 0xEC38;
                        box.fill(entry.items.map(id => things[id]).filter(t => !!t));
                        fresh.push(box);
                    }
                }
                fresh.push(slotComp.createObject(left, { to: BarLayout.barLayout.length }));
                made = fresh;
                for (const m of old) m.destroy();
                for (const name in things) if (things[name].parent !== was[name] && was[name] !== null) things[name].held = true;
                showing.restart();
                fitLater.restart();
            }
            Component.onCompleted: place()
            // (not laid again as arranging starts or ends: the places to land are there all
            // along, with no size until something's carried, so the bar eases into its arranging
            // look with nothing hidden and shown again, which flashed every thing on it)
            Connections { target: BarLayout; function onBarLayoutChanged() { left.arrange(); } function onBarRedraw() { left.afresh = true; left.arrange(); } }
            Connections { target: bar; function onVertChanged() { left.arrange(); } function onAtRightChanged() { left.arrange(); } }

        }

        // ---- Arranging: dragging things about on the bar itself (BarArranger.qml) ----
        BarArranger { id: arranger; win: bar; line: left; area: content }
        // ---- Everything that can go in a container ---------------------------------
        // Written out here, once each; arrange() hands each to its container on the line above
        // in its turn. Whatever isn't in the arrangement stays here, unseen. (All of them here, none
        // written straight onto the line: a thing taken off a showing line and put back in the
        // same breath kept its place and size but was never drawn again.)
        Item {
            id: parked
            visible: false
            // The focused window, as two things: its icon and its title. Each sits in a container
            // like the rest (together, in Slate's own arrangement). While the pointer's over
            // something on the bar, the title gives a description of that instead (cross-faded:
            // bar.titleFade) and the icon steps out
            Segment {
                id: winIcon
                hover: false
                // (and not for an app Slate found no icon for: an empty tile says nothing)
                wanted: Config.s.barShowTitleIcon && (bar.arrangeShown || (!!appTile.focusedTop && !appTile.noIcon))
                length: bar.capsuleHeight + 4
                Item {
                    id: appTile
                    anchors.centerIn: parent
                    width: bar.capsuleHeight; height: bar.capsuleHeight
                    opacity: bar.titleFade * bar.arrangeSwap
                    readonly property var focusedTop: bar.shownTop
                    readonly property var entry: Config.appEntry(Config.appIdOf(focusedTop))
                    readonly property string winKey: entry ? entry.id : Config.appIdOf(focusedTop)
                    // (while the bar's being arranged: Slate Settings' own icon, as a stand-in)
                    readonly property string key: bar.arrangeShown ? "slate-settings" : winKey
                    readonly property string path: Config.tilePath(key)
                    // The focused window came from a space: its tile takes the space's colour
                    // (the whole button, for icon styles with no tile behind the icon)
                    readonly property var space: bar.arrangeShown || !Config.s.spaceBarTint ? null
                        : Spaces.spaceById(Hyprland.activeToplevel ? Spaces.spaceOfAddress[Hyprland.activeToplevel.address] : "")
                    Rectangle {
                        anchors { fill: parent; margins: 2 }
                        radius: Config.corner(Math.max(0, bar.capsuleRadius - 2))
                        visible: !!appTile.space && !tilePlate.visible
                        color: appTile.space ? appTile.space.colour : "transparent"
                    }
                    readonly property int version: tileGen.version
                    // Drawn without an icon: appicon.py leaves "<tile>.placeholder" beside a tile
                    // it found no icon for, and takes it away once it finds one. Looked at again
                    // whenever the tile's drawn (version) or the icons change (tileVersion)
                    property bool noIcon: false
                    FileView {
                        id: placeholderMark
                        path: appTile.key ? appTile.path + ".placeholder" : ""
                        printErrors: false
                        onPathChanged: appTile.noIcon = false
                        onLoaded: appTile.noIcon = true
                        onLoadFailed: appTile.noIcon = false
                    }
                    function lookAgain() { if (placeholderMark.path !== "") placeholderMark.reload(); }
                    onVersionChanged: lookAgain()
                    Connections { target: Config; function onTileVersionChanged() { appTile.lookAgain(); } }
                    Image {
                        anchors { fill: parent; margins: 3 }
                        visible: appTile.key !== ""
                        source: appTile.key ? "file://" + appTile.path + "?v=" + appTile.version + "." + Config.tileVersion : ""
                        sourceSize: Qt.size(96, 96)
                        smooth: true
                        mipmap: true
                        layer.enabled: Config.iconTint > 0; layer.effect: IconTint {}
                        onStatusChanged: if (status === Image.Error) tileGen.missing()
                        // The tile behind, in the theme's colour (or the space's)
                        IconPlate {
                            id: tilePlate
                            anchors.fill: parent; z: -1
                            // (app: IconPlate's own, worked out from the tile image it sits behind)
                            color: appTile.space ? appTile.space.colour : Config.iconTileFor(app, Config.iconPlateColor)
                            shaded: !appTile.space && Config.iconTileShade(app) !== null
                            Behavior on color { ColorAnimation { duration: Config.ms(200) } }
                        }
                        IconGloss { amount: Config.barGlossAmount }            // glass: a sheen on the tile, as on the dock's icons
                    }
                    TileDrawer { id: tileGen; app: appTile.key; path: appTile.path }
                }
            }
            Segment {
                id: winTitle
                hover: false
                stretchy: true              // (it takes the room the rest of the line doesn't need)
                pad: 18
                wanted: Config.s.barShowTitle && ((BarLayout.barShowAll && bar.arrangeShown) || (titleText.text !== "" && !bar.slimTitle))
                // Room for the title: what the line has left once everything else on it has what
                // it needs (the gaps between them included). A long title stops there and fades
                // out rather than running under whatever comes next
                // (all it likes while the bar's arranged: the line scrolls then, if it has to)
                readonly property real room: BarLayout.barShowAll ? 100000 : Math.max(0, bar.lineLength - bar.lineFixed - bar.spacesLeast)
                length: (bar.vert ? titleBody.height : titleBody.width) + pad
                // Eased: from the window's title to "Window" and back as arranging starts and ends,
                // and from one title to the next, so the flexible spaces either side (worked out
                // from this length) and everything beyond them slide to their new places rather
                // than jump (bar.flex). Not while being dragged about, which follows the pointer
                Behavior on length {
                    enabled: Config.animate && (bar.arrangeMoving || !Config.barArranging)
                    NumberAnimation { id: titleSlide; duration: Config.ms(bar.arrangeMoving ? 130 : 220); easing.type: Easing.OutCubic }
                }
                // (a longer title is wider than its box until the box has grown to it: kept
                // inside, so it never runs under its neighbours on the way)
                clip: titleSlide.running
                // The title (turned to run down a side bar)
                Item {
                    id: titleBody
                    anchors.centerIn: parent
                    opacity: bar.titleFade * bar.arrangeSwap
                    width: bar.vert ? titleText.height : titleText.width
                    height: bar.vert ? titleText.width : titleText.height
                    Text {
                        id: titleText
                        anchors.centerIn: parent
                        rotation: bar.textRotation
                        width: Math.min(implicitWidth, bar.vert ? 320 : 560, winTitle.room)
                        // Too long for its room: the end fades away (drawn through fadeMask)
                        readonly property bool cut: implicitWidth > width + 0.5
                        layer.enabled: cut
                        // (thresholds set so the mask's soft edge fades the text, rather than
                        // cutting it off wherever the mask isn't fully clear)
                        layer.effect: MultiEffect { maskEnabled: true; maskSource: titleFade; maskThresholdMin: 0.5; maskSpreadAtMin: 1 }
                        // (while the bar's being arranged it just says what it is, to leave room)
                        textFormat: Text.PlainText        // never markup: the window's title is the app's (a web page's) to choose
                        text: bar.arrangeShown ? "Window" : bar.shownTop ? bar.shownTop.title : ""
                        color: bar.textColor
                        font.family: bar.fontFamily
                        font.pixelSize: Config.text(bar.fontSize)
                        font.weight: Font.Medium
                    }
                    // The title's fade: solid, then clear over its last 32 px (in the text's own
                    // direction, so it works turned down a side bar too)
                    Item {
                        id: titleFade
                        width: titleText.width; height: titleText.height
                        visible: false
                        layer.enabled: titleText.cut
                        Rectangle {
                            anchors.fill: parent
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: "white" }
                                GradientStop { position: Math.max(0, 1 - 32 / Math.max(1, titleFade.width)); color: "white" }
                                GradientStop { position: 1; color: "transparent" }
                            }
                        }
                    }
                }
            }

            // Control centre: Slate's mark (a slab of slate, accent along its top edge)
            Segment {
                id: flameBtn
                wanted: Config.s.barShowControl
                length: bar.capsuleHeight + 8
                onClicked: bar.openPopout("control", flameBtn)
                onRightClicked: bar.openSlateMenu(flameBtn)
                // Turns white (the text colour) while the control centre is open
                // (the Slate mark, Apps, Spaces and the window mode icon are all drawn 13 px tall,
                // from their top drawn pixel to their bottom one, so they line up)
                // ...or the icon chosen for it (Settings → Menu Bar → Control Center icon), drawn as
                // the bar's other icons are, white while the control centre is open
                readonly property int chosen: parseInt(Config.s.barControlIcon, 16) || 0
                Text {
                    visible: flameBtn.chosen !== 0
                    anchors.centerIn: parent
                    text: Config.glyph(flameBtn.chosen)
                    color: bar.textColor
                    font.family: bar.iconFont
                    font.pixelSize: 17
                }
                SlateMark {
                    visible: flameBtn.chosen === 0
                    anchors.centerIn: parent
                    size: 19.5              // (its drawn part, accent line to slab, 13 px tall)
                    flat: true              // (straight on here; tilted elsewhere)
                    accent: bar.accent
                    body: bar.popoutHere && bar.popouts.current === "control" ? bar.textColor : Config.palette.mark
                    Behavior on body { ColorAnimation { duration: Config.ms(220); easing.type: Easing.OutCubic } }
                }
            }
            // Apps: three soft rounded bars
            Segment {
                id: appsBtn
                wanted: Config.s.barShowApps
                length: bar.capsuleHeight + 8
                onClicked: { if (!Config.barClosed("launcher")) Config.slateCall("launcher", "toggle"); }
                // (in a 16 px slot, as every icon on the bar, but drawn about 13 px, the bars a
                // little thinner: optically matched to the line icons round it)
                Column {
                    anchors.centerIn: parent
                    spacing: 3.5
                    Repeater {
                        model: 3
                        // Colourful look: each bar its own pastel
                        Rectangle {
                            required property int index
                            width: 13; height: 2; radius: Config.corner(height / 2)
                            color: Config.partColour(Config.appsPastels, 0, bar.textColor)      // (one pastel for the whole icon)
                        }
                    }
                }
            }

            // Spaces: four small squares (Spaces.qml). While a space is coming back they take
            // its colour and light up in turn
            Segment {
                id: spacesBtn
                wanted: Config.s.barShowSpaces
                length: bar.capsuleHeight + 8
                onClicked: bar.openPopout("spaces", spacesBtn)
                property int beat: 0
                Timer { interval: 220; repeat: true; running: Spaces.restoring !== ""; onTriggered: spacesBtn.beat = (spacesBtn.beat + 1) % 4 }
                // Four squares in outline, in the weight of the line icons round them (the window
                // mode's beside it most of all: a frame with lines in it). Drawn here, not from
                // the icon font, so each can light up in turn while a space opens: filled then
                Grid {
                    anchors.centerIn: parent
                    columns: 2
                    spacing: 1.5       // (13 px in all, the drawn height of the icons beside it)
                    Repeater {
                        model: 4
                        Rectangle {
                            required property int index
                            readonly property bool busy: Spaces.restoring !== ""
                            width: 5.75; height: 5.75; radius: Config.corner(1.6)
                            // Clockwise: top left, top right, bottom right, bottom left
                            readonly property bool lit: busy && [0, 1, 3, 2][spacesBtn.beat] === index
                            // (Colourful look: one pastel; a space's own colour while it opens)
                            readonly property color ink: busy && Spaces.restoringSpace ? Spaces.restoringSpace.colour : Config.partColour(Config.spacesPastels, 0, bar.textColor)
                            color: lit ? ink : "transparent"
                            border.width: 1.3; border.color: ink
                            antialiasing: true
                            opacity: !busy || lit ? 1 : 0.45
                            Behavior on opacity { NumberAnimation { duration: Config.ms(160) } }
                            Behavior on color { ColorAnimation { duration: Config.ms(200) } }
                            Behavior on border.color { ColorAnimation { duration: Config.ms(200) } }
                        }
                    }
                }
            }

            // Nova, the assistant (Assistant.qml), while it's switched on: opens its prompt
            // window, and shows a spinner while a prompt is out
            Segment {
                id: novaBtn
                wanted: Config.s.barShowAssistant && Config.assistantOn
                length: bar.capsuleHeight + 8
                onClicked: { if (!Config.barClosed("assistant")) Config.slateCall("assistant", "toggle"); }
                // One pastel in the Colourful look, as Apps and Spaces have (the Assistant page's
                // colour); the text colour otherwise.
                // While Nova is thinking, Slate's loading spinner takes its place, turning (the
                // spinner Settings and the login screen use; still, with animations off or in
                // game mode)
                // (two items, so the icon is never the one that was turned: as one, it came back at
                // whatever angle the spinner had stopped at)
                Text {
                    anchors.centerIn: parent
                    visible: !Config.assistantWorking
                    text: Config.glyph(0xF014)
                    color: Config.colourful ? Config.pageColour("assistant") : bar.textColor
                    font.family: bar.iconFont
                    font.pixelSize: 17
                }
                Spinner {
                    anchors.centerIn: parent
                    visible: Config.assistantWorking
                    colour: Config.colourful ? Config.pageColour("assistant") : bar.textColor
                    size: 17
                }
            }

            // Workspaces: grey/white dots, plus an accent marker that glides between them
            // (WorkspaceMarker).
            // (two things on the bar: the window mode's icon, and the dots)
            Segment {
                id: wsMode
                // (with the dots, as it always was: no dots, no icon)
                wanted: Config.s.barShowWindowMode && Config.s.barShowWorkspaces
                readonly property var mode: Config.windowModes.find(m => m.value === Config.focusedMode) ?? Config.windowModes[0]
                iconCode: mode.icon
                // (its drawn part 13 px tall, as the Slate mark, Apps and Spaces beside it:
                // each mode's icon fills a different share of its height)
                iconSize: 13 / (mode.ink || 0.75)
                // Closer in than a status icon: its glyph is drawn larger to match its
                // neighbours' height, so it carries blank space of its own at the sides
                pad: 12
                // A green pastel in the Colourful look; otherwise the bar's text colour, like
                // every other icon on it. Its own mode or the default alike (the panel says
                // which)
                tint: Config.statusColour("windowmode", bar.textColor)
                tipText: "Window mode: " + mode.label
                onClicked: bar.openPopout("windowmode", wsMode)
            }
            // The dots (each with its own hover highlight, behind it)
            Segment {
                id: wsCap
                wanted: Config.s.barShowWorkspaces
                hover: false
                readonly property real dot: 14
                readonly property real dotGap: 5
                readonly property var spaces: Config.workspaceList
                readonly property int activeIndex: Math.max(0, spaces.findIndex(w => Config.sameWorkspace(w, Hyprland.focusedWorkspace)))
                length: (bar.vert ? wsRow.height : wsRow.width) + 16
                // The label says which workspace the dot under the pointer is, as the
                // overview calls it, under that dot
                tip: wsRow.litDot >= 0 && wsRow.spaces[wsRow.litDot] ? Config.workspaceLabelOf(wsRow.spaces[wsRow.litDot]) : ""
                tipAt: wsRow.litDot >= 0 ? wsRow.dotItem(wsRow.litDot) : null
                // The dots and the accent marker, six at most: with more workspaces, the row
                // scrolls to keep yours in view, and shrinks away at an end with more beyond
                // (WorkspaceDots)
                WorkspaceDots {
                    id: wsRow
                    anchors.centerIn: parent
                    spaces: wsCap.spaces
                    activeIndex: wsCap.activeIndex
                    dot: wsCap.dot; gap: wsCap.dotGap
                    maxVisible: 6
                    vertical: bar.vert
                    accent: bar.accent
                    interactive: true
                    hoverFill: bar.hoverFill
                    hoverStrength: bar.hoverStrength
                    // (each dot pressed and lit across the bar's whole depth, as everything on it)
                    reachAcross: Config.barArranging ? 0 : bar.reachOut + (bar.capsuleHeight - wsCap.dot) / 2
                    pretend: bar.testPointer
                }
            }

            // The workspace's name: its own (the pencil on the window mode panel), or "Workspace 3"
            // without one, as the overview and the switch's display call it (Config.workspaceLabel).
            // The workspace in use, as the dots' marker shows (one for the whole desktop, so every
            // screen's bar says the same). Click for the window mode panel, where it's named.
            // Only text, like the clock: short of room it doesn't slim (there'd be nothing left),
            // it leaves for More whole, early (BarLayout.barOverflowDefault)
            Segment {
                id: wsName
                readonly property string says: Config.focusedWorkspaceLabel
                wanted: Config.s.barShowWorkspaceName && says !== ""
                label: says             // (what it says: for the arranging panel's chips, and what's carried)
                length: wsNameText.implicitWidth + 20
                onClicked: bar.openPopout("windowmode", wsName)
                Text {
                    id: wsNameText
                    anchors.centerIn: parent
                    // Turned to run along a side bar, like the clock
                    rotation: bar.textRotation
                    // (it just changes, as the clock does)
                    textFormat: Text.PlainText        // never markup: a workspace's name
                    text: wsName.says
                    color: bar.textColor
                    font.family: bar.fontFamily
                    font.pixelSize: Config.text(bar.fontSize)
                    font.weight: Font.Medium
                }
            }

            // Tray. Collapsed (Settings → Menu Bar): one button that slides open to show the icons,
            // and closes again a few seconds after the pointer leaves (or when clicked)
            Segment {
                id: trayCapsule
                wanted: Config.s.barShowTray && SystemTray.items.values.length > 0
                hover: false
                readonly property bool collapsible: Config.s.barTrayCollapsed
                property bool expanded: false
                onCollapsibleChanged: expanded = false
                // 0 closed … 1 open, eased; the icons stay laid out until it has finished closing
                property real openness: !collapsible || expanded ? 1 : 0
                Behavior on openness { NumberAnimation { duration: Config.ms(280); easing.type: Easing.OutCubic } }
                readonly property bool showIcons: !collapsible || openness > 0
                readonly property real fullLength: (bar.vert ? trayRow.height : trayRow.width) + 10     // 5 px each side
                readonly property real closedLength: 22 + 10
                length: collapsible ? closedLength + (fullLength - closedLength) * openness : fullLength
                // (only while it slides: clipped, its icons' reach past it would be cut off.
                // Open or closed, nothing's past its edges to clip)
                clip: collapsible && openness > 0 && openness < 1
                // (the pointer anywhere across the bar over it, as over its icons)
                readonly property bool reached: reach.hovered
                onReachedChanged: if (reached) trayClose.stop(); else if (trayCapsule.expanded) trayClose.restart()
                // Stays open while one of its apps' menus is open
                Timer { id: trayClose; interval: 4000; onTriggered: if (trayMenuWin.visible) restart(); else trayCapsule.expanded = false }
                BarLine {
                    id: trayRow
                    // Held at the end with the button, so the icons slide out from it
                    x: bar.vert ? (parent.width - width) / 2 : parent.width - width - 5
                    y: bar.vert ? parent.height - height - 5 : (parent.height - height) / 2
                    spacing: 2
                    Repeater {
                        // An icon for each app, kept while the app's in the tray (ScriptModel).
                        // Handed the list itself, one app coming or going made every icon
                        // again, each to be loaded and measured afresh (trayMeasure)
                        model: ScriptModel { values: trayCapsule.showIcons ? SystemTray.items.values : [] }
                        delegate: Item {
                            id: trayItem
                            required property var modelData
                            Component.onCompleted: if (Config.testMode) bar.trayTest.made++
                            opacity: trayCapsule.openness
                            width: bar.vert ? 22 : 26; height: bar.vert ? 26 : 22
                            required property int index
                            // Hover highlight: the whole of its part of the container, as the status icons'
                            TrayFill {
                                lit: trayReach.hovered
                                atStart: trayItem.index === 0
                                atEnd: !trayCapsule.collapsible && trayItem.index === SystemTray.items.values.length - 1
                            }
                            TrayIcon { win: bar; iconSrc: String(trayItem.modelData.icon || "") }
                            // Right-click (or any click, for apps that only have a menu): the app's
                            // menu, drawn by Slate (TrayMenu.qml). Left-click: the app's own action;
                            // middle-click: its other one. Across the bar's whole depth, as
                            // everything on it
                            Reach {
                                id: trayReach
                                extra: (bar.capsuleHeight - (bar.vert ? trayItem.width : trayItem.height)) / 2
                                tip: BarLayout.trayName(trayItem.modelData)
                                ClickArea {
                                    anchors.fill: parent
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                                    onClicked: m => {
                                        const it = trayItem.modelData;
                                        const menuOnly = it.onlyMenu || bar.indicatorIds.includes(it.id);
                                        if (m.button === Qt.RightButton || (m.button === Qt.LeftButton && menuOnly)) {
                                            if (it.hasMenu) bar.openTrayMenu(it.menu, trayItem);
                                            else it.activate();
                                        } else if (m.button === Qt.MiddleButton) it.secondaryActivate();
                                        else it.activate();
                                    }
                                }
                            }
                        }
                    }
                    // The button that opens and closes it (collapsed tray only). It sits at the
                    // end nearest the rest of the bar, so the icons open out away from it
                    Item {
                        id: trayToggle
                        visible: trayCapsule.collapsible
                        width: 22; height: 22
                        TrayFill { lit: toggleReach.hovered; atStart: SystemTray.items.values.length === 0 || !trayCapsule.showIcons; atEnd: true }
                        Text {
                            anchors.centerIn: parent
                            // Points the way the icons open (away from the rest of the bar), turning
                            // round to point back as it opens
                            text: Config.glyph(bar.vert ? 0xEA62 : 0xEA60)
                            rotation: 180 * trayCapsule.openness
                            color: bar.textColor
                            font.family: bar.iconFont; font.pixelSize: 16
                        }
                        Reach {
                            id: toggleReach
                            extra: (bar.capsuleHeight - 22) / 2
                            tip: BarLayout.barItem("tray").label
                            ClickTap { onTapped: { trayCapsule.expanded = !trayCapsule.expanded; trayClose.stop(); } }
                        }
                    }
                }
            }

            // The status icons: notifications, clipboard, screenshot, game mode, keyboard,
            // Bluetooth, volume, Wi-Fi, battery. Each a thing of its own on the bar; in Slate's
            // own arrangement they share one container
            // Notifications: crossed-out bell during Do Not Disturb, unread count beside it
            Segment {
                id: bellBtn
                wanted: Config.s.barShowNotifications
                pastel: "notifications"            // its colour when the look is Colourful
                iconCode: bar.notifs && bar.notifs.quiet ? 0xECE9 : 0xEA35
                // Unread count beside the bell (hidden during Do Not Disturb)
                sample: "50"
                label: bar.notifs && bar.notifs.unread > 0 && !bar.notifs.quiet
                    ? (bar.notifs.unread > 99 ? "99+" : String(bar.notifs.unread)) : ""
                tipText: !bar.notifs ? "" : bar.notifs.quiet ? "Notifications: Do Not Disturb is on" + (bar.notifs.quietWhy ? " " + bar.notifs.quietWhy : "")
                    : bar.notifs.unread === 1 ? "1 new notification" : bar.notifs.unread > 1 ? bar.notifs.unread + " new notifications" : ""
                onClicked: bar.openPopout("notifications", bellBtn)
            }
            // Clipboard history: how many items it holds; click for the list
            Segment {
                id: clipSeg
                wanted: Config.s.barShowClipboard
                pastel: "clipboard"            // its colour when the look is Colourful
                iconCode: Config.s.clipboardHistory ? 0xEA6F : 0xF0CE
                sample: "12"; textOn: Config.s.barValueClipboard
                label: Config.s.barValueClipboard && Config.s.clipboardHistory && Config.clipCount > 0 ? String(Config.clipCount) : ""
                tipText: !Config.s.clipboardHistory ? "Clipboard history is off" : Config.clipCount === 1 ? "Clipboard: 1 item"
                    : Config.clipCount > 1 ? "Clipboard: " + Config.clipCount + " items" : "Clipboard: empty"
                onClicked: bar.openPopout("clipboard", clipSeg)
            }
            // Screenshots: click for area / window / screen. While the screen's being
            // recorded it's the recording's indicator (shown even when it's turned off):
            // a red dot and how long it's been; a click stops it
            Segment {
                id: shotSeg
                wanted: Config.s.barShowScreenshot || Config.recording
                pastel: Config.recording ? "" : "screenshot"     // its colour when the look is Colourful
                iconCode: Config.recording ? 0xF692 : 0xF201
                tint: Config.recording ? Config.palette.danger : bar.textColor
                label: Config.recording ? Config.recordingTime() : ""
                tipText: Config.recording ? "Recording the screen: click to stop" : ""
                onClicked: Config.recording ? Quickshell.execDetached([Quickshell.shellPath("scripts/record.sh"), "stop"])
                    : bar.openPopout("screenshot", shotSeg)
            }
            // The camera: an open eye, lit, while an app is using it (Config.cameraOn); a
            // closed one otherwise. Only shows: nothing to click
            Segment {
                id: camSeg
                wanted: Config.s.barShowCamera
                pastel: "camera"              // its colour when the look is Colourful
                iconCode: Config.cameraOn ? 0xEA9A : 0xECF0
                tint: Config.cameraOn ? bar.accent : bar.textColor
                tipText: Config.cameraOn ? "Your camera is in use" : "Camera: not in use"
                clickable: false
            }
            // Game mode: On or Off beside it, lit while it's on; click for the panel to turn it on or off
            Segment {
                id: gameSeg
                wanted: Config.s.barShowGameMode
                pastel: "gamemode"            // its colour when the look is Colourful
                iconCode: 0xF1D2
                sample: "Off"; textOn: Config.s.barValueGameMode
                label: Config.s.barValueGameMode ? (Config.gameMode ? "On" : "Off") : ""
                tint: Config.gameMode ? bar.accent : bar.textColor
                tipText: Config.gameMode ? "Game Mode: on" : "Game Mode: off"
                onClicked: bar.openPopout("gamemode", gameSeg)
            }
            // The drink reminder (Timers.qml): a droplet and the time to the next drink, lit
            // (and "Drink") when one's due
            Segment {
                id: drinkSeg
                wanted: Config.s.barShowDrink && Timers.drinkOn
                pastel: "drink"
                iconCode: 0xEA97
                sample: "45 min"; textOn: Config.s.barValueDrink
                label: !Config.s.barValueDrink ? "" : Timers.drinkOverdue ? "Drink" : Timers.minutes(Timers.drinkLeft)
                tint: Timers.drinkOverdue ? bar.accent : bar.textColor
                tipText: Timers.drinkOverdue ? "Time for a drink" : "Next drink in " + Timers.minutes(Timers.drinkLeft)
                onClicked: bar.openPopout("drink", drinkSeg)
            }
            // The focus timer (Timers.qml): a clock (a mug on a break), with the time left
            Segment {
                id: focusSeg
                wanted: Config.s.barShowFocus && Timers.focusOn
                pastel: "focus"
                iconCode: Timers.phase === "break" || Timers.phase === "long" ? 0xEAFB : 0xEA70
                sample: "24:59"; textOn: Config.s.barValueFocus
                label: !Config.s.barValueFocus || Timers.phase === "idle" ? "" : Timers.clock(Timers.focusLeft)
                tint: Timers.phase === "focus" && !Timers.paused ? bar.accent : bar.textColor
                tipText: Timers.phase === "idle" ? "Focus timer" : (Timers.phase === "focus" ? "Focusing" : "On a break") + (Timers.paused ? ", paused" : "")
                onClicked: bar.openPopout("focus", focusSeg)
            }
            // Keyboard layout: its short code (GB, FR…); click to pick one, scroll to cycle
            Segment {
                id: kbSeg
                wanted: Config.s.barShowKeyboard && Config.kbLayoutList.length > 1
                pastel: "keyboard"            // its colour when the look is Colourful
                readonly property var current: Config.kbLayoutList[Config.kbActive] ?? Config.kbLayoutList[0] ?? null
                iconCode: 0xEBD6
                sample: "GB"; textOn: Config.s.barValueKeyboard
                label: Config.s.barValueKeyboard && current ? current.code : ""
                tipText: current ? "Keyboard: " + current.name : ""
                onClicked: bar.openPopout("keyboard", kbSeg)
                onWheel: delta => Config.switchLayout(Config.kbActive + (delta > 0 ? -1 : 1))
            }
            // Bluetooth: off / on / something connected; beside it, how many are connected
            Segment {
                id: btSeg
                wanted: Config.s.barShowBluetooth && !!Bluetooth.defaultAdapter
                pastel: "bluetooth"            // its colour when the look is Colourful
                readonly property var adapter: Bluetooth.defaultAdapter
                readonly property bool on: !!adapter && adapter.enabled
                readonly property var connected: on ? adapter.devices.values.filter(d => d.connected) : []
                iconCode: !on ? 0xECEB : connected.length > 0 ? 0xECEA : 0xEA37
                sample: "5"; textOn: Config.s.barValueBluetooth
                label: Config.s.barValueBluetooth && connected.length > 0 ? String(connected.length) : ""
                tipText: !on ? "Bluetooth: off" : connected.length === 1 ? "Bluetooth: " + (connected[0].name || connected[0].deviceName || "1 device connected")
                    : connected.length > 1 ? "Bluetooth: " + connected.length + " devices connected" : "Bluetooth: on"
                onClicked: bar.openPopout("bluetooth", btSeg)
            }
            Segment {
                id: volSeg
                // (only with something to turn up or down: speakers or a microphone)
                wanted: Config.s.barShowVolume && (!!Pipewire.defaultAudioSink || !!Pipewire.defaultAudioSource || Config.pretendAudio)
                pastel: "volume"            // its colour when the look is Colourful
                readonly property var sink: Pipewire.defaultAudioSink
                readonly property bool muted: sink && sink.audio ? sink.audio.muted : false
                readonly property real vol: sink && sink.audio ? sink.audio.volume : 0
                tint: muted ? bar.errorColor : bar.textColor
                iconCode: muted || vol === 0 ? 0xF1C3 : vol > 0.5 ? 0xEB51 : 0xEB4F
                sample: "50%"; textOn: Config.s.barValueVolume
                label: Config.s.barValueVolume ? Math.round(vol * 100) + "%" : ""
                tipText: !sink ? "" : muted ? "Volume: muted" : "Volume: " + Math.round(vol * 100) + "%"
                onClicked: bar.openPopout("volume", volSeg)
                onWheel: delta => {
                    if (!sink || !sink.audio) return;
                    sink.audio.muted = false;
                    sink.audio.volume = Math.max(0, Math.min(1, vol + (delta > 0 ? 0.05 : -0.05)));
                }
                PwObjectTracker { objects: [Pipewire.defaultAudioSink] }
            }
            // Wi-Fi: just before the battery
            Segment {
                id: wifiSeg
                // The network: Wi-Fi, or the cable while one's plugged in and connected (its
                // own icon, and "Wired"). Only on a computer with either
                wanted: Config.s.barShowWifi && (!!wifi || !!wired || Config.pretendWifi)
                readonly property var wired: Networking.devices.values.find(d => d.type === DeviceType.Wired) ?? null
                readonly property bool onWire: Networking.devices.values.some(d => d.type === DeviceType.Wired && d.connected)
                pastel: "wifi"            // its colour when the look is Colourful
                readonly property var wifi: Networking.devices.values.find(d => d.type === DeviceType.Wifi) ?? null
                readonly property var net: wifi ? wifi.networks.values.find(n => n.connected) ?? null : null
                readonly property real signal: net ? net.signalStrength : 0
                iconCode: onWire ? 0xF09F : !wifi && !Config.pretendWifi ? 0xF0A0 : !net ? 0xECFA : signal > 0.66 ? 0xEB52 : signal > 0.33 ? 0xEBA5 : 0xEBA4
                sample: "Wi-Fi"; textOn: Config.s.barValueWifi
                label: Config.s.barValueWifi ? (onWire ? "Wired" : net ? net.name : "Offline") : ""
                tipText: onWire ? "Network: wired" : net ? "Wi-Fi: " + net.name : wifi ? "Wi-Fi: not connected" : ""
                onClicked: bar.openPopout("wifi", wifiSeg)
            }
            Segment {
                id: batSeg
                // On a computer with no battery it stays, as a way into the same panel
                // (power mode, the processor, memory and disk): a bolt, and no percentage
                wanted: Config.s.barShowBattery
                readonly property bool has: !!UPower.displayDevice && UPower.displayDevice.isPresent
                pastel: "battery"            // its colour when the look is Colourful
                readonly property var dev: UPower.displayDevice
                readonly property real pct: dev && dev.ready ? dev.percentage : 0
                readonly property bool charging: dev && (dev.state === UPowerDeviceState.Charging || dev.state === UPowerDeviceState.FullyCharged || dev.state === UPowerDeviceState.PendingCharge)
                iconCode: !has ? 0xEA38 : charging || !UPower.onBattery ? 0xEBD9 : pct > 0.8 ? 0xEA32 : pct > 0.55 ? 0xEA31 : pct > 0.3 ? 0xEA30 : 0xEA2F
                sample: has ? "80%" : ""; textOn: Config.s.barValueBattery && has
                label: Config.s.barValueBattery && has ? Math.round(pct * 100) + "%" : ""
                // (without a battery it's the way into power: so it says, not "Battery")
                tipText: !has ? "Power" : "Battery: " + Math.round(pct * 100) + "%" + (dev.state === UPowerDeviceState.FullyCharged ? ", full"
                    : charging ? ", charging" : !UPower.onBattery ? ", plugged in" : "")
                onClicked: bar.openPopout("battery", batSeg)
            }

            // Clock
            Segment {
                id: clockCap
                wanted: Config.s.barShowClock
                length: clock.implicitWidth + 20
                SystemClock { id: sysClock; precision: Config.s.barClockSeconds ? SystemClock.Seconds : SystemClock.Minutes }
                // (woken or unlocked: the time read again, not up to a minute later: Config.woke)
                Connections { target: Config; function onWoke() { sysClock.enabled = false; sysClock.enabled = true; } }
                Text {
                    id: clock
                    anchors.centerIn: parent
                    // Turned to run along a side bar, like the window title
                    rotation: bar.textRotation
                    // (short of room, it sheds its date, then its seconds: bar.slimClock)
                    readonly property bool date: Config.s.barClockDate && bar.slimClock < 1
                    readonly property bool seconds: Config.s.barClockSeconds && bar.slimClock < 2
                    readonly property string now: (date ? Config.dateText(Config.clockDate(sysClock.date), "short") + "  " : "")
                        + Config.timeText(Config.clockDate(sysClock.date), { seconds: seconds })
                    // (it just changes: no fade from one minute to the next)
                    text: now
                    color: bar.textColor
                    font.family: bar.fontFamily
                    font.pixelSize: Config.text(bar.fontSize)
                    font.weight: Font.Medium
                }
                // (the label says the whole date, whatever the clock shows)
                tipText: Config.dateText(Config.clockDate(sysClock.date), "long")
                onClicked: bar.openPopout("calendar", clockCap)
            }

            // More: what holds whatever there isn't room for (bar.overflowed). Only there when
            // something is, or while the bar's arranged, so it can be put where it's wanted
            Segment {
                id: moreBtn
                wanted: bar.inMore.length > 0 || BarLayout.barShowAll
                iconCode: 0xEA95
                length: bar.capsuleHeight + 8
                onClicked: { if (bar.popouts) bar.popouts.moreBar = bar; bar.openPopout("more", moreBtn); }
            }
            Segment {       // power
                id: powerBtn
                wanted: Config.s.barShowPower; iconCode: 0xEB0D; iconSize: 17; tint: bar.errorColor
                length: bar.capsuleHeight + 8
                onClicked: bar.openPopout("session", powerBtn)
            }
        }
    }

    // ---- Building blocks ---------------------------------------------------

    // Hover highlight behind bar items: the accent colour, lightly (as everywhere: Config.hover)
    readonly property color hoverFill: bar.accent
    readonly property real hoverStrength: Config.hoverStrength

    // One row across the bar, or one column down a side bar, sized to what it holds (one row
    // or column, left open: a grid counts what it shows itself, and leaves a gap for every
    // column it's told to have, even empty ones)
    component BarLine: Grid {
        columns: bar.vert ? 1 : -1
        rows: bar.vert ? -1 : 1
    }


    component Capsule: Rectangle {
        id: cap
        property bool hoverTint: true
        property real length: bar.capsuleHeight      // size along the bar
        width: bar.vert ? bar.capsuleHeight : length
        height: bar.vert ? length : bar.capsuleHeight
        radius: Config.corner(bar.capsuleRadius)
        // With a Contents opacity chosen (Settings → Menu Bar → Glass), or a Hover opacity and
        // the pointer over it: drawn solid, and the whole container at that opacity, its fill
        // and everything in it (icons, text, the highlight, the lines between things), faded as
        // one. While the bar's being arranged: solid and at full strength, there to be picked up
        // (`over`: the pointer's on it, or on what it goes with; `fades` false: what it's part of
        // does the fading. Both for the active window's icon, which goes with its title)
        // (anywhere in it: on its own room, a divider say, or on anything in it, whose own Reach
        // takes the hover from this one. Only the dividers let it through, so Hover opacity came
        // on only there: bar.overReaches has every Reach the pointer's in)
        property bool over: capReach.hovered || bar.overReaches.some(r => {
            for (let p = r ? r.parent : null; p; p = p.parent) if (p === cap) return true;
            return false;
        })
        property bool fades: true
        readonly property bool lifted: over && Config.barSeeThrough
        readonly property bool own: !Config.barArranging && (lifted || Config.barSeeThrough)
        color: own || (Config.barArranging && Config.barSeeThrough) ? bar.capsuleSolid : bar.capsuleColor
        opacity: !own || !fades ? 1 : lifted ? Config.barItemHoverOpacity : Config.barItemOpacity
        // (each part fades by itself rather than the container as one picture: drawn that way,
        // through a layer, a container showed nothing at all)
        Behavior on color { ColorAnimation { duration: Config.ms(120) } }
        // (its opacity changes at once: it's the hover, which comes and goes with the pointer)
        Rectangle {
            anchors { fill: parent; margins: bar.fillInset }
            radius: Config.corner(Math.max(0, bar.capsuleRadius - bar.fillInset))
            color: bar.hoverFill
            opacity: cap.hoverTint && capReach.hovered ? bar.hoverStrength : 0   // (at once: CONVENTIONS, the muted hover)
        }
        Gloss { radius: cap.radius; amount: Config.barGlossAmount }          // glass: a sheen
        ContrastEdge { radius: cap.radius }    // high contrast: a clear edge
        // (pointed at across the bar's whole depth, as the things in it are)
        // (a container itself does nothing when pressed: what's in it takes the clicks, so
        // nothing here clicks or turns the pointer into a hand)
        Reach { id: capReach }
    }

    // One flared corner's shape: drawn for the top bar's left end, mirrored for the others
    // (a Shape, as TitleBar's are: drawn by the GPU, recoloured without being painted
    // again in software on every frame of a colour change)
    component CornerShape: Shape {
        property color colour
        property int at: 0                      // which end: 0 the start, 1 the end
        anchors.fill: parent
        transform: Scale {
            xScale: bar.vert ? (bar.atRight ? -1 : 1) : (at === 0 ? 1 : -1)
            yScale: bar.vert ? (at === 0 ? 1 : -1) : (bar.atBottom ? -1 : 1)
            origin.x: bar.cornerRadius / 2; origin.y: bar.cornerRadius / 2
        }
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: colour; strokeColor: "transparent"; strokeWidth: -1
            startX: 0; startY: 0
            PathLine { x: bar.cornerRadius; y: 0 }
            PathArc { x: 0; y: bar.cornerRadius; radiusX: bar.cornerRadius; radiusY: bar.cornerRadius; direction: PathArc.Counterclockwise }
            PathLine { x: 0; y: 0 }
        }
    }

    // One thing on the bar: a button, an icon with a value, the tray, the dots… It sits in a
    // container (its `shell`, a Container below) alone or with others, and draws the same
    // either way: the container is the rounded shape, and this is its hover fill (rounded where
    // it's at the container's end, fading out where it meets a separator), its icon and value,
    // or whatever is put inside it instead. `wanted`: whether it has anything to show (its
    // switch in Settings, and whether this computer has the thing at all); `length`: its size
    // along the bar, when that isn't just its icon and value.
    component Segment: Item {
        id: seg
        // (its panel follows it: bar.followOpened)
        onXChanged: if (bar.openedFrom === seg) Qt.callLater(bar.followOpened)
        onYChanged: if (bar.openedFrom === seg) Qt.callLater(bar.followOpened)
        onWidthChanged: if (bar.openedFrom === seg) Qt.callLater(bar.followOpened)
        onHeightChanged: if (bar.openedFrom === seg) Qt.callLater(bar.followOpened)
        property Item shell: null
        property string name: ""                // what it's called in the arrangement (set as it's placed)
        property bool wanted: true
        property bool isToggle: false           // a container's open/close button (it doesn't fade with the rest)
        property bool hover: true               // false: its parts have hover fills of their own
        property bool clickable: true           // false: it only shows something (no click, no hand pointer)
        property real length: -1
        default property alias inside: custom.data
        readonly property bool plain: custom.children.length === 0
        readonly property bool first: shell ? shell.isFirst(seg) : true
        readonly property bool last: shell ? shell.isLast(seg) : true
        property bool held: false               // (kept unseen for a moment as it's moved: see place())
        // (a screen reader: a button, named as its tip names it, or by the words on it)
        Accessible.role: clickable ? Accessible.Button : Accessible.StaticText
        Accessible.name: tip !== "" ? tip : Config.textOf(seg)
        Accessible.onPressAction: if (clickable) clicked()
        // Keyboard (Super+Alt+B: bar.startKeys): each thing you can press is a stop for the arrow
        // keys and Tab (keyStop); the ring is round the one selected (bar.keySeg)
        readonly property bool keyStop: clickable && wanted && visible
        // (the focus ring: an accent outline round it, inside the container's edge)
        Rectangle {
            z: 5
            visible: bar.keyNav && bar.keySeg === seg
            anchors { fill: parent; margins: bar.fillInset }
            color: "transparent"
            radius: Config.corner(6)
            border.width: 2
            border.color: Config.accent
        }
        property bool carried: false            // being dragged (arranging): off the line till it lands
        property bool stretchy: false           // the window's title: as long as the line has room for
        visible: shell && !held ? shell.shows(seg) : false
        opacity: shell && !isToggle ? shell.openness : 1
        property int iconCode: 0
        property real iconSize: 16
        property string label: ""
        // While the bar's being arranged, a thing with its text on always has some to show, so
        // it's seen as it will be: its own, or an example (`sample`) when there's none just now
        // (nothing unread, no devices connected). `textOn`: its text isn't switched off
        property string sample: ""
        property bool textOn: true
        readonly property string exampleLabel: label !== "" ? label : sample
        readonly property string shownLabel: !bar.arrangeShown ? label : textOn ? exampleLabel : ""   // (halfway into arranging, with the rest)
        // What's drawn: the same, taken up at the middle of a cross-fade, so a change of text
        // (the volume, a network's name) fades from the old to the new. Changes that come
        // while one's under way are picked up by it, or by another straight after
        property string drawnLabel: ""
        property bool slimText: false           // short of room: its text is put away (bar.fit)
        property bool overflowed: false         // ...or it has left the bar for More
        readonly property real labelLength: segLabel.implicitWidth + 6
        function relayout() { segRow.forceLayout(); }
        Component.onCompleted: drawnLabel = shownLabel
        onShownLabelChanged: if (!labelSwap.running) labelSwap.start()
        SequentialAnimation {
            id: labelSwap
            NumberAnimation { target: segLabel; property: "opacity"; to: 0; duration: Config.ms(90); easing.type: Easing.InQuad }
            ScriptAction { script: seg.drawnLabel = seg.shownLabel }
            NumberAnimation { target: segLabel; property: "opacity"; to: 1; duration: Config.ms(140); easing.type: Easing.OutQuad }
            onFinished: if (seg.drawnLabel !== seg.shownLabel) start()
        }
        property color tint: bar.textColor
        // Colourful look: the icon in this pastel (Config.statusPastels), unless it's showing a
        // warning colour (tint other than the text colour)
        property string pastel: ""
        signal clicked()
        signal rightClicked()
        signal wheel(real delta)
        // Icon and value across a top/bottom bar; just the icon, stacked, on a side bar. pad: the
        // space beside the icon, both sides together
        property real pad: 20
        // What the label off the bar says for it (BarLabel.qml), and what that's centred on
        // What the label says for it in place of its name, when there's more to say: its state
        // ("Volume: 40%"), the clock's whole date
        property string tipText: ""
        property string tip: bar.thingTip(seg)
        property Item tipAt: null
        width: bar.vert ? bar.capsuleHeight : length >= 0 ? length : segRow.width + pad
        height: bar.vert ? (length >= 0 ? length : segRow.height + 14) : bar.capsuleHeight

        // What takes the pointer: the whole depth of the bar across it (Reach). (First, so
        // whatever's put inside it, the dots or the tray's icons, has the pointer before it)
        Reach {
            id: segReach
            tip: seg.tip
            tipAt: seg.tipAt
            ClickTap { id: segTap; enabled: seg.clickable; onTapped: seg.clicked() }
            ClickTap { enabled: seg.clickable; acceptedButtons: Qt.RightButton; onTapped: seg.rightClicked() }
            WheelHandler { onWheel: e => seg.wheel(e.angleDelta.y) }
        }
        property alias reach: segReach
        readonly property bool lit: hover && segReach.hovered
        // Pressed: held down, or its panel open (bar.openedFrom; More's while its panel is)
        // (from the press on: the panel is "pending" until its first frame is drawn, a moment
        // after the click; counted only once "current", the hover flashed between the two)
        readonly property bool active: clickable && (segTap.pressed
            || (bar.openedFrom === seg && !!bar.popouts && bar.popouts.screen === bar.screen
                && bar.openedName !== "" && (bar.popouts.current === bar.openedName || bar.popouts.pending === bar.openedName)))
        readonly property color fillColor: active ? bar.pressFill : bar.hoverFill
        // Hover fill (and the pressed one): solid at the group's rounded ends, fading out at the
        // square sides that meet a separator
        Rectangle {
            id: segFill
            // (inside the container's bright edge: across it, and at its ends)
            anchors {
                fill: parent
                topMargin: bar.vert ? (seg.first ? bar.fillInset : 0) : bar.fillInset
                bottomMargin: bar.vert ? (seg.last ? bar.fillInset : 0) : bar.fillInset
                leftMargin: bar.vert ? bar.fillInset : (seg.first ? bar.fillInset : 0)
                rightMargin: bar.vert ? bar.fillInset : (seg.last ? bar.fillInset : 0)
            }
            readonly property real fade: Math.min(0.45, 12 / Math.max(1, width))   // ~12px soft edge
            gradient: Gradient {
                orientation: bar.vert ? Gradient.Vertical : Gradient.Horizontal
                GradientStop { position: 0.0; color: seg.first ? seg.fillColor : "transparent" }
                GradientStop { position: segFill.fade; color: seg.fillColor }
                GradientStop { position: 1 - segFill.fade; color: seg.fillColor }
                GradientStop { position: 1.0; color: seg.last ? seg.fillColor : "transparent" }
            }
            readonly property real inner: Math.max(0, bar.capsuleRadius - bar.fillInset)
            topLeftRadius: Config.corner(seg.first ? inner : 0)
            bottomLeftRadius: Config.corner((bar.vert ? seg.last : seg.first) ? inner : 0)
            topRightRadius: Config.corner((bar.vert ? seg.first : seg.last) ? inner : 0)
            bottomRightRadius: Config.corner(seg.last ? inner : 0)
            opacity: seg.active ? bar.pressStrength : seg.lit ? bar.hoverStrength : 0   // (at once: CONVENTIONS, the muted hover)
        }
        // Picked, while the bar's being arranged: lit in the accent colour, with an outline
        Rectangle {
            visible: Config.barArranging && !!seg.shell && BarLayout.barSelected === seg.shell.index && BarLayout.barSelectedItem === seg.name && seg.name !== ""
            anchors { fill: parent; margins: 2 }
            radius: Config.corner(Math.max(0, bar.capsuleRadius - 2))
            color: Qt.rgba(bar.accent.r, bar.accent.g, bar.accent.b, 0.18)
            border.width: 2; border.color: bar.accent
        }
        // What's put inside it, in place of the icon and value
        Item { id: custom; anchors.fill: parent }
        Row {
            id: segRow
            visible: seg.plain
            anchors.centerIn: parent
            // No gap when there's no label, so a lone icon sits in the middle
            spacing: seg.drawnLabel !== "" && !bar.vert && !seg.slimText ? 6 : 0
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: Config.glyph(seg.iconCode)
                color: seg.pastel !== "" && Qt.colorEqual(seg.tint, bar.textColor) ? Config.statusColour(seg.pastel, seg.tint) : seg.tint
                font.family: bar.iconFont
                font.pixelSize: seg.iconSize
            }
            Text {
                id: segLabel
                visible: seg.drawnLabel !== "" && !bar.vert && !seg.slimText
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText        // never markup: a Wi-Fi network's name, a layout's, what an app calls itself
                text: seg.drawnLabel
                color: seg.tint
                font.family: bar.fontFamily
                font.pixelSize: Config.text(bar.fontSize)
                font.weight: Font.Medium
            }
        }
    }

    // What takes the pointer for a thing on the bar (its parent): the whole depth of the bar
    // across it, from the screen's edge to the bar's inner edge, rather than only the container
    // drawn in the middle; along the bar, just the thing's own length. What it holds (tap and
    // wheel handlers, a click area) works anywhere in it, and `hovered` is the pointer in it.
    // `extra`: how far in from the container's edges the thing sits (a tray icon is smaller).
    // (Nothing it's in may clip it: a container that tucks clips only while it slides)
    component Reach: Item {
        id: rc
        property real extra: 0
        // What the label just off the bar says while the pointer's here (BarLabel.qml; "": none,
        // or whatever this sits in has its say), and what it's centred on (null: this)
        property string tip: ""
        property Item tipAt: null
        readonly property real out: Config.barArranging ? 0 : bar.reachOut + extra
        x: bar.vert ? -out : 0
        y: bar.vert ? 0 : -out
        width: parent ? parent.width + (bar.vert ? 2 * out : 0) : 0
        height: parent ? parent.height + (bar.vert ? 0 : 2 * out) : 0
        HoverHandler { id: rcHover }
        // (or the tests' pretend pointer: bar.testPointer)
        readonly property bool hovered: rcHover.hovered
            || (bar.testPointer.x >= 0 && rc.visible && rc.contains(rc.mapFromItem(null, bar.testPointer.x, bar.testPointer.y)))
        onHoveredChanged: bar.reachHovered(rc, hovered)
        Component.onDestruction: bar.reachHovered(rc, false)
        // A press here, any button, puts the label away at once. (On top of what's in it, and
        // only looking: whatever's here still gets the press)
        Item {
            anchors.fill: parent
            z: 100
            PointHandler { acceptedButtons: Qt.AllButtons; onActiveChanged: if (active) barLabel.dismiss() }
        }
    }

    // A container on the bar: the rounded shape, holding one thing or several in a row with a
    // line between each. Made by the line for each container in the arrangement (arrange()),
    // which hands it its things in order. It can tuck them away behind one button that slides
    // them open, closing again a few seconds after the pointer leaves (or when clicked).
    component Container: Capsule {
        id: box
        // (an open panel follows its thing, which moves with its container: bar.followOpened)
        onXChanged: if (bar.openedFrom) Qt.callLater(bar.followOpened)
        onYChanged: if (bar.openedFrom) Qt.callLater(bar.followOpened)
        readonly property bool isBox: true
        property int index: -1                  // its place in the arrangement
        property var cells: []                  // its things, in order
        // Being arranged (Config.barArranging): outlined, brighter when it's the one
        // picked, with a gripper at its start to move it whole by. Only then: the ordinary bar
        // has neither
        // (eased open as arranging starts, and closed as it ends; the line's fitted by where it's going)
        readonly property real gripTarget: Config.barArranging ? 14 : 0
        readonly property real grip: 14 * bar.arrangeLook
        // (an outline of its own, not the shape's border: giving the shape a border, even of
        // no width, changed how its edge was drawn by a few pixels)
        Rectangle {
            visible: bar.arrangeLook > 0
            opacity: bar.arrangeLook
            anchors.fill: parent
            radius: parent.radius
            color: "transparent"
            PickDashes { picked: box.picked }
        }
        // (picked as a whole, by its gripper: one of its things picked lights that instead)
        readonly property bool picked: BarLayout.barSelected === box.index && BarLayout.barSelectedItem === ""
        Text {
            visible: bar.arrangeLook > 0
            opacity: bar.arrangeLook
            x: bar.vert ? (parent.width - width) / 2 : (box.grip - width) / 2 + 1
            y: bar.vert ? (box.grip - height) / 2 + 1 : (parent.height - height) / 2
            text: Config.glyph(bar.vert ? 0xEC00 : 0xEC01)
            color: box.picked ? bar.accent : bar.dimTextColor
            font.family: bar.iconFont; font.pixelSize: 13
        }
        // How it collapses (BarLayout.barBox): "always" tucked behind its button until that's clicked;
        // "needed", only when the bar's short of room and has asked it to (needTuck, from bar.fit),
        // and only with two things or more to tuck; "never"
        property string collapse: "needed"
        property bool needTuck: false
        readonly property bool always: collapse === "always"
        readonly property bool tuck: always || (collapse === "needed" && needTuck && !BarLayout.barShowAll)
        property string tuckFrom: "end"         // "start": the button first, the things after it; else last
        property int tuckIcon: 0xEC38
        hoverTint: false                        // (each thing has its own hover fill)
        // Opened by its button: counted open when the line's fitted (settledLength), so room's
        // made for it as when the bar's short (other things leave for More). Closed once it no
        // longer collapses (bar.fit does that after fitting), not while the line's being tried
        // with it uncollapsed: that closed it straight after it was opened, as opening it fits
        // the line again
        property bool expanded: false
        onTuckChanged: if (!bar.fitting) expanded = false
        // 0 closed … 1 open, eased; the things stay laid out until it has finished closing
        // (open while the bar's being arranged, so what's in it can be got at)
        // (...unless it's being tried shorter, when it closes as it would)
        property real openness: !tuck || expanded || BarLayout.barShowAll ? 1 : 0
        Behavior on openness { NumberAnimation { duration: Config.ms(280); easing.type: Easing.OutCubic } }
        readonly property bool showThings: !tuck || openness > 0
        // Along the container: its things, and the button at one end while it tucks
        // (the button's always among them, unseen unless it tucks: a container can start to at any time)
        readonly property var order: tuckFrom === "start" ? [toggle].concat(cells) : cells.concat([toggle])
        // As long as it will be once it's settled (opening and closing are eased): what the line
        // is fitted by
        readonly property real settledLength: (tuck && !expanded ? closedLength : stretchyCell ? fixedLength - grip : fullLength) + gripTarget
        function shows(c) { return !c.carried && !c.overflowed && (c === toggle ? tuck : (c.wanted && showThings)); }
        property bool carried: false            // being dragged (arranging): off the line till it lands
        function isFirst(c) { const i = order.indexOf(c); for (let k = 0; k < i; k++) if (shows(order[k])) return false; return true; }
        function isLast(c) { const i = order.indexOf(c); for (let k = i + 1; k < order.length; k++) if (shows(order[k])) return false; return true; }
        function sepBefore(c) { return shows(c) && !isFirst(c); }
        // (one fresh from the pool, with nothing in it yet, shows while the bar's being arranged)
        readonly property bool hollow: Config.barArranging && cells.length === 0
        visible: !carried && (cells.some(c => c.wanted && !c.carried && !c.overflowed) || hollow)
        function settle() { carried = false; toggle.carried = false; }
        function relayout() { for (const c of cells) c.relayout(); toggle.relayout(); row.forceLayout(); }
        // Holding the window's title: how long it is without the title's own text (the things
        // beside it, the title's padding, a line between each two, the gripper), which is what
        // the line counts when it works out the title's room
        readonly property var stretchyCell: cells.find(c => c.stretchy && shows(c)) || null
        readonly property real fixedLength: {
            let sum = grip, n = 0;
            for (const c of order) {
                if (!shows(c)) continue;
                n++;
                sum += c.stretchy ? c.pad : (bar.vert ? c.height : c.width);
            }
            return sum + Math.max(0, n - 1);
        }
        readonly property real fullLength: hollow ? Math.max(30, bar.vert ? row.height : row.width) : bar.vert ? row.height : row.width
        readonly property real closedLength: bar.vert ? toggle.height : toggle.width
        length: (tuck ? closedLength + (fullLength - closedLength) * openness : fullLength) + grip
        // (only while it slides open or closed: clipped, its things' reach past it would be cut
        // off. Open or closed, nothing's past its edges to clip)
        clip: tuck && openness > 0 && openness < 1
        onOverChanged: if (over) closing.stop(); else if (box.expanded) closing.restart()
        // Stays open while one of its panels is open
        Timer { id: closing; interval: 4000; onTriggered: if (bar.popoutHere) restart(); else box.expanded = false }
        BarLine {
            id: row
            // Held at the end with the button, so the things slide out from it
            x: bar.vert ? 0 : box.tuckFrom === "start" ? box.grip : parent.width - width
            y: !bar.vert ? 0 : box.tuckFrom === "start" ? box.grip : parent.height - height
        }
        property alias row: row
        // The button that opens and closes it (while it tucks)
        Segment {
            id: toggle
            shell: box
            // (no name in the arrangement: it isn't picked up by itself. It's its container's, set
            // up in the container's options)
            isToggle: true
            iconCode: box.tuckIcon
            onClicked: { box.expanded = !box.expanded; closing.stop(); }
        }
        // Take its things, in order, with a line before each but the first
        function fill(things) {
            cells = things;
            const seq = order;
            // (a place to land before each thing, numbered as the arrangement's items are: the
            // button is one of them only in a container that always tucks)
            let n = 0;
            for (let i = 0; i < seq.length; i++) {
                const counted = seq[i] !== toggle || box.always;
                if (counted) slotComp.createObject(row, { to: box.index, slot: n });
                if (i > 0) sepComp.createObject(row, { shell: box, cell: seq[i] });
                seq[i].shell = box;
                seq[i].parent = row;
                if (counted) n++;
            }
            slotComp.createObject(row, { to: box.index, slot: n });
        }
    }

    // The highlight under the pointer for one of the tray's icons (or its open/close button):
    // the full height of the container over that icon's share of it, as a status icon's is.
    // Rounded where it's at the container's own end, fading out where it meets its neighbour
    component TrayFill: Rectangle {
        id: tf
        property bool lit: false
        property bool atStart: false        // the first thing in the tray (5 px in from its edge)
        property bool atEnd: false
        readonly property bool endFirst: atStart && trayCapsule.first
        readonly property bool endLast: atEnd && trayCapsule.last
        // (to the tray's edge, inside its bright line, or half the gap between icons)
        readonly property real before: atStart ? 5 - (endFirst ? bar.fillInset : 0) : 1
        readonly property real after: atEnd ? 5 - (endLast ? bar.fillInset : 0) : 1
        readonly property real across: bar.capsuleHeight - 2 * bar.fillInset
        x: bar.vert ? (parent.width - across) / 2 : -before
        y: bar.vert ? -before : (parent.height - across) / 2
        width: bar.vert ? across : parent.width + before + after
        height: bar.vert ? parent.height + before + after : across
        readonly property real fade: Math.min(0.45, 10 / Math.max(1, bar.vert ? height : width))
        gradient: Gradient {
            orientation: bar.vert ? Gradient.Vertical : Gradient.Horizontal
            GradientStop { position: 0.0; color: tf.endFirst ? bar.hoverFill : "transparent" }
            GradientStop { position: tf.fade; color: bar.hoverFill }
            GradientStop { position: 1 - tf.fade; color: bar.hoverFill }
            GradientStop { position: 1.0; color: tf.endLast ? bar.hoverFill : "transparent" }
        }
        readonly property real inner: Math.max(0, bar.capsuleRadius - bar.fillInset)
        topLeftRadius: Config.corner(endFirst ? inner : 0)
        bottomLeftRadius: Config.corner((bar.vert ? endLast : endFirst) ? inner : 0)
        topRightRadius: Config.corner((bar.vert ? endFirst : endLast) ? inner : 0)
        bottomRightRadius: Config.corner(endLast ? inner : 0)
        opacity: lit ? bar.hoverStrength : 0                                 // (at once: CONVENTIONS, the muted hover)
    }

    // A dashed outline round its parent (a Rectangle: it takes its rounding), for the things
    // marked out while the bar's being arranged: containers, flexible spaces, the active
    // window, the place something would land. Heavier, in the full accent, round the one picked
    // The dashes round something on the bar while it's arranged: bolder and solid accent on the
    // one picked up
    component PickDashes: Dashes {
        property bool picked: false
        colour: picked ? bar.accent : Qt.rgba(bar.accent.r, bar.accent.g, bar.accent.b, 0.55)
        line: picked ? 2 : 1
    }

    // The line between two things in a container: shown when the thing after it shows and
    // isn't the first
    component Separator: Item {
        property var shell: null
        property var cell: null
        visible: shell && cell ? shell.sepBefore(cell) : true
        width: bar.vert ? bar.capsuleHeight : 1
        height: bar.vert ? 1 : bar.capsuleHeight
        Rectangle {
            anchors.centerIn: parent
            width: bar.vert ? parent.width * 0.5 : 1
            height: bar.vert ? 1 : parent.height * 0.5
            color: bar.separatorColor
        }
    }
}
