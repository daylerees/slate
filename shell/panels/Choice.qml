import QtQuick
import qs

// A choice of two or three side by side in one well, for a panel (Settings' own is
// settings/SegmentedChoice.qml, with the same look): the chosen one filled with the accent,
// which slides to a new choice. Each option: { value, label, code? (an icon) }.
//   Choice { options: [...]; value: Config.captureKind; onPicked: v => Config.captureKind = v }
// One stop for the keyboard (a row of choices): Left and Right choose, Enter or Space moves on
// to the next.
Rectangle {
    id: choice
    readonly property var pop: PanelHost.pop
    property var options: []
    property var value
    property string name: ""                 // (what it chooses, for a screen reader)
    signal picked(var value)
    readonly property int at: Math.max(0, options.findIndex(o => o.value === value))
    readonly property real segment: options.length > 0 ? width / options.length : width
    height: 34; radius: Config.corner(9)
    color: pop.card

    function step(by) {
        const n = options.length;
        if (n > 0) picked(options[(at + by + n) % n].value);
    }
    activeFocusOnTab: visible && enabled
    Keys.onPressed: e => {
        if (e.key === Qt.Key_Left || e.key === Qt.Key_Right) {
            const i = at + (e.key === Qt.Key_Right ? 1 : -1);
            if (i >= 0 && i < options.length) picked(options[i].value);
            e.accepted = true;
        } else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) {
            step(1);
            e.accepted = true;
        }
    }
    Accessible.role: Accessible.PageTabList
    Accessible.name: name
    Accessible.description: options.length > 0 ? options[at].label : ""
    FocusRing { round: 9 }

    Rectangle {
        width: choice.segment - 6; height: parent.height - 6; radius: Config.corner(7)
        y: 3; x: 3 + choice.at * choice.segment
        color: choice.pop.accent
        Behavior on x { NumberAnimation { duration: Config.ms(160); easing.type: Easing.OutCubic } }
    }
    Row {
        anchors.fill: parent
        Repeater {
            model: choice.options
            delegate: Item {
                id: opt
                required property var modelData
                required property int index
                readonly property bool on: choice.at === index
                readonly property color ink: on ? choice.pop.accentText : choice.pop.text
                width: choice.segment; height: choice.height
                Accessible.role: Accessible.PageTab
                Accessible.name: modelData.label
                Accessible.selected: on
                Accessible.onPressAction: choice.picked(modelData.value)
                // (the muted hover, at once, on the ones not chosen)
                Rectangle {
                    anchors { fill: parent; margins: 3 }
                    radius: Config.corner(7)
                    color: Config.hover
                    visible: !opt.on && optHover.hovered
                }
                HoverHandler { id: optHover }
                Row {
                    anchors.centerIn: parent
                    spacing: 6
                    Icon {
                        visible: !!opt.modelData.code
                        anchors.verticalCenter: parent.verticalCenter
                        code: opt.modelData.code || 0; font.pixelSize: 15; color: opt.ink
                        Behavior on color { ColorAnimation { duration: Config.ms(160) } }
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: opt.modelData.label; color: opt.ink
                        Behavior on color { ColorAnimation { duration: Config.ms(160) } }
                    }
                }
                ClickTap { onTapped: choice.picked(opt.modelData.value) }
            }
        }
    }
}
