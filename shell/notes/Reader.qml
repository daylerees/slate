// A note as you read it: its Markdown drawn as headings, paragraphs, lists with boxes to tick,
// code and tables. The note is never handed to Qt's own Markdown or rich text, which fetch the
// pictures a note names and show links that can say one address and go to another (a note may
// have come from anywhere: a synced folder, another app). scripts/safe_markdown.py --notes reads
// it into plain blocks, as it does Nova's answers, and they're drawn here with Slate's own
// items: every character escaped, then only the tags Slate writes (b, i, a span for code or dim
// words, and a link to a web or mail address, checked again when it's clicked).
import QtQuick
import Quickshell.Io

Flickable {
    id: reader
    property string text: ""                 // the note's Markdown
    property var blocks: []
    signal ticked(int line)                  // a box clicked: the note's line it's on
    contentWidth: width
    contentHeight: col.implicitHeight + 24
    FocusRing { round: 8 }          // (the note itself, while its keys scroll it)
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    // ---- Reading it: safe_markdown.py --notes, a moment after it changes ----------------------
    readonly property string script: Theme.slateDir + "/scripts/safe_markdown.py"
    onTextChanged: readSoon.restart()
    onVisibleChanged: if (visible) readSoon.restart()
    Timer { id: readSoon; interval: 120; onTriggered: if (reader.visible) { reading.running = false; reading.running = true; } }
    Process {
        id: reading
        command: ["python3", reader.script, "--notes"]
        stdinEnabled: true
        property string sent: ""
        onStarted: { sent = reader.text; write(sent); stdinEnabled = false; }
        onExited: stdinEnabled = true
        stdout: StdioCollector {
            onStreamFinished: {
                try { const b = JSON.parse(text); if (Array.isArray(b)) reader.blocks = b; } catch (e) {}
            }
        }
    }

    // ---- Words: escaped, then Slate's own tags --------------------------------------------------
    readonly property string codeFont: "monospace"
    function esc(s) { return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;"); }
    function hex(c) { return "#" + [c.r, c.g, c.b].map(v => Math.round(Math.max(0, Math.min(1, v)) * 255).toString(16).padStart(2, "0")).join(""); }
    // Only a web or mail address is ever a link, here and again when it's clicked
    function openable(link) { return /^(?:https?:\/\/|mailto:)[^\s<>"'`]+$/i.test(String(link || "")); }
    function rich(runs, strong) {
        let h = "";
        for (const r of runs || []) {
            let t = esc(r.text);
            if (r.code) t = "<span style=\"font-family:'" + codeFont + "'; background-color:" + hex(Theme.card) + "\"> " + t + " </span>";
            if (r.dim) t = "<span style=\"color:" + hex(Theme.dim) + "\">" + t + "</span>";
            if (r.italic) t = "<i>" + t + "</i>";
            if (r.bold) t = "<b>" + t + "</b>";
            if (r.link && openable(r.link)) t = "<a href=\"" + esc(r.link) + "\" style=\"color:" + hex(Theme.accent) + "\">" + t + "</a>";
            h += t;
        }
        if (strong) h = "<b>" + h + "</b>";
        return "<span style=\"white-space:pre-wrap\">" + h + "</span>";
    }

    // One block's words: selectable, links open in your browser
    component Words: TextEdit {
        property var runs: []
        property bool strong: false
        textFormat: TextEdit.RichText
        text: reader.rich(runs, strong)
        readOnly: true
        selectByMouse: true
        wrapMode: TextEdit.Wrap
        color: Theme.text
        selectionColor: Theme.accent; selectedTextColor: Theme.accentText
        font.family: Theme.font; font.pixelSize: Theme.textSize(14)
        onLinkActivated: link => { if (reader.openable(link)) Qt.openUrlExternally(link); }
        HoverHandler { cursorShape: parent.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.IBeamCursor }
        Accessible.role: Accessible.StaticText
        Accessible.name: (runs || []).map(r => r.text).join("")
    }

    Column {
        id: col
        width: reader.width - 8
        spacing: 10
        Repeater {
            model: reader.blocks
            delegate: Loader {
                required property var modelData
                width: col.width
                sourceComponent: modelData.type === "heading" ? heading
                               : modelData.type === "list" ? list
                               : modelData.type === "code" || modelData.type === "table" ? code
                               : paragraph
                property var block: modelData
            }
        }
    }

    Component {
        id: heading
        Words {
            readonly property var block: parent ? parent.block : ({})
            width: parent ? parent.width : 0
            runs: block.runs
            strong: true
            topPadding: 6
            font.pixelSize: Theme.textSize([0, 22, 19, 17, 15, 14, 14][block.level || 2] || 15)
            Accessible.role: Accessible.Heading
        }
    }
    Component {
        id: paragraph
        Words { readonly property var block: parent ? parent.block : ({}); width: parent ? parent.width : 0; runs: block.runs }
    }
    Component {
        id: code
        Rectangle {
            readonly property var block: parent ? parent.block : ({})
            width: parent ? parent.width : 0
            height: codeText.implicitHeight + 20
            radius: Theme.corner(8)
            color: Theme.card
            TextEdit {
                id: codeText
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                text: block.text
                textFormat: TextEdit.PlainText
                readOnly: true
                selectByMouse: true
                wrapMode: TextEdit.Wrap
                color: Theme.text
                selectionColor: Theme.accent; selectedTextColor: Theme.accentText
                font.family: reader.codeFont; font.pixelSize: Theme.textSize(13)
            }
        }
    }
    Component {
        id: list
        Column {
            id: listCol
            readonly property var block: parent ? parent.block : ({})
            width: parent ? parent.width : 0
            spacing: 4
            Repeater {
                model: listCol.block.items || []
                delegate: Item {
                    id: li
                    required property var modelData
                    readonly property bool isTask: modelData.check !== undefined
                    width: listCol.width
                    height: Math.max(liWords.implicitHeight, 24)
                    readonly property real indent: 6 + (modelData.level || 0) * 22
                    // A box to tick: the note's line changes, and it's saved as you'd typed it
                    Rectangle {
                        id: box
                        visible: li.isTask
                        x: li.indent; y: 2
                        width: 18; height: 18
                        radius: Theme.corner(5)
                        color: li.modelData.check ? Theme.accentFor(boxHover.hovered) : "transparent"
                        border.width: li.modelData.check ? 0 : 1.5
                        border.color: Theme.dim
                        HoverFill { hovered: boxHover.hovered && !li.modelData.check; radius: parent.radius }
                        Text {
                            anchors.centerIn: parent
                            visible: !!li.modelData.check
                            text: Theme.glyph(0xEA5E)
                            color: Theme.accentText
                            font.family: Theme.iconFont; font.pixelSize: 14
                        }
                        HoverHandler { id: boxHover }
                        ClickTap { onTapped: reader.ticked(li.modelData.line) }
                        activeFocusOnTab: visible
                        Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { reader.ticked(li.modelData.line); e.accepted = true; } }
                        Accessible.role: Accessible.CheckBox
                        Accessible.checkable: true
                        Accessible.checked: !!li.modelData.check
                        Accessible.name: (li.modelData.runs || []).map(r => r.text).join("")
                        Accessible.onToggleAction: reader.ticked(li.modelData.line)
                        Accessible.onPressAction: reader.ticked(li.modelData.line)
                        FocusRing { round: 7 }
                    }
                    Text {
                        id: marker
                        visible: !li.isTask
                        x: li.indent; y: 1
                        text: li.modelData.marker || "•"
                        color: Theme.dim
                        font.family: Theme.font; font.pixelSize: Theme.textSize(14)
                    }
                    Words {
                        id: liWords
                        anchors { left: parent.left; leftMargin: li.indent + 26; right: parent.right }
                        runs: li.modelData.runs
                        // (done: quieter, so what's left stands out)
                        opacity: li.modelData.check ? 0.55 : 1
                    }
                }
            }
        }
    }
}
