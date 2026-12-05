import QtQuick
import Quickshell
import Quickshell.Bluetooth
import qs

// ---- Bluetooth --------------------------------------------------------
// On/off, then paired devices (click one to connect or disconnect), then Settings for
// finding and pairing new ones
Column {
    required property var pop
    id: btView
    width: 300
    spacing: 10
    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool on: !!adapter && adapter.enabled
    // (paired ones only: a device that's linked but not paired, a phone partway through pairing,
    // isn't one of yours yet, and showed as connected)
    readonly property var devices: on ? adapter.devices.values.filter(d => d.paired || d.bonded).slice()
        .sort((a, b) => (b.connected - a.connected) || (a.name || "").localeCompare(b.name || "")) : []
    function iconFor(d) {
        const i = (d.icon || "").toLowerCase();
        if (i.includes("headset") || i.includes("headphone") || i.includes("audio")) return 0xEABD;
        if (i.includes("gam") || i.includes("joystick")) return 0xF1D2;
        if (i.includes("mouse")) return 0xEAF9;
        if (i.includes("keyboard")) return 0xEBD6;
        if (i.includes("phone")) return 0xEA8A;
        return 0xEA37;
    }

    PanelTitle {
        text: "Bluetooth"
        Switch {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            visible: !!btView.adapter
            checked: btView.on
            onToggled: if (btView.adapter) btView.adapter.enabled = !btView.adapter.enabled
        }
    }

    Label {
        visible: !btView.on || btView.devices.length === 0
        width: parent.width
        wrapMode: Text.Wrap
        color: pop.dim
        font.pixelSize: Config.text(12)
        font.weight: Font.Normal
        text: !btView.adapter ? "This computer has no Bluetooth" : !btView.on ? "Bluetooth is off"
            : "No paired devices yet. You can pair one in Bluetooth settings"
    }
    Column {
        visible: btView.on && btView.devices.length > 0
        width: parent.width
        spacing: 6
        Repeater {
            // (a row for each device, kept while it's there and moved when the order changes)
            model: ScriptModel { values: btView.devices }
            delegate: RowButton {
                id: devRow
                required property var modelData
                readonly property var d: modelData
                readonly property bool busy: d.state === BluetoothDeviceState.Connecting || d.state === BluetoothDeviceState.Disconnecting
                width: parent.width
                height: 44
                toggles: true
                selected: d.connected
                onClicked: d.connected ? d.disconnect() : d.connect()
                RowIcon {
                    id: devIcon
                    code: btView.iconFor(devRow.d)
                    color: devRow.fg
                    font.pixelSize: 17
                    anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                }
                Column {
                    anchors { left: devIcon.right; leftMargin: 10; right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    spacing: 1
                    RowLabel {
                        width: parent.width
                        text: devRow.d.name || devRow.d.deviceName || devRow.d.address
                        color: devRow.fg
                    }
                    RowLabel {
                        width: parent.width
                        font.pixelSize: Config.text(11); font.weight: Font.Normal
                        color: devRow.fgDim
                        opacity: devRow.selected ? 0.8 : 1
                        text: devRow.busy ? (devRow.d.connected ? "Disconnecting…" : "Connecting…")
                            : devRow.d.connected ? "Connected" + (devRow.d.batteryAvailable ? " · " + Math.round(devRow.d.battery * 100) + "% battery" : "")
                            : "Not connected"
                    }
                }
            }
        }
    }

    // (visible to phones nearby while this is open: Radios.qml, Config.btView)
    readonly property bool open: pop.current === "bluetooth"
    onOpenChanged: Config.btView("panel", open)
    Component.onCompleted: Config.btView("panel", open)
    Component.onDestruction: Config.btView("panel", false)
    Label {
        visible: btView.on && btView.adapter.discoverable
        // (in line with the rows' words above and below, not the panel's edge)
        x: 10
        width: parent.width - 20
        wrapMode: Text.Wrap
        color: pop.dim
        font.pixelSize: Config.text(12)
        font.weight: Font.Normal
        text: "Visible to devices nearby as " + (btView.adapter && btView.adapter.name ? btView.adapter.name : "this computer")
            + (Config.btAutoVisible ? " while this is open" : "")
    }

    Divider {}
    LinkRow {
        code: 0xEB20; text: "Bluetooth settings"
        onClicked: pop.openSettingsPage("bluetooth")
    }
}
