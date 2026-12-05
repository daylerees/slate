// Slate's screen-sharing picker: when an app asks to share your screen (a browser, Discord,
// OBS…), Hyprland's portal runs bin/slate-share-picker (once Settings → Screenshots → Slate's
// screen-sharing picker is on), which asks here what to share and waits for the answer
// (scripts/share-picker.py). A card like the confirmation window's: your screens, your windows
// and "An area", the choice to let the app share it again without asking, Cancel and Share.
//
//   share pick <id> <json>   show it: {screens: [{name, x, y, w, h}], windows: [{id, cls, title,
//                            address}], remember} (what the portal offers)
//   share answer <id>        "" while you choose; then {"kind", "remember", …} or {"kind": "cancel"}
//   share withdraw <id>      the helper gave up waiting: close it
//
// Keys: arrows move between the choices, Tab to the switch and the buttons, Enter shares, Escape
// cancels. Game mode shows the apps' icons and a screen's outline instead of pictures.

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

PanelWindow {
    id: root

    // ---- Look (the confirmation window's) -----------------------------------
    readonly property color cardColor: Config.surface(Config.palette.base)
    readonly property color fieldColor: Config.raised(Config.palette.card)
    readonly property color textColor: Config.palette.text
    readonly property color dimTextColor: Config.palette.dim
    readonly property color accent: Config.accent
    readonly property color accentText: Config.palette.accentText
    readonly property string fontFamily: Config.s.fontFamily
    readonly property bool live: !Config.gameMode

    // ---- The question --------------------------------------------------------
    property string qid: ""
    property var offered: ({ screens: [], windows: [] })
    property bool remember: false
    property var answers: ({})               // qid → the answer, until the helper reads it
    property bool picking: false             // dragging out an area (the card's hidden meanwhile)
    readonly property bool shown: qid !== "" && !picking

    // Every choice, in order: the screens, the windows, then an area
    readonly property var choices: {
        const c = [];
        for (const s of offered.screens || []) c.push({ kind: "screen", screen: s, label: screenLabel(s), code: 0xEA89 });
        for (const w of offered.windows || []) c.push({ kind: "window", win: w, label: w.title || w.cls || "A window", code: 0xEFE6,
                                                        toplevel: toplevelOf(w.address) });
        if ((offered.screens || []).length > 0) c.push({ kind: "region", label: "An area", code: 0xEEAE });
        return c;
    }
    property int index: 0
    property int focusZone: 0                // 0 the choices, 1 the switch, 2 Cancel, 3 Share

    function screenLabel(s) {
        const n = Quickshell.screens.length;
        const q = Quickshell.screens.find(x => x.name === s.name);
        const model = q && q.model ? q.model : "";
        return n <= 1 ? "Your screen" : (model !== "" ? model + " (" + s.name + ")" : s.name);
    }
    function toplevelOf(address) {
        if (!address) return null;
        // (the portal gives Hyprland's address, in hex here: scripts/share-picker.py)
        const a = String(address).replace(/^0x/, "");
        return Hyprland.toplevels.values.find(t => String(t.address).replace(/^0x/, "") === a) || null;
    }

    function ask(id, spec) {
        let s = {};
        try { s = JSON.parse(spec); } catch (e) { return; }
        if (qid !== "") finish({ kind: "cancel" });          // (one at a time: an older question is cancelled)
        offered = { screens: Array.isArray(s.screens) ? s.screens : [], windows: Array.isArray(s.windows) ? s.windows : [] };
        remember = s.remember === true;
        index = 0;
        focusZone = 0;
        picking = false;
        screen = Config.focusedScreen;
        qid = id;
        Config.attention();
    }
    function finish(answer) {
        if (qid === "") return;
        const a = Object.assign({}, answers);
        a[qid] = JSON.stringify(answer);
        answers = a;
        qid = "";
        picking = false;
    }
    function cancel() { finish({ kind: "cancel" }); }
    function share() {
        const c = choices[index];
        if (!c) return;
        if (c.kind === "screen") finish({ kind: "screen", name: c.screen.name, remember: remember });
        else if (c.kind === "window") finish({ kind: "window", id: c.win.id, remember: remember });
        else { picking = true; slurp.running = true; }
    }
    function move(step) {
        if (choices.length === 0) return;
        index = Math.max(0, Math.min(choices.length - 1, index + step));
        focusZone = 0;
    }

    // An area: dragged out with slurp (as screenshots do), in the screen's own coordinates
    Process {
        id: slurp
        command: ["slurp", "-f", "%o %x %y %w %h"]
        stdout: StdioCollector { id: slurpOut }
        onExited: code => {
            const parts = slurpOut.text.trim().split(/\s+/);
            const s = parts.length === 5 ? (root.offered.screens || []).find(x => x.name === parts[0]) : null;
            if (code !== 0 || !s) { root.picking = false; return; }     // (Esc: back to the choices)
            const [x, y, w, h] = parts.slice(1).map(Number);
            root.finish({ kind: "region", name: s.name, x: Math.max(0, x - s.x), y: Math.max(0, y - s.y), w: w, h: h, remember: root.remember });
        }
    }

    // ---- Naming it in the portal's settings ------------------------------------
    // Settings → Screenshots → Slate's screen-sharing picker: one marked line in
    // ~/.config/hypr/xdph.conf, put in or taken out (scripts/share-picker.py setup), as Slate
    // starts and when the setting changes. A moment after either, so settings that arrive as
    // Slate starts are what's used
    Timer { id: setupLater; interval: 1500; running: true; onTriggered: setup.go() }
    Connections { target: Config.s; function onSharePickerChanged() { setupLater.restart(); } }
    Process {
        id: setup
        function go() {
            if (running) { setupLater.restart(); return; }
            command = Config.s.sharePicker
                ? ["python3", Quickshell.shellPath("scripts/share-picker.py"), "setup", "on", Quickshell.shellPath("bin/slate-share-picker")]
                : ["python3", Quickshell.shellPath("scripts/share-picker.py"), "setup", "off"];
            running = true;
        }
        onExited: code => Config.sharePickerNote = code === 3
            ? "Hyprland's portal already uses another picker (named in ~/.config/hypr/xdph.conf), so Slate left it as it is" : ""
    }

    IpcHandler {
        target: "share"
        function pick(id: string, spec: string): void { root.ask(id, spec); }
        function answer(id: string): string {
            const a = root.answers[id];
            if (a === undefined) return id === root.qid ? "waiting" : JSON.stringify({ kind: "cancel" });
            const rest = Object.assign({}, root.answers);
            delete rest[id];
            root.answers = rest;
            return a;
        }
        function withdraw(id: string): void { if (id === root.qid) { root.qid = ""; root.picking = false; } }
        // (the tests: choose, share and cancel as the keys would)
        function testChoose(i: int): void { if (Config.testMode) { root.index = i; } }
        function testShare(): void { if (Config.testMode) root.share(); }
        function testCancel(): void { if (Config.testMode) root.cancel(); }
        function testRemember(on: bool): void { if (Config.testMode) root.remember = on; }
    }
    function testState() {
        return { shown: shown, qid: qid, index: index, remember: remember, focusZone: focusZone,
                 choices: choices.map(c => ({ kind: c.kind, label: c.label, preview: !!c.toplevel })) };
    }

    // ---- Window --------------------------------------------------------------
    property real fade: shown ? 1 : 0
    Behavior on fade { NumberAnimation { duration: Config.ms(180); easing.type: Easing.OutCubic } }

    visible: shown || fade > 0
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "slate-share-picker"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    DialogBackdrop { fade: root.fade; active: root.shown; onDismissed: root.cancel() }

    DialogCard {
        id: card
        fade: root.fade
        width: Math.min(root.width - 48, 4 * tileW + 3 * 12 + 48)
        height: content.implicitHeight + 48
        color: root.cardColor
        readonly property real tileW: 168
        readonly property real tileH: 150
        readonly property int perRow: Math.max(1, Math.floor((width - 48 + 12) / (tileW + 12)))

        FocusScope {
            anchors.fill: parent
            focus: root.shown
            Keys.onPressed: e => {
                const k = e.key;
                if (k === Qt.Key_Escape) root.cancel();
                else if (k === Qt.Key_Tab) root.focusZone = (root.focusZone + 1) % 4;
                else if (k === Qt.Key_Backtab) root.focusZone = (root.focusZone + 3) % 4;
                else if (root.focusZone === 0 && k === Qt.Key_Left) root.move(-1);
                else if (root.focusZone === 0 && k === Qt.Key_Right) root.move(1);
                else if (root.focusZone === 0 && k === Qt.Key_Up) root.move(-card.perRow);
                else if (root.focusZone === 0 && k === Qt.Key_Down) root.move(card.perRow);
                else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) {
                    if (root.focusZone === 1) root.remember = !root.remember;
                    else if (root.focusZone === 2) root.cancel();
                    else root.share();
                } else return;
                e.accepted = true;
            }

            Column {
                id: content
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 24 }
                spacing: 0

                DialogIcon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    color: root.fieldColor
                    code: 0xED18     // screen-share
                    glyph: root.accent
                }
                Item { width: 1; height: 16 }
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: "Choose what to share"
                    color: root.textColor
                    font.family: root.fontFamily; font.pixelSize: Config.text(18); font.weight: Font.DemiBold
                }
                Item { width: 1; height: 6 }
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    text: "An app would like to see your screen. It sees only what you choose, until you stop sharing."
                    color: root.dimTextColor
                    font.family: root.fontFamily; font.pixelSize: Config.text(13); font.weight: Font.Medium
                }
                Item { width: 1; height: 18 }

                // The choices (scrolling, with the shades and the scrollbar, when there are many)
                Item {
                width: parent.width
                height: choiceList.height
                Flickable {
                    id: choiceList
                    width: parent.width - (scrollbar.visible ? 14 : 0)
                    height: Math.min(grid.implicitHeight, Math.max(card.tileH, root.height * 0.5))
                    contentHeight: grid.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    SmoothWheel { flick: choiceList }
                    Accessible.role: Accessible.List
                    Accessible.name: "What to share"
                    Flow {
                        id: grid
                        width: choiceList.width
                        spacing: 12
                        Repeater {
                            model: root.choices
                            delegate: Rectangle {
                                id: tile
                                required property var modelData
                                required property int index
                                readonly property bool chosen: root.index === index
                                // (kept in view as the arrows move)
                                onChosenChanged: {
                                    if (!chosen) return;
                                    if (y < choiceList.contentY) choiceList.contentY = y;
                                    else if (y + height > choiceList.contentY + choiceList.height) choiceList.contentY = y + height - choiceList.height;
                                }
                                width: card.tileW; height: card.tileH
                                radius: Config.corner(12)
                                color: chosen ? root.accent : Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0)
                                Behavior on color { ColorAnimation { duration: Config.ms(100) } }
                                HoverFill { base: root.fieldColor; hovered: tileHover.hovered; gone: tile.chosen; radius: parent.radius }
                                HoverHandler { id: tileHover }
                                ClickTap {
                                    onTapped: { root.index = tile.index; root.focusZone = 0; }
                                    onDoubleTapped: { root.index = tile.index; root.share(); }
                                }
                                Accessible.role: Accessible.ListItem
                                Accessible.name: tile.modelData.label
                                Accessible.selected: tile.chosen
                                Accessible.onPressAction: { root.index = tile.index; root.share(); }
                                // The keyboard's ring, on the chosen one while the choices have it
                                Rectangle {
                                    anchors { fill: parent; margins: -4 }
                                    radius: Config.corner(parent.radius + 4)
                                    color: "transparent"
                                    border.width: 2; border.color: root.accent
                                    opacity: tile.chosen && root.focusZone === 0 ? 0.55 : 0
                                    Behavior on opacity { NumberAnimation { duration: Config.ms(100) } }
                                }
                                // The picture: the screen, the window, or an icon
                                Item {
                                    id: pic
                                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                                    height: parent.height - 48
                                    readonly property var qscreen: tile.modelData.kind === "screen"
                                        ? (Quickshell.screens.find(x => x.name === tile.modelData.screen.name) || null) : null
                                    // (a screen, through WindowPreview too: it takes a screen as its window)
                                    WindowPreview {
                                        id: screenShot
                                        anchors.centerIn: parent
                                        visible: root.live && hasContent
                                        readonly property real ratio: sourceSize.height > 0 ? sourceSize.width / sourceSize.height : 16 / 10
                                        width: Math.min(parent.width, parent.height * ratio); height: width / ratio
                                        window: root.shown && root.live && pic.qscreen ? pic.qscreen : null
                                        address: ""            // (a screen: never closes)
                                        running: root.shown
                                        rate: 5
                                    }
                                    WindowPreview {
                                        id: winShot
                                        anchors.centerIn: parent
                                        visible: root.live && hasContent
                                        readonly property real ratio: sourceSize.height > 0 ? sourceSize.width / sourceSize.height : 16 / 10
                                        width: Math.min(parent.width, parent.height * ratio); height: width / ratio
                                        window: root.shown && root.live && tile.modelData.toplevel ? tile.modelData.toplevel.wayland : null
                                        address: tile.modelData.toplevel ? tile.modelData.toplevel.address : ""
                                        running: root.shown
                                        rate: 10
                                    }
                                    // An app's tile, without a picture of its window
                                    Image {
                                        id: appTile
                                        readonly property string key: tile.modelData.kind !== "window" ? ""
                                            : tile.modelData.toplevel ? Config.appIdOf(tile.modelData.toplevel.wayland) : tile.modelData.win.cls
                                        anchors.centerIn: parent
                                        visible: key !== "" && !winShot.visible && status === Image.Ready
                                        width: 56; height: 56
                                        source: key !== "" ? "file://" + Config.tilePath(key) + "?v=" + Config.tileVersion : ""
                                        sourceSize: Qt.size(128, 128)
                                        smooth: true; mipmap: true
                                        layer.enabled: Config.iconTint > 0; layer.effect: IconTint {}
                                        IconPlate { anchors.fill: parent; z: -1 }
                                    }
                                    Text {
                                        anchors.centerIn: parent
                                        visible: !screenShot.visible && !winShot.visible && !appTile.visible
                                        text: String.fromCodePoint(tile.modelData.code)
                                        color: tile.chosen ? root.accentText : root.dimTextColor
                                        font.family: Config.iconFont; font.pixelSize: 40
                                    }
                                }
                                Text {
                                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 12; bottomMargin: 12 }
                                    horizontalAlignment: Text.AlignHCenter
                                    textFormat: Text.PlainText        // never markup: a window's title is the app's to choose
                                    text: tile.modelData.label
                                    elide: Text.ElideRight
                                    color: tile.chosen ? root.accentText : root.textColor
                                    Behavior on color { ColorAnimation { duration: Config.ms(100) } }
                                    font.family: root.fontFamily; font.pixelSize: Config.text(12); font.weight: Font.Medium
                                }
                            }
                        }
                    }
                }
                ScrollShade {
                    anchors { left: choiceList.left; right: choiceList.right; top: choiceList.top }
                    cornerRadius: 12
                    distance: choiceList.contentY
                }
                ScrollShade {
                    atBottom: true
                    anchors { left: choiceList.left; right: choiceList.right; bottom: choiceList.bottom }
                    cornerRadius: 12
                    distance: choiceList.contentHeight - choiceList.height - choiceList.contentY
                }
                ThinScrollbar {
                    id: scrollbar
                    flick: choiceList
                    color: root.textColor
                    anchors { top: choiceList.top; bottom: choiceList.bottom; left: choiceList.right; leftMargin: 6 }
                }
                }
                Item { width: 1; height: 16 }

                // Let it share again without asking (the portal's restore token)
                Rectangle {
                    id: again
                    width: parent.width
                    height: againText.implicitHeight + 24
                    radius: Config.corner(12)
                    color: "transparent"
                    HoverFill { base: root.fieldColor; hovered: againHover.hovered; radius: parent.radius }
                    HoverHandler { id: againHover }
                    ClickTap { onTapped: { root.remember = !root.remember; root.focusZone = 1; } }
                    Accessible.role: Accessible.CheckBox
                    Accessible.name: againTitle.text
                    Accessible.checkable: true
                    Accessible.checked: root.remember
                    Accessible.onToggleAction: root.remember = !root.remember
                    Rectangle {
                        anchors { fill: parent; margins: -4 }
                        radius: Config.corner(parent.radius + 4)
                        color: "transparent"
                        border.width: 2; border.color: root.textColor
                        opacity: root.focusZone === 1 ? 0.35 : 0
                        Behavior on opacity { NumberAnimation { duration: Config.ms(100) } }
                    }
                    Column {
                        id: againText
                        anchors { left: parent.left; leftMargin: 14; right: againSwitch.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                        spacing: 2
                        Text {
                            id: againTitle
                            width: parent.width
                            text: "Remember this choice"
                            color: root.textColor
                            font.family: root.fontFamily; font.pixelSize: Config.text(13); font.weight: Font.DemiBold
                        }
                        Text {
                            width: parent.width
                            wrapMode: Text.WordWrap
                            text: "The app can share the same thing again next time without asking"
                            color: root.dimTextColor
                            font.family: root.fontFamily; font.pixelSize: Config.text(12); font.weight: Font.Medium
                        }
                    }
                    Toggle {
                        id: againSwitch
                        anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                        plain: true; hovered: againHover.hovered
                        checked: root.remember
                        offColor: Config.palette.control
                        knobOn: root.accentText; knobOff: root.textColor
                    }
                }
                Item { width: 1; height: 16 }

                Row {
                    width: parent.width
                    spacing: 10
                    DialogButton {
                        width: (parent.width - parent.spacing) / 2
                        label: "Cancel"
                        focused: root.focusZone === 2
                        ring: true; fill: root.fieldColor; textColor: root.textColor; accentText: root.accentText
                        onClicked: root.cancel()
                    }
                    DialogButton {
                        width: (parent.width - parent.spacing) / 2
                        label: root.choices[root.index] && root.choices[root.index].kind === "region" ? "Choose an area" : "Share"
                        primary: true
                        focused: root.focusZone === 3
                        ring: true; fill: root.fieldColor; textColor: root.textColor; accentText: root.accentText
                        dimmed: root.choices.length === 0
                        onClicked: root.share()
                    }
                }
            }
        }
    }
}
