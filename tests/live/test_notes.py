"""Notes (shell/notes/): Slate's notes and todo lists, an app of its own. `slate notes` starts it
as its own Quickshell process, beside Slate rather than inside it, with its own app id
(slate-notes), floating in the middle of the screen; a second `slate notes` brings the open one
forward rather than starting another. It draws in Slate's look from the theme file Slate keeps
(Config.appTheme → ~/.cache/slate/app-theme.json), and follows it as the theme changes."""
import json
import os
import re

from live import LiveCase


class Notes(LiveCase):
    def notes_dir(self):
        return os.path.join(self.s.slate_dir, "notes")

    def notes(self, *args):
        """`slate notes`, as the launcher runs it."""
        code, out = self.s.run([os.path.join(self.s.slate_dir, "bin", "slate"), "notes", *args])
        self.assertEqual(code, 0, out)

    def state(self):
        """Notes' own state (its `notes` IPC target), or None while it isn't running."""
        code, out = self.s.run(["qs", "-p", self.notes_dir(), "ipc", "call", "notes", "state"])
        try:
            return json.loads(out) if code == 0 else None
        except ValueError:
            return None

    def instances(self):
        code, out = self.s.run(["qs", "list", "-p", self.notes_dir()])
        return len(re.findall(r"Process ID:", out)) if code == 0 else 0

    def window(self):
        return [c for c in self.s.hyprctl("clients", json_out=True) if c.get("class") == "slate-notes" and c.get("mapped")]

    def setUp(self):
        super().setUp()
        self.addCleanup(self.quit)

    def quit(self):
        self.s.run(["qs", "-p", self.notes_dir(), "ipc", "call", "notes", "close"])
        self.wait(lambda _: self.instances() == 0, "Notes to quit")

    def open(self):
        self.notes()
        self.wait(lambda _: (self.state() or {}).get("shown") and self.window(), "Notes open")
        return self.state()

    def test_it_opens_on_its_own_floating_in_the_middle(self):
        self.open()
        w = self.window()
        self.assertEqual(len(w), 1, w)
        self.assertTrue(w[0]["floating"], "Notes didn't float")
        self.assertEqual(w[0]["title"], "Notes")
        # (its own program: Slate's process is still the one it was, and Notes' is another)
        self.assertTrue(self.s.alive(), "Slate went with it")
        self.assertEqual(self.instances(), 1)
        # (centred on the screen it opened on)
        mon = [m for m in self.s.hyprctl("monitors", json_out=True) if m["id"] == w[0]["monitor"]][0]
        mid_x = w[0]["at"][0] + w[0]["size"][0] / 2 - mon["x"]
        mid_y = w[0]["at"][1] + w[0]["size"][1] / 2 - mon["y"]
        self.assertLess(abs(mid_x - mon["width"] / 2), 40, f"not centred across: {w[0]['at']} {w[0]['size']}")
        self.assertLess(abs(mid_y - mon["height"] / 2), 60, f"not centred down: {w[0]['at']} {w[0]['size']}")

    def test_a_second_launch_brings_it_forward(self):
        self.open()
        # Something else gets the focus, then Notes is launched again
        self.s.hyprctl("dispatch", "function() hl.dispatch(hl.dsp.focus({ workspace = 2 })) end")
        self.wait(lambda _: self.s.hyprctl("activeworkspace", json_out=True)["id"] == 2, "on workspace 2")
        self.notes()
        self.wait(lambda _: (self.s.hyprctl("activewindow", json_out=True) or {}).get("class") == "slate-notes",
                  "Notes brought forward")
        self.assertEqual(self.instances(), 1, "a second launch started another Notes")
        self.assertEqual(len(self.window()), 1)

    def test_it_follows_the_theme(self):
        for k in ("accent", "accentFromWallpaper", "roundedElements"):
            self.keep_setting(k)
        self.config("accentFromWallpaper", "false")      # (the accent chosen, not the wallpaper's)
        self.config("accent", "#e89f8f")
        self.config("roundedElements", "true")
        before = self.open()
        self.assertTrue(before["rounded"])
        self.config("roundedElements", "false")
        self.wait(lambda _: (self.state() or {}).get("rounded") is False, "Notes' corners to go square")
        self.config("accent", "#8fd0c8")
        self.wait(lambda _: (self.state() or {}).get("accent") not in (None, before["accent"]), "Notes' accent to follow Slate's")

    def test_closing_it_leaves_slate_running(self):
        self.open()
        pid = self.s.slate_pid()
        self.s.run(["qs", "-p", self.notes_dir(), "ipc", "call", "notes", "close"])
        self.wait(lambda _: self.instances() == 0 and not self.window(), "Notes closed")
        self.assertEqual(self.s.slate_pid(), pid, "Slate restarted or went with Notes")
        self.assertTrue(self.s.alive())

    def test_it_logs_no_errors(self):
        self.open()
        self.s.settle(1)
        code, out = self.s.run(["qs", "log", "-p", self.notes_dir()])
        bad = [l for l in out.splitlines() if re.search(r"\b(ERROR|WARN)\b", l) and "qml" in l.lower()]
        self.assertEqual(bad, [], "Notes logged problems")
