// Slate's ClickTap (../ClickTap.qml), for Notes: a tap that clicks (Settings → Sound) and turns
// the pointer into a hand over what it's on
import QtQuick

TapHandler {
    id: tap
    property bool hand: true
    property bool sound: true
    onTapped: if (sound) Theme.playSound("click")
    cursorShape: hand ? Qt.PointingHandCursor : Qt.ArrowCursor
}
