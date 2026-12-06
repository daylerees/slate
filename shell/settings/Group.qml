import QtQuick
import ".."

// Rounded card holding a few rows
Rectangle {
    readonly property var win: SettingsHost.win
    default property alias rows: groupCol.data
    width: parent ? parent.width : 0
    height: groupCol.implicitHeight + 8
    radius: Config.corner(12)
    color: win.card
    // (no sheen: Settings' cards stay plain with any Gloss, the author's call, 2026-12-06)
    ContrastEdge { radius: parent.radius }   // high contrast: a clear edge
    Column { id: groupCol; anchors { left: parent.left; right: parent.right; top: parent.top; margins: 4 } }
}
