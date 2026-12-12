// Settings' IconButton (../settings/IconButton.qml), for Notes: a round icon button (Close…)
import QtQuick

Rectangle {
    id: iconButton
    property int icon                  // a Tabler glyph's code point
    property string name: ""           // what it does, for the screen reader
    signal clicked()
    Accessible.role: Accessible.Button
    Accessible.name: name
    Accessible.onPressAction: clicked()
    width: 34; height: 34; radius: Theme.corner(17)
    color: hov.hovered ? Theme.hover : "transparent"
    Text {
        anchors.centerIn: parent
        text: Theme.glyph(iconButton.icon)
        color: hov.hovered ? Theme.text : Theme.dim
        font.family: Theme.iconFont; font.pixelSize: 18
    }
    HoverHandler { id: hov }
    ClickTap { onTapped: iconButton.clicked() }
    activeFocusOnTab: visible && enabled
    Keys.onPressed: e => {
        if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { iconButton.clicked(); e.accepted = true; }
    }
    FocusRing { round: 19 }
}
