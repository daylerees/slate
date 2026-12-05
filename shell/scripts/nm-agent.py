#!/usr/bin/env python3
"""Slate's NetworkManager secret agent: when a network needs a login NetworkManager doesn't have
(work or university Wi-Fi's username and password, 802.1X; a Wi-Fi password not saved; a VPN
that asks each time), it asks you in Slate's confirmation window (NetworkLogin.qml, over IPC).
Without one, those connections failed with "secrets were required" and never asked.

Started by Slate while it runs (NetworkLogin.qml), registered on the system bus with
NetworkManager's AgentManager, and again whenever NetworkManager comes back. GetSecrets asks
only when NetworkManager allows asking (ALLOW_INTERACTION); otherwise it says it has none, as
an agent should. What's typed goes back to NetworkManager, which keeps it as the connection
says (saved, as it does for a password typed anywhere); Slate doesn't log or keep it.

  802-1x                    username (when the connection hasn't one) and password
  802-11-wireless-security  the Wi-Fi password (WPA/WPA2/WPA3 personal)
  vpn                       the VPN's password
Anything else (a certificate's passphrase, WEP, a smart card): no secrets, so NetworkManager
says it couldn't connect, as before.

SLATE_NM_BUS=session (the tests) uses the session bus, with a stand-in NetworkManager on it.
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
PATH = "/org/freedesktop/NetworkManager/SecretAgent"
NM = "org.freedesktop.NetworkManager"
ANSWER_TIMEOUT = 120 * 1000           # ms
POLL = 250
ALLOW_INTERACTION, REQUEST_NEW = 0x1, 0x2

XML = """<node><interface name="org.freedesktop.NetworkManager.SecretAgent">
  <method name="GetSecrets"><arg type="a{sa{sv}}" direction="in"/><arg type="o" direction="in"/>
    <arg type="s" direction="in"/><arg type="as" direction="in"/><arg type="u" direction="in"/>
    <arg type="a{sa{sv}}" direction="out"/></method>
  <method name="CancelGetSecrets"><arg type="o" direction="in"/><arg type="s" direction="in"/></method>
  <method name="SaveSecrets"><arg type="a{sa{sv}}" direction="in"/><arg type="o" direction="in"/></method>
  <method name="DeleteSecrets"><arg type="a{sa{sv}}" direction="in"/><arg type="o" direction="in"/></method>
</interface></node>"""


class NotRunning(Exception):
    pass


def ipc(*words):
    cmd = os.environ.get("SLATE_COMMAND")
    words = [str(w) for w in words]
    argv = [cmd, "ipc", "call", *words] if cmd else ["qs", "-p", SLATE_DIR, "ipc", "call", *words]
    try:
        p = subprocess.run(argv, capture_output=True, text=True, timeout=5)
    except (OSError, subprocess.SubprocessError):
        raise NotRunning() from None
    out = p.stdout.rstrip("\n")
    if p.returncode != 0 or re.search(r"(Target|Function) not found|No running instances", out + p.stderr):
        raise NotRunning()
    return out


def wanted(conn, setting):
    """What to ask for this setting: a list of ("username"|"password"), the network's name and
    its kind, or None when it's nothing Slate asks for."""
    c = conn.get("connection", {})
    name = str(c.get("id") or "the network")
    if setting == "802-1x":
        eap = list(conn.get("802-1x", {}).get("eap") or [])
        if eap and not set(eap) & {"peap", "ttls", "pwd", "leap", "fast", "md5"}:
            return None                     # (a certificate, a smart card: not a password)
        ask = [] if conn.get("802-1x", {}).get("identity") else ["username"]
        return ask + ["password"], name, "work"
    if setting == "802-11-wireless-security":
        mgmt = str(conn.get(setting, {}).get("key-mgmt") or "")
        if mgmt not in ("wpa-psk", "sae", ""):
            return None
        return ["password"], name, "wifi"
    if setting == "vpn":
        return ["password"], name, "vpn"
    return None


def secrets(setting, conn, got):
    """What GetSecrets returns, for what was typed."""
    if setting == "802-1x":
        out = {"password": GLib.Variant("s", got["password"])}
        if "username" in got:
            out["identity"] = GLib.Variant("s", got["username"])
        return {setting: out}
    if setting == "802-11-wireless-security":
        return {setting: {"psk": GLib.Variant("s", got["password"])}}
    # (a VPN's secrets are a{ss} under "secrets"; its plugin names the key, "password" for most)
    return {setting: {"secrets": GLib.Variant("a{ss}", {"password": got["password"]})}}


class Agent:
    def __init__(self, bus):
        self.bus = bus
        self.asking = {}                 # (connection path, setting) → qid of the open question
        info = Gio.DBusNodeInfo.new_for_xml(XML)
        bus.register_object(PATH, info.interfaces[0], self.call, None, None)

    def register(self):
        try:
            self.bus.call_sync(NM, "/org/freedesktop/NetworkManager/AgentManager",
                               "org.freedesktop.NetworkManager.AgentManager", "Register",
                               GLib.Variant("(s)", ("org.slate.desktop",)), None, 0, 5000, None)
            print("nm-agent: registered", flush=True)
        except GLib.Error as e:
            print("nm-agent: couldn't register: %s" % e.message, file=sys.stderr, flush=True)

    def call(self, conn, sender, path, iface, method, params, inv):
        args = params.unpack()
        if method in ("SaveSecrets", "DeleteSecrets"):
            return inv.return_value(None)       # (NetworkManager keeps them; Slate doesn't)
        if method == "CancelGetSecrets":
            qid = self.asking.pop((args[0], args[1]), None)
            if qid:
                try:
                    ipc("netlogin", "withdraw", qid)
                except NotRunning:
                    pass
            return inv.return_value(None)
        connection, cpath, setting, hints, flags = args
        w = wanted(connection, setting)
        if not w or not flags & ALLOW_INTERACTION:
            return inv.return_dbus_error("org.freedesktop.NetworkManager.SecretAgent.NoSecrets", "No secrets")
        fields, name, kind = w
        self.ask(inv, cpath, setting, connection, fields, name, kind, bool(flags & REQUEST_NEW))

    def ask(self, inv, cpath, setting, connection, fields, name, kind, again):
        """One question per field (the username, then the password), each in Slate's window."""
        got = {}

        def next_field():
            if len(got) == len(fields):
                inv.return_value(GLib.Variant("(a{sa{sv}})", (secrets(setting, connection, got),)))
                return
            field = fields[len(got)]
            qid = uuid.uuid4().hex[:16]
            spec = {"kind": kind, "field": field, "network": name, "again": again}
            try:
                ipc("netlogin", "ask", qid, json.dumps(spec))
            except NotRunning:
                return inv.return_dbus_error("org.freedesktop.NetworkManager.SecretAgent.NoSecrets", "Slate isn't running")
            self.asking[(cpath, setting)] = qid
            waited = [0]

            def look():
                if self.asking.get((cpath, setting)) != qid:
                    # (NetworkManager cancelled it: it says so itself, nothing to answer)
                    inv.return_dbus_error("org.freedesktop.NetworkManager.SecretAgent.AgentCanceled", "Canceled")
                    return False
                waited[0] += POLL
                try:
                    a = ipc("netlogin", "answer", qid)
                except NotRunning:
                    a = '{"yes": false}'
                if a == "waiting" and waited[0] < ANSWER_TIMEOUT:
                    return True
                self.asking.pop((cpath, setting), None)
                try:
                    ans = json.loads(a) if a != "waiting" else {}
                except ValueError:
                    ans = {}
                if a == "waiting":
                    try:
                        ipc("netlogin", "withdraw", qid)
                    except NotRunning:
                        pass
                text = str(ans.get("text") or "")
                if not ans.get("yes") or text == "":
                    inv.return_dbus_error("org.freedesktop.NetworkManager.SecretAgent.UserCanceled", "Canceled")
                    return False
                got[field] = text
                next_field()
                return False
            GLib.timeout_add(POLL, look)

        next_field()


def main():
    bus = Gio.bus_get_sync(Gio.BusType.SESSION if os.environ.get("SLATE_NM_BUS") == "session" else Gio.BusType.SYSTEM)
    agent = Agent(bus)
    Gio.bus_watch_name_on_connection(bus, NM, Gio.BusNameWatcherFlags.NONE, lambda *a: agent.register(), None)
    GLib.MainLoop().run()


if __name__ == "__main__":
    main()
