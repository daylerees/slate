"""The bar's panels open under their buttons and close again."""
import json
import os
import subprocess

import slate
from live import LiveCase

# Each panel, and the setting that puts its button on the bar (None: always there)
PANELS = {
    "control": None, "spaces": "barShowSpaces", "notifications": "barShowNotifications", "session": "barShowPower",
    "volume": "barShowVolume", "wifi": "barShowWifi", "clipboard": "barShowClipboard",
    "screenshot": "barShowScreenshot", "keyboard": "barShowKeyboard", "bluetooth": "barShowBluetooth",
    "battery": "barShowBattery", "gamemode": "barShowGameMode", "calendar": None, "windowmode": "barShowWindowMode",
}


# The test session's day (FAKE_TIME), as the clock's label says it
DATE = "Monday, 5 January 2026"


class Bar(LiveCase):
    def test_panels_open_and_close(self):
        for name, setting in PANELS.items():
            with self.subTest(name):
                if setting:
                    self.keep_setting(setting)
                    self.config(setting, "true")
                self.ipc("bar", "panel", name)
                self.wait(lambda st: st["popout"] == name, f"the {name} panel to open")
                self.ipc("popout", "close")
                self.wait(lambda st: st["popout"] == "", f"the {name} panel to close")

    def test_one_panel_at_a_time(self):
        self.ipc("bar", "panel", "control")
        self.wait(lambda st: st["popout"] == "control")
        self.ipc("bar", "panel", "calendar")
        self.wait(lambda st: st["popout"] == "calendar", "the calendar to replace the control center")

    def test_a_thing_shows_pressed_while_its_panel_is_open(self):
        """A thing on the bar shows pressed (the accent, much darker) from the press, for as long
        as its panel is open, and only it; it goes back once the panel closes."""
        self.addCleanup(lambda: self.ipc("popout", "close"))
        line = lambda st: st["bar"]["line"]
        self.assertFalse(any(t["active"] for t in line(self.s.state()).values()), "something showed pressed with no panel open")
        self.ipc("bar", "panel", "calendar")
        st = self.wait(lambda st: st["popout"] == "calendar" and line(st)["clock"]["active"], "the clock to show pressed with its panel open")
        self.assertEqual([n for n, t in line(st).items() if t["active"]], ["clock"], "something else showed pressed too")
        self.ipc("bar", "panel", "control")
        st = self.wait(lambda st: st["popout"] == "control" and not line(st)["clock"]["active"], "the clock to stop showing pressed")
        self.ipc("popout", "close")
        self.wait(lambda st: st["popout"] == "" and not any(t["active"] for t in line(st).values()), "pressed to go with the panel")

    def test_an_open_panel_stays_under_its_thing_as_it_changes_width(self):
        """A panel stays centred on the thing that opened it while it's open, though the thing's
        words change its width ("10 min" to "9 min", "Drink") and move it. It stayed where the
        thing was when it opened, which once showed in the timers' pictures as a panel off to
        one side, depending on whether the time had arrived before the panel opened."""
        for key in ("drinkReminder", "barShowDrink", "barValueDrink", "barShowTitle"):
            self.keep_setting(key)
        self.addCleanup(lambda: self.ipc("popout", "close"))
        # Room on the bar for the time: a window left open by an earlier file puts its title there,
        # and on a full bar the drink reminder's time is among the first words to go (Bar.gives)
        self.config("barShowTitle", "false")
        self.config("drinkReminder", "true")
        self.config("barShowDrink", "true")
        self.config("barValueDrink", "false")
        drink = lambda st: st["bar"]["line"]["drink"]
        # (its time gone before it's measured: it starts on, and was once measured with it still there)
        st = self.wait(lambda st: drink(st)["visible"] and drink(st)["w"] > 0 and drink(st)["text"] == "",
                       "the drink reminder on the bar, without its time")
        self.ipc("bar", "panel", "drink")
        st = self.wait(lambda st: st["popout"] == "drink", "the drink panel to open")
        centre = lambda st: drink(st)["x"] + drink(st)["w"] / 2
        offset, narrow = st["popoutAnchor"] - centre(st), drink(st)["w"]
        self.config("barValueDrink", "true")                    # the time beside the droplet: wider
        try:
            st = self.wait(lambda st: drink(st)["text"] != "" and drink(st)["w"] > narrow + 10, "the drink reminder to show its time")
        except AssertionError:
            st = self.s.state()
            self.fail(f"the drink reminder's time didn't show: {drink(st)}; slimmed {st['bar']['gives']}, in More {st['bar']['overflowed']}")
        self.wait(lambda st: st["popout"] == "drink" and abs(st["popoutAnchor"] - centre(st) - offset) <= 1,
                  "the panel to stay centred on the drink reminder")

    def test_bar_positions(self):
        """The bar moves to each edge and back, staying on screen as a layer."""
        old = self.keep_setting("barPosition")
        for edge in ("bottom", "left", "right", "top"):
            with self.subTest(edge):
                self.config("barPosition", edge)
                self.s.settle(0.8)
                self.wait(lambda st: st["barEdge"] == edge)
                self.assertIn("namespace: slate-bar", self.s.hyprctl("layers"))
        self.config("barPosition", old)

    def test_window_mode_panel(self):
        """The window mode panel (before the workspace dots): a mode for this workspace only;
        picking the default's mode puts it back to following the default."""
        self.keep_setting("windowMode")
        self.config("windowMode", "tiling")
        ws = self.s.hyprctl("activeworkspace", json_out=True)["id"]
        self.addCleanup(lambda: self.ipc("workspacemode", "set", str(ws), ""))
        self.ipc("bar", "panel", "windowmode")
        self.wait(lambda st: st["popout"] == "windowmode", "the window mode panel")
        # (what its rows and tiles do)
        self.ipc("workspacemode", "set", str(ws), "scrolling")
        self.assertEqual(self.ipc("workspacemode", "get", str(ws)), "scrolling")
        self.ipc("workspacemode", "set", str(ws), "tiling")        # the default's mode: follows it again
        self.assertEqual(self.ipc("workspacemode", "get", str(ws)), "")
        self.ipc("popout", "close")


class BarMenu(LiveCase):
    """The bar's right-click menu (DesktopMenu.qml): the keys work it, and its submenus choose."""
    def menu(self):
        return self.s.state()["barMenu"]

    def key(self, *keys):
        for k in keys:
            self.ipc("test", "menuKey", k)
        self.s.settle(0.2)

    def test_keys(self):
        self.addCleanup(lambda: self.ipc("test", "menuKey", "Escape"))
        self.ipc("test", "barMenu", "open")
        self.wait(lambda st: st["barMenu"]["open"], "the bar's menu to open")
        items = self.menu()["items"]
        chooseable = [i for i, x in enumerate(items) if x != "-"]
        self.key("Down")
        self.assertEqual(self.menu()["hot"], chooseable[0], "Down from nothing lights the first item")
        self.key("Down")
        self.assertEqual(self.menu()["hot"], chooseable[1])
        self.assertEqual(items[chooseable[1]], "Position")
        with self.subTest("into a submenu and out"):
            self.key("Right")
            m = self.menu()
            self.assertTrue(m["inSub"] and m["sub"] == chooseable[1] and m["subHot"] == 0, m)
            self.key("Left")
            m = self.menu()
            self.assertFalse(m["inSub"], m)
            self.assertEqual(m["sub"], -1, "Left closes the submenu")
            self.assertTrue(m["open"], "Left leaves the menu open")
        with self.subTest("Home and End, separators skipped"):
            self.key("End")
            self.assertEqual(self.menu()["hot"], chooseable[-1])
            self.key("Up")
            self.assertEqual(self.menu()["hot"], chooseable[-2], "Up skips the separator")
            self.key("Home")
            self.assertEqual(self.menu()["hot"], chooseable[0])
        with self.subTest("Escape closes"):
            self.key("Escape")
            self.wait(lambda st: not st["barMenu"]["open"], "Escape to close the menu")

    def test_submenu_moves_with_its_items(self):
        """Pointing from one item with a submenu to another: the submenu showing changes after a
        moment, and stays beside its own item till then (it moved at once, so the last one's
        items showed beside the next item for a moment: seen by Dayle, 2026-11-12)."""
        self.addCleanup(lambda: self.ipc("test", "menuKey", "Escape"))
        self.ipc("test", "barMenu", "open")
        self.wait(lambda st: st["barMenu"]["open"], "the bar's menu to open")
        items = self.menu()["items"]
        first, second = items.index("Position"), items.index("Clock")
        self.ipc("test", "menuPoint", str(first), "30")
        self.wait(lambda st: st["barMenu"]["sub"] == first, "Position's submenu")
        self.ipc("test", "menuPoint", str(second), "60")
        m = self.menu()
        self.assertEqual(m["sub"], first, "the submenu changed without the wait")
        self.assertEqual(m["subRowY"], 30, "the submenu moved to the next item with the last one's items in it")
        self.wait(lambda st: st["barMenu"]["sub"] == second, "Clock's submenu")
        self.assertEqual(self.menu()["subRowY"], 60, "the submenu didn't move beside its item")

    def test_enter_chooses(self):
        self.keep_setting("barAutoHide")
        self.config("barAutoHide", "false")
        self.ipc("test", "barMenu", "open")
        self.wait(lambda st: st["barMenu"]["open"])
        items = self.menu()["items"]
        self.key(*["Down"] * (items.index("Auto-hide") + 1), "Enter")
        self.wait(lambda st: not st["barMenu"]["open"], "the menu to close once something's chosen")
        self.assertEqual(self.setting("barAutoHide"), "true", "Enter on Auto-hide didn't switch it on")

    def test_position_submenu_moves_the_bar(self):
        self.keep_setting("barPosition")
        self.config("barPosition", "top")
        self.wait(lambda st: st["barEdge"] == "top")
        self.ipc("test", "barMenu", "Position/Bottom")
        self.wait(lambda st: st["barEdge"] == "bottom", "the bar to move to the bottom from its menu's Position")


class WorkspaceDots(LiveCase):
    """The bar's workspace dots (WorkspaceDots.qml): six at most; with more workspaces the row
    scrolls to hold the one in use in the middle, stopping at either end."""
    def setUp(self):
        super().setUp()
        self.close_windows()

    def go(self, ws):
        self.s.hyprctl("dispatch", f"function() hl.dispatch(hl.dsp.focus({{ workspace = {ws} }})) end")
        self.s.settle(0.6)

    def dots(self):
        return self.s.state()["bar"]["dots"]

    def test_scrolls_with_lots_of_workspaces(self):
        self.addCleanup(self.close_windows)
        for ws in range(1, 14):
            self.go(ws)
            self.s.hyprctl("eval", 'hl.exec_cmd("foot")')
            self.s.settle(0.3)
        self.wait(lambda st: st["bar"]["dots"]["count"] >= 13, "thirteen workspaces on the bar", timeout=15)
        for ws in (1, 7, 13):
            with self.subTest(ws):
                self.go(ws)
                self.s.settle(0.6)              # (the row glides)
                d = self.dots()
                self.assertEqual(d["shown"], 6, d)
                # The one in use in the middle (third of six), the row stopping at either end
                # (with "keep an empty workspace" on, there's a spare one after the last)
                first = max(0, min(d["count"] - 6, d["active"] - 2))
                self.assertEqual(d["firstWanted"], first, d)
                if ws == 1:
                    self.assertEqual(first, 0)
                if ws == 7:
                    self.assertEqual(d["active"] - first, 2, "the one in use isn't held in the middle")
                # (the regression: setting `first` once cut its binding, so the row never moved)
                self.assertAlmostEqual(d["first"], first, delta=0.05, msg=d)


class FullDepth(LiveCase):
    """The bar's buttons take the pointer across the bar's whole depth (Bar.qml, Reach): just
    inside the screen's edge and just inside the bar's inner edge, above or below a button, it
    lights and a click opens its panel, at each edge of the screen. Along the bar nothing grows:
    the gaps between containers are still empty bar. (The session has no pointer: a pretend one,
    test barPoint, goes by the same areas the real one does.)"""
    def point(self, x, y, what="hover"):
        return json.loads(self.ipc("test", "barPoint", str(x), str(y), what))

    def tearDown(self):
        self.point(-1, -1, "leave")
        super().tearDown()

    def test_every_edge(self):
        self.keep_setting("barPosition")
        for edge in ("top", "bottom", "left", "right"):
            with self.subTest(edge):
                self.config("barPosition", edge)
                self.wait(lambda st: st["barEdge"] == edge, f"the bar at the {edge}")
                vert = edge in ("left", "right")
                read = lambda: (self.s.state()["bar"]["band"], self.s.state()["bar"]["line"])
                band, line = self.steady(read, floor=0.6)
                # (along the bar, and the two ends across it: a pixel in from each)
                along = lambda t: (t["y"] + t["h"] / 2) if vert else (t["x"] + t["w"] / 2)
                ends = (band["x"] + 1, band["x"] + band["w"] - 1) if vert else (band["y"] + 1, band["y"] + band["h"] - 1)
                at = lambda a, c: (c, a) if vert else (a, c)
                for name in ("clock", "control"):
                    t = line[name]
                    self.assertTrue(t["visible"], f"{name} isn't on the bar")
                    for c in ends:
                        got = self.point(*at(along(t), c))
                        self.assertEqual(got["thing"], name, f"{edge}: {c} across isn't on {name}: {got}")
                        self.assertTrue(got["lit"], f"{edge}: {name} isn't lit with the pointer {c} across")
                        self.assertTrue(self.s.state()["bar"]["line"][name]["lit"])
                    self.point(-1, -1, "leave")
                    self.assertFalse(self.s.state()["bar"]["line"][name]["lit"], f"{name} stayed lit")
                # A click at the screen's edge opens the clock's panel, and one at the inner edge
                # the control centre's
                self.point(*at(along(line["clock"]), ends[0]), "click")
                self.wait(lambda st: st["popout"] == "calendar", f"{edge}: the calendar from a click at the screen's edge")
                self.point(*at(along(line["control"]), ends[1]), "click")
                self.wait(lambda st: st["popout"] == "control", f"{edge}: the control center from a click at the bar's inner edge")
                self.ipc("popout", "close")
                self.wait(lambda st: st["popout"] == "")
                # The first workspace dot, the same (8 px in from its container's end, 14 across)
                dots = line["workspaces"]
                got = self.point(*at((dots["y"] if vert else dots["x"]) + 8 + 7, ends[0]))
                self.assertEqual((got["thing"], got["dot"], got["lit"]), ("workspaces", 0, True), f"{edge}: the dot at the screen's edge: {got}")
                # Between two containers, and before the first: still empty bar
                shown = sorted((t for t in line.values() if t["visible"] and t["box"] >= 0 and (t["h"] if vert else t["w"]) > 0),
                               key=lambda t: t["y"] if vert else t["x"])
                gaps = [(a, b) for a, b in zip(shown, shown[1:]) if a["box"] != b["box"]]
                self.assertTrue(gaps, "no two containers to look between")
                a, b = gaps[0]
                end_a = (a["y"] + a["h"]) if vert else (a["x"] + a["w"])
                start_b = b["y"] if vert else b["x"]
                for c in ends:
                    got = self.point(*at((end_a + start_b) / 2, c))
                    self.assertEqual(got["thing"], "", f"{edge}: the gap between containers took the pointer: {got}")
                first = shown[0]["y"] if vert else shown[0]["x"]
                got = self.point(*at(first - 3, ends[0]))
                self.assertEqual(got["thing"], "", f"{edge}: the bar's end took the pointer: {got}")


class WorkspaceName(LiveCase):
    """The workspace's name on the bar (off to start with): the focused workspace's own name, or
    "Workspace 3" without one, following a rename and a switch; clicking it opens the window mode
    panel, where it's named."""
    def go(self, ws):
        self.s.hyprctl("dispatch", f"function() hl.dispatch(hl.dsp.focus({{ workspace = {ws} }})) end")

    def shown(self, text, what):
        self.wait(lambda st: st["bar"]["line"]["workspacename"]["visible"] and st["bar"]["line"]["workspacename"]["text"] == text,
                  f"the bar to say {text!r} ({what})")

    def test_follows_the_workspace(self):
        self.keep_setting("barShowWorkspaceName")
        self.wait(lambda st: not st["bar"]["line"]["workspacename"]["visible"], "it to be off the bar to start with")
        ws = self.s.hyprctl("activeworkspace", json_out=True)["id"]
        self.addCleanup(lambda: (self.go(ws), self.ipc("workspacename", "set", str(ws), "")))
        # A window on it, so it's still there to come back to: an empty workspace closes when
        # left, and its name goes with it (as it should). In a full run earlier tests can leave
        # the one in use empty, and "Coding" was gone on coming back
        self.addCleanup(self.close_windows)
        self.s.hyprctl("eval", 'hl.exec_cmd("foot")')
        self.wait(lambda st: any(c.get("mapped") and c["workspace"]["id"] == ws for c in self.s.hyprctl("clients", json_out=True)),
                  "a window on the workspace", timeout=15)
        # (put on the bar as Edit layout's pool does)
        self.ipc("test", "arrange", "shown", "workspacename", "true", "")
        self.shown(f"Workspace {ws}", "no name of its own")
        self.ipc("workspacename", "set", str(ws), "Coding")
        self.shown("Coding", "renamed")
        other = ws + 1
        self.go(other)
        self.shown(f"Workspace {other}", "switched to another workspace")
        self.ipc("workspacename", "set", str(other), "Music")
        self.shown("Music", "the other one renamed")
        self.go(ws)
        self.shown("Coding", "switched back")
        # Clicked: the window mode panel, where it's named
        t = self.s.state()["bar"]["line"]["workspacename"]
        got = json.loads(self.ipc("test", "barPoint", str(t["x"] + t["w"] // 2), str(t["y"] + t["h"] // 2), "click"))
        self.ipc("test", "barPoint", "-1", "-1", "leave")
        self.assertEqual(got["thing"], "workspacename", got)
        self.wait(lambda st: st["popout"] == "windowmode", "the window mode panel from a click on the name")
        self.ipc("popout", "close")
        self.ipc("workspacename", "set", str(ws), "")
        self.shown(f"Workspace {ws}", "its name taken away")


class KeyboardLayouts(LiveCase):
    def keyboard_shown(self, shown, what):
        self.wait(lambda st: st["bar"]["line"]["keyboard"]["visible"] == shown, what, timeout=15)

    def test_layouts_put_back_leave_the_bar(self):
        """Layouts of your own put back to Hyprland's (config set, as a test's clean-up does):
        Hyprland is given its own again, and the layout switcher leaves the bar with them. (They
        stayed in use, and the switcher on the bar, until Hyprland next reloaded: every later
        test in the session saw a bar a thing longer)"""
        self.keep_setting("kbLayouts")
        layout = lambda: self.s.hyprctl("getoption", "input:kb_layout", json_out=True).get("str")
        self.keyboard_shown(False, "one layout, and no switcher, to start with")
        own = layout()
        self.config("kbLayouts", "gb,us")
        self.keyboard_shown(True, "the switcher with two layouts")
        self.wait(lambda st: layout() == "gb,us", "Hyprland to have the two layouts", timeout=15)
        self.config("kbLayouts", "")
        self.wait(lambda st: layout() == own, "Hyprland to have its own layouts again (it kept the ones put back)", timeout=15)
        self.keyboard_shown(False, "the switcher gone with the layouts put back")


class Label(LiveCase):
    """The label just off the bar saying what the pointer's over (BarLabel.qml): Edit layout's
    name for Slate's own things, which workspace a dot is, a tray app's name. It shows after a
    rest, under the thing (beside it on a side bar) and on screen, changes at once going
    straight to the next thing, and never shows while the bar's arranged or a panel's open. A
    click puts it away quickly, and it stays away until the pointer leaves and comes back. (The
    session has no pointer: test barPoint's pretend one goes by the same areas.)"""
    def point(self, x, y, what="hover"):
        return json.loads(self.ipc("test", "barPoint", str(int(x)), str(int(y)), what))

    def label(self):
        return self.s.state()["bar"]["label"]

    def tearDown(self):
        self.point(-1, -1, "leave")
        super().tearDown()

    def centre(self, name):
        t = self.s.state()["bar"]["line"][name]
        self.assertTrue(t["visible"], f"{name} isn't on the bar")
        return t["x"] + t["w"] / 2, t["y"] + t["h"] / 2

    def showing(self, text, what):
        st = self.wait(lambda st: st["bar"]["label"]["shown"] and st["bar"]["label"]["text"] == text
                       and st["bar"]["label"]["opacity"] > 0.99, f"the label to say {text!r} ({what})")
        return st["bar"]["label"]

    def gone(self, what, timeout=8):
        self.wait(lambda st: not st["bar"]["label"]["shown"] and st["bar"]["label"]["opacity"] < 0.01,
                  f"the label to go ({what})", timeout=timeout)

    def at(self, edge):
        self.keep_setting("barPosition")
        self.config("barPosition", edge)
        self.wait(lambda st: st["barEdge"] == edge, f"the bar at the {edge}")
        self.steady(lambda: self.s.state()["bar"]["line"], floor=0.4)

    def test_says_what_it_is_under_it(self):
        self.at("top")
        st = self.s.state()
        band, width = st["bar"]["band"], st["screens"][0]["width"]
        x, y = self.centre("clock")
        self.point(x, y)
        lab = self.showing(DATE, "over the clock")
        # Just under the bar, centred on the clock (or held in from the screen's end), on screen
        self.assertGreaterEqual(lab["y"], band["y"] + band["h"], f"not below the bar: {lab} {band}")
        self.assertLessEqual(lab["y"], band["y"] + band["h"] + 12, f"not just under the bar: {lab} {band}")
        self.assertGreaterEqual(lab["x"], 0, lab)
        self.assertLessEqual(lab["x"] + lab["w"], width, lab)
        self.assertTrue(abs(lab["x"] + lab["w"] / 2 - x) <= 1.5 or lab["x"] + lab["w"] >= width - 10, f"not under the clock ({x}): {lab}")
        # Straight on to the next thing: it changes at once, under that
        cx, cy = self.centre("control")
        self.point(cx, cy)
        lab = self.label()
        self.assertTrue(lab["shown"], "it went, going straight from one thing to the next")
        self.assertEqual(lab["text"], "Control Center")
        self.assertTrue(abs(lab["x"] + lab["w"] / 2 - cx) <= 1.5 or lab["x"] <= 10, f"not under the control center ({cx}): {lab}")
        # A workspace dot: which workspace it is, as the overview says it
        dots = self.s.state()["bar"]["line"]["workspaces"]
        got = self.point(dots["x"] + 8 + 7, dots["y"] + dots["h"] / 2)
        self.assertEqual((got["thing"], got["dot"]), ("workspaces", 0), got)
        first = min(w["id"] for w in self.s.hyprctl("workspaces", json_out=True) if w["id"] > 0)
        self.assertEqual(self.label()["text"], self.ipc("workspacename", "label", str(first)))
        # Off the bar: gone
        self.point(-1, -1, "leave")
        self.gone("the pointer off the bar")

    def test_power_on_a_computer_without_a_battery(self):
        """Without a battery the battery item is a bolt and the way into the power panel, so it
        says "Power", not "Battery" (it fell back to its name). The test session has none."""
        self.at("top")
        self.addCleanup(lambda: self.ipc("test", "barHover", ""))
        self.keep_setting("barShowBattery")
        self.config("barShowBattery", "true")
        self.wait(lambda st: st["bar"]["line"]["battery"]["visible"], "the battery item on the bar")
        self.ipc("test", "barHover", "battery")
        self.showing("Power", "the power item with no battery")

    def test_says_more_than_a_name(self):
        """The clock says the whole date, as Settings → Region writes dates; a status icon says
        how it is, not only what it is."""
        self.at("top")
        self.addCleanup(lambda: self.ipc("test", "barHover", ""))
        self.ipc("test", "barHover", "clock")
        self.showing(DATE, "the clock's whole date")
        self.keep_setting("dateFormat")
        self.config("dateFormat", "mdy")
        self.showing("Monday, January 5, 2026", "the date as Region writes it")
        self.keep_setting("barShowGameMode")
        self.config("barShowGameMode", "true")
        self.wait(lambda st: st["bar"]["line"]["gamemode"]["visible"], "game mode on the bar")
        self.ipc("test", "barHover", "gamemode")
        self.showing("Game Mode: off", "game mode's state")

    def test_beside_a_side_bar(self):
        self.at("left")
        st = self.s.state()
        band, height = st["bar"]["band"], st["screens"][0]["height"]
        x, y = self.centre("clock")
        self.point(x, y)
        lab = self.showing(DATE, "over the clock on a side bar")
        self.assertGreaterEqual(lab["x"], band["x"] + band["w"], f"not beside the bar: {lab} {band}")
        self.assertLessEqual(lab["x"], band["x"] + band["w"] + 12, lab)
        self.assertGreaterEqual(lab["y"], 0, lab)
        self.assertLessEqual(lab["y"] + lab["h"], height, lab)
        self.assertTrue(abs(lab["y"] + lab["h"] / 2 - y) <= 1.5 or lab["y"] + lab["h"] >= height - 10, f"not beside the clock ({y}): {lab}")

    def test_not_while_arranging(self):
        self.at("top")
        self.addCleanup(lambda: self.wait(lambda st: not st["bar"]["arranging"], "arranging to end"))
        self.addCleanup(lambda: self.ipc("bar", "edit", "done"))
        self.ipc("bar", "edit", "start")
        self.wait(lambda st: st["bar"]["arranging"], "arranging")
        self.steady(lambda: self.s.state()["bar"]["line"], floor=0.4)
        self.point(*self.centre("clock"))
        lab = self.steady(self.label, floor=1.0)
        self.assertFalse(lab["shown"], f"a label while the bar's arranged: {lab}")

    def test_not_with_a_panel_open(self):
        self.at("top")
        self.addCleanup(lambda: self.ipc("popout", "close"))
        self.ipc("bar", "panel", "calendar")
        self.wait(lambda st: st["popout"] == "calendar", "the calendar")
        self.point(*self.centre("control"))
        lab = self.steady(self.label, floor=1.0)
        self.assertFalse(lab["shown"], f"a label with a panel open: {lab}")

    def test_a_click_puts_it_away(self):
        self.at("top")
        self.addCleanup(lambda: self.ipc("popout", "close"))
        x, y = self.centre("clock")
        self.point(x, y)
        self.showing(DATE, "over the clock")
        self.point(x, y, "click")
        self.assertFalse(self.label()["shown"], "the label didn't go at the click itself")
        self.gone("clicked", timeout=1)
        self.wait(lambda st: st["popout"] == "calendar", "the calendar from the click")
        lab = self.steady(self.label, floor=1.0)
        self.assertFalse(lab["shown"], f"back with the panel open: {lab}")
        # The panel closed, the pointer still on the clock: still away, till it leaves and comes back
        self.ipc("popout", "close")
        self.wait(lambda st: st["popout"] == "", "the calendar to close")
        lab = self.steady(self.label, floor=1.0)
        self.assertFalse(lab["shown"], f"back without the pointer leaving the clock: {lab}")
        self.point(-1, -1, "leave")
        self.point(x, y)
        self.showing(DATE, "the pointer back on the clock")

    def test_tray_app_name(self):
        self.at("top")
        for key in ("barShowTray", "barTrayCollapsed"):
            self.keep_setting(key)
        self.config("barShowTray", "true")
        self.config("barTrayCollapsed", "false")
        # An app whose tray icon has only a raw id: tidied to a name
        app = subprocess.Popen(["python3", os.path.join(slate.FIXTURES, "live", "fake_tray_app.py"), "chrome_status_icon_1", ""],
                               env=self.s.env, stdout=subprocess.PIPE, text=True)
        self.addCleanup(lambda: self.wait(lambda st: "chrome_status_icon_1" not in st["tray"], "the pretend app's icon to go", timeout=10))
        self.addCleanup(app.kill)
        self.assertEqual(app.stdout.readline().strip(), "registered")
        self.wait(lambda st: "chrome_status_icon_1" in st["tray"] and st["bar"]["line"]["tray"]["visible"], "the icon in the tray")
        self.steady(lambda: self.s.state()["bar"]["line"], floor=0.4)
        got = self.point(*self.centre("tray"))
        self.assertEqual(got["thing"], "tray", got)
        self.showing("Chrome", "over the tray icon")

    def test_a_windows_title_is_shown_as_typed(self):
        """A window's title is its app's to choose (a web page's, in a browser), so the bar shows
        it as plain text: tags in it are shown, not obeyed. They were read as markup, so a
        title could resize or recolour itself, or name a picture for Slate to fetch.
        Bug, 2026-11-14."""
        self.close_windows()
        self.addCleanup(self.close_windows)
        self.keep_setting("barShowTitle")
        self.config("barShowTitle", "true")
        title = "<font size=1><b></b><i></i><u></u><b></b><i></i><u></u>x</font>"
        self.s.hyprctl("eval", 'hl.exec_cmd("foot -T \'%s\' sleep 60")' % title)
        self.wait(lambda st: any(w["title"] == title for w in st["windows"]), "the window, with its title", timeout=15)
        # (read as markup, all that's left of it is a very small "x")
        st = self.wait(lambda st: st["bar"]["titleWidth"] > 0, "its title on the bar")
        st = self.steady(self.s.state, floor=0.6)
        self.assertGreater(st["bar"]["titleWidth"], 200, "the title's tags were read as markup, not shown")

    def test_no_window_icon_for_an_app_without_one(self):
        """An app Slate finds no icon for gets an empty tile, which says nothing on the bar: the
        window's icon steps out and its title stays. An app with an icon keeps it. Asked for,
        2026-11-21."""
        self.close_windows()
        self.addCleanup(self.close_windows)
        for key in ("barShowTitle", "barShowTitleIcon"):
            self.keep_setting(key)
            self.config(key, "true")

        def icon_shown(st):
            return st["bar"]["line"]["windowicon"]["visible"]

        self.s.hyprctl("eval", 'hl.exec_cmd("foot --app-id slate-test-no-icon -T Iconless sleep 60")')
        self.wait(lambda st: any(w["title"] == "Iconless" for w in st["windows"]), "the window with no icon", timeout=15)
        self.wait(lambda st: st["bar"]["titleWidth"] > 0, "its title on the bar")
        st = self.wait(lambda st: not icon_shown(st), "the empty icon to step out", timeout=10)
        self.assertGreater(st["bar"]["titleWidth"], 0, "the title went with the icon")
        self.s.hyprctl("eval", 'hl.exec_cmd("foot -T WithIcon sleep 60")')
        self.wait(lambda st: any(w["title"] == "WithIcon" for w in st["windows"]), "a terminal, which has an icon", timeout=15)
        self.wait(icon_shown, "the terminal's icon on the bar", timeout=10)

    # (quiet: seeing the slide takes frames drawn often enough to land between its ends, which a
    # busy computer doesn't)
    @slate.quiet
    def test_things_slide_as_the_title_changes_length(self):
        """With a flexible space either side of the window's title (nice on very wide screens),
        a longer or shorter title moves the title's container: it slides there with animations
        on, rather than jumping, and goes at once with them off."""
        self.close_windows()
        self.addCleanup(self.close_windows)
        self.keep_setting("barShowTitle")
        self.config("barShowTitle", "true")
        self.keep_setting("barLayout")
        self.keep_setting("animations")
        # A space before the window's icon and title too (Slate's own has one after them)
        at = next(i for i, e in enumerate(self.s.state()["bar"]["layout"])
                  if not isinstance(e, str) and "windowtitle" in e["items"])
        self.ipc("test", "arrange", "addSpace", str(at), "", "")
        self.wait(lambda st: st["bar"]["layout"].count("space") == 2, "a flexible space either side of the title")
        short, long_ = "Short", "A much longer title, to move the things either side of it along the bar"
        for t in (short, long_):
            self.s.hyprctl("eval", 'hl.exec_cmd("foot -T \'%s\' sleep 60")' % t)
        windows = {}
        for t in (short, long_):
            st = self.wait(lambda st: any(w["title"] == t for w in st["windows"]), f"the window called {t!r}", timeout=15)
            windows[t] = next(w["address"] for w in st["windows"] if w["title"] == t)

        def focus(t):
            self.s.hyprctl("dispatch", 'function() hl.dispatch(hl.dsp.focus({ window = "address:0x%s" })) end' % windows[t])

        def icon_x():
            return self.s.state()["bar"]["line"]["windowicon"]["x"]

        def switch(t):
            """Focus t's window: where the title's container was, every place seen on the way, and where it ended."""
            before = icon_x()
            focus(t)
            seen = []
            for _ in range(40):
                seen.append(icon_x())
                self.s.settle(0.02)
            return before, seen, self.steady(icon_x, floor=0.4)

        for anim, sliding in (("normal", True), ("off", False)):
            self.config("animations", anim)
            focus(short)
            self.steady(icon_x, floor=0.4)
            before, seen, after = switch(long_)
            self.assertLess(after, before - 50, f"the title's container didn't move along for the longer title ({anim})")
            between = [x for x in seen if after + 2 < x < before - 2]
            if sliding:
                self.assertGreaterEqual(len(between), 2, f"it jumped rather than slid: {seen}")
            else:
                self.assertEqual(between, [], f"it slid with animations off: {seen}")

    def test_tray_names_tidied(self):
        """What a tray icon is called: its title, then its tooltip's, then its id; a raw id tidied."""
        for (id_, title, tip), want in {
            ("chrome_status_icon_1", "", ""): "Chrome",
            ("steam", "", ""): "Steam",
            ("nm-applet", "", ""): "Nm",
            ("org.kde.kdeconnect", "", ""): "Kdeconnect",
            ("StatusNotifierItem-1234-1", "", ""): "",
            ("telegram-desktop", "", ""): "Telegram desktop",
            ("discord", "Discord", ""): "Discord",
            ("whatever_1", "", "Fake tray app"): "Fake tray app",
            ("whatever_1", "spotify", "Spotify Premium"): "Spotify",
        }.items():
            with self.subTest(id_):
                self.assertEqual(self.ipc("test", "trayName", id_, title, tip), want)


class BarWithOverlays(LiveCase):
    """The menu bar stays usable while the launcher, Nova, the dock's Downloads grid or a dock
    menu is open: a press on a bar item does what it does and closes the overlay, and the
    overlays' click catchers leave the bar's place free so the press gets there. (The session
    has no pointer: test barPoint's pretend press goes the bar's own way, pressStarted.)"""
    def press(self, name):
        t = self.s.state()["bar"]["line"][name]
        self.assertTrue(t["visible"], f"{name} isn't on the bar")
        self.ipc("test", "barPoint", str(int(t["x"] + t["w"] / 2)), str(int(t["y"] + t["h"] / 2)), "click")
        self.ipc("test", "barPoint", "-1", "-1", "leave")

    def setUp(self):
        super().setUp()
        self.addCleanup(lambda: (self.ipc("popout", "close"), self.ipc("launcher", "close"),
                                 self.ipc("assistant", "close"), self.ipc("dock", "closeMenu")))

    def test_the_bar_knows_its_place(self):
        """What the catchers leave out: the bar's own band, on the screen, at its edge."""
        self.keep_setting("barPosition")
        for edge in ("top", "bottom", "left", "right"):
            with self.subTest(edge):
                self.config("barPosition", edge)
                self.wait(lambda st: st["barEdge"] == edge, f"the bar at the {edge}")
                self.s.settle(0.8)
                rects = self.s.state()["barRects"]
                self.assertTrue(rects, "no bar place published")
                r = next(iter(rects.values()))
                screen = self.s.state()["screens"][0]
                if edge in ("top", "bottom"):
                    self.assertEqual(r["width"], screen["width"])
                    self.assertEqual(r["y"] == 0, edge == "top")
                    self.assertGreater(r["height"], 0)
                else:
                    self.assertEqual(r["height"], screen["height"])
                    self.assertEqual(r["x"] == 0, edge == "left")
                    self.assertGreater(r["width"], 0)

    def test_launcher_closes_and_the_panel_opens(self):
        self.ipc("launcher", "open")
        self.wait(lambda st: st["launcher"]["open"], "the launcher")
        self.press("clock")
        self.wait(lambda st: not st["launcher"]["open"], "the launcher to close on a press on the bar")
        self.wait(lambda st: st["popout"] == "calendar", "the calendar from the same press")

    def test_nova_stays_and_the_panel_opens(self):
        """Nova is a real window, as Settings is: a press on the bar opens its panel, and Nova
        stays open behind it."""
        self.ipc("assistant", "open")
        self.wait(lambda st: st["assistant"]["open"] and st["assistant"]["window"]["mapped"], "Nova")
        self.press("clock")
        self.wait(lambda st: st["popout"] == "calendar", "the calendar from the press")
        self.assertTrue(self.s.state()["assistant"]["open"], "Nova closed on a press on the bar")

    def test_dock_overlays_close(self):
        self.ipc("dock", "downloads")
        self.wait(lambda st: st["dock"]["menu"] == "other", "the Downloads grid")
        self.press("clock")
        self.wait(lambda st: st["dock"]["menu"] == "", "the Downloads grid to close on a press on the bar")
        self.ipc("test", "dockMenu", "open")
        self.wait(lambda st: st["dockMenu"]["open"], "the dock's menu")
        self.press("clock")
        self.wait(lambda st: not st["dockMenu"]["open"], "the dock's menu to close on a press on the bar")

    def test_the_button_that_opened_it_still_closes_it(self):
        """Pressing Apps with the launcher open closes it, and doesn't open it again."""
        self.ipc("launcher", "open")
        self.wait(lambda st: st["launcher"]["open"], "the launcher")
        self.press("apps")
        self.wait(lambda st: not st["launcher"]["open"], "the launcher to close")
        self.s.settle(1.0)
        self.assertFalse(self.s.state()["launcher"]["open"], "the launcher came back")


class NotificationsPanelStaysPut(LiveCase):
    """Opening the notifications panel with some unread: the count beside the bell stays while
    it's open and goes once it has closed. It went as the panel opened, so the bell narrowed and
    the panel, placed from it, jumped sideways as it appeared."""

    def test_the_count_goes_once_the_panel_has_closed(self):
        self.addCleanup(lambda: (self.ipc("popout", "close"), self.ipc("notifications", "clear")))
        self.ipc("notifications", "clear")
        self.wait(lambda st: st["notifications"]["unread"] == 0, "no unread notifications")
        for i in range(3):
            self.s.run(["notify-send", "-a", "Tests", "Hello %d" % i, "Unread"])
        self.wait(lambda st: st["notifications"]["unread"] == 3 and st["bars"][0]["bell"] == "3", "3 beside the bell")
        self.ipc("bar", "panel", "notifications")
        self.wait(lambda st: st["popout"] == "notifications", "the notifications panel")
        self.s.settle(0.5)
        first = self.s.state()["popoutBox"]["x"]
        self.s.settle(0.8)
        st = self.s.state()
        self.assertEqual((st["notifications"]["unread"], st["bars"][0]["bell"]), (3, "3"),
                         "the count went while the panel was open")
        self.assertEqual(st["popoutBox"]["x"], first, "the panel moved while it was open")
        self.ipc("popout", "close")
        self.wait(lambda st: st["popout"] == "" and st["notifications"]["unread"] == 0
                  and st["bars"][0]["bell"] == "", "the count gone once the panel closed")


class CornersShowTheWallpaper(LiveCase):
    """A see-through bar with its blur off: its flared corners show the wallpaper behind them,
    as the bar's band does, not the window under them. They hang over where windows go, and
    showed a window there instead, another colour from the bar beside them."""

    def corner(self):
        from PIL import Image
        st = self.s.state()
        b = st["barRects"][next(iter(st["barRects"]))]
        im = Image.open(self.screenshot("bar-corner")).convert("RGB")
        x, y = 2, int(b["y"] + b["height"]) + 2
        return im.getpixel((x, y)), (x, y)

    def test_a_window_under_the_corner_doesnt_show(self):
        for key in ("barOpacity", "barBlur", "roundedScreenCorners", "glassOpacity"):
            self.keep_setting(key)
        self.config("glassOpacity", "1")
        self.config("roundedScreenCorners", "true")
        self.config("barOpacity", "0.6")
        self.config("barBlur", "false")
        self.close_windows()
        self.s.hyprctl("dispatch", "function() hl.dispatch(hl.dsp.focus({ workspace = 7 })) end")
        self.s.settle(1.5)
        alone, at = self.corner()
        before = {c["address"] for c in self.s.hyprctl("clients", json_out=True)}
        self.s.hyprctl("eval", 'hl.exec_cmd("foot")')
        self.wait(lambda st: len(st["windows"]) > len(before), "the window")
        self.addCleanup(self.close_windows)
        self.s.settle(1.5)
        over, _ = self.corner()
        self.assertTrue(all(abs(a - b) <= 6 for a, b in zip(alone, over)),
                        f"the corner at {at} showed the window under it: {alone} alone, {over} over a window")


class HoverOpacity(LiveCase):
    """Settings → Appearance → Menu bar → Contents hover opacity: on while the pointer's anywhere
    in a container, on what's in it too. It came on only over the dividers, where the
    container's own room shows between its things."""

    def test_on_while_the_pointer_is_on_a_thing_in_it(self):
        from pointer import Pointer
        for key in ("barOpacity", "barItemOpacity", "barItemHoverOpacity"):
            self.keep_setting(key)
        self.config("barOpacity", "0.6")
        self.config("barItemOpacity", "0.5")
        self.config("barItemHoverOpacity", "1")
        self.s.settle(0.5)
        self.assertAlmostEqual(float(self.ipc("test", "barCapOpacity", "clock")), 0.5, places=2)
        clock = self.s.state()["bar"]["line"]["clock"]
        with Pointer(self.s.env, self.s.width, self.s.height) as p:
            p.move(clock["x"] + clock["w"] // 2, clock["y"] + clock["h"] // 2)
            self.wait(lambda st: float(self.ipc("test", "barCapOpacity", "clock")) > 0.99, "Hover opacity over the clock")
            p.move(self.s.width // 2, self.s.height // 2)
            self.wait(lambda st: float(self.ipc("test", "barCapOpacity", "clock")) < 0.51, "Contents opacity again, away from it")


class HoverShadow(LiveCase):
    """Settings → Appearance → Menu bar → Shadow on hover: off, pointing at the bar brings no
    shadow; on (as it starts), it does."""

    def test_off_and_on(self):
        from pointer import Pointer
        self.keep_setting("barHoverShadow")
        clock = self.s.state()["bar"]["line"]["clock"]
        with Pointer(self.s.env, self.s.width, self.s.height) as p:
            for on in ("false", "true"):
                with self.subTest(on=on):
                    self.config("barHoverShadow", on)
                    p.move(self.s.width // 2, self.s.height // 2)
                    self.wait(lambda st: not st["bar"]["shadow"], "no shadow, away from the bar")
                    p.move(clock["x"] - 40, clock["y"] + clock["h"] // 2)
                    self.s.settle(0.8)
                    self.assertEqual(self.s.state()["bar"]["shadow"], on == "true")
            # (and off the bar again: the session's pointer stays where this one leaves it, and
            # the label tests after this found the bar already pointed at)
            p.move(self.s.width // 2, self.s.height // 2)


class FloatingBar(LiveCase):
    """Settings → Menu Bar → Style → Floating: the bar sits in from the screen's edges with space
    all round, windows keep clear of it and a gap below it, and its panels slide out of it as an
    attached bar's do. Attached puts it back edge to edge."""

    def test_floating_and_back(self):
        self.keep_setting("barStyle")
        self.addCleanup(lambda: self.ipc("popout", "close"))
        self.config("barStyle", "floating")
        band = self.wait(lambda st: st["bar"]["band"]["x"] >= 8, "the bar in from the edge")["bar"]["band"]
        st = self.s.state()
        self.assertEqual((band["x"], band["w"]), (8, self.s.width - 16), "not in from both ends")
        self.wait(lambda st: self.s.hyprctl("monitors", json_out=True)[0]["reserved"][1] >= 56,
                  "windows kept clear of the bar and a gap above and below it")
        # (and their own spacing nothing on the bar's side, the bar's gap being that space;
        # the other sides as before)
        gaps = lambda: self.s.run(["hyprctl", "getoption", "general:gaps_out"])[1].split("css gap data:")[-1].split()[:4]
        self.wait(lambda st: gaps()[0] == "0" and gaps()[1] != "0", "no window spacing on the bar's side, the rest kept")
        self.ipc("bar", "panel", "calendar")
        self.wait(lambda st: st["popout"] == "calendar", "the calendar")
        box = self.steady(lambda: self.s.state()["popoutBox"], floor=0.6)      # (once it's slid out)
        self.assertEqual(box["y"], 8 + 40, "the panel doesn't come out of the floating bar's edge: %s" % box)
        self.ipc("popout", "close")
        self.config("barStyle", "attached")
        band = self.wait(lambda st: st["bar"]["band"]["x"] == 0, "the bar back edge to edge")["bar"]["band"]
        self.wait(lambda st: gaps()[0] != "0", "window spacing back on the bar's side")
        self.assertEqual(band["w"], self.s.width)
