"""A big dialog fits the free part of the screen: an app's file chooser (from the GTK portal)
opened taller than the room between the menu bar and the dock, centred on the whole screen,
so its Cancel and Select buttons were under the menu bar. Floating windows were only fitted on
floating workspaces (slateFitFloating), and the dock wasn't counted at all."""
import json
import subprocess

from live import LiveCase

TITLE = "Choose a file"
OPEN = ["gdbus", "call", "--session", "--dest", "org.freedesktop.portal.Desktop",
        "--object-path", "/org/freedesktop/portal/desktop",
        "--method", "org.freedesktop.portal.FileChooser.OpenFile", "", TITLE, "{}"]


class DialogFit(LiveCase):
    def open_chooser(self):
        proc = subprocess.Popen(OPEN, env=self.s.env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.addCleanup(proc.kill)
        self.addCleanup(lambda: self.s.run(["pkill", "-f", "xdg-desktop-portal-gtk"]))
        self.wait(lambda st: any(w["title"] == TITLE for w in st["windows"]), "the file chooser", timeout=20)
        # (fitted as it opens, and again a moment later: wait for it to settle where it goes)
        def box():
            c = next(c for c in self.s.hyprctl("clients", json_out=True) if c["title"] == TITLE)
            return c["at"][1], c["at"][1] + c["size"][1]
        return self.steady(box, floor=0.6, timeout=8)

    def monitor(self):
        m = self.s.hyprctl("monitors", json_out=True)[0]
        return m["reserved"][1], m["height"] / m["scale"]

    def test_below_the_menu_bar(self):
        top, bottom = self.open_chooser()
        reserved_top, height = self.monitor()
        self.assertGreaterEqual(top, reserved_top, "the dialog's top is under the menu bar")
        self.assertLessEqual(bottom, height, "the dialog runs off the bottom of the screen")

    def test_clear_of_a_dock_that_always_shows(self):
        self.keep_setting("dockAutoHide")
        self.config("dockAutoHide", "false")
        # (sent to Hyprland, not only worked out: it goes a moment later, and a dialog opened
        # before then was fitted as if there were no dock)
        room = self.wait(lambda st: st.get("dockRoom", 0) > 0 and st.get("dockRoomSent") == st["dockRoom"],
                         "the dock's room handed to Hyprland")["dockRoom"]
        self.s.settle(0.3)          # (hyprctl eval, started then, to have run)
        top, bottom = self.open_chooser()
        reserved_top, height = self.monitor()
        self.assertGreaterEqual(top, reserved_top)
        self.assertLessEqual(bottom, height - room, "the dialog's bottom is under the dock (top %s, bottom %s; "
                             "the screen %s high, the bar's %s, the dock's room %s)" % (top, bottom, height, reserved_top, room))
