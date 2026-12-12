// Settings' Button (../settings/Button.qml), for Notes: a short verb, an optional icon before it;
// `primary` is filled with the accent (lit under the pointer), `destructive` is written in red and
// hovers red
import QtQuick

Rectangle {
    id: btn
    property string label
    property bool primary: false
    property bool destructive: false
    property int icon: 0
    property bool compactLabel: false   // with an icon: just the icon (a narrow window)
    signal clicked()
    Accessible.role: Accessible.Button
    Accessible.name: label
    Accessible.onPressAction: clicked()
    property int pad: 28                // (the room either side of its words, together)
    width: btnRow.implicitWidth + pad; height: 32; radius: Theme.corner(8)
    opacity: enabled ? 1 : 0.4
    color: primary && enabled ? Theme.accentFor(btnHover.hovered) : "transparent"
    HoverFill { base: Theme.control; hover: btn.destructive ? Theme.hoverDanger : Theme.hover; hovered: btnHover.hovered && btn.enabled; gone: btn.primary && btn.enabled; radius: btn.radius }
    Behavior on color { ColorAnimation { duration: Theme.ms(100) } }
    readonly property color fg: !enabled ? Theme.dim : primary ? Theme.accentText : destructive ? Theme.danger : Theme.text
    Row {
        id: btnRow
        anchors.centerIn: parent
        spacing: 6
        Text {
            visible: btn.icon !== 0
            anchors.verticalCenter: parent.verticalCenter
            text: btn.icon ? Theme.glyph(btn.icon) : ""
            color: btn.fg
            font.family: Theme.iconFont; font.pixelSize: 15
        }
        Text {
            visible: !(btn.compactLabel && btn.icon !== 0)
            anchors.verticalCenter: parent.verticalCenter
            text: btn.label
            color: btn.fg
            font.family: Theme.font; font.pixelSize: Theme.textSize(12); font.weight: Font.Medium
        }
    }
    HoverHandler { id: btnHover }
    ClickTap { onTapped: btn.clicked() }
    activeFocusOnTab: visible && enabled
    Keys.onPressed: e => {
        if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { btn.clicked(); e.accepted = true; }
    }
    FocusRing { round: 10 }
}
