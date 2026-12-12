// Slate's FocusRing (../FocusRing.qml), for Notes: the accent outline round whatever has the
// keyboard
import QtQuick

Rectangle {
    property real round: 10
    z: 5
    visible: parent.activeFocus
    anchors { fill: parent; margins: -2 }
    color: "transparent"
    radius: Theme.corner(round)
    border.width: 2
    border.color: Theme.accent
}
