"""Hyprland's own questions in Slate's window (HyprDialogs.qml): the stand-in for
hyprland-dialog (session/dialog), run as Hyprland runs it, asks in the confirmation window and
answers with the button's label; a question Hyprland gives up on (it kills the dialog when the
app answers again) is taken back. And the stand-in is first on Hyprland's PATH."""
import subprocess
import time

from live import LiveCase

ANR = ["--title", "Application Not Responding", "--text",
       "An application Inbox - org.gnome.Evolution is not responding.\nWhat do you want to do with it?",
       "--buttons", "Terminate;Wait"]


class HyprDialogs(LiveCase):
    def start(self, args):
        p = subprocess.Popen([self.s.slate_dir + "/session/dialog/hyprland-dialog", *args], env=self.s.env,
                             stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        self.addCleanup(lambda: p.poll() is None and p.kill())
        return p

    def test_first_on_hyprlands_path(self):
        code, out = self.s.run(["hyprctl", "eval", "error('PATH '..os.getenv('PATH'))"])
        self.assertIn("PATH " + self.s.slate_dir + "/session/dialog:", out)

    def test_wait_and_close(self):
        p = self.start(ANR)
        st = self.wait(lambda st: st["power"]["open"], "the question", timeout=10)
        self.assertEqual(st["power"]["title"], "Inbox isn't responding")
        self.ipc("power", "cancel")
        out, _ = p.communicate(timeout=10)
        self.assertEqual(out, "Wait\n")
        p = self.start(ANR)
        self.wait(lambda st: st["power"]["open"], "the question again", timeout=10)
        self.press_until(lambda st: not st["power"]["open"], "Right then Enter to close the app", "-k", "Right", "-k", "Return")
        out, _ = p.communicate(timeout=10)
        self.assertEqual(out, "Terminate\n")

    def test_taken_back_when_hyprland_stops_asking(self):
        p = self.start(ANR)
        self.wait(lambda st: st["power"]["open"], "the question", timeout=10)
        p.kill()                        # (as Hyprland does once the app answers again)
        self.wait(lambda st: not st["power"]["open"], "the question taken back", timeout=8)
