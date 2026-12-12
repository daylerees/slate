"""Opening a panel from the menu bar: it's made and drawn out of sight for two frames, then
slides in. Those steps wait on drawn frames; two timers (200 ms and 120 ms) are only there in
case a frame never comes. A panel that waits for them opens a noticeable moment late."""
from live import LiveCase

PANELS = ["control", "volume", "wifi", "notifications", "calendar", "session", "battery", "clipboard"]


class PanelOpening(LiveCase):
    def test_opening_waits_on_frames_not_timers(self):
        report = []
        for name in PANELS:
            for i in range(3):
                self.ipc("popout", "toggle", name, "700")
                st = self.wait(lambda st: st["popout"] == name and st["popoutOpen"]["ms"] >= 0, f"{name} open")
                o = st["popoutOpen"]
                report.append((name, o["ms"], o["fallbacks"], o.get("steps", [])))
                self.ipc("popout", "close")
                self.wait(lambda st: st["popout"] == "", "closed")
                self.s.settle(0.4)
        slow = [(n, ms, fb, steps) for n, ms, fb, steps in report if fb]
        self.assertEqual(slow, [], "panels that waited for a fallback timer (with each step's ms)")

    def test_opening_keeps_hold_of_the_keyboard(self):
        """It asks for the keyboard as the opening starts and lets go only as it closes: never in
        between. Moving from being prepared to sliding in let go for a moment, and on a slow
        machine the keyboard went to the window beneath and stayed there."""
        self.ipc("popout", "close")
        self.wait(lambda st: st["popout"] == "", "closed")
        before = self.s.state()["popoutLetGo"]
        self.ipc("popout", "toggle", "control", "700")
        self.wait(lambda st: st["popout"] == "control" and st["popoutOpen"]["ms"] >= 0, "control open")
        self.assertEqual(self.s.state()["popoutLetGo"], before, "the panel let go of the keyboard while opening")
        self.ipc("popout", "close")
        self.wait(lambda st: st["popoutLetGo"] == before + 1, "closing lets go once")
