"""Slate's screen-sharing picker (SharePicker.qml): what Hyprland's portal asks through
scripts/share-picker.py when an app wants to share your screen. Run here the way the portal runs
it, with the portal's lists: it shows Slate's picker, the choice comes back as the line the portal
reads, and Escape is a cancel that prints nothing."""
import json
import subprocess

from live import LiveCase


class SharePickerLive(LiveCase):
    def start(self, args=()):
        """The helper, as the portal starts it: the screens it offers (this session's own), and a
        window that isn't open (its tile, no picture)."""
        mons = self.s.hyprctl("monitors", json_out=True)
        outputs = "".join("%d:%s:%d:%d:%d:%d;" % (len(m["name"]), m["name"], m["x"], m["y"],
                                                   round(m["width"] / m["scale"]), round(m["height"] / m["scale"])) for m in mons)
        env = dict(self.s.env, XDPH_OUTPUT_SHARING_LIST=outputs,
                   XDPH_WINDOW_SHARING_LIST="77[HC>]org.gnome.Nautilus[HT>]Home[HE>]0[HA>]")
        script = self.s.slate_dir + "/scripts/share-picker.py"
        p = subprocess.Popen(["python3", script, *args], env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        self.addCleanup(lambda: p.poll() is None and p.kill())
        st = self.wait(lambda st: st["share"]["shown"], "Slate's picker to show", timeout=10)
        return p, mons, st["share"]

    def result(self, p):
        out, err = p.communicate(timeout=15)
        self.assertEqual(p.returncode, 0, err)
        return out.strip()

    def test_choices_and_sharing_a_screen(self):
        p, mons, share = self.start(["--allow-token"])
        kinds = [c["kind"] for c in share["choices"]]
        self.assertEqual(kinds, ["screen"] * len(mons) + ["window", "region"])
        self.assertEqual(share["choices"][-2]["label"], "Home")
        self.assertTrue(share["remember"], "--allow-token: remember starts on")
        self.assertEqual(share["index"], 0, "the first screen is chosen to begin with")
        self.ipc("share", "testShare")
        self.assertEqual(self.result(p), "[SELECTION]r/screen:" + mons[0]["name"])
        self.wait(lambda st: not st["share"]["shown"], "the picker to close")

    def test_a_window_without_remembering(self):
        p, mons, _ = self.start()
        self.ipc("share", "testRemember", "false")
        self.ipc("share", "testChoose", str(len(mons)))
        self.ipc("share", "testShare")
        self.assertEqual(self.result(p), "[SELECTION]/window:77")

    def test_escape_cancels(self):
        p, _, _ = self.start()
        self.press_until(lambda st: not st["share"]["shown"], "Escape to close the picker", "-k", "Escape")
        self.assertEqual(self.result(p), "")

    def test_arrows_move_between_the_choices(self):
        p, mons, _ = self.start()
        self.press_until(lambda st: st["share"]["index"] >= 1, "Right to move along", "-k", "Right")
        self.ipc("share", "testCancel")
        self.assertEqual(self.result(p), "")
