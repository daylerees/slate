// Settings' SearchField (../settings/SearchField.qml), for Notes: a magnifier, the words and an ×
// to clear them
import QtQuick

Rectangle {
    id: box
    property alias text: input.text
    property alias input: input
    property string hint: ""
    signal keyPressed(var e)
    height: 34; radius: Theme.corner(9)
    color: Theme.faint
    border.width: input.activeFocus ? 1 : 0; border.color: Theme.accent
    HoverHandler { cursorShape: Qt.IBeamCursor }
    TapHandler { onTapped: input.forceActiveFocus(); property bool keyboardExempt: true }     // (the words take Tab themselves)
    Text {
        id: glass
        anchors { left: parent.left; leftMargin: 11; verticalCenter: parent.verticalCenter }
        text: Theme.glyph(0xEB1C)
        color: Theme.dim; font.family: Theme.iconFont; font.pixelSize: 15
    }
    TextInput {
        id: input
        activeFocusOnTab: true
        anchors { left: glass.right; leftMargin: 8; right: clear.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
        color: Theme.text; font.family: Theme.font; font.pixelSize: Theme.textSize(13)
        selectionColor: Theme.accent; selectedTextColor: Theme.accentText
        clip: true
        Accessible.role: Accessible.EditableText
        Accessible.name: box.hint
        Keys.onPressed: e => box.keyPressed(e)
        Text {
            visible: input.text === ""
            anchors.verticalCenter: parent.verticalCenter
            text: box.hint
            color: Theme.dim; font: input.font
        }
    }
    Text {
        id: clear
        visible: input.text !== ""
        width: visible ? implicitWidth : 0
        anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
        text: Theme.glyph(0xEB55)
        color: clearHover.hovered ? Theme.text : Theme.dim
        font.family: Theme.iconFont; font.pixelSize: 14
        Accessible.role: Accessible.Button
        Accessible.name: "Clear"
        HoverHandler { id: clearHover }
        // (by keyboard: Escape clears the words)
        ClickTap { onTapped: { input.text = ""; input.forceActiveFocus(); } property bool keyboardExempt: true }
    }
}
