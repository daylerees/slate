// Slate's HoverFill (../HoverFill.qml), for Notes: the muted hover, there at once with the
// pointer; only `gone` (the row chosen, its active color fading in) fades it
import QtQuick

Item {
    id: hf
    property color hover: Theme.hover          // (Theme.hoverDanger for something destructive)
    property bool hovered: false
    property bool gone: false
    property real radius: 0
    anchors.fill: parent
    z: -1
    opacity: gone ? 0 : 1
    Behavior on opacity { NumberAnimation { duration: Theme.ms(100) } }
    Rectangle { anchors.fill: parent; radius: hf.radius; color: hf.hover; visible: hf.hovered }
}
