// Wi-Fi and Bluetooth through IPC, the way the bar's panels do them (Popouts.qml), for
// assistants (scripts/slate-mcp.py's wifi and bluetooth tools). Through Quickshell's own
// Networking and Bluetooth services, so it works however the distro runs them.
//   slate ipc call wifi list                   {available, on, wired, connected, networks: the saved ones in range}
//   slate ipc call wifi power true|false
//   slate ipc call wifi connect <name>         a saved network only: ok | off | unknown | notsaved
//   slate ipc call wifi disconnect             ok | none
//   slate ipc call bluetooth list              {available, on, devices: the paired ones}
//   slate ipc call bluetooth power true|false  ok | none
//   slate ipc call bluetooth connect <address> a paired device only: ok | off | unknown
//   slate ipc call bluetooth disconnect <address>
//   slate ipc call bluetooth visible true|false  this computer visible to devices nearby for
//                                              Config.btVisibleSeconds (hidden again on locking): ok | off | none
//
// Never a new network or a new device: one that needs a password, or pairing, is the
// person's to set up in its panel or in Settings. Networks you haven't saved aren't listed
// either (what's around you says where you are).

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth
import Quickshell.Networking

Scope {
    id: root
    property var lockScreen: null
    readonly property var wifiDev: Networking.devices.values.find(d => d.type === DeviceType.Wifi) ?? null
    readonly property var adapter: Bluetooth.defaultAdapter
    function saved() {
        if (!wifiDev) return [];
        const seen = new Set();
        return wifiDev.networks.values.filter(n => n.name && n.known && !seen.has(n.name) && seen.add(n.name));
    }
    function paired() {
        return adapter ? adapter.devices.values.filter(d => d.paired || d.bonded) : [];
    }

    IpcHandler {
        target: "wifi"
        function list(): string {
            const on = !!root.wifiDev && Networking.wifiEnabled;
            const nets = on ? root.saved() : [];
            const now = nets.find(n => n.connected);
            return JSON.stringify({
                available: !!root.wifiDev, on: on,
                wired: Networking.devices.values.some(d => d.type === DeviceType.Wired && d.connected),
                connected: now ? now.name : "",
                networks: nets.sort((a, b) => b.signalStrength - a.signalStrength)
                    .map(n => ({ name: n.name, connected: n.connected, signal: Math.round(n.signalStrength * 100) }))
            });
        }
        function power(on: bool): string {
            if (!root.wifiDev) return "none";
            Networking.wifiEnabled = on;
            return "ok";
        }
        function connect(name: string): string {
            if (!root.wifiDev || !Networking.wifiEnabled) return "off";
            const n = root.wifiDev.networks.values.find(n => n.name === name && n.known)
                ?? root.wifiDev.networks.values.find(n => n.name === name);
            if (!n) return "unknown";
            if (!n.known) return "notsaved";
            if (!n.connected) n.connect();
            return "ok";
        }
        function disconnect(): string {
            const n = root.wifiDev ? root.wifiDev.networks.values.find(n => n.connected) : null;
            if (!n) return "none";
            n.disconnect();
            return "ok";
        }
    }

    IpcHandler {
        target: "bluetooth"
        function list(): string {
            const on = !!root.adapter && root.adapter.enabled;
            return JSON.stringify({
                available: !!root.adapter, on: on,
                visible: on && root.adapter.discoverable, name: root.adapter ? root.adapter.name : "",
                devices: (on ? root.paired() : []).map(d => {
                    const o = { name: d.name || d.deviceName || d.address, address: d.address, connected: d.connected };
                    if (d.connected && d.batteryAvailable) o.battery = Math.round(d.battery * 100);
                    return o;
                })
            });
        }
        function visible(on: bool): string { return root.setVisible(on); }
        function power(on: bool): string {
            if (!root.adapter) return "none";
            root.adapter.enabled = on;
            return "ok";
        }
        function connect(address: string): string { return root.device(address, true); }
        function disconnect(address: string): string { return root.device(address, false); }
    }
    // Visible to devices nearby (a phone looking for this computer), for a few minutes: BlueZ
    // hides it again by itself after the timeout. Hidden again as the screen locks
    function setVisible(on) {
        if (!adapter) return "none";
        if (on && !adapter.enabled) return "off";
        Config.btAutoVisible = false;            // (asked for: the views closing don't hide it)
        if (on) adapter.discoverableTimeout = Config.btVisibleSeconds;
        adapter.discoverable = false;            // (again, so the timeout starts now)
        adapter.discoverable = on;
        return "ok";
    }
    // Visible by itself while Settings → Bluetooth or the Bluetooth panel is open (no timeout),
    // hidden as they close: only when it was made visible that way, not by the switch or by
    // something else. Not while locked
    function syncAuto() {
        const a = adapter;
        if (!a || !a.enabled) { Config.btAutoVisible = false; return; }
        const want = Config.btViewOpen && !(lockScreen && lockScreen.locked);
        if (want && !a.discoverable) {
            a.discoverableTimeout = 0;
            a.discoverable = true;
            Config.btAutoVisible = true;
        } else if (!want && Config.btAutoVisible) {
            Config.btAutoVisible = false;
            if (a.discoverable) a.discoverable = false;
        }
    }
    Connections {
        target: Config
        function onBtViewOpenChanged() { root.syncAuto(); }
        function onBtVisibleAsked(on) { root.setVisible(on); }
    }
    function noteVisible() {
        const a = adapter;
        Config.btVisibleUntil = a && a.discoverable && a.discoverableTimeout > 0 ? Date.now() + a.discoverableTimeout * 1000 : 0;
    }
    Connections {
        target: root.adapter
        ignoreUnknownSignals: true
        function onDiscoverableChanged() {
            root.noteVisible();
            // (hidden by something else: no longer ours to hide)
            if (!root.adapter.discoverable) Config.btAutoVisible = false;
        }
        function onEnabledChanged() { root.syncAuto(); }
    }
    Connections {
        target: root.lockScreen
        ignoreUnknownSignals: true
        function onLockedChanged() {
            if (root.lockScreen.locked && root.adapter && root.adapter.discoverable) root.adapter.discoverable = false;
            root.syncAuto();
        }
    }
    function device(address, on) {
        if (!adapter || !adapter.enabled) return "off";
        const d = paired().find(d => d.address === address);
        if (!d) return "unknown";
        if (on && !d.connected) d.connect();
        else if (!on && d.connected) d.disconnect();
        return "ok";
    }
}
