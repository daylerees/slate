// Confirmation dialog in the middle of the screen over a dimmed desktop: for log out /
// restart / shut down, and for anything else that needs a yes first (deleting a space…).
// Keyboard: Left/Right or Tab pick a button (the action is picked first), Enter or Space
// presses it, Escape or a click outside cancels. (Your apps are kept for the next login as you
// leave, whichever you choose: Settings → Startup Apps → Your apps from last time.)
// Open with powerConfirm.ask("<logout|reboot|shutdown>"), or from anywhere with:
//   slate ipc call power confirm shutdown
// For other questions:
//   powerConfirm.confirmWith({ title: "Delete “Work”?", body: "…", button: "Delete",
//                              code: 0xEB41, danger: true }, () => { … })
// A question can also have a switch to go further (option: { label, detail }; its answer is
// passed to onConfirm), and something to run if it's cancelled (onCancel).

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

PanelWindow {
    id: root

    // ---- Look --------------------------------------------------------------
    readonly property color cardColor: Config.surface(Config.palette.base)     // same as the top bar
    readonly property color buttonColor: Config.palette.card   // bar capsules
    readonly property color textColor: Config.palette.text
    readonly property color dimTextColor: Config.palette.dim
    readonly property color accent: Config.accent
    readonly property color accentText: Config.palette.accentText
    readonly property color danger: Config.palette.danger
    readonly property string fontFamily: Config.s.fontFamily
    readonly property int fadeMs: 180

    // ---- Actions -----------------------------------------------------------
    readonly property var actions: ({
        logout:   { title: "Log out?",   body: "Your apps will close and you'll be back at the login screen. See you soon.", button: "Log out",   code: 0xEBA8, danger: false },
        reboot:   { title: "Restart?",   body: "Your apps will close and your computer will restart. Back in a moment.",          button: "Restart",   code: 0xEB13, danger: false },
        shutdown: { title: "Shut down?", body: "Your apps will close and your computer will turn off. See you next time.",         button: "Shut down", code: 0xEB0D, danger: true }
    })

    property string action: ""                 // action being asked about ("custom": confirmWith)
    property bool shown: false
    property var custom: null                  // confirmWith: what to show, and what to run
    property var customAction: null
    property var customCancel: null
    property bool customOption: false          // the question's own switch (custom.option), off to start
    readonly property var info: action === "custom" && custom ? custom : (actions[action] ?? actions.shutdown)

    property int focusedButton: 1          // 0 = Cancel, 1 = the action, 2 = the question's switch
    // The switch row: a question's own option (Up or Tab reaches it, Enter or Space flips it)
    readonly property bool hasOption: action === "custom" && !!custom && !!custom.option
    readonly property bool optionOn: customOption
    function flipOption() { customOption = !customOption; }
    readonly property var focusOrder: hasOption ? [2, 0, 1] : [0, 1]   // Tab order, top to bottom
    function ask(name) {
        if (!actions[name]) return;
        open(name);
    }
    // A question can also ask for a line of text (naming a workspace): spec.input is
    // { text, placeholder, maxLength }; the field has the keyboard, Enter confirms, and onConfirm
    // gets what was typed as its second argument. It opens without the attention sound: you
    // asked for it, Slate isn't asking you.
    readonly property bool hasInput: action === "custom" && !!custom && !!custom.input
    property alias inputText: field.text
    readonly property bool inputHidden: field.echoMode === TextInput.Password      // (the tests)
    readonly property int inputLength: field.text.length                            // (the tests: how much is typed, never what)
    // Any other question: spec is { title, body, button, code, danger, option?, cancelLabel?, input?, id?, long? }; onConfirm runs on
    // yes (given the option's answer), onCancel (if any) on no
    // A question asked while another is showing waits its turn (it used to replace it, and the
    // first was never answered)
    property var waiting: []
    onShownChanged: if (!shown && waiting.length > 0) nextQuestion.restart()
    Timer {
        id: nextQuestion
        interval: root.fadeMs + 80           // once this one has faded out, so it's clearly a new one
        onTriggered: {
            if (root.shown) return;          // something else came up first: after that, then
            if (root.waiting.length === 0) return;
            const q = root.waiting[0];
            root.waiting = root.waiting.slice(1);
            root.confirmWith(q.spec, q.onConfirm, q.onCancel);
        }
    }
    function confirmWith(spec, onConfirm, onCancel) {
        if (shown) { waiting = waiting.concat([{ spec: spec, onConfirm: onConfirm, onCancel: onCancel }]); return; }
        custom = spec;
        customAction = onConfirm;
        customCancel = onCancel || null;
        customOption = false;
        field.text = spec.input ? String(spec.input.text || "") : "";
        open("custom");
        focusedButton = spec.input ? 1 : 0;      // Cancel first: Enter alone doesn't delete things
        if (spec.input) Qt.callLater(() => { field.forceActiveFocus(); field.selectAll(); });
    }
    // Take a question back before it's answered (spec.id), whether it's showing or waiting its
    // turn: neither its onConfirm nor its onCancel runs. For questions asked on something
    // else's behalf that has stopped waiting (AssistantGate.qml)
    function withdraw(id) {
        if (!id) return;
        waiting = waiting.filter(q => !(q.spec && q.spec.id === id));
        if (shown && action === "custom" && custom && custom.id === id) {
            customAction = null; customCancel = null;
            shown = false;
        }
    }
    function open(name) {
        screen = Config.focusedScreen;     // open on the focused screen
        action = name;
        focusedButton = 1;
        shown = true;
        // (with a line to type, it's usually you asking, so no sound; a question that comes by
        // itself with one, like a network asking for its password, says `attention`)
        if (!hasInput || (custom && custom.attention)) Config.attention();
        Qt.callLater(() => keys.forceActiveFocus());
    }
    function press() {
        if (focusedButton === 2) flipOption();
        else if (focusedButton === 0) cancel();
        else confirm();
    }
    function step(d) {
        const i = focusOrder.indexOf(focusedButton);
        focusedButton = focusOrder[(i + d + focusOrder.length) % focusOrder.length];
    }
    function cancel() {
        if (!shown) return;
        shown = false;
        const c = action === "custom" ? customCancel : null;
        customAction = null; customCancel = null;
        field.text = "";
        if (c) c();
    }
    function confirm() {
        if (!shown) return;
        shown = false;
        if (action === "custom") {
            const f = customAction, opt = customOption, typed = field.text;
            customAction = null; customCancel = null;
            field.text = "";                 // (handed on once, not kept here: it may be a password)
            if (f) f(opt, typed);
            return;
        }
        Config.sessionAction(action);
    }

    IpcHandler {
        target: "power"
        function confirm(action: string): void { root.ask(action); }
        function cancel(): void { root.cancel(); }
    }

    // ---- Window ------------------------------------------------------------
    property real fade: shown ? 1 : 0
    Behavior on fade { NumberAnimation { duration: Config.ms(root.fadeMs); easing.type: Easing.OutCubic } }

    visible: shown || fade > 0
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "slate-confirm"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    // Dimmed desktop; click it to cancel
    DialogBackdrop { fade: root.fade; active: root.shown; onDismissed: root.cancel() }

    // ---- Card --------------------------------------------------------------
    DialogCard {
        id: card
        fade: root.fade
        width: root.info.long ? 470 : 380
        height: content.implicitHeight + 48
        color: root.cardColor

        FocusScope {
            id: keys
            anchors.fill: parent
            focus: root.shown
            Keys.onPressed: e => {
                switch (e.key) {
                case Qt.Key_Escape: root.cancel(); break;
                case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Space: root.press(); break;
                case Qt.Key_Left: root.focusedButton = 0; break;
                case Qt.Key_Right: root.focusedButton = 1; break;
                case Qt.Key_Up: if (root.hasOption) root.focusedButton = 2; break;
                case Qt.Key_Down: if (root.focusedButton === 2) root.focusedButton = 1; break;
                case Qt.Key_Tab: root.step(1); break;
                case Qt.Key_Backtab: root.step(-1); break;
                default: return;
                }
                e.accepted = true;
            }

            Column {
                id: content
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 24 }
                spacing: 0

                // Icon
                DialogIcon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    color: root.buttonColor
                    code: root.info.code
                    glyph: root.info.danger ? root.danger : root.info.code === 0xF014 ? Config.pageColour("assistant") : root.accent
                }
                Item { width: 1; height: 16 }
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: root.info.title
                    textFormat: Text.PlainText        // never markup: some questions carry names other programs chose
                    wrapMode: Text.WordWrap
                    color: root.textColor
                    font.family: root.fontFamily
                    font.pixelSize: Config.text(18)
                    font.weight: Font.DemiBold
                }
                Item { width: 1; height: 6 }
                Text {
                    width: parent.width
                    // A long question of Slate's own (spec.long): read from the left, with bold
                    // headings and a link. Everything else is plain text, markup and all
                    horizontalAlignment: root.info.long ? Text.AlignLeft : Text.AlignHCenter
                    textFormat: root.info.long ? Text.StyledText : Text.PlainText
                    linkColor: root.accent
                    onLinkActivated: link => Qt.openUrlExternally(link)
                    wrapMode: Text.WordWrap
                    text: root.info.body
                    color: root.dimTextColor
                    font.family: root.fontFamily
                    font.pixelSize: Config.text(13)
                    font.weight: Font.Medium
                }
                // A code to check or type (spec.shown: a Bluetooth pairing code), large and
                // spaced out on a tile of its own, so it can be read across the room
                Item { width: 1; height: 16; visible: shownCode.visible }
                Rectangle {
                    id: shownCode
                    readonly property string value: root.action === "custom" && root.custom && root.custom.shown ? String(root.custom.shown) : ""
                    visible: value !== ""
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: codeText.implicitWidth + 40; height: codeText.implicitHeight + 20
                    radius: Config.corner(12)
                    color: root.buttonColor
                    Text {
                        id: codeText
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: shownCode.value
                        color: root.textColor
                        font.family: root.fontFamily
                        font.pixelSize: Config.text(30)
                        font.weight: Font.DemiBold
                        font.letterSpacing: 6
                    }
                    Accessible.role: Accessible.StaticText
                    Accessible.name: shownCode.value.split("").join(" ")
                }
                Item { width: 1; height: 22 }

                // A line of text to type (spec.input), like the Spaces panel's name field
                Rectangle {
                    visible: root.hasInput
                    width: parent.width; height: 38; radius: Config.corner(10)
                    color: root.buttonColor
                    border.width: field.activeFocus ? 1 : 0
                    border.color: root.accent
                    TextInput {
                        id: field
                        anchors { fill: parent; leftMargin: 14; rightMargin: 14 }
                        verticalAlignment: TextInput.AlignVCenter
                        clip: true
                        color: root.textColor
                        selectionColor: root.accent; selectedTextColor: root.accentText
                        font.family: root.fontFamily; font.pixelSize: Config.text(14)
                        maximumLength: root.hasInput && root.custom.input.maxLength ? root.custom.input.maxLength : 200
                        // (input.secret: a password, a PIN: shown as dots)
                        echoMode: root.hasInput && root.custom.input.secret ? TextInput.Password : TextInput.Normal
                        passwordCharacter: "•"
                        selectByMouse: true
                        onAccepted: root.confirm()
                        Keys.onEscapePressed: root.cancel()
                        // Tab: on to the buttons
                        Keys.onTabPressed: { root.focusedButton = 0; keys.forceActiveFocus(); }
                    }
                    Text {
                        anchors { fill: parent; leftMargin: 14; rightMargin: 14 }
                        verticalAlignment: Text.AlignVCenter
                        visible: field.text === "" && root.hasInput
                        textFormat: Text.PlainText        // never markup
                        text: root.hasInput ? root.custom.input.placeholder || "" : ""
                        color: root.dimTextColor
                        font.family: root.fontFamily; font.pixelSize: Config.text(14)
                        elide: Text.ElideRight
                    }
                }
                Item { width: 1; height: 16; visible: root.hasInput }

                // The question's own option
                Rectangle {
                    id: reopen
                    visible: root.hasOption
                    width: parent.width
                    height: reopenText.implicitHeight + 24
                    radius: Config.corner(12)
                    readonly property bool on: root.optionOn
                    color: "transparent"
                    HoverFill { base: root.buttonColor; hovered: reopenHover.hovered; radius: parent.radius }
                    HoverHandler { id: reopenHover; onHoveredChanged: if (hovered) root.focusedButton = 2 }
                    ClickTap { onTapped: root.flipOption() }
                    // Keyboard focus ring, as on the buttons
                    Rectangle {
                        anchors { fill: parent; margins: -4 }
                        radius: Config.corner(parent.radius + 4)
                        color: "transparent"
                        border.width: 2; border.color: root.textColor
                        opacity: root.focusedButton === 2 ? 0.35 : 0
                        Behavior on opacity { NumberAnimation { duration: Config.ms(100) } }
                    }
                    Column {
                        id: reopenText
                        anchors { left: parent.left; leftMargin: 14; right: reopenSwitch.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                        spacing: 2
                        Text {
                            width: parent.width
                            text: root.custom && root.custom.option ? root.custom.option.label : ""
                            color: root.textColor
                            font.family: root.fontFamily; font.pixelSize: Config.text(13); font.weight: Font.DemiBold
                        }
                        Text {
                            width: parent.width
                            wrapMode: Text.WordWrap
                            visible: text !== ""
                            text: root.custom && root.custom.option ? root.custom.option.detail || "" : ""
                            color: root.dimTextColor
                            font.family: root.fontFamily; font.pixelSize: Config.text(12); font.weight: Font.Medium
                        }
                    }
                    Toggle {
                        id: reopenSwitch
                        anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                        plain: true; hovered: reopenHover.hovered
                        checked: reopen.on
                        offColor: Config.palette.control
                        knobOn: root.accentText; knobOff: root.textColor
                    }
                }
                Item { width: 1; height: 16; visible: root.hasOption }

                // Buttons
                Row {
                    width: parent.width
                    spacing: 10
                    DialogButton {
                        width: (parent.width - parent.spacing) / 2
                        label: (root.action === "custom" && root.custom && root.custom.cancelLabel) || "Cancel"
                        focused: root.focusedButton === 0
                        ring: true; fill: root.buttonColor; textColor: root.textColor; accentText: root.accentText
                        onHoveredChanged: if (hovered) root.focusedButton = 0
                        onClicked: root.cancel()
                    }
                    DialogButton {
                        width: (parent.width - parent.spacing) / 2
                        label: root.info.button
                        primary: true
                        focused: root.focusedButton === 1
                        ring: true; fill: root.buttonColor; textColor: root.textColor; accentText: root.accentText
                        danger: !!root.info.danger; dangerColor: root.danger
                        onHoveredChanged: if (hovered) root.focusedButton = 1
                        onClicked: root.confirm()
                    }
                }
            }
        }
    }
}
