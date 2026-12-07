"""Switching workspace with the slide (Super+Left/Right): the desktop never shows between the
workspace leaving and the one arriving, and windows are square while they move."""
import json
import os
import tempfile
import time

from PIL import Image

import test_switcher_animations as switching     # (the module, so its tests aren't collected again here)


class Waits:
    """Waiting for what Hyprland has done, in place of set pauses."""

    def until(self, read, what, timeout=10, step=0.1):
        """read()'s answer once it's true."""
        end = time.monotonic() + timeout
        while True:
            got = read()
            if got:
                return got
            if time.monotonic() >= end:
                self.fail(f"timed out waiting for {what}")
            time.sleep(step)

    def animations(self):
        out, leaf = {}, None
        for line in self.s.hyprctl("animations").splitlines():
            line = line.strip()
            if line.startswith("name:"):
                leaf = line.split(":", 1)[1].strip()
                out[leaf] = {}
            elif leaf and ":" in line:
                k, v = line.split(":", 1)
                out[leaf][k.strip()] = v.strip()
        return out

    def sliding_back(self):
        """Once the workspace animation is back after go_to_workspace (its instantTo turns it off
        for the switch, and a timer in Hyprland puts it back a moment later: animations.lua)."""
        on = lambda: all(self.animations()[leaf].get("enabled") in ("1", "true") for leaf in ("workspacesIn", "workspacesOut"))
        self.until(on, "the workspace animation to come back after an instant switch")

    def slowed(self, speeds):
        """Once Hyprland has the slowed workspace animation: `speeds` is what they were before, by
        leaf, and slowed is ten times that."""
        a = lambda: self.animations()
        self.until(lambda: all(abs(float(a()[leaf]["speed"]) - 10 * v) < 0.05 * v for leaf, v in speeds.items()),
                   "Hyprland to have the slowed workspace animation")

    def lua(self, expr):
        """Whether expr is true in Hyprland's Lua config (eval answers an error when the assert fails)."""
        code, _ = self.s.run(["hyprctl", "eval", f"assert({expr})"])
        return code == 0

    def slow_slide(self):
        """Once Hyprland has the slowed slide (SLATE_ANIM_SLOW, setWorkspaceAnimation("slidefade"))."""
        on = lambda: self.lua('SLATE_ANIM_SLOW == 10 and WORKSPACE_ANIM == "slidefade"') and             self.animations()["workspacesIn"].get("enabled") in ("1", "true")
        self.until(on, "Hyprland to have the slowed slide")

    def laid_out(self):
        """Every window, once they're all on screen and have stopped moving (tiled again as one
        opens)."""
        where = lambda: sorted((c["address"], c["mapped"], c["workspace"]["id"], c["at"], c["size"])
                               for c in self.s.hyprctl("clients", json_out=True))
        self.until(lambda: all(c["mapped"] for c in self.s.hyprctl("clients", json_out=True)), "every window to be on screen")
        return self.steady(where)


class WorkspaceSwitch(Waits, switching.SwitcherAnimations):
    # (only this file's tests: the ones it borrows its helpers from run in their own)
    test_overview_every_move_and_pick = None
    test_window_switcher_every_move_and_pick = None
    test_overview_grid_arrows = None

    def test_old_workspace_lasts_as_long_as_the_new_one_takes(self):
        a = self.animations()
        self.assertEqual(a["workspacesOut"]["bezier"], "holdFade")
        self.assertEqual(a["workspacesOut"]["speed"], a["workspacesIn"]["speed"],
                         "the old workspace is gone before the new one has arrived: the desktop shows in between")

    def test_no_desktop_between_the_workspaces_mid_slide(self):
        # (without the spare empty workspace: keeping one, Slate looks after the workspaces as
        # they change, which puts the usual animation back over this test's slowed-down one)
        self.keep_setting("keepEmptyWorkspace")
        self.config("keepEmptyWorkspace", "false")
        # (lone windows filling the screen, so any wallpaper seen is a gap in the slide; with space
        # round them, as Slate starts now, it shows at their edges on purpose)
        self.keep_setting("soloWindowGap")
        self.config("soloWindowGap", "0")
        # (one window on each, filling it: a window left by an earlier test made one a split,
        # whose gaps at the screen's edges show the wallpaper anyway, and this failed now and then)
        self.close_windows()
        self.windows_on_two_workspaces()
        # (that ended with an instant switch, which turns the workspace animation off and has
        # Hyprland put the usual one back 300 ms later (instantTo, animations.lua). Slowed down
        # before that, the slow one was put back to the usual speed behind this test's back: it
        # timed out waiting for the slowed animation, or took its pictures of a slide that was
        # over in a moment. So wait for the usual one to be back first)
        self.sliding_back()
        self.addCleanup(lambda: self.s.hyprctl("eval", 'hl.config({ animations = { enabled = false } }); setWorkspaceAnimation("slidefade")'))
        # The switch as it is, ten times slower, so a picture can be taken partway through
        a = self.animations()
        slow = lambda leaf: ('hl.animation({ leaf = "%s", enabled = true, speed = %s, bezier = "%s", style = "%s" })'
                             % (leaf, float(a[leaf]["speed"]) * 10, a[leaf]["bezier"], a[leaf]["style"]))
        self.s.hyprctl("eval", "hl.config({ animations = { enabled = true } }); " + slow("workspacesIn") + "; " + slow("workspacesOut"))
        self.slowed({leaf: float(a[leaf]["speed"]) for leaf in ("workspacesIn", "workspacesOut")})
        self.s.settle(0.3)                       # (a frame or two drawn that way, for the picture)
        before = os.path.join(tempfile.mkdtemp(), "before.png")
        self.s.screenshot(before)
        self.s.hyprctl("dispatch", 'function() hl.dispatch(hl.dsp.focus({ workspace = "m+1" })) end')
        shots = []
        for i in range(3):                       # (about half way, and on towards the end)
            self.s.settle(1.0)
            shots.append(self.s.screenshot(os.path.join(os.path.dirname(before), f"mid{i}.png")))
        # (the slowed slide's end, before the cleanup puts the animations back: Hyprland doesn't
        # say when a slide is over)
        self.s.settle(3.0)
        # The window fills the screen under the bar on both workspaces, so across the middle
        # there's only ever a window: the one arriving, or the one leaving under it (dimmed, and
        # a touch see-through as it starts to go). Never the bare wallpaper, which showed in the
        # strip the arriving workspace hadn't reached yet. The tests' wallpaper is a known
        # gradient (lib/session.py make_wallpaper), so "bare" is a pixel that matches it
        w, h = Image.open(before).size
        y = h // 2
        def wallpaper(x):
            t = (x / w + y / h) / 2
            return (int(28 + 40 * t), int(44 + 50 * t), int(72 + 70 * (1 - t)))
        for shot in shots:
            im = Image.open(shot).convert("RGB")
            xs = [x for x in range(w) if all(abs(a - b) <= 14 for a, b in zip(im.getpixel((x, y)), wallpaper(x)))]
            if xs:
                # (kept with the run's other output, to look at)
                keep = os.path.join(self.s.out, "slide-" + os.path.basename(shot))
                im.save(keep)
                Image.open(before).save(os.path.join(self.s.out, "slide-before.png"))
            self.assertEqual(len(xs), 0, f"the wallpaper shows across {len(xs)} px during the switch, at x {xs[:1]}…{xs[-1:]} ({shot})")

    def test_windows_keep_their_corners_while_a_switch_slides(self):
        """A window that doesn't fill the screen keeps its rounded corners through a workspace
        switch: they were squared for the length of every slide, and the author saw the corners
        of a padded lone window flick square and back (2026-11-15). Only windows that fill the
        screen (alone and unpadded, or maximized) are square, all the time."""
        self.windows_on_two_workspaces()
        self.addCleanup(lambda: (self.s.hyprctl("eval", "SOLO_SQUARE_RULE:set_enabled(true)"), self.go_to_workspace(1)))
        self.s.hyprctl("eval", "SOLO_SQUARE_RULE:set_enabled(false)")     # (as with lone windows padded)
        rounding = lambda: self.s.hyprctl("getprop", "active", "rounding").strip()
        self.until(lambda: rounding() != "0", "the lone window's corners to round")
        usual = self.steady(rounding)
        self.s.hyprctl("dispatch", 'function() cycleWorkspace(1) end')
        seen = set()
        for _ in range(8):                       # (through the slide, about half a second)
            self.s.settle(0.08)
            seen.add(rounding())
        self.assertEqual(seen, {usual}, "the corners went square during the switch")

    def test_slide_to_an_empty_workspace_isnt_cut_short(self):
        # To an empty workspace the windows slide away. The usual animation (which holds the
        # workspace that's leaving where it was) came back before the slide was over, and the
        # windows showed again in place: an echo of them
        self.windows_on_two_workspaces()
        self.addCleanup(lambda: self.go_to_workspace(1))
        self.s.hyprctl("dispatch", "function() slideAwayTo(hl.dsp.focus({ workspace = 9 })) end")
        self.s.settle(0.43)                      # (partway through the slide, which takes about 0.58s)
        self.assertTrue(self.animations()["workspacesOut"]["style"].startswith("slidefade"),
                        "the slide away was replaced while the windows were still leaving")
        self.until(lambda: self.animations()["workspacesOut"]["style"] == "fade", "the usual animation to come back")
        self.assertEqual(self.animations()["workspacesOut"]["style"], "fade", "the usual animation never came back")


class SplitSlides(Waits, switching.SwitcherAnimations):
    """Every window on the workspace arriving slides in with it. Going from a workspace with one
    window to one with two side by side, only one slid; the other faded in once the slide was
    over (seen by Dayle, 2026-11-12). The windows are filled with colours of their own, and a
    picture partway through the (slowed) slide has to have both of the arriving ones in it."""
    test_overview_every_move_and_pick = None
    test_window_switcher_every_move_and_pick = None
    test_overview_grid_arrows = None

    COLOURS = {"left": (230, 30, 30), "right": (30, 200, 60), "alone": (220, 200, 40)}
    ALPHA = {}

    def coloured(self, ws, name):
        self.go_to_workspace(ws)
        before = {c["address"] for c in self.s.hyprctl("clients", json_out=True)}
        r, g, b = self.COLOURS[name]
        alpha = self.ALPHA.get(name, 1.0)
        self.s.hyprctl("eval", f'hl.exec_cmd("foot -o colors-dark.background={r:02x}{g:02x}{b:02x} -o colors-dark.alpha={alpha}")')
        self.until(lambda: {c["address"] for c in self.s.hyprctl("clients", json_out=True)} - before, "the window", timeout=15, step=0.2)

    def share(self, im, colour):
        """How much of the middle row is this window: by which colour leads, as a window that
        isn't focused is dimmed (and a touch see-through), so it's darker than it's filled."""
        w, h = im.size
        lead = max(range(3), key=lambda i: colour[i])
        hits = 0
        for x in range(0, w, 4):
            p = im.getpixel((x, h // 2))
            others = [p[i] for i in range(3) if i != lead]
            if p[lead] > 60 and p[lead] > 2 * max(others):
                hits += 1
        return hits

    def slide(self, frm, to, how="keys"):
        self.go_to_workspace(frm)
        self.sliding_back()
        self.s.hyprctl("eval", 'hl.config({ animations = { enabled = true } }); SLATE_ANIM_SLOW = 10; setWorkspaceAnimation("slidefade")')
        self.slow_slide()
        d = tempfile.mkdtemp()
        if how == "keys":     # as Super+Left/Right do it: with the windows squared for the slide, and so on
            self.s.hyprctl("dispatch", f"function() cycleWorkspace({1 if to > frm else -1}) end")
        else:                 # straight there, as the number keys and the bar's dots do
            self.s.hyprctl("dispatch", f"function() hl.dispatch(hl.dsp.focus({{ workspace = {to} }})) end")
        shots = []
        for i in range(3):                       # (pictures at points through the slowed slide)
            self.s.settle(0.7)
            shots.append(Image.open(self.s.screenshot(os.path.join(d, f"s{i}.png"))).convert("RGB"))
        # (the slowed slide's end, before the next: Hyprland doesn't say when a slide is over)
        self.s.settle(3.0)
        return shots

    def test_both_windows_slide_in(self):
        self.addCleanup(lambda: self.s.hyprctl("eval", 'hl.config({ animations = { enabled = false } }); SLATE_ANIM_SLOW = nil; setWorkspaceAnimation("slidefade")'))
        self.keep_setting("glass")
        self.config("glass", "true")
        self.close_windows()
        self.coloured(1, "alone")
        self.coloured(2, "left")
        self.coloured(2, "right")
        self.laid_out()
        # (3's window is opened last, so it's newer than both arriving ones: the case that went wrong)
        self.coloured(3, "alone")
        self.laid_out()
        for frm, to, how in ((1, 2, "keys"), (3, 2, "keys"), (3, 2, "straight")):
            with self.subTest(f"{frm} to {to} ({how})"):
                shots = self.slide(frm, to, how)
                mid = shots[1]
                left, right = self.share(mid, self.COLOURS["left"]), self.share(mid, self.COLOURS["right"])
                if not (left and right):
                    for i, im in enumerate(shots):
                        im.save(os.path.join(self.s.out, f"split-{frm}-{to}-{i}.png"))
                self.assertTrue(left > 0 and right > 0,
                                f"partway through, only one of the arriving windows was there (left {left}, right {right})")


class FastSwitching(SplitSlides):
    """Switching through several workspaces quickly (Super+Right, again and again): the one you
    started on mustn't show through the others. Each workspace left held on, fully there, until
    the next had arrived, so a bright window on the first could be made out behind every one
    passed (Dayle, 2026-11-12)."""
    test_both_windows_slide_in = None
    COLOURS = {"white": (255, 255, 255), "black": (0, 0, 0)}
    ALPHA = {"black": 0.5}            # (see-through, as a terminal often is: what's behind shows)

    def test_first_workspace_gone_when_hurrying(self):
        self.addCleanup(lambda: self.s.hyprctl("eval", 'SLATE_ANIM_SLOW = nil; hl.config({ animations = { enabled = false } }); setWorkspaceAnimation("slidefade")'))
        self.keep_setting("keepEmptyWorkspace")
        self.config("keepEmptyWorkspace", "false")
        self.close_windows()
        self.coloured(1, "white")
        for ws in (2, 3, 4):
            self.coloured(ws, "black")
        self.laid_out()
        self.go_to_workspace(1)
        self.sliding_back()
        # Everything ten times slower, so "quickly" is easy to do and see
        self.s.hyprctl("eval", 'SLATE_ANIM_SLOW = 10; hl.config({ animations = { enabled = true } }); setWorkspaceAnimation("slidefade")')
        self.slow_slide()
        for _ in range(3):
            self.s.hyprctl("dispatch", "function() cycleWorkspace(1) end")
            self.s.settle(0.5)                   # ("quickly": the next before this slide's over)
        # (partway through the last slide: what isn't covered yet by the workspace arriving
        # should be the one just left, black, not the first)
        shot = Image.open(self.s.screenshot(os.path.join(tempfile.mkdtemp(), "fast.png"))).convert("RGB")
        w, h = shot.size
        # Seen through the half see-through black windows, the white first workspace is a plain
        # grey; what should be there is the wallpaper behind them, which is blue
        def grey(p):
            return p[0] > 25 and abs(p[0] - p[2]) < 10 and abs(p[0] - p[1]) < 10
        white = sum(1 for x in range(0, w, 4) for y in (h // 3, h // 2, 2 * h // 3) if grey(shot.getpixel((x, y))))
        if white:
            shot.save(os.path.join(self.s.out, "fast-switch.png"))
        self.assertEqual(white, 0, f"the first workspace's white window still shows ({white} spots), 3 switches later")


class FloatingSlides(SplitSlides):
    """A floating window leaves with its workspace. Hyprland draws every floating window after
    every tiled one, whatever workspace it's on, and the workspace being left is held solid where
    it was while the new one slides in over it: so a floating window stayed still over the tiled
    windows arriving, then vanished at the end, rather than going with its workspace (Dayle,
    2026-11-15: "sometimes", as it took a floating window on the workspace left and a tiled one
    on the one arriving)."""
    test_both_windows_slide_in = None
    COLOURS = {"float": (230, 30, 30), "tiled": (30, 200, 60), "other": (40, 60, 230)}
    FLOAT = (300, 300, 500, 300)          # (where the floating window sits: x, y, width, height)

    def floating(self, ws):
        before = {c["address"] for c in self.s.hyprctl("clients", json_out=True)}
        self.coloured(ws, "float")
        new = [c for c in self.s.hyprctl("clients", json_out=True) if c["address"] not in before][0]
        win = f'address:{new["address"]}'
        x, y, w, h = self.FLOAT
        self.s.hyprctl("dispatch", f'function() hl.dispatch(hl.dsp.window.float({{ action = "enable", window = "{win}" }})) end')
        self.s.hyprctl("dispatch", f'function() hl.dispatch(hl.dsp.window.resize({{ x = {w}, y = {h}, window = "{win}" }})); '
                                   f'hl.dispatch(hl.dsp.window.move({{ x = {x}, y = {y}, window = "{win}" }})) end')
        self.laid_out()

    def still_there(self, im, where=None, lead=0):
        """How much of a window's middle row is it (the floating one's, by default: red, as
        colour `lead` leads), where it was before the switch."""
        x, y, w, h = where or self.FLOAT
        coloured = lambda p: p[lead] > 60 and p[lead] > 2 * max(p[i] for i in range(3) if i != lead)
        xs = range(x + 20, x + w - 20, 4)
        return sum(1 for px in xs if coloured(im.getpixel((px, y + h // 2)))) / len(xs)

    def slowed_slide(self, start, switch, where=None, lead=0):
        """A picture partway through the switch `switch` makes from workspace `start` (Lua, or a
        Python function that makes it), slowed ten times, and how much of a window (still_there)
        is still where it was in it."""
        self.go_to_workspace(start)
        self.sliding_back()
        self.s.hyprctl("eval", 'hl.config({ animations = { enabled = true } }); SLATE_ANIM_SLOW = 10; setWorkspaceAnimation("slidefade")')
        self.slow_slide()
        d = tempfile.mkdtemp()
        before = Image.open(self.s.screenshot(os.path.join(d, "before.png"))).convert("RGB")
        self.assertGreater(self.still_there(before, where, lead), 0.9, "the window isn't where it was put")
        if callable(switch):
            switch()
        else:
            self.s.hyprctl("dispatch", f"function() {switch} end")
        self.s.settle(1.5)                       # (partway through the slowed slide, about 5 s)
        mid = Image.open(self.s.screenshot(os.path.join(d, "mid.png"))).convert("RGB")
        self.s.settle(4.0)                       # (the slide's end: Hyprland doesn't say when it's over)
        return mid, self.still_there(mid, where, lead)

    def setup_workspaces(self, keep_empty=False):
        """A tiled window with a floating one over it on workspace 1, a tiled one on 2 (and an
        empty one after them, with keep_empty)."""
        self.addCleanup(lambda: self.s.hyprctl("eval", 'hl.config({ animations = { enabled = false } }); SLATE_ANIM_SLOW = nil; setWorkspaceAnimation("slidefade")'))
        self.keep_setting("keepEmptyWorkspace")
        self.config("keepEmptyWorkspace", "true" if keep_empty else "false")
        self.close_windows()
        self.coloured(1, "other")
        self.floating(1)
        self.coloured(2, "tiled")
        self.laid_out()

    def test_a_floating_window_leaves_with_its_workspace(self):
        self.setup_workspaces()
        self.keep_setting("wrapWorkspaces")
        self.config("wrapWorkspaces", "true")
        # On to the next, and round from the first to the last (the same two: wrapping)
        for what, step in (("next", 1), ("wrapping", -1)):
            with self.subTest(what):
                mid, left = self.slowed_slide(1, f"cycleWorkspace({step})")
                if left > 0.5:
                    mid.save(os.path.join(self.s.out, f"floating-{what}.png"))
                self.assertLess(left, 0.5, f"partway through, the floating window was still where it was ({left:.0%} of it)")



class BarDotSlides(FloatingSlides):
    """A click on a workspace dot on the menu bar switches as Super+Left/Right do. Clicking the
    empty last one, the windows stayed where they were and faded at the end of the switch (the
    workspace left is held solid until the new one has covered it, and nothing came in), where
    the keys slide them away (Dayle, 2026-11-15)."""
    test_a_floating_window_leaves_with_its_workspace = None
    TILED = (100, 300, 1240, 300)         # (a strip across the middle, which a tiled window fills)

    def click_dot(self, ws):
        """A click on workspace ws's dot, as a real one goes (Bar.qml testPoint)."""
        st = self.s.state()["bar"]
        ids = sorted(w["id"] for w in self.s.hyprctl("workspaces", json_out=True) if w["id"] > 0)
        self.assertEqual(st["dots"]["count"], len(ids), f"the bar doesn't have a dot for each workspace: {st['dots']}")
        dots = st["line"]["workspaces"]
        i = ids.index(ws)
        got = json.loads(self.ipc("test", "barPoint", str(int(dots["x"] + 8 + 7 + i * 19)), str(int(dots["y"] + dots["h"] / 2)), "click"))
        self.ipc("test", "barPoint", "-1", "-1", "leave")
        self.assertEqual((got["thing"], got["dot"]), ("workspaces", i), got)

    def test_a_dot_slides_as_the_keys_do(self):
        self.setup_workspaces(keep_empty=True)
        self.wait(lambda st: st["bar"]["dots"]["count"] == 3, "three dots on the bar (the last workspace empty)", timeout=10)
        # The empty last workspace: the tiled window slides away
        mid, left = self.slowed_slide(2, lambda: self.click_dot(3), self.TILED, lead=1)
        if left > 0.5:
            mid.save(os.path.join(self.s.out, "dot-to-empty.png"))
        self.assertLess(left, 0.5, f"partway to the empty workspace, the window was still where it was ({left:.0%} of it)")
        # From a workspace with a floating window: it leaves with its workspace
        mid, left = self.slowed_slide(1, lambda: self.click_dot(2))
        if left > 0.5:
            mid.save(os.path.join(self.s.out, "dot-from-floating.png"))
        self.assertLess(left, 0.5, f"partway through, the floating window was still where it was ({left:.0%} of it)")
