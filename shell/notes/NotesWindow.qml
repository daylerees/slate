// Notes' window: Slate's look for an app window (as Settings and Software have it): a sidebar on
// the window's own background with the app's icon and name at the top, and the content on the
// sunken pane beside it, with the close button at its top right. Empty-space drags move it.
import QtQuick
import Quickshell
import Quickshell.Hyprland

FloatingWindow {
    id: win
    title: "Notes"
    color: Theme.window

    // 960×640, or less on a small screen (Hyprland centres it at the size it asks for:
    // windowrules.lua). The screen you're on, in Qt's units (already at the Interface size)
    readonly property var fitScreen: {
        const m = Hyprland.focusedMonitor;
        return (m && Quickshell.screens.find(s => s.name === m.name)) || Quickshell.screens[0] || null;
    }
    function fitSize(scr) { return Qt.size(Math.min(960, scr.width * 0.9), Math.min(640, (scr.height - 60) * 0.9)); }
    implicitWidth: Math.round(fitScreen ? fitSize(fitScreen).width : 960)
    implicitHeight: Math.round(fitScreen ? fitSize(fitScreen).height : 640)
    minimumSize: Qt.size(Math.min(520, implicitWidth), Math.min(380, implicitHeight))
    // Narrow window (a small screen): the sidebar shows just its icons
    readonly property bool compact: width < 700

    Item {
        anchors.fill: parent
        focus: true
        // Ctrl+W or Ctrl+Q closes it, as other apps do
        Keys.onPressed: e => {
            if ((e.key === Qt.Key_W || e.key === Qt.Key_Q) && (e.modifiers & Qt.ControlModifier)) { Qt.quit(); e.accepted = true; }
        }

        // ---- Sidebar ---------------------------------------------------------------------
        Rectangle {
            id: sidebar
            width: win.compact ? 66 : 240
            anchors { top: parent.top; bottom: parent.bottom; left: parent.left }
            color: "transparent"
            Column {
                anchors { fill: parent; margins: 14 }
                spacing: 4
                // Notes' icon beside its name; drag it to move the window
                Item {
                    width: parent.width
                    height: head.implicitHeight
                    Row {
                        id: head
                        leftPadding: 4; topPadding: 4; bottomPadding: 14
                        spacing: 10
                        Image {
                            anchors.verticalCenter: parent.verticalCenter
                            source: "file://" + Theme.slateDir + "/assets/icon/notes-128.png"
                            width: win.compact ? 30 : 40; height: width
                            sourceSize: Qt.size(80, 80)
                            smooth: true; mipmap: true
                        }
                        Column {
                            visible: !win.compact
                            anchors.verticalCenter: parent.verticalCenter
                            Text { text: "Notes"; color: Theme.text; font.family: Theme.font; font.pixelSize: Theme.textSize(18); font.weight: Font.Medium }
                            Text { text: "Notes and todo lists"; color: Theme.dim; font.family: Theme.font; font.pixelSize: Theme.textSize(12) }
                        }
                    }
                    MouseArea { anchors.fill: parent; onPressed: win.startSystemMove() }
                }
            }
        }

        // ---- Content -----------------------------------------------------------------------
        Rectangle {
            id: pane
            anchors { top: parent.top; bottom: parent.bottom; left: sidebar.right; right: parent.right }
            color: Theme.well
            // The empty space moves the window, as a title bar would
            MouseArea { anchors.fill: parent; onPressed: win.startSystemMove() }

            IconButton {
                id: closeBtn
                icon: 0xEB55
                name: "Close"
                anchors { top: parent.top; right: parent.right; topMargin: 16; rightMargin: 16 }
                onClicked: Qt.quit()
            }

            // Nothing here yet: a gentle nudge rather than a blank pane
            Column {
                anchors.centerIn: parent
                width: Math.min(parent.width - 80, 360)
                spacing: 10
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Theme.glyph(0xEB6E)
                    color: Theme.colourful ? Theme.pageColour : Theme.dim
                    font.family: Theme.iconFont; font.pixelSize: 44
                }
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: "Nothing here yet"
                    color: Theme.text
                    font.family: Theme.font; font.pixelSize: Theme.textSize(17); font.weight: Font.Medium
                }
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    text: "Your notes and todo lists will show up here."
                    color: Theme.dim
                    font.family: Theme.font; font.pixelSize: Theme.textSize(13)
                }
            }
        }
    }
}
