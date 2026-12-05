"""scripts/share-picker.py: what Hyprland's screen-sharing portal (xdg-desktop-portal-hyprland)
runs to ask what to share, once Settings → Screenshots → Slate's screen-sharing picker is on.
It reads the portal's lists, asks the running Slate (SharePicker.qml) and prints the answer the
way the portal reads it; with Slate not there it runs Hyprland's own picker; and `setup` puts its
one line into xdph.conf, or takes it out, leaving the rest of the file (and a picker of your own)
alone. Slate here is a stand-in `slate ipc` (SLATE_COMMAND) that answers from a file."""
import json
import os
import sys

import slate
from slate import Case, run
from stubs import Stubs

SCRIPT = slate.path("shell", "scripts", "share-picker.py")

# The portal's lists, as XDPH 1.5 writes them (a window's address is Hyprland's, in decimal)
WINDOWS = ("123[HC>]firefox[HT>]A page [HE>]94489280512[HA>]"
           "456[HC>]org.gnome.Nautilus[HT>]Home[HE>]0[HA>]")
OUTPUTS = "4:DP-1:0:0:2560:1440;5:eDP-1:2560:0:1440:900;"

SLATE = """#!%s
import json, os, sys
d = %r
args = sys.argv[1:]
open(os.path.join(d, "calls"), "a").write(json.dumps(args) + "\\n")
if os.path.exists(os.path.join(d, "gone")):
    print("Target not found.")
    sys.exit(0)
if args[3:4] == ["answer"]:
    n = len(open(os.path.join(d, "calls")).read().splitlines())
    print(open(os.path.join(d, "answer")).read() if n >= 4 else "waiting")
"""


class SharePicker(Case):
    scratch = True

    def setUp(self):
        super().setUp()
        self.s = Stubs(self.h)
        self.d = os.path.join(self.h.dir, "slate-stand-in")
        os.makedirs(self.d)
        fake = os.path.join(self.d, "slate")
        with open(fake, "w") as f:
            f.write(SLATE % (sys.executable, self.d))
        os.chmod(fake, 0o755)
        self.env = dict(self.s.env, SLATE_COMMAND=fake, XDPH_WINDOW_SHARING_LIST=WINDOWS,
                        XDPH_OUTPUT_SHARING_LIST=OUTPUTS)
        self.s.add("hyprland-share-picker", stdout="[SELECTION]/screen:HYPRLANDS-OWN\n")
        self.s.add("systemctl")

    def answer(self, a):
        with open(os.path.join(self.d, "answer"), "w") as f:
            f.write(json.dumps(a))

    def forget(self):
        if os.path.exists(os.path.join(self.d, "calls")):
            os.remove(os.path.join(self.d, "calls"))

    def calls(self):
        with open(os.path.join(self.d, "calls")) as f:
            return [json.loads(l) for l in f if l.strip()]

    def pick(self, *args):
        code, out = run(["python3", SCRIPT, *args], env=self.env, timeout=30)
        self.assertEqual(code, 0, out)
        return out

    # ---- Picking -----------------------------------------------------------------------------

    def test_slate_is_asked_with_what_the_portal_offers(self):
        self.answer({"kind": "cancel"})
        self.pick("--allow-token")
        first = self.calls()[0]
        self.assertEqual(first[:3], ["ipc", "call", "share"])
        self.assertEqual(first[3], "pick")
        spec = json.loads(first[5])
        self.assertEqual(spec["screens"], [{"name": "DP-1", "x": 0, "y": 0, "w": 2560, "h": 1440},
                                           {"name": "eDP-1", "x": 2560, "y": 0, "w": 1440, "h": 900}])
        self.assertEqual(spec["windows"], [
            {"id": 123, "cls": "firefox", "title": "A page ", "address": "1600000000"},
            {"id": 456, "cls": "org.gnome.Nautilus", "title": "Home", "address": ""}])
        self.assertTrue(spec["remember"], "--allow-token: remember starts ticked")
        # (and it asked for the answer by the same id)
        self.assertEqual(self.calls()[1][3:5], ["answer", first[4]])

    def test_each_kind_of_answer_as_the_portal_reads_it(self):
        for a, line in [({"kind": "screen", "name": "eDP-1", "remember": True}, "[SELECTION]r/screen:eDP-1"),
                        ({"kind": "screen", "name": "DP-1", "remember": False}, "[SELECTION]/screen:DP-1"),
                        ({"kind": "window", "id": 456}, "[SELECTION]/window:456"),
                        ({"kind": "region", "name": "DP-1", "x": 10, "y": 20, "w": 300, "h": 200, "remember": True},
                         "[SELECTION]r/region:DP-1@10,20,300,200")]:
            with self.subTest(a=a):
                self.forget()
                self.answer(a)
                self.assertEqual(self.pick().strip(), line)

    def test_a_cancel_or_anything_not_offered_prints_nothing(self):
        for a in [{"kind": "cancel"}, {"kind": "screen", "name": "HDMI-9"}, {"kind": "window", "id": 999},
                  {"kind": "region", "name": "DP-1", "x": 0, "y": 0, "w": 0, "h": 10}, "not json"]:
            with self.subTest(a=a):
                self.forget()
                with open(os.path.join(self.d, "answer"), "w") as f:
                    f.write(a if isinstance(a, str) else json.dumps(a))
                self.assertNotIn("[SELECTION]", self.pick())

    def test_without_slate_hyprlands_own_picker_answers(self):
        open(os.path.join(self.d, "gone"), "w").close()
        out = self.pick("--allow-token")
        self.assertEqual(out.strip(), "[SELECTION]/screen:HYPRLANDS-OWN")
        self.assertEqual(self.s.calls("hyprland-share-picker"), [["--allow-token"]])

    def test_a_title_with_the_portals_separators_cut_short_does_not_shift_the_rest(self):
        # (the portal blanks the "]" of a ">]" in a title; what's left still reads)
        env = dict(self.env, XDPH_WINDOW_SHARING_LIST="7[HC>]app[HT>]a [HE> title[HE>]0[HA>]")
        self.answer({"kind": "window", "id": 7})
        code, out = run(["python3", SCRIPT], env=env, timeout=30)
        self.assertEqual(out.strip(), "[SELECTION]/window:7")

    # ---- xdph.conf ---------------------------------------------------------------------------

    def conf(self):
        return os.path.join(self.h.config, "hypr", "xdph.conf")

    def setup(self, *args):
        return run(["python3", SCRIPT, "setup", *args], env=self.env, timeout=30)

    def test_setup_adds_one_line_and_takes_it_out_again(self):
        os.makedirs(os.path.dirname(self.conf()))
        mine = "screencopy {\n    allow_token_by_default = true\n}"
        with open(self.conf(), "w") as f:
            f.write(mine)
        code, _ = self.setup("on", "/opt/slate/bin/slate-share-picker")
        self.assertEqual(code, 0)
        text = open(self.conf()).read()
        self.assertTrue(text.startswith(mine + "\n"), "your own lines kept as they were")
        self.assertIn("\nscreencopy:custom_picker_binary = /opt/slate/bin/slate-share-picker\n", text)
        self.assertEqual(open(self.conf() + ".bak-slate").read(), mine, "a copy of it as it was")
        self.assertIn(["--user", "try-restart", "xdg-desktop-portal-hyprland.service"], self.s.calls("systemctl"))
        # (again: nothing changes, and the portal isn't started again)
        restarts = len(self.s.calls("systemctl"))
        self.setup("on", "/opt/slate/bin/slate-share-picker")
        self.assertEqual(open(self.conf()).read(), text)
        self.assertEqual(len(self.s.calls("systemctl")), restarts)
        # (moved: the line follows it, once)
        self.setup("on", "/usr/local/share/slate/bin/slate-share-picker")
        self.assertEqual(open(self.conf()).read().count("custom_picker_binary"), 1)
        code, _ = self.setup("off")
        self.assertEqual(code, 0)
        self.assertEqual(open(self.conf()).read(), mine + "\n")

    def test_setup_with_no_file(self):
        code, _ = self.setup("off")
        self.assertEqual(code, 0)
        self.assertFalse(os.path.exists(self.conf()), "off makes no file")
        code, _ = self.setup("on", "/opt/slate/bin/slate-share-picker")
        self.assertEqual(code, 0)
        self.assertIn("custom_picker_binary = /opt/slate/bin/slate-share-picker", open(self.conf()).read())

    def test_a_picker_of_your_own_is_left_alone(self):
        os.makedirs(os.path.dirname(self.conf()))
        for mine in ["screencopy {\n    custom_picker_binary = /usr/bin/my-picker\n}\n",
                     "screencopy:custom_picker_binary = /usr/bin/my-picker\n"]:
            with self.subTest(mine=mine):
                with open(self.conf(), "w") as f:
                    f.write(mine)
                code, out = self.setup("on", "/opt/slate/bin/slate-share-picker")
                self.assertEqual(code, 3, out)
                self.assertEqual(open(self.conf()).read(), mine)
                self.assertEqual(self.setup("off")[0], 0)
                self.assertEqual(open(self.conf()).read(), mine)
