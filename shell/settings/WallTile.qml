import QtQuick
import QtQuick.Effects
import ".."

// A wallpaper in Settings → Appearance: its thumbnail and name; click to use it. For the
// images in your folder and the ones that come with Slate
Item {
    readonly property var win: SettingsHost.win
    id: tile
    property real tileW: 200
    property bool small: false           // too small to be a wallpaper: hidden
    property string title: ""            // under it, in place of the file's name
    signal picked()
    required property string filePath
    required property string fileName
    readonly property bool current: Config.wallpaper === filePath
    visible: !tile.small
    // Near enough the view (within a screen's height of it) to be worth drawing: its picture
    // decoded and its rounded layers made once it first is, and kept (a folder of pictures was
    // decoded all at once, each with two offscreen layers, as the page opened)
    readonly property bool near: {
        const f = win ? win.scrollView : null;
        if (!f || !visible) return !!visible;
        const top = y + (parent ? parent.y : 0);            // (in its page: a grid's tile)
        return top + height > f.contentY - f.height && top < f.contentY + f.height * 2;
    }
    property bool seen: false
    function look() { if (near && !seen) { seen = true; if (win) win.thumbsMade++; } }
    onNearChanged: if (placed) look()
    // (looked at once the grid has placed it: as it's made, every tile is at the top. When its
    // grid says it's laid them out, not after a set time: on a busy computer 30 ms came before
    // the grid had, every tile was still at the top, and every picture was decoded)
    property bool placed: false
    function place() { if (placed) return; placed = true; look(); }
    Connections {
        target: tile.parent && tile.parent.positioningComplete ? tile.parent : null
        function onPositioningComplete() { tile.place(); }
    }
    // (not in a grid: nothing will say so, so a moment after it's made)
    Timer { running: !(tile.parent && tile.parent.positioningComplete); interval: 30; onTriggered: tile.place() }
    width: tile.tileW
    height: width * 10 / 16 + 26
    Rectangle {
        id: thumbFrame
        width: parent.width; height: parent.width * 10 / 16
        radius: Config.corner(10)
        color: win.card
        border.width: parent.current ? 3 : wallHover.hovered ? 1 : 0
        border.color: parent.current ? win.accent : Config.palette.outline
        Item {
            anchors { fill: parent; margins: parent.parent.current ? 3 : 0 }
            layer.enabled: tile.seen
            layer.effect: MultiEffect { maskEnabled: true; maskSource: thumbMask }
            Image {
                anchors.fill: parent
                // (nothing decoded for a tile that's hidden as too small to be a wallpaper)
                source: tile.small || !tile.seen ? "" : "file://" + filePath
                // Decoded at twice the tile's width, in steps of 64 so resizing the window
                // doesn't decode every picture again at each pixel
                sourceSize.width: Math.max(64, Math.ceil(tile.tileW * 2 / 64) * 64)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Config.ms(200) } }
                // (counted while loading, for the tests: win.thumbsLoading)
                property bool counted: false
                function count() {
                    const l = status === Image.Loading;
                    if (l !== counted) { win.thumbsLoading += l ? 1 : -1; counted = l; }
                }
                onStatusChanged: count()
                Component.onCompleted: count()
                Component.onDestruction: if (counted) win.thumbsLoading -= 1
            }
            Item {
                id: thumbMask
                anchors.fill: parent
                visible: false
                layer.enabled: tile.seen
                Rectangle { anchors.fill: parent; radius: Config.corner(8) }
            }
        }
        // Tick on the wallpaper in use
        Rectangle {
            visible: parent.parent.current
            anchors { right: parent.right; top: parent.top; margins: 8 }
            width: 24; height: 24; radius: Config.corner(12)
            color: win.accent
            Text { anchors.centerIn: parent; text: Config.glyph(0xEA5E); color: win.accentText; font.family: win.bar.iconFont; font.pixelSize: 15 }
        }
    }
    Text {
        anchors { top: thumbFrame.bottom; topMargin: 6; left: parent.left; right: parent.right }
        textFormat: Text.PlainText        // never markup: a file's name
        text: tile.title || fileName
        color: parent.current ? win.text : win.dim
        font.family: win.font; font.pixelSize: Config.text(11)
        elide: Text.ElideMiddle
        horizontalAlignment: Text.AlignHCenter
    }
    HoverHandler { id: wallHover }
    ClickTap { onTapped: tile.picked() }
    // By keyboard: a stop for Tab, Enter or Space does what a click does, with the ring while it has the keyboard
    activeFocusOnTab: visible && enabled
    Keys.onPressed: e => { if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { tile.picked(); e.accepted = true; } }
    Accessible.role: Accessible.Button
    // (its name as shown under it: Slate's own by its title, yours by the file's name; and which
    // is the wallpaper now)
    Accessible.name: tile.title || fileName
    Accessible.checkable: true
    Accessible.checked: current
    FocusRing { round: 10 }
}
