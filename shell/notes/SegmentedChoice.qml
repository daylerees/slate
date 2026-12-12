// Settings' SegmentedChoice (../settings/SegmentedChoice.qml), for Notes: a row of choices, the
// chosen one lit in the accent (Write | Read). The muted hover over the others, at once
import QtQuick

Rectangle {
    id: choice
    property var options: []                 // [{ value, label, icon }]
    property var value
    property color track: Theme.card
    signal picked(var value)
    readonly property int segment: 84
    readonly property int at: Math.max(0, options.findIndex(o => o.value === value))
    width: options.length * segment; height: 32; radius: Theme.corner(9)
    color: track
    Accessible.role: Accessible.PageTabList
    Rectangle {
        width: choice.segment - 6; height: parent.height - 6; radius: Theme.corner(7)
        y: 3; x: 3 + choice.at * choice.segment
        color: Theme.accent
        Behavior on x { NumberAnimation { duration: Theme.ms(160); easing.type: Easing.OutCubic } }
    }
    Row {
        anchors.fill: parent
        Repeater {
            model: choice.options
            delegate: Item {
                id: opt
                required property var modelData
                readonly property bool on: choice.value === modelData.value
                readonly property color ink: on ? Theme.accentText : Theme.dim
                width: choice.segment; height: choice.height
                Rectangle {
                    anchors { fill: parent; margins: 3 }
                    radius: Theme.corner(7)
                    color: Theme.hover
                    visible: !opt.on && optHover.hovered
                }
                HoverHandler { id: optHover }
                Row {
                    anchors.centerIn: parent
                    spacing: 6
                    Text {
                        visible: !!opt.modelData.icon
                        anchors.verticalCenter: parent.verticalCenter
                        text: opt.modelData.icon ? Theme.glyph(opt.modelData.icon) : ""
                        color: opt.ink; font.family: Theme.iconFont; font.pixelSize: 14
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: opt.modelData.label; color: opt.ink
                        font.family: Theme.font; font.pixelSize: Theme.textSize(12); font.weight: Font.Medium
                    }
                }
                ClickTap { onTapped: choice.picked(opt.modelData.value) }
                activeFocusOnTab: visible && enabled
                Keys.onPressed: e => {
                    if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { choice.picked(opt.modelData.value); e.accepted = true; }
                }
                Accessible.role: Accessible.PageTab
                Accessible.name: opt.modelData.label
                Accessible.selected: opt.on
                Accessible.onPressAction: choice.picked(opt.modelData.value)
                FocusRing { round: 7 }
            }
        }
    }
}
