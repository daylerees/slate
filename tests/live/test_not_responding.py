"""An app that stops responding, for real (a foot window, stopped): Hyprland notices, runs its
dialog program (Slate's stand-in, session/dialog/hyprland-dialog), and Slate's question appears
and stays up while the app is frozen; when the app answers again, it goes. On the author's
desktop it sometimes never came, or went again after a second with the app still frozen."""
import time

from live import LiveCase

APP = "slate-anr"


class NotResponding(LiveCase):
    def setUp(self):
        super().setUp()
        self.close_windows()
        self.addCleanup(self.close_windows)

    def window(self):
        return next((c for c in self.s.hyprctl("clients", json_out=True) if c["class"] == APP and c["mapped"]), None)

    def open_and_freeze(self):
        self.s.hyprctl("dispatch", 'function() hl.exec_cmd("foot --app-id %s") end' % APP)
        w = self.until_true(self.window, "the window")
        self.addCleanup(lambda: self.s.run(["kill", "-CONT", str(w["pid"])]))
        self.s.hyprctl("dispatch", 'function() hl.dispatch(hl.dsp.focus({ window = "class:^(%s)$" })) end' % APP)
        self.s.settle(0.5)
        self.s.run(["kill", "-STOP", str(w["pid"])], check=True)
        return w

    def until_true(self, read, what, timeout=10):
        end = time.time() + timeout
        while time.time() < end:
            v = read()
            if v:
                return v
            self.s.settle(0.1)
        self.fail("timed out waiting for " + what)

    def timeline(self, seconds, nudge=True):
        """(seconds in, whether the question showed), each half second; a key now and then for
        the frozen window, as someone clicking at it would."""
        out, start = [], time.time()
        while time.time() - start < seconds:
            if nudge and int(time.time() - start) % 2 == 0:
                self.s.run(["wtype", "-k", "Shift_L"])
            out.append((round(time.time() - start, 1), self.s.state()["power"]["open"]))
            self.s.settle(0.5)
        return out

    def test_asked_while_frozen_and_gone_when_it_answers(self):
        w = self.open_and_freeze()
        seen = self.timeline(25)
        shown = [t for t, up in seen if up]
        self.assertTrue(shown, "never asked: %s" % seen)
        first = shown[0]
        # (up from the first time it showed to the end, the app still frozen)
        gaps = [t for t, up in seen if t > first and not up]
        self.assertEqual(gaps, [], "the question went with the app still frozen: %s" % seen)
        self.s.run(["kill", "-CONT", str(w["pid"])], check=True)
        self.until_true(lambda: not self.s.state()["power"]["open"], "the question gone once it answers", timeout=15)
