"""scripts/nm-agent.py: Slate's NetworkManager secret agent. On a private bus with a stand-in
NetworkManager (its AgentManager) and a stand-in Slate (SLATE_COMMAND, answering from a file), it
registers, and GetSecrets asks Slate one field at a time and hands back what NetworkManager
expects for work Wi-Fi (802.1X), a Wi-Fi password and a VPN; it says it has none without asking
when asking isn't allowed or it's not a password, Cancel in Slate is the person cancelling, and
NetworkManager's CancelGetSecrets takes the question back."""
import json
import os
import shutil
import subprocess
import sys
import time
import unittest

import slate
from slate import Case

SCRIPT = slate.path("shell", "scripts", "nm-agent.py")
AGENT = "/org/freedesktop/NetworkManager/SecretAgent"
IFACE = "org.freedesktop.NetworkManager.SecretAgent"
CONN = "/org/freedesktop/NetworkManager/Settings/7"

NM = r'''
import json, sys
import gi
gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib
log = open(sys.argv[1], "a", buffering=1)
XML = """<node><interface name="org.freedesktop.NetworkManager.AgentManager">
  <method name="Register"><arg type="s" direction="in"/></method></interface></node>"""
info = Gio.DBusNodeInfo.new_for_xml(XML)
def call(conn, sender, path, iface, method, params, inv):
    log.write(json.dumps({"method": method, "args": list(params.unpack()), "sender": sender}) + "\n")
    inv.return_value(None)
bus = Gio.bus_get_sync(Gio.BusType.SESSION)
bus.register_object("/org/freedesktop/NetworkManager/AgentManager", info.interfaces[0], call, None, None)
Gio.bus_own_name_on_connection(bus, "org.freedesktop.NetworkManager", Gio.BusNameOwnerFlags.NONE,
                               lambda *a: print("ready", flush=True), None)
GLib.MainLoop().run()
'''

SLATE = r'''#!%s
import json, os, sys
d = %r
args = sys.argv[1:]
with open(os.path.join(d, "calls"), "a") as f:
    f.write(json.dumps(args) + "\n")
if args[3:4] == ["answer"]:
    answers = json.load(open(os.path.join(d, "answers")))
    n = len([l for l in open(os.path.join(d, "calls")) if '"ask"' in l])
    print(json.dumps(answers[min(n, len(answers)) - 1]) if answers else "waiting")
'''


@unittest.skipUnless(shutil.which("dbus-daemon"), "needs dbus-daemon")
class NmAgent(Case):
    scratch = True

    def setUp(self):
        super().setUp()
        from gi.repository import Gio, GLib
        self.Gio, self.GLib = Gio, GLib
        d = self.h.dir
        conf = os.path.join(d, "bus.conf")
        with open(conf, "w") as f:
            f.write('<busconfig><type>session</type><listen>unix:dir=%s</listen>'
                    '<policy context="default"><allow send_destination="*" eavesdrop="true"/>'
                    '<allow eavesdrop="true"/><allow own="*"/></policy></busconfig>' % d)
        bus = self.spawn(["dbus-daemon", "--config-file", conf, "--print-address", "--nofork"],
                         stdout=subprocess.PIPE, text=True)
        address = bus.stdout.readline().strip()
        env = dict(self.h.env, DBUS_SESSION_BUS_ADDRESS=address)
        self.log = os.path.join(d, "nm.log")
        script = os.path.join(d, "nm.py")
        with open(script, "w") as f:
            f.write(NM)
        nm = self.spawn([sys.executable, script, self.log], env=env, stdout=subprocess.PIPE, text=True)
        self.assertEqual(nm.stdout.readline().strip(), "ready")
        self.d = os.path.join(d, "slate-stand-in")
        os.makedirs(self.d)
        fake = os.path.join(self.d, "slate")
        with open(fake, "w") as f:
            f.write(SLATE % (sys.executable, self.d))
        os.chmod(fake, 0o755)
        self.answers([])
        self.spawn([sys.executable, SCRIPT], env=dict(env, SLATE_NM_BUS="session", SLATE_COMMAND=fake),
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.bus = Gio.DBusConnection.new_for_address_sync(
            address, Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)
        self.agent = self.until(lambda: next((c["sender"] for c in self.nm() if c["method"] == "Register"), None),
                                "the agent to register")

    def until(self, read, what, timeout=10):
        end = time.time() + timeout
        while time.time() < end:
            v = read()
            if v:
                return v
            time.sleep(0.05)
        self.fail("timed out waiting for " + what)

    def nm(self):
        try:
            with open(self.log) as f:
                return [json.loads(l) for l in f if l.strip()]
        except FileNotFoundError:
            return []

    def answers(self, a):
        with open(os.path.join(self.d, "answers"), "w") as f:
            json.dump(a, f)
        if os.path.exists(os.path.join(self.d, "calls")):
            os.remove(os.path.join(self.d, "calls"))

    def asked(self):
        try:
            with open(os.path.join(self.d, "calls")) as f:
                return [json.loads(json.loads(l)[5]) for l in f if '"ask"' in l]
        except FileNotFoundError:
            return []

    def conn(self, **settings):
        V = self.GLib.Variant
        out = {"connection": {"id": V("s", "Campus"), "type": V("s", "802-11-wireless")}}
        for name, values in settings.items():
            out[name.replace("_", "-")] = {k: (V("as", v) if isinstance(v, list) else V("s", v)) for k, v in values.items()}
        return out

    def get(self, conn, setting, flags=1):
        GLib = self.GLib
        try:
            r = self.bus.call_sync(self.agent, AGENT, IFACE, "GetSecrets",
                                   GLib.Variant("(a{sa{sv}}osasu)", (conn, CONN, setting, [], flags)),
                                   GLib.VariantType.new("(a{sa{sv}})"), 0, 20000, None)
            return r.unpack()[0]
        except GLib.Error as e:
            return self.Gio.DBusError.get_remote_error(e)

    def test_registers(self):
        self.assertEqual([c["args"] for c in self.nm() if c["method"] == "Register"], [["org.slate.desktop"]])

    def test_work_wifi_username_then_password(self):
        self.answers([{"yes": True, "text": "dayle"}, {"yes": True, "text": "correct horse"}])
        got = self.get(self.conn(**{"802_1x": {"eap": ["peap"]}}), "802-1x")
        self.assertEqual(got, {"802-1x": {"identity": "dayle", "password": "correct horse"}})
        self.assertEqual([(q["field"], q["kind"], q["network"]) for q in self.asked()],
                         [("username", "work", "Campus"), ("password", "work", "Campus")])

    def test_work_wifi_with_a_username_asks_only_the_password(self):
        self.answers([{"yes": True, "text": "pw"}])
        got = self.get(self.conn(**{"802_1x": {"eap": ["ttls"], "identity": "dayle"}}), "802-1x")
        self.assertEqual(got, {"802-1x": {"password": "pw"}})

    def test_a_wifi_password_and_a_vpn(self):
        self.answers([{"yes": True, "text": "hunter2"}])
        got = self.get(self.conn(**{"802_11_wireless_security": {"key-mgmt": "wpa-psk"}}), "802-11-wireless-security")
        self.assertEqual(got, {"802-11-wireless-security": {"psk": "hunter2"}})
        self.answers([{"yes": True, "text": "otp123"}])
        got = self.get(self.conn(vpn={"service-type": "org.freedesktop.NetworkManager.openvpn"}), "vpn")
        self.assertEqual(got, {"vpn": {"secrets": {"password": "otp123"}}})

    def test_no_secrets_without_asking(self):
        self.answers([{"yes": True, "text": "x"}])
        for conn, setting, flags in [(self.conn(**{"802_1x": {"eap": ["peap"]}}), "802-1x", 0),          # not allowed to ask
                                     (self.conn(**{"802_1x": {"eap": ["tls"]}}), "802-1x", 1),           # a certificate
                                     (self.conn(**{"802_11_wireless_security": {"key-mgmt": "none"}}), "802-11-wireless-security", 1),  # WEP
                                     (self.conn(), "gsm", 1)]:
            with self.subTest(setting=setting, flags=flags):
                self.assertEqual(self.get(conn, setting, flags), "org.freedesktop.NetworkManager.SecretAgent.NoSecrets")
        self.assertEqual(self.asked(), [])

    def test_cancelled_in_slate(self):
        self.answers([{"yes": False}])
        got = self.get(self.conn(**{"802_11_wireless_security": {"key-mgmt": "sae"}}), "802-11-wireless-security")
        self.assertEqual(got, "org.freedesktop.NetworkManager.SecretAgent.UserCanceled")

    def test_networkmanager_cancelling_takes_the_question_back(self):
        self.answers([])                 # (no answer: it waits)
        GLib = self.GLib
        self.bus.call(self.agent, AGENT, IFACE, "GetSecrets",
                      GLib.Variant("(a{sa{sv}}osasu)", (self.conn(**{"802_11_wireless_security": {"key-mgmt": "wpa-psk"}}),
                                                        CONN, "802-11-wireless-security", [], 1)),
                      None, 0, 20000, None, None, None)
        self.until(self.asked, "the question")
        self.bus.call_sync(self.agent, AGENT, IFACE, "CancelGetSecrets",
                           GLib.Variant("(os)", (CONN, "802-11-wireless-security")), None, 0, 5000, None)
        self.until(lambda: any('"withdraw"' in l for l in open(os.path.join(self.d, "calls"))), "the question taken back")
