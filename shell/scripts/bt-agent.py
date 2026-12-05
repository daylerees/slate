#!/usr/bin/env python3
"""Slate's Bluetooth pairing agent: answers BlueZ's pairing questions by asking you in Slate's
confirmation window (BluetoothPairing.qml, over IPC). Without one, a device that wants a code
confirmed or typed (most keyboards, some phones) failed to pair without asking anything.

Started by Slate while it runs (BluetoothPairing.qml). It registers on the system bus as
BlueZ's default agent (org.bluez.AgentManager1, capability KeyboardDisplay), and again whenever
bluetoothd comes back. Each of BlueZ's questions becomes one of Slate's:
  RequestConfirmation(device, passkey)   "Does <device> show 123456?"  Pair / Cancel
  RequestAuthorization(device)            "Pair with <device>?"  Pair / Cancel
  RequestPinCode(device) / RequestPasskey  a code to type here
  DisplayPinCode / DisplayPasskey          "Type 123456 on <device>, then press Enter"
  AuthorizeService(device, uuid)           yes for a device you've paired, asked otherwise
  Cancel()                                  the question taken back
A no (or no answer in two minutes) is org.bluez.Error.Rejected; BlueZ cancels the pairing.
Nothing typed is logged or kept: it's handed to BlueZ and forgotten.

SLATE_BT_BUS=session (the tests) uses the session bus, with a stand-in BlueZ on it.
"""
import json
import os
import re
import subprocess
import sys
import uuid

import gi
gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib

SLATE_DIR = os.environ.get("SLATE_DIR") or os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PATH = "/org/slate/bluetooth/agent"
ANSWER_TIMEOUT = 120 * 1000           # ms
POLL = 250                            # ms between looks for the answer

XML = """<node><interface name="org.bluez.Agent1">
  <method name="Release"/>
  <method name="RequestPinCode"><arg type="o" direction="in"/><arg type="s" direction="out"/></method>
  <method name="DisplayPinCode"><arg type="o" direction="in"/><arg type="s" direction="in"/></method>
  <method name="RequestPasskey"><arg type="o" direction="in"/><arg type="u" direction="out"/></method>
  <method name="DisplayPasskey"><arg type="o" direction="in"/><arg type="u" direction="in"/><arg type="q" direction="in"/></method>
  <method name="RequestConfirmation"><arg type="o" direction="in"/><arg type="u" direction="in"/></method>
  <method name="RequestAuthorization"><arg type="o" direction="in"/></method>
  <method name="AuthorizeService"><arg type="o" direction="in"/><arg type="s" direction="in"/></method>
  <method name="Cancel"/>
</interface></node>"""


class NotRunning(Exception):
    pass


def ipc_argv(*words):
    cmd = os.environ.get("SLATE_COMMAND")
    words = [str(w) for w in words]
    return [cmd, "ipc", "call", *words] if cmd else ["qs", "-p", SLATE_DIR, "ipc", "call", *words]


def ipc(*words):
    try:
        p = subprocess.run(ipc_argv(*words), capture_output=True, text=True, timeout=5)
    except (OSError, subprocess.SubprocessError):
        raise NotRunning() from None
    out = p.stdout.rstrip("\n")
    if p.returncode != 0 or re.search(r"(Target|Function) not found|No running instances", out + p.stderr):
        raise NotRunning()
    return out


def code(n):
    """A passkey as BlueZ shows it: six digits."""
    return "%06d" % int(n)


class Agent:
    def __init__(self, bus):
        self.bus = bus
        self.asking = None            # (qid, the device, invocation or None) while one is open
        info = Gio.DBusNodeInfo.new_for_xml(XML)
        bus.register_object(PATH, info.interfaces[0], self.call, None, None)

    # ---- BlueZ ---------------------------------------------------------------------------------
    def register(self):
        try:
            for method, args in (("RegisterAgent", GLib.Variant("(os)", (PATH, "KeyboardDisplay"))),
                                 ("RequestDefaultAgent", GLib.Variant("(o)", (PATH,)))):
                self.bus.call_sync("org.bluez", "/org/bluez", "org.bluez.AgentManager1", method, args,
                                   None, 0, 5000, None)
            print("bt-agent: registered", flush=True)
        except GLib.Error as e:
            # (already registered, from before bluetoothd restarted: the default is what counts)
            if "AlreadyExists" not in str(e):
                print("bt-agent: couldn't register: %s" % e.message, file=sys.stderr, flush=True)

    def name(self, device):
        """The device's name as BlueZ has it (its alias), or "the device"."""
        try:
            v = self.bus.call_sync("org.bluez", device, "org.freedesktop.DBus.Properties", "Get",
                                   GLib.Variant("(ss)", ("org.bluez.Device1", "Alias")), None, 0, 2000, None)
            return str(v.unpack()[0]) or "the device"
        except GLib.Error:
            return "the device"

    def prop(self, device, key):
        try:
            v = self.bus.call_sync("org.bluez", device, "org.freedesktop.DBus.Properties", "Get",
                                   GLib.Variant("(ss)", ("org.bluez.Device1", key)), None, 0, 2000, None)
            return v.unpack()[0]
        except GLib.Error:
            return None

    def cancel_pairing(self, device):
        try:
            self.bus.call_sync("org.bluez", device, "org.bluez.Device1", "CancelPairing", None, None, 0, 5000, None)
        except GLib.Error:
            pass

    # ---- BlueZ's calls -------------------------------------------------------------------------
    def call(self, conn, sender, path, iface, method, params, inv):
        args = params.unpack()
        if method == "Release":
            self.withdraw()
            return inv.return_value(None)
        if method == "Cancel":
            self.withdraw()
            return inv.return_value(None)
        device = args[0]
        if method == "AuthorizeService":
            # (a device you've paired with, connecting a service: yes, as it was let in already)
            if self.prop(device, "Paired") or self.prop(device, "Trusted"):
                return inv.return_value(None)
            return self.ask(inv, device, {"kind": "authorize"}, lambda a: None)
        if method == "RequestAuthorization":
            return self.ask(inv, device, {"kind": "authorize"}, lambda a: None)
        if method == "RequestConfirmation":
            return self.ask(inv, device, {"kind": "confirm", "code": code(args[1])}, lambda a: None)
        if method == "RequestPinCode":
            return self.ask(inv, device, {"kind": "pin"},
                            lambda a: GLib.Variant("(s)", (a,)) if re.fullmatch(r"[0-9A-Za-z]{1,16}", a) else False)
        if method == "RequestPasskey":
            return self.ask(inv, device, {"kind": "passkey"},
                            lambda a: GLib.Variant("(u)", (int(a),)) if re.fullmatch(r"\d{1,6}", a) else False)
        if method == "DisplayPinCode":
            self.show(device, {"kind": "display", "code": str(args[1])})
            return inv.return_value(None)
        if method == "DisplayPasskey":
            self.show(device, {"kind": "display", "code": code(args[1]), "typed": int(args[2])})
            return inv.return_value(None)
        inv.return_dbus_error("org.bluez.Error.Rejected", "Not handled")

    # ---- Asking Slate --------------------------------------------------------------------------
    def ask(self, inv, device, spec, reply):
        """Ask, then answer BlueZ when Slate does (yes: reply(answer) is what's returned, False for
        an answer that isn't usable; no, or none: rejected)."""
        self.withdraw()
        qid = uuid.uuid4().hex[:16]
        spec = dict(spec, device=self.name(device))
        try:
            ipc("btpair", "ask", qid, json.dumps(spec))
        except NotRunning:
            return inv.return_dbus_error("org.bluez.Error.Rejected", "Slate isn't running to ask")
        self.asking = (qid, device, inv)
        waited = [0]

        def look():
            if not self.asking or self.asking[0] != qid:
                return False
            waited[0] += POLL
            try:
                a = ipc("btpair", "answer", qid)
            except NotRunning:
                a = '{"yes": false}'
            if a == "waiting" and waited[0] < ANSWER_TIMEOUT:
                return True
            self.asking = None
            try:
                got = json.loads(a) if a != "waiting" else {}
            except ValueError:
                got = {}
            if a == "waiting":
                self.take_back(qid)
            if got.get("yes"):
                value = reply(str(got.get("text") or ""))
                if value is not False:
                    inv.return_value(value)
                    return False
            inv.return_dbus_error("org.bluez.Error.Rejected", "Not paired")
            return False
        GLib.timeout_add(POLL, look)

    def show(self, device, spec):
        """A code to type on the device: shown until pairing ends (Cancel, or the device paired),
        or you cancel it, which cancels the pairing."""
        same = self.asking and self.asking[2] is None and self.asking[1] == device
        qid = self.asking[0] if same else uuid.uuid4().hex[:16]
        if not same:
            self.withdraw()
        spec = dict(spec, device=self.name(device))
        try:
            ipc("btpair", "ask", qid, json.dumps(spec))
        except NotRunning:
            return
        if same:
            return
        self.asking = (qid, device, None)

        def look():
            if not self.asking or self.asking[0] != qid:
                return False
            if self.prop(device, "Paired"):
                self.withdraw()
                return False
            try:
                a = ipc("btpair", "answer", qid)
            except NotRunning:
                a = "none"
            if a == "waiting":
                return True
            self.asking = None
            try:
                done = json.loads(a).get("yes") is True
            except (ValueError, AttributeError):
                done = False
            if not done:
                self.cancel_pairing(device)      # (you cancelled it; Done leaves it going)
            return False
        GLib.timeout_add(POLL, look)

    def withdraw(self):
        """Take back the question that's open (BlueZ's Cancel, or a new one coming)."""
        if not self.asking:
            return
        qid, _, inv = self.asking
        self.asking = None
        self.take_back(qid)
        if inv is not None:
            inv.return_dbus_error("org.bluez.Error.Canceled", "Canceled")

    def take_back(self, qid):
        try:
            ipc("btpair", "withdraw", qid)
        except NotRunning:
            pass


def main():
    bus = Gio.bus_get_sync(Gio.BusType.SESSION if os.environ.get("SLATE_BT_BUS") == "session" else Gio.BusType.SYSTEM)
    agent = Agent(bus)
    # (registered whenever BlueZ is there: at the start, and each time bluetoothd starts again)
    Gio.bus_watch_name_on_connection(bus, "org.bluez", Gio.BusNameWatcherFlags.NONE,
                                     lambda *a: agent.register(), lambda *a: agent.withdraw())
    GLib.MainLoop().run()


if __name__ == "__main__":
    main()
