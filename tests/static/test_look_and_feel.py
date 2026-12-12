"""Places that must follow docs/CONVENTIONS.md "Look and feel", found by reading the code:
scrolling views get shades, a scrollbar and smooth wheel; the title bar's buttons hover with
the muted hover, not the active colour; questions go through Slate's confirmation window."""
import glob
import os
import re

import slate
from slate import Case

# Files whose scrolling views were brought in line (the others keep their own checks)
SCROLLING = ["Popouts.qml"] + ["panels/" + n for n in os.listdir(slate.path("shell", "panels")) if n.endswith("Panel.qml")] + ["TrayMenu.qml", "Picker.qml", "SettingsWindow.qml", "AvatarPicker.qml", "BarEditor.qml",
             "Launcher.qml", "Assistant.qml", "QuickLook.qml", "SoftwareWindow.qml", "WallpaperSwitcher.qml"]

# Views that scroll sideways, by keys or selection rather than a wheel and a scrollbar: a code
# block in Nova's answer (the wheel scrolls the conversation), Software's row of screenshots, and
# the wallpaper switcher's row of cards (it follows the chosen one)
SIDEWAYS = {"Assistant.qml": {"codeScroll"}, "SoftwareWindow.qml": {"shotFlick"}, "WallpaperSwitcher.qml": {"list"}}

SCROLLING_PANELS = ["Popouts.qml"] + [f for f in SCROLLING if f.startswith("panels/")]


class Scrolling(Case):
    def test_every_scrolling_view_has_shades_scrollbar_and_smooth_wheel(self):
        """Anything that scrolls shows a soft shadow along its top edge once scrolled down and along
        its bottom edge while there's more below (ScrollShade, two), a ThinScrollbar and
        SmoothWheel. The Picker's list and grid share one pair, which follow root.view()."""
        for f in SCROLLING:
            src = slate.read("shell", f)
            for m in re.finditer(r"^\s*(?:Flickable|ListView|GridView)\s*\{\s*\n\s*id:\s*(\w+)", src, re.M):
                v = m.group(1)
                if v in SIDEWAYS.get(f, ()):
                    continue
                view = rf"(?:{v}|root\.view\(\))" if f == "Picker.qml" else v
                with self.subTest(f"{f}: {v}"):
                    self.assertRegex(src, rf"SmoothWheel\s*\{{\s*(?:id:\s*\w+;?\s*)?flick:\s*{v}\b", "no smooth wheel")
                    self.assertRegex(src, rf"ThinScrollbar\s*\{{[^}}]{{0,200}}?flick:\s*{view}", "no scrollbar")
                    # (one shade at the top, one at the bottom: each says how far it is from its end)
                    self.assertGreaterEqual(len(re.findall(rf"distance:[^\n]*{view}\.contentY", src)), 2, "shades missing")
                    self.assertRegex(src, rf"atBottom:\s*true", "no shade at the bottom")

    def test_no_hand_drawn_shades_or_scrollbars(self):
        """The shades and the bar are the shared ScrollShade and ThinScrollbar, never drawn again
        in a panel (Spaces, the notifications) or a dropdown (a 1 px bar)."""
        for f in SCROLLING_PANELS + ["SettingsWindow.qml"]:
            src = slate.read("shell", f)
            self.assertNotIn("Config.shade(Config.s.lightMode ? 0.12 : 0.32)", src, f"{f} draws a scroll shade of its own")
            self.assertNotIn("GradientStop { position: 0.0; color: pop.bg }", src, f"{f} draws a scroll shade of its own")
            self.assertNotRegex(src, r"width: 1\s*\n\s*height: Math\.max\(16, track", f"{f} draws a scrollbar of its own")


    def test_scrollbar_is_grabbed_wider_than_it_is_drawn(self):
        """The scrollbar stays thin on screen (a 3 px track, a 4–6 px thumb) but can be grabbed
        across 18 px: its 10 px in the layout and 4 more each side. The wider strip takes presses
        and hover only (no hoverEnabled, no wheel), so the list beside it keeps its wheel."""
        src = slate.read("shell", "ThinScrollbar.qml")
        width = int(re.search(r"^    width: (\d+)", src, re.M).group(1))
        reach = float(re.search(r"property real reach: ([\d.]+)", src).group(1))
        # (the track's and the thumb's widths, as drawn)
        drawn = re.findall(r"^\s{8}width: (?:sb\.active \? )?(\d+)(?: : (\d+))?", src, re.M)
        self.assertEqual(len(drawn), 2, "the track and the thumb not found")
        self.assertLessEqual(max(int(x) for m in drawn for x in m if x), 6, "the scrollbar is drawn thicker than before")
        self.assertGreaterEqual(width + 2 * reach, 16, "the scrollbar is hard to grab")
        area = src[src.index("MouseArea {"):]
        self.assertRegex(area, r"leftMargin: -sb\.reach; rightMargin: -sb\.reach", "the grab area doesn't reach past the bar")
        self.assertIn("HoverHandler { id: hover }", area, "hovering the wider strip doesn't show the bar")
        self.assertNotIn("hoverEnabled", area)
        self.assertNotIn("onWheel", area)


class TitleBarHover(Case):
    def test_title_bar_buttons_use_the_muted_hover(self):
        """Hovering is the muted hover (red for close), never the active colour or a solid red."""
        src = slate.read("shell", "TitleBar.qml")
        block = src[src.index('model: [{ act: "maximise"'):]
        block = block[:block.index("ClickArea")]
        self.assertNotIn("Config.accent", block, "a title bar button hovers in the active color")
        self.assertNotIn('Config.tint("#f28b8b")', block, "close hovers in a solid red")
        self.assertIn("Config.hoverDanger", block)
        self.assertIn("Config.hover", block)


class Questions(Case):
    def test_settings_asks_one_way(self):
        """Every question a Settings page asks goes through win.askQuestion: they were asked three
        ways (setting win.ask, askAfter, win.confirmer directly, some without a null check)."""
        import glob
        for p in glob.glob(slate.path("shell", "settings", "pages", "*.qml")):
            src = open(p, encoding="utf-8").read()
            with self.subTest(os.path.basename(p)):
                self.assertNotRegex(src, r"win\.ask\s*=|confirmer\.confirmWith\(", "asks its own way: use win.askQuestion")

    def test_updates_confirm_in_slates_confirmation_window(self):
        """Updating over your changes and going back are asked with win.askQuestion (PowerConfirm), not
        by a second click on the same button."""
        page = slate.read("shell", "settings", "pages", "UpdatesPage.qml")
        self.assertNotIn("confirmUpdate", page)
        self.assertNotIn("confirmRevert", page)
        self.assertNotRegex(page, r"(?i)click again")
        self.assertEqual(len(re.findall(r"win\.askQuestion\(", page)), 2, "Update anyway and Go back both ask")
        self.assertIn("Updates.install()", page)
        self.assertIn("Updates.revert()", page)

    def test_welcome_asks_in_slates_confirmation_window(self):
        """The Welcome window has no confirmation card of its own: its light mode question goes
        through the confirmation window it's handed."""
        welcome = slate.read("shell", "Welcome.qml")
        self.assertNotIn("askCard", welcome)
        self.assertIn("confirmer.confirmWith(", welcome)
        self.assertRegex(slate.read("shell", "shell.qml"), r"Welcome \{[^}]*confirmer: powerConfirm")


class Greying(Case):
    def test_what_the_system_lacks_is_said_by_the_row(self):
        """A setting that can't be used because this computer has no systemd/elogind or no time
        service says so with its row's needs line, not by greying itself out with enabled:."""
        src = slate.read("shell", "SettingsWindow.qml")
        for expr in ("Config.canInhibit", "Config.hasLogind", "Config.canSuspend", "dateTimePane.canSet"):
            with self.subTest(expr):
                self.assertNotRegex(src, rf"\benabled:\s*{re.escape(expr)}\b")
                self.assertRegex(src, rf"\bneedsMet:\s*{re.escape(expr)}\s*\n\s*needs:\s*\"[^\"]{{12,}}\"")


class Sliders(Case):
    def test_the_hue_slider_keeps_its_drag(self):
        """Like ValueSlider: the scrolling page mustn't take the drag when the pointer drifts."""
        src = slate.read("shell", "SettingsWindow.qml")
        block = src.split("// Hue slider", 1)[1].split("MouseArea {", 1)[1][:400]
        self.assertIn("preventStealing: true", block)


class SpacesSave(Case):
    def test_save_lights_the_accent_under_the_pointer(self):
        src = slate.read("shell", "panels", "SpacesPanel.qml")
        self.assertRegex(src, r"spacesView\.canSave \? \(spSaveHover\.hovered \? Config\.accentLit : pop\.accent\)")


# Slate's own windows with a glass border (the panel each one draws), and how many each draws
BORDERED_WINDOWS = {"Launcher.qml": 1, "Switcher.qml": 1, "Picker.qml": 1,
                    "WallpaperSwitcher.qml": 1, "BarEditor.qml": 1}


class WindowBorders(Case):
    def test_slates_windows_share_the_window_border(self):
        """The border round Slate's own windows (the launcher, the switchers, the pickers,
        the bar's arranging panel) is one shared definition, drawn as Hyprland draws the active
        window's (the same colours and glass sheen, from one function both use), as wide as
        Settings → Windows → Window borders (in Hyprland's pixels, so divided by the Interface
        size), none without glass."""
        cfg = slate.read("shell", "Config.qml")
        self.assertRegex(cfg, r"readonly property var activeBorderSheen: borderSheen\(accent, 0\.6,")
        self.assertRegex(cfg, r"readonly property var windowBorderColours: activeBorderSheen\.")
        self.assertRegex(cfg, r"readonly property real windowBorderWidth: glass \? [^\n]*s\.windowBorderSize[^\n]*/ uiScale : 0")
        look = slate.read("shell", "HyprlandLook.qml")
        self.assertIn("sheen(Config.activeBorderSheen)", look, "Hyprland's active border isn't the shared sheen")
        self.assertNotIn("toWhite", look, "Hyprland's border sheen worked out on its own")
        ring = slate.read("shell", "WindowBorder.qml")
        self.assertIn("Config.windowBorderColours", ring)
        self.assertIn("Config.windowBorderWidth", ring)
        for f, n in BORDERED_WINDOWS.items():
            src = slate.read("shell", f)
            with self.subTest(f):
                self.assertEqual(len(re.findall(r"\bWindowBorder \{ radius: parent\.radius \}", src)), n, "not the shared window border")
                self.assertNotRegex(src, r"border\.(width|color): Config\.windowBorder", "a plain border instead of the shared one")
                self.assertNotIn("Config.glassEdge", src, "a border of its own")
                self.assertNotRegex(src, r"border\.width: Config\.glass \? 1 : 0", "a border of its own")
        # Nova's is a real window, as Settings is: Hyprland draws its border and shadow, and a
        # second of Slate's own would double them
        nova = slate.read("shell", "Assistant.qml")
        self.assertIn("FloatingWindow {", nova)
        self.assertNotRegex(nova, r"\b(WindowBorder|Shadow) \{", "Nova's window draws a border or shadow Hyprland already draws")


# The muted hover in a color binding: Config.hover itself (not hoverStrength), its red, or
# hoverOn(); a file's own color properties set from them (BarEditor's controlLit) count too
_HOVER = r"Config\.hover\b(?!Strength)|Config\.hoverDanger\b|Config\.hoverOn\("


def _objects(src):
    """Each { } block's own text (what's nested in it left out) and the line it starts on."""
    stack, own, out = [], {}, []
    for i, ch in enumerate(src):
        if ch == "{":
            stack.append(i)
            own[i] = []
        elif ch == "}":
            if stack:
                s = stack.pop()
                out.append((src.count("\n", 0, s) + 1, "".join(own.pop(s))))
        elif stack:
            own[stack[-1]].append(ch)
    return out


def _binding(text, prop):
    """`prop: …` in an object's own text, with the lines that carry it on (starting ? or :)."""
    m = re.search(rf"^[ \t]*{prop}:(.*(?:\n[ \t]*[?:].*)*)", text, re.M)
    return m.group(1) if m else ""


class HoverTracksThePointer(Case):
    # Everywhere: the menu bar's hovers and the login screen's too (an exception there once let
    # the bar's fade). Nothing is skipped
    SKIP = ()
    SKIP_FILES = ()

    def test_the_muted_hover_never_fades(self):
        """Under the pointer the muted hover is there at once and gone at once, as the launcher's
        highlight is (moved by the pointer, it doesn't slide or fade: Launcher.qml's moveMs).
        A fade on each row's hover (90-100 ms in menus, panels and Settings) left a trail of
        half-lit rows behind a pointer moving down a list, and read as lag. So nothing whose
        color is the muted hover fades its color; where a row is also selectable, the active
        color fades on the row and the hover is HoverFill's, which never fades."""
        for f in slate.files("shell", ".qml", skip=self.SKIP):
            if f in self.SKIP_FILES:
                continue
            src = slate.read(f)
            names = [_HOVER] + [rf"\b{n}\b" for n in re.findall(rf"property color (\w+):[^\n]*(?:{_HOVER})", src)]
            hover = re.compile("|".join(names))
            # (what follows the pointer: a HoverHandler's `hovered`, or a bool made from the
            # pointer, like the dots' `lit`; not a `lit` that's a state, as NovaMic's listening)
            under = re.findall(r"property bool (\w+):[^\n]*(?:\.hovered|containsMouse|\bunder\b)", src)
            pointer = re.compile("|".join([r"\.hovered\b"] + [rf"(?<![\w.])(?:\w+\.)?{n}\b" for n in under]))
            for line, text in _objects(src):
                with self.subTest(f"{f}:{line}"):
                    if hover.search(_binding(text, "color")):
                        self.assertNotIn("Behavior on color", text, "the muted hover fades: drop the fade, or put the hover in a HoverFill")
                    # (a color that follows the pointer some other way: brighter under it, or its
                    # own tint of the hover, as the control center's buttons and the workspace
                    # dots had. The lit accent, accentFor, keeps its fade on purpose)
                    c = _binding(text, "color")
                    own = {n for n, d in re.findall(r"property bool (\w+):([^\n]*)", text)
                           if not re.search(r"\.hovered|containsMouse|\bunder\b", d)}
                    if own:      # (a `lit` of this object's own, not from the pointer: the bar's busy beat)
                        c = re.sub(r"(?<![\w.])(?:%s)\b" % "|".join(own), "", c)
                    if pointer.search(c) and "accentFor" not in c and "accentLit" not in c:
                        self.assertNotIn("Behavior on color", text, "a color that follows the pointer fades")
                    # (a hover drawn as the accent at the hover's strength, shown by opacity)
                    o = _binding(text, "opacity")
                    if re.search(r"\b(Config\.|bar\.|wd\.)?hoverStrength\b", o) and re.search(r"\.hovered\b|\blit\b", o):
                        self.assertNotIn("Behavior on opacity", text, "the muted hover fades in and out")
                    # (the menu bar's containers, shown at Hover opacity under the pointer: their
                    # 120 ms fade was a hover that faded)
                    if "barItemHoverOpacity" in o:
                        self.assertNotIn("Behavior on opacity", text, "the bar's hover opacity fades in and out")

    def test_hover_fill_fades_only_with_selection(self):
        """HoverFill shows its hover layer at once; only `gone` (selected, or let go of) fades."""
        src = slate.read("shell", "HoverFill.qml")
        self.assertEqual(src.count("Behavior on"), 1, "HoverFill animates more than its `gone` fade")
        self.assertRegex(src, r"opacity: gone \? 0 : 1\s*\n\s*Behavior on opacity \{ NumberAnimation \{ duration: Config\.ms\(")
        self.assertEqual(len(re.findall(r"visible: !?hf\.hovered", src)), 2, "the base and hover layers swap on hovered, at once")


class DockBackings(Case):
    def test_settings_cards_have_no_sheen(self):
        """Settings' group cards stay plain with any Gloss (the author's call, 2026-12-06): no
        Gloss in settings/Group.qml, whatever the sliders say."""
        self.assertNotRegex(slate.read("shell", "settings", "Group.qml"), r"(?m)^\s*(Icon)?Gloss\s*\{", "a sheen on Settings' cards")

    def test_dock_backings_follow_glass(self):
        """A dock tile's backing (DockBacking: the dock's glass behind a lifted tile) shows only
        while the dock is see-through: DockBacking decides that itself, and a tile that narrows it
        further keeps `&& Config.dockSeeThrough`. More's once set its own `visible`, and showed a
        backing with glass off."""
        import glob, os
        for path in sorted(glob.glob(os.path.join(slate.ROOT, "shell", "*.qml"))):
            src = open(path, encoding="utf-8").read()
            for m in re.finditer(r"\bDockBacking \{([^{}]*)\}", src):
                with self.subTest(os.path.basename(path)):
                    vis = re.search(r"\bvisible:([^\n]*)", m.group(1))
                    if vis:
                        self.assertRegex(vis.group(1), r"&& Config\.dockSeeThrough\s*$", "a DockBacking that shows without glass")
        self.assertIn("visible: Config.dockSeeThrough", slate.read("shell", "DockBacking.qml"))


class Tooltips(Case):
    """Every tooltip is Slate's one Tooltip (Tooltip.qml), the dock's look: the menu bar's label
    once was a capsule of its own in a smaller font, and Settings' a bordered box in another."""

    # The tooltips there are, and a line inside each that shows it's the shared Tooltip
    HOSTS = [("shell/Dock.qml", "id: label"), ("shell/BarLabel.qml", "id: box"),
             ("shell/settings/SettingRow.qml", "visible: changedDot.visible && dotHover.hovered")]

    @staticmethod
    def blocks(src, kind):
        """Each `kind { … }` item in src, whole (matched by brackets)."""
        for m in re.finditer(rf"(?<![\w.]){kind}\s*\{{", src):
            depth = 0
            for j in range(m.end() - 1, len(src)):
                depth += {"{": 1, "}": -1}.get(src[j], 0)
                if depth == 0:
                    yield src[m.start():j + 1]
                    break

    def test_the_tooltip_has_the_docks_look(self):
        src = slate.read("shell", "Tooltip.qml")
        self.assertRegex(src, r"(?m)^Rectangle \{", "a tooltip is a box")
        self.assertIn("radius: Config.corner(6)", src)
        self.assertIn('Config.surface(Config.palette.base)', src, "not the bar's and the dock's colour")
        self.assertIn("Gloss { radius: parent.radius; amount: tip.glossAmount }", src, "no sheen with glass (its host's: the bar's or the dock's)")
        self.assertRegex(src, r"(?m)^    Shadow \{ visible: tip\.shadowed \}", "not raised with Slate's shadow, as other raised surfaces are")
        # ...except in the dock's window with its blur, where Hyprland blurs behind anything at
        # all (dockGlassCut), and the shadow's soft edge showed as a large clear frame
        dock = slate.read("shell", "Dock.qml")
        self.assertRegex(dock, r"Tooltip \{[^}]*?shadowed: !Config\.dockSeeThrough \|\| !Config\.s\.dockBlur", "the dock's tooltip keeps a shadow Hyprland blurs behind")
        self.assertNotRegex(src, r"DropShadow|MultiEffect|shadowEnabled", "a shadow of its own instead of Shadow.qml")
        self.assertIn("textFormat: Text.PlainText", src, "a tooltip often shows a name another program chose")
        self.assertIn("font.family: Config.s.fontFamily", src)
        self.assertIn("font.pixelSize: Config.text(13)", src)

    def test_every_tooltip_is_the_shared_one(self):
        for f, line in self.HOSTS:
            with self.subTest(f):
                src = slate.read(*f.split("/"))
                self.assertTrue(any(line in b for b in self.blocks(src, "Tooltip")), f"{f}'s tooltip isn't a Tooltip")

    def test_no_tooltip_drawn_by_hand(self):
        """A box shown while something's pointed at, holding only words and taking no clicks, is a
        tooltip, and is drawn with Tooltip rather than a Rectangle and Text of its own."""
        seen = 0
        for f in slate.files("shell", ".qml", skip=("shell/greeter",)):
            if f == "shell/Tooltip.qml":
                continue
            with open(slate.path(f), encoding="utf-8") as fh:    # (each file once: not Settings read whole)
                src = fh.read()
            for b in self.blocks(src, "Rectangle"):
                shown = "\n".join(l for l in b.splitlines() if re.match(r"\s*(visible|opacity):", l))
                if not re.search(r"\.hovered\b|hoveredIndex", shown):
                    continue
                seen += 1
                if re.search(r"HoverHandler|ClickTap|TapHandler|MouseArea|ClickArea|Rectangle \{|Image \{|Icon\b", b[1:]):
                    continue
                words = [t for t in self.blocks(b, "Text") if "fromCodePoint" not in t]
                with self.subTest(f, at=b[:80]):
                    self.assertFalse(words, f"{f} draws a tooltip of its own: use Tooltip")
        self.assertGreater(seen, 3, "the check has stopped finding what it looks through")


class ScrollShadesFollowShadows(Case):
    def test_scroll_shades_take_the_shadow_settings_but_not_the_switch(self):
        """The shades at a scrolling list's ends follow Settings → Appearance → Shadows like the
        rest (color, darkness, spread and softness), but stay with shadows switched off: they
        say there's more to scroll to. They once had a look of their own."""
        src = slate.read("shell", "ScrollShade.qml")
        for need in ("Config.shade(", "Config.s.shadowDarkness", "Config.shadowSpread", "Config.shadowReach"):
            self.assertIn(need, src, f"the scroll shades don't follow {need}")
        self.assertNotRegex(src, r"shadowsOn|s\.shadows\b", "the scroll shades go with shadows switched off")


class TabOrder(Case):
    """Every text box in Settings and the Welcome window is in the Tab order (Tab to the next,
    Shift+Tab back), so a form like Settings → Users' Add someone can be filled in from the
    keyboard. Left out on purpose: the search boxes inside a dropdown and a picker, which are
    pop-ups (tabbing out would leave them open)."""
    POPUPS = {"dropFind", "findBox"}        # (a dropdown's and the picker's search boxes, by id)

    def test_every_box(self):
        import glob
        files = ["shell/SettingsWindow.qml", "shell/Welcome.qml"] + sorted(
            p.replace(slate.path() + "/", "") for p in glob.glob(slate.path("shell", "settings", "**", "*.qml"), recursive=True))
        missing = []
        for rel in files:
            with open(slate.path(*rel.split("/")), encoding="utf-8") as f:   # (each file as it is)
                src = f.read()
            for m in re.finditer(r"TextInput \{\n((?:.*\n){0,4})", src):
                head = m.group(1)
                ident = re.search(r"id: (\w+)", head)
                if ident and ident.group(1) in self.POPUPS:
                    continue
                if "activeFocusOnTab: true" not in head:
                    missing.append(f"{rel}:{src[:m.start()].count(chr(10)) + 1}")
        self.assertEqual(missing, [], "text boxes Tab skips over: " + ", ".join(missing))



class SoftwareCategoryColours(Case):
    """Slate Software's categories (Discover's rows, Colorful) each have a colour of their own:
    no two alike (some were near-repeats: two blues, peach beside orange)."""
    def test_no_two_alike(self):
        import colorsys
        src = slate.read("shell", "Config.qml")
        found = dict(re.findall(r'"software-([A-Z]\w+)":\s*"(#[0-9a-fA-F]{6})"', src))
        self.assertGreaterEqual(len(found), 10, found)
        hues = {k: colorsys.rgb_to_hls(*(int(v[i:i + 2], 16) / 255 for i in (1, 3, 5)))[0] * 360 for k, v in found.items()}
        names = sorted(hues)
        for i, a in enumerate(names):
            for b in names[i + 1:]:
                gap = abs(hues[a] - hues[b]) % 360
                self.assertGreaterEqual(min(gap, 360 - gap), 30, f"{a} and {b} are nearly the same colour")


class TextSize(Case):
    """Accessibility → Text size: every Text's size goes through Config.text(), so it grows with
    the setting; icons (font glyphs: the icon font, an Icon, a code:) keep theirs. The login
    screen keeps its own (it never has the setting)."""
    ICON = re.compile(r"\bcode:|\bIcon\s*\{|IconTile|IconButton|HeadButton|iconFont|tabler|fromCodePoint|glyph\(|\.icon\b")

    def test_text_follows_the_setting(self):
        def indent(l):
            return len(l) - len(l.lstrip(" "))
        root = slate.path("shell")
        missing = []
        for dirpath, dirs, names in os.walk(root):
            dirs[:] = [d for d in dirs if d not in ("greeter", "reloading", "data") and not d.startswith(".")]
            for name in names:
                if not name.endswith(".qml") or name in ("LoginScreen.qml", "Config.qml", "Icon.qml"):
                    continue
                path = os.path.join(dirpath, name)
                lines = open(path, encoding="utf-8").read().split("\n")
                for i, line in enumerate(lines):
                    # (Notes runs without Config: its Theme.textSize is the same, from the setting)
                    if "font.pixelSize:" not in line or "Config.text(" in line or line.strip().startswith("//"):
                        continue
                    if os.path.basename(dirpath) == "notes" and "Theme.textSize(" in line:
                        continue
                    ind = indent(line)
                    if "{" in line and line.rstrip().endswith("}"):
                        block = line
                    else:
                        a = i
                        while a > 0 and not (lines[a].rstrip().endswith("{") and indent(lines[a]) < ind):
                            a -= 1
                        b = i
                        while b + 1 < len(lines) and (indent(lines[b + 1]) >= ind or not lines[b + 1].strip()):
                            b += 1
                        block = "\n".join(lines[a:b + 1])
                    if not self.ICON.search(block):
                        missing.append("%s:%d" % (os.path.relpath(path, root), i + 1))
        self.assertEqual(missing, [], "text that doesn't follow Accessibility → Text size (use Config.text(px)): " + ", ".join(missing[:20]))


class PageColours(Case):
    def test_each_settings_page_has_its_own(self):
        """In Colorful mode each Settings page has a pastel of its own: three pairs shared one
        (Input, Nova and All Settings; Timers and Startup Apps; Control Center and Wallpaper)."""
        src = slate.read("shell", "Config.qml")
        block = src[src.index("readonly property var pagePastels"):src.index("// Slate Software's sections")]
        pairs = re.findall(r'(\w+): "(#[0-9a-fA-F]{6})"', block)
        seen = {}
        for page, colour in pairs:
            with self.subTest(page):
                self.assertNotIn(colour.lower(), seen, f"{page} shares its colour with {seen.get(colour.lower())}")
                seen[colour.lower()] = page


class Palette(Case):
    def test_colors_for_tint_are_named_once_in_config(self):
        """Slate's palette was written out by hand about 200 times across 49 files, each window
        working the theme out again for itself, where one mistyped value drifts silently. Every
        color for tint() is named once, in Config.palette, and used by its name."""
        found = []
        for path in glob.glob(slate.path("shell", "**", "*.qml"), recursive=True):
            for n, line in enumerate(open(path), 1):
                if re.search(r'tint\([^)]*"#', line) and "root.tint(" not in line:
                    found.append(f"{os.path.relpath(path, slate.path('shell'))}:{n}: {line.strip()[:90]}")
        self.assertEqual(found, [], "a color for tint() written out: use (or add) a Config.palette name")


class PanelFooters(Case):
    """Every bar panel ends with a link to its Settings page (CONVENTIONS: bar panels; the docs
    promise it): the Wi-Fi, Sound, Battery and Notifications panels had none."""
    # (the calendar has no settings of its own beyond the clock's, and the session panel is
    # its actions; the control center has its Settings button at the top)
    WITHOUT = {"CalendarPanel.qml", "SessionPanel.qml", "ControlPanel.qml"}

    def test_every_panel_links_to_its_settings(self):
        import glob, os
        for path in sorted(glob.glob(os.path.join(slate.ROOT, "shell", "panels", "*Panel.qml"))):
            name = os.path.basename(path)
            if name in self.WITHOUT:
                continue
            with self.subTest(name):
                src = open(path, encoding="utf-8").read()
                self.assertRegex(src, r'LinkRow \{[^}]*?code: 0xEB20; text: "[^"]+ settings"', "no \"… settings\" link at the bottom")


class ClearingAsks(Case):
    def test_clearing_the_clipboard_asks_first(self):
        """Both clear buttons (the picker's Clear all and the panel's Clear history) deleted the
        whole history in one click: they ask in Slate's confirmation window first."""
        picker = slate.read("shell", "Picker.qml")
        self.assertIn("ClickTap { onTapped: root.askClearClips() }", picker)
        self.assertIn("confirmer.confirmWith(Config.clearClipsQuestion", picker)
        panel = slate.read("shell", "panels", "ClipboardPanel.qml")
        self.assertIn("pop.powerConfirm.confirmWith(Config.clearClipsQuestion", panel)
        self.assertIn("win.askQuestion(Object.assign({}, Config.clearClipsQuestion", slate.read("shell", "settings", "pages", "GeneralPage.qml"))
        self.assertIn("confirmer: powerConfirm", slate.read("shell", "shell.qml")[slate.read("shell", "shell.qml").index("Picker {"):][:200])


class PanelKeys(Case):
    def test_panel_controls_press_through_press_js(self):
        """Enter, Return and Space press a panel's control: one handler (panels/Press.js),
        rather than the same five lines in eleven places."""
        import glob, os
        for path in sorted(glob.glob(os.path.join(slate.ROOT, "shell", "panels", "*.qml"))):
            if path.endswith("RowButton.qml"):      # (its own keys: the menu and Delete too)
                continue
            with self.subTest(os.path.basename(path)):
                src = open(path, encoding="utf-8").read()
                self.assertNotRegex(src, r"if \(e\.key !== Qt\.Key_Return && e\.key !== Qt\.Key_Enter && e\.key !== Qt\.Key_Space",
                                    "presses by keyboard with a handler of its own: use Press.keys")
