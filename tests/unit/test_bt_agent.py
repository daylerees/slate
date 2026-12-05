"""scripts/bt-agent.py: Slate's Bluetooth pairing agent. On a private bus with a stand-in BlueZ
(AgentManager1, and two devices: one paired, one not) and a stand-in Slate (SLATE_COMMAND, its
answers from a file), it registers as the default agent, and each of BlueZ's questions is asked
of Slate and answered as BlueZ expects: a yes returns, a no is org.bluez.Error.Rejected, a code
typed is handed back (and nothing that isn't a code), cancelling a code to type cancels the
pairing, BlueZ's Cancel takes the question back, and a paired device's services need no question."""
import json
import os
import shutil
import subprocess
import sys
import time
import unittest

import slate
from slate import Case

SCRIPT = slate.path("shell", "scripts", "bt-agent.py")
AGENT = "/org/slate/bluetooth/agent"
NEW = "/org/bluez/hci0/dev_AA_BB"        # a keyboard, not paired yet
PAIRED = "/org/bluez/hci0/dev_CC_DD"     # headphones, paired

BLUEZ = r'''
import json, sys
import gi
gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib
log = open(sys.argv[1], "a", buffering=1)
XML = """<node>
<interface name="org.bluez.AgentManager1">
  <method name="RegisterAgent"><arg type="o" direction="in"/><arg type="s" direction="in"/></method>
  <method name="RequestDefaultAgent"><arg type="o" direction="in"/></method>
</interface>
<interface name="org.bluez.Device1"><method name="CancelPairing"/></interface>
<interface name="org.freedesktop.DBus.Properties">
  <method name="Get"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="v" direction="out"/></method>
</interface></node>"""
info = Gio.DBusNodeInfo.new_for_xml(XML)
DEVICES = {"/org/bluez/hci0/dev_AA_BB": {"Alias": "Keychron K2", "Paired": False, "Trusted": False},
           "/org/bluez/hci0/dev_CC_DD": {"Alias": "Headphones", "Paired": True, "Trusted": True}}
def call(conn, sender, path, iface, method, params, inv):
    args = params.unpack()
    if method == "Get":
        v = DEVICES.get(path, {}).get(args[1])
        if v is None:
            return inv.return_dbus_error("org.freedesktop.DBus.Error.UnknownProperty", "no")
        return inv.return_value(GLib.Variant("(v)", (GLib.Variant("b" if isinstance(v, bool) else "s", v),)))
    log.write(json.dumps({"method": method, "path": path, "args": list(args), "sender": sender}) + "\n")
    inv.return_value(None)
bus = Gio.bus_get_sync(Gio.BusType.SESSION)
for p in ["/org/bluez"] + list(DEVICES):
    for i in info.interfaces:
        bus.register_object(p, i, call, None, None)
Gio.bus_own_name_on_connection(bus, "org.bluez", Gio.BusNameOwnerFlags.NONE, lambda *a: print("ready", flush=True), None)
GLib.MainLoop().run()
'''

SLATE = r'''#!%s
import json, os, sys
d = %r
args = sys.argv[1:]
with open(os.path.join(d, "calls"), "a") as f:
    f.write(json.dumps(args) + "\n")
if args[3:4] == ["answer"]:
    seen = os.path.join(d, "seen-" + args[4])
    if not os.path.exists(seen):
        open(seen, "w").close()
        print("waiting")
    else:
        print(open(os.path.join(d, "answer")).read())
'''


@unittest.skipUnless(shutil.which("dbus-daemon"), "needs dbus-daemon")
class BtAgent(Case):
    scratch = True

    def setUp(self):
        super().setUp()
        from gi.repository import Gio
        self.Gio = Gio
        d = self.h.dir
        conf = os.path.join(d, "bus.conf")
        with open(conf, "w") as f:
            f.write('<busconfig><type>session</type><listen>unix:dir=%s</listen>'
                    '<policy context="default"><allow send_destination="*" eavesdrop="true"/>'
                    '<allow eavesdrop="true"/><allow own="*"/></policy></busconfig>' % d)
        bus = self.spawn(["dbus-daemon", "--config-file", conf, "--print-address", "--nofork"],
                         stdout=subprocess.PIPE, text=True)
        self.address = bus.stdout.readline().strip()
        env = dict(self.h.env, DBUS_SESSION_BUS_ADDRESS=self.address)
        self.log = os.path.join(d, "bluez.log")
        bz = os.path.join(d, "bluez.py")
        with open(bz, "w") as f:
            f.write(BLUEZ)
        bluez = self.spawn([sys.executable, bz, self.log], env=env, stdout=subprocess.PIPE, text=True)
        self.assertEqual(bluez.stdout.readline().strip(), "ready")
        self.d = os.path.join(d, "slate-stand-in")
        os.makedirs(self.d)
        fake = os.path.join(self.d, "slate")
        with open(fake, "w") as f:
            f.write(SLATE % (sys.executable, self.d))
        os.chmod(fake, 0o755)
        self.spawn([sys.executable, SCRIPT], env=dict(env, SLATE_BT_BUS="session", SLATE_COMMAND=fake),
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.bus = Gio.DBusConnection.new_for_address_sync(
            self.address, Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)
        self.agent = self.until(lambda: next((c["sender"] for c in self.bluez() if c["method"] == "RequestDefaultAgent"), None),
                                "the agent to register as the default")

    def until(self, read, what, timeout=10):
        end = time.time() + timeout
        while time.time() < end:
            v = read()
            if v:
                return v
            time.sleep(0.05)
        self.fail("timed out waiting for " + what)

    def bluez(self):
        try:
            with open(self.log) as f:
                return [json.loads(l) for l in f if l.strip()]
        except FileNotFoundError:
            return []

    def slate(self):
        try:
            with open(os.path.join(self.d, "calls")) as f:
                return [json.loads(l)[2:] for l in f if l.strip()]
        except FileNotFoundError:
            return []

    def answer(self, a):
        with open(os.path.join(self.d, "answer"), "w") as f:
            f.write(json.dumps(a))

    def call(self, method, sig, args, reply_sig=None):
        """BlueZ calling the agent: (the reply's values, or the error's name)."""
        from gi.repository import GLib
        try:
            r = self.bus.call_sync(self.agent, AGENT, "org.bluez.Agent1", method, GLib.Variant(sig, args),
                                   GLib.VariantType.new(reply_sig) if reply_sig else None, 0, 20000, None)
            return r.unpack() if r is not None else ()
        except GLib.Error as e:
            return self.Gio.DBusError.get_remote_error(e)

    def asked(self):
        return [json.loads(c[3]) for c in self.slate() if c[:2] == ["btpair", "ask"]]

    def test_registers_as_the_default_agent(self):
        calls = [(c["method"], c["args"]) for c in self.bluez()]
        self.assertIn(("RegisterAgent", [AGENT, "KeyboardDisplay"]), calls)
        self.assertIn(("RequestDefaultAgent", [AGENT]), calls)

    def test_confirming_a_code(self):
        self.answer({"yes": True})
        self.assertEqual(self.call("RequestConfirmation", "(ou)", (NEW, 42)), ())
        self.assertEqual(self.asked()[-1], {"kind": "confirm", "code": "000042", "device": "Keychron K2"})
        self.answer({"yes": False})
        self.assertEqual(self.call("RequestConfirmation", "(ou)", (NEW, 42)), "org.bluez.Error.Rejected")

    def test_a_pin_and_a_passkey_typed(self):
        self.answer({"yes": True, "text": "0000"})
        self.assertEqual(self.call("RequestPinCode", "(o)", (NEW,), "(s)"), ("0000",))
        self.answer({"yes": True, "text": "123456"})
        self.assertEqual(self.call("RequestPasskey", "(o)", (NEW,), "(u)"), (123456,))
        for typed in ("", "12 34", "1234567", "abc;rm"):
            with self.subTest(typed=typed):
                self.answer({"yes": True, "text": typed})
                self.assertEqual(self.call("RequestPasskey", "(o)", (NEW,), "(u)"), "org.bluez.Error.Rejected")

    def test_a_code_to_type_on_the_device(self):
        self.answer({"yes": False})
        self.assertEqual(self.call("DisplayPasskey", "(ouq)", (NEW, 123456, 0)), ())
        self.assertEqual(self.asked()[-1]["code"], "123456")
        self.until(lambda: any(c["method"] == "CancelPairing" and c["path"] == NEW for c in self.bluez()),
                   "Cancel to cancel the pairing")

    def test_a_paired_devices_services_need_no_question(self):
        self.assertEqual(self.call("AuthorizeService", "(os)", (PAIRED, "0000110b-0000-1000-8000-00805f9b34fb")), ())
        self.assertEqual(self.asked(), [])
        self.answer({"yes": True})
        self.assertEqual(self.call("RequestAuthorization", "(o)", (NEW,)), ())
        self.assertEqual(self.asked()[-1]["kind"], "authorize")

    def test_bluez_cancelling_takes_the_question_back(self):
        os.remove(os.path.join(self.d, "answer")) if os.path.exists(os.path.join(self.d, "answer")) else None
        with open(os.path.join(self.d, "answer"), "w") as f:
            f.write("waiting")
        from gi.repository import GLib
        done = []
        self.bus.call(self.agent, AGENT, "org.bluez.Agent1", "RequestConfirmation", GLib.Variant("(ou)", (NEW, 1)),
                      None, 0, 20000, None, lambda b, r: done.append(r))
        self.until(lambda: self.asked(), "the question")
        self.assertEqual(self.call("Cancel", "()", ()), ())
        self.until(lambda: any(c[:2] == ["btpair", "withdraw"] for c in self.slate()), "the question taken back")
