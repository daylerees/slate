import QtQuick
import Quickshell
import Quickshell.Bluetooth
import "../.."
import ".."

Column {
    readonly property var win: SettingsHost.win
    id: bluetoothPane
    spacing: 4
    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property var devices: adapter ? adapter.devices.values.slice().sort((a, b) =>
        (b.connected - a.connected) || (b.paired - a.paired) || (a.name || "").localeCompare(b.name || "")) : []
    function deviceIcon(d) {
        const i = (d.icon || "").toLowerCase();
        if (i.includes("headset") || i.includes("headphone") || i.includes("audio")) return 0xEABD;
        if (i.includes("gam") || i.includes("joystick")) return 0xF1D2;
        if (i.includes("mouse")) return 0xEAF9;
        if (i.includes("keyboard")) return 0xEBD6;
        if (i.includes("phone")) return 0xEA8A;
        return 0xEA37;
    }

    PageTitle { text: "Bluetooth" }
    GroupLabel { text: "Status" }
    Group {
        SettingRow {
            label: "Bluetooth"
            detail: bluetoothPane.adapter ? (bluetoothPane.adapter.enabled ? "On" : "Off") : "This computer has no Bluetooth"
            SettingToggle { visible: !!bluetoothPane.adapter; checked: bluetoothPane.adapter ? bluetoothPane.adapter.enabled : false; onToggled: v => { if (bluetoothPane.adapter) bluetoothPane.adapter.enabled = v; } }
        }
        // This computer visible to devices nearby, for a few minutes (Radios.qml counts it down,
        // and hides it again as the screen locks)
        Separator { visible: bluetoothPane.adapter && bluetoothPane.adapter.enabled }
        SettingRow {
            id: findMe
            visible: bluetoothPane.adapter && bluetoothPane.adapter.enabled
            // (on: visible by the switch, for a few minutes; visible while this page is open is
            // the page's own doing, not the switch's)
            readonly property bool on: !!bluetoothPane.adapter && bluetoothPane.adapter.discoverable && !Config.btAutoVisible
            readonly property bool open: win.visible && bluetoothPane.visible
            onOpenChanged: Config.btView("settings", open)
            Component.onCompleted: Config.btView("settings", open)
            Component.onDestruction: Config.btView("settings", false)
            readonly property string name: bluetoothPane.adapter ? bluetoothPane.adapter.name : ""
            property real now: Date.now()
            Timer { interval: 1000; repeat: true; running: findMe.on && findMe.visible; triggeredOnStart: true; onTriggered: findMe.now = Date.now() }
            readonly property int secondsLeft: Config.btVisibleUntil > 0 ? Math.max(0, Math.ceil((Config.btVisibleUntil - now) / 1000)) : -1
            label: "Let other devices find this computer"
            detail: !on && Config.btAutoVisible ? "Devices nearby can see " + (name !== "" ? name : "this computer") + " while this page or the Bluetooth panel is open. Turn this on to keep it visible for " + Math.round(Config.btVisibleSeconds / 60) + " minutes after"
                : !on ? "Phones and other devices nearby can see " + (name !== "" ? name : "this computer") + " for " + Math.round(Config.btVisibleSeconds / 60) + " minutes, to pair from their side"
                : secondsLeft >= 0 ? "Showing as " + (name !== "" ? name : "this computer") + " for " + Math.floor(secondsLeft / 60) + ":" + String(secondsLeft % 60).padStart(2, "0") + " more. Locking the screen hides it again"
                : "Showing as " + (name !== "" ? name : "this computer") + " until you turn this off"
            SettingToggle {
                checked: findMe.on
                Accessible.name: "Let other devices find this computer"
                onToggled: v => Config.btVisibleAsked(v)
            }
        }
        Separator { visible: bluetoothPane.adapter && bluetoothPane.adapter.enabled }
        SettingRow {
            visible: bluetoothPane.adapter && bluetoothPane.adapter.enabled
            label: "New devices"
            detail: bluetoothPane.adapter && bluetoothPane.adapter.discovering ? "Searching… put your device in pairing mode" : "Find nearby devices to pair"
            Row {
                spacing: 10
                Spinner {
                    visible: bluetoothPane.adapter && bluetoothPane.adapter.discovering
                    anchors.verticalCenter: parent.verticalCenter
                    colour: win.accent
                }
                Button {
                    icon: 0xEA37
                    label: bluetoothPane.adapter && bluetoothPane.adapter.discovering ? "Stop" : "Search"
                    primary: !(bluetoothPane.adapter && bluetoothPane.adapter.discovering)
                    onClicked: if (bluetoothPane.adapter) bluetoothPane.adapter.discovering = !bluetoothPane.adapter.discovering
                }
            }
        }
    }
    GroupLabel { visible: bluetoothPane.adapter && bluetoothPane.adapter.enabled; text: "Devices" }
    Group {
        visible: bluetoothPane.adapter && bluetoothPane.adapter.enabled
        Text {
            visible: bluetoothPane.devices.length === 0
            x: 16; height: 48; verticalAlignment: Text.AlignVCenter
            text: "No devices just yet"
            color: win.dim; font.family: win.font; font.pixelSize: Config.text(13)
        }
        Repeater {
            // (a row for each device, kept while it's there and moved when the order changes)
            model: ScriptModel { values: bluetoothPane.devices }
            delegate: Item {
                id: devRow
                required property var modelData
                required property int index
                readonly property var d: modelData
                // (linked but not paired: a phone pairing from its side, or one whose pairing was
                // cancelled, keeps a link up for a while. Not "Connected")
                readonly property bool linked: d.connected && (d.paired || d.bonded)
                // A pairing that ended without pairing says so for a while (it was silent: the
                // button seemed to do nothing)
                property bool failed: false
                property bool wasPairing: false
                Connections {
                    target: devRow.d
                    function onPairingChanged() {
                        if (devRow.d.pairing) { devRow.wasPairing = true; devRow.failed = false; return; }
                        if (devRow.wasPairing && !(devRow.d.paired || devRow.d.bonded)) { devRow.failed = true; failedFor.restart(); }
                        devRow.wasPairing = false;
                    }
                }
                Timer { id: failedFor; interval: 8000; onTriggered: devRow.failed = false }
                width: parent.width
                height: 60
                Separator { visible: index > 0 }
                Rectangle {
                    id: devIcon
                    anchors { left: parent.left; leftMargin: 14; verticalCenter: parent.verticalCenter }
                    width: 34; height: 34; radius: Config.corner(9)
                    color: devRow.linked ? win.accent : win.outline
                    Text {
                        anchors.centerIn: parent
                        text: Config.glyph(bluetoothPane.deviceIcon(d))
                        color: devRow.linked ? win.accentText : win.text
                        font.family: win.bar.iconFont; font.pixelSize: 17
                    }
                }
                Column {
                    anchors { left: devIcon.right; leftMargin: 12; right: devButtons.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                    spacing: 2
                    Text { width: parent.width; textFormat: Text.PlainText; text: d.name || d.deviceName || d.address; color: win.text; font.family: win.font; font.pixelSize: Config.text(13); font.weight: Font.Medium; elide: Text.ElideRight }
                    Text {
                        width: parent.width
                        text: d.pairing ? "Pairing…"
                            : devRow.failed ? "Couldn't pair with it. Check it's ready to pair, then try again"
                            : devRow.linked ? "Connected" + (d.batteryAvailable ? " · " + Math.round(d.battery * 100) + "% battery" : "")
                            : d.paired || d.bonded ? "Paired"
                            : d.connected ? "Nearby, not paired" : "Not paired"
                        color: devRow.failed ? win.danger : devRow.linked ? win.accent : win.dim
                        elide: Text.ElideRight
                        font.family: win.font; font.pixelSize: Config.text(12)
                    }
                }
                Row {
                    id: devButtons
                    anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                    spacing: 8
                    Button {
                        visible: d.paired || d.bonded
                        label: d.connected ? "Disconnect" : "Connect"
                        primary: !d.connected
                        onClicked: d.connected ? d.disconnect() : d.connect()
                    }
                    Button {
                        visible: !(d.paired || d.bonded)
                        label: d.pairing ? "Cancel" : "Pair"
                        primary: !d.pairing
                        onClicked: d.pairing ? d.cancelPair() : d.pair()
                    }
                    Button {
                        visible: d.paired || d.bonded
                        label: "Forget"
                        destructive: true
                        onClicked: d.forget()
                    }
                }
            }
        }
    }
}
