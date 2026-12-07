"""Full-screen and floating parts: the launcher, picker, overview, window switcher, lock
screen preview, screensaver, power confirmation and password prompt."""
import os
import re

from live import LiveCase


class Overlays(LiveCase):
    def test_launcher_search(self):
        self.ipc("launcher", "open")
        self.wait(lambda st: st["launcher"]["open"], "the launcher")
        self.ipc("launcher", "search", "foot")
        st = self.wait(lambda st: st["launcher"]["query"] == "foot", "the search")
        self.assertIn("Foot", st["launcher"]["results"])
        self.ipc("launcher", "search", "zzzz-no-such-app")
        st = self.wait(lambda st: st["launcher"]["query"] == "zzzz-no-such-app")
        self.assertNotIn("Foot", st["launcher"]["results"])
        self.ipc("launcher", "close")
        self.wait(lambda st: not st["launcher"]["open"], "the launcher to close")

    def test_launcher_calculator(self):
        self.ipc("launcher", "open")
        self.ipc("launcher", "search", "2+3*4")
        self.wait(lambda st: st["launcher"]["query"] == "2+3*4")
        self.s.settle(0.3)

    def test_launcher_copies_a_negative_answer(self):
        """Enter on a sum copies its answer, one below zero included: "-5" went to wl-copy as
        an option, so nothing was copied and the launcher closed as if it had been. Bug,
        2026-11-14."""
        self.addCleanup(lambda: self.ipc("launcher", "close"))
        self.s.run(["wl-copy", "--", "what was copied before"])
        self.ipc("launcher", "search", "2-7")
        st = self.wait(lambda st: st["launcher"]["query"] == "2-7" and st["launcher"]["results"], "the sum's answer")
        self.assertEqual(st["launcher"]["current"], 0, st["launcher"]["results"][:3])
        self.ipc("launcher", "launchSelected")
        self.wait(lambda st: not st["launcher"]["open"], "the launcher to close")
        pasted = ""
        for _ in range(40):
            code, pasted = self.s.run(["wl-paste", "--no-newline"])
            if pasted == "-5":
                break
            self.s.settle(0.1)
        self.assertEqual(pasted, "-5")

    def test_launcher_keeps_the_top_result(self):
        """Typing a sum a character at a time, quickly: the selection stays on the top result
        (the answer) as later results come in. The list used to carry it along with its row,
        so it ended on "Search the web" under the answer. Bug, 2026-11-12."""
        self.addCleanup(lambda: self.ipc("launcher", "close"))
        self.ipc("launcher", "open")
        self.wait(lambda st: st["launcher"]["open"], "the launcher")
        for q in ("c", "ca", "cal", "", "2", "24", "24*", "24*7"):
            self.ipc("launcher", "search", q)
            self.s.settle(0.08)
        st = self.wait(lambda st: st["launcher"]["query"] == "24*7" and st["launcher"]["results"], "the sum's results")
        self.steady(self.s.state, floor=0.6)  # (any late results)
        st = self.s.state()["launcher"]
        self.assertEqual(st["current"], 0, f"the selection left the top result: {st['results'][:3]}")
        self.assertTrue(st["results"][0].startswith("= 168") or "168" in st["results"][0], st["results"][:3])

    def test_launcher_search_keeps_it_open(self):
        """Searching while it's open changes the text, as typing does, rather than opening it
        afresh (which put the selection back and cleared the search on each call)."""
        self.addCleanup(lambda: self.ipc("launcher", "close"))
        self.ipc("launcher", "search", "f")
        self.wait(lambda st: st["launcher"]["open"] and st["launcher"]["query"] == "f")
        self.ipc("launcher", "search", "fo")
        st = self.wait(lambda st: st["launcher"]["query"] == "fo", "the search to become fo")
        self.assertTrue(st["launcher"]["open"])

    def test_picker(self):
        for mode in ("clipboard", "emoji"):
            with self.subTest(mode):
                self.ipc("picker", mode)
                self.wait(lambda st: st["picker"]["open"] and st["picker"]["mode"] == mode, f"the {mode} picker")
                self.ipc("picker", "close")
                self.wait(lambda st: not st["picker"]["open"])

    def test_only_one_at_a_time(self):
        """Opening the launcher closes the picker, and the overview closes the launcher."""
        self.ipc("picker", "emoji")
        self.wait(lambda st: st["picker"]["open"])
        self.ipc("launcher", "open")
        st = self.wait(lambda st: st["launcher"]["open"])
        self.assertFalse(st["picker"]["open"])
        self.ipc("overview", "open")
        st = self.wait(lambda st: st["overview"]["open"])
        self.assertFalse(st["launcher"]["open"])

    def test_overview(self):
        self.ipc("overview", "open")
        self.wait(lambda st: st["overview"]["open"], "the overview")
        self.ipc("overview", "close")
        self.wait(lambda st: not st["overview"]["open"])

    def test_switcher(self):
        """With two windows open, the switcher shows and cancels."""
        before = len(self.s.hyprctl("clients", json_out=True))
        for _ in range(2 - min(before, 2)):
            self.s.hyprctl("eval", 'hl.exec_cmd("foot")')
        for _ in range(50):
            if len(self.s.hyprctl("clients", json_out=True)) >= 2:
                break
            self.s.settle(0.2)
        self.ipc("switcher", "next")
        self.wait(lambda st: st["switcher"]["open"], "the window switcher")
        self.ipc("switcher", "cancel")
        self.wait(lambda st: not st["switcher"]["open"])

    def test_lock_preview(self):
        for mode in ("lock", "login"):
            with self.subTest(mode):
                self.ipc("lock", "preview", mode)
                self.wait(lambda st: st["lock"]["previewing"], f"the {mode} preview")
                self.ipc("lock", "closePreview")
                st = self.wait(lambda st: not st["lock"]["previewing"])
                self.assertFalse(st["lock"]["locked"])

    def test_screensaver(self):
        self.ipc("screensaver", "start")
        self.wait(lambda st: st["screensaver"]["open"], "the screensaver")
        self.ipc("screensaver", "stop")
        self.wait(lambda st: not st["screensaver"]["open"])

    def test_power_confirm_cancel(self):
        """The confirmation for each session action shows, and cancelling it does nothing."""
        for action in ("logout", "reboot", "shutdown"):
            with self.subTest(action):
                self.ipc("power", "confirm", action)
                self.wait(lambda st: st["power"]["open"], f"the {action} confirmation")
                self.ipc("power", "cancel")
                self.wait(lambda st: not st["power"]["open"])
                self.assertTrue(self.s.alive(), "the session ended")

    def test_settings_asks_in_slates_window(self):
        """A question from Settings opens in Slate's own confirmation window (with its switch),
        not a card inside Settings, and cancelling closes it."""
        self.ipc("settings", "open")
        self.wait(lambda st: st["settings"]["open"], "Settings")
        self.ipc("test", "settingsAsk")
        st = self.wait(lambda st: st["power"]["open"], "the confirmation window")
        self.assertEqual(st["power"]["action"], "custom")
        self.assertTrue(st["power"]["option"], "the question's switch is missing")
        self.ipc("power", "cancel")
        self.wait(lambda st: not st["power"]["open"], "the confirmation window to close")

    def test_polkit_preview(self):
        self.ipc("polkit", "preview")
        self.wait(lambda st: st["polkit"]["open"], "the password prompt")
        self.ipc("polkit", "close")
        self.wait(lambda st: not st["polkit"]["open"])

    def test_notifications(self):
        """A notification arrives and is kept in the history."""
        before = self.s.state()["notifications"]["history"]
        self.s.run(["notify-send", "-a", "Tests", "Hello", "From the test suite"])
        self.wait(lambda st: st["notifications"]["history"] == before + 1, "the notification")

    def test_closing_a_notification_the_app_already_closed(self):
        """An app closes its notification while its pop-up is still showing; when the pop-up's
        time runs out Slate must not close it again. It did, and Quickshell logged "Cannot
        close destroyed notification". Bug, 2026-11-14."""
        self.ipc("notifications", "clear")
        self.wait(lambda st: st["notifications"]["toasts"] == 0, "earlier pop-ups to go")
        self.s.new_log_errors()
        dbus = ["gdbus", "call", "--session", "--dest", "org.freedesktop.Notifications",
                "--object-path", "/org/freedesktop/Notifications", "--method"]
        _, out = self.s.run(dbus + ["org.freedesktop.Notifications.Notify", "Tests", "0", "",
                                    "Closed early", "The app closes this itself", "[]", "{}", "3000"])
        nid = re.search(r"uint32 (\d+)", out)
        self.assertTrue(nid, f"no id from Notify: {out!r}")
        self.wait(lambda st: st["notifications"]["toasts"] >= 1, "the pop-up")
        self.s.run(dbus + ["org.freedesktop.Notifications.CloseNotification", nid.group(1)])
        self.wait(lambda st: st["notifications"]["toasts"] == 0, "the pop-up's time to run out", timeout=12)
        self.assertEqual(self.s.new_log_errors(), [])

    def test_closing_a_notification_the_app_replaced(self):
        """The same, for one the app replaced (same id) before the pop-up and the bell's list
        closed it: Clear all and a pop-up's close button reach the old one. Bug, 2026-11-14."""
        self.ipc("notifications", "clear")
        self.wait(lambda st: st["notifications"]["toasts"] == 0, "earlier pop-ups to go")
        self.s.new_log_errors()
        dbus = ["gdbus", "call", "--session", "--dest", "org.freedesktop.Notifications",
                "--object-path", "/org/freedesktop/Notifications", "--method",
                "org.freedesktop.Notifications.Notify", "Tests"]
        _, out = self.s.run(dbus + ["0", "", "First", "Replaced soon", "[]", "{}", "20000"])
        nid = re.search(r"uint32 (\d+)", out).group(1)
        self.wait(lambda st: st["notifications"]["toasts"] >= 1, "the pop-up")
        self.s.run(dbus + [nid, "", "Second", "Replaced", "[]", "{}", "20000"])
        self.s.settle(0.5)
        self.ipc("notifications", "clear")
        self.wait(lambda st: st["notifications"]["toasts"] == 0, "the pop-ups to go", timeout=6)
        self.s.settle(0.5)
        self.assertEqual(self.s.new_log_errors(), [])

    def test_running_a_notifications_action_closes_it_once(self):
        """Clicking a notification runs its action, and the app's notification closes with it;
        Slate must not close it a second time ("Cannot close destroyed notification").
        Bug, 2026-11-14."""
        self.ipc("notifications", "clear")
        self.wait(lambda st: st["notifications"]["toasts"] == 0, "earlier pop-ups to go")
        self.s.new_log_errors()
        before = self.s.state()["notifications"]["history"]
        self.s.run(["gdbus", "call", "--session", "--dest", "org.freedesktop.Notifications",
                    "--object-path", "/org/freedesktop/Notifications", "--method",
                    "org.freedesktop.Notifications.Notify", "Tests", "0", "", "With a button",
                    "Click me", "['default', 'Open']", "{}", "20000"])
        self.wait(lambda st: st["notifications"]["history"] == before + 1, "the notification")
        self.ipc("test", "activateNotification", "0")
        self.wait(lambda st: st["notifications"]["toasts"] == 0, "the pop-up to go", timeout=6)
        self.s.settle(0.5)
        self.assertEqual(self.s.new_log_errors(), [])

    def test_clear_all_takes_the_pop_ups_too(self):
        """Clear all also sends the pop-ups showing on their way. They stayed, each an empty
        card (its words were in the history being cleared) until its time ran out. Bug,
        2026-11-12."""
        self.s.run(["notify-send", "-a", "Tests", "-t", "20000", "Hello", "Still here?"])
        self.wait(lambda st: st["notifications"]["toasts"] >= 1, "the pop-up")
        self.ipc("notifications", "clear")
        self.wait(lambda st: st["notifications"]["toasts"] == 0 and st["notifications"]["history"] == 0,
                  "the pop-up to go with the history", timeout=4)

    def test_a_notification_cant_restyle_its_card(self):
        """A notification's title is shown as typed, tags and all, and its message keeps only
        the markup the spec allows: other tags are shown as typed, a picture it names is never
        loaded, and a link to a file loses its link. Left to itself, the card read all of it as
        rich text (any size or colour, a picture fetched from any address). Bug, 2026-11-14."""
        self.ipc("notifications", "clear")
        self.wait(lambda st: st["notifications"]["toasts"] == 0, "earlier pop-ups to go")
        self.addCleanup(lambda: self.ipc("notifications", "clear"))
        self.s.run(["notify-send", "-a", "Tests", "-t", "20000", '<font size="1"><b></b><i></i><u></u><b></b><i></i>x</font>',
                    '<img src="http://127.0.0.1:9/x.png"><font size=40>big</font> <b>fine</b> <a href="file:///etc/passwd">open</a>'])
        st = self.wait(lambda st: st["notifications"]["toasts"] >= 1 and st["notifications"]["toast"], "the pop-up")
        toast = st["notifications"]["toast"]
        # (read as markup, all that's left of the title is a very small "x")
        self.assertGreater(toast["titleWidth"], 150, "the title's tags were read as markup, not shown")
        self.assertEqual(toast["body"], "&lt;font size=40&gt;big&lt;/font&gt; <b>fine</b> open")

    def test_notification_markup_is_kept_to_the_safe_kind(self):
        """What the card makes of a message, asked of Slate itself (NotificationText.js; every
        case is in tests/unit/test_notification_text.py)."""
        for body, want in {
            "<b>bold</b> and <i>italic</i>": "<b>bold</b> and <i>italic</i>",
            '<a href="https://example.org/a?b=1&c=2">a page</a>': '<a href="https://example.org/a?b=1&c=2">a page</a>',
            '<a href="file:///etc/passwd">a file</a>': "a file",
            '<a href="javascript:alert(1)">a script</a>': "a script",
            '<A HREF=\'https://example.org\' onclick="x()">tidy</A>': '<a href="https://example.org">tidy</a>',
            'a picture <img src="http://example.org/y.png"> <IMG SRC=file:///etc/passwd> gone': "a picture   gone",
            "<font size=40>big</font>": "&lt;font size=40&gt;big&lt;/font&gt;",
            "a < b, AT&T, &lt;b&gt;": "a &lt; b, AT&amp;T, &lt;b&gt;",
            "unclosed <b": "unclosed &lt;b",
            "<b>left open": "<b>left open</b>",
        }.items():
            with self.subTest(body):
                self.assertEqual(self.ipc("test", "safeBody", body), want)
        for link, opens in {"https://example.org": "true", "mailto:someone@example.org": "true",
                            "file:///etc/passwd": "false", "javascript:alert(1)": "false", "slate://x": "false"}.items():
            with self.subTest(link):
                self.assertEqual(self.ipc("test", "opensLink", link), opens)

    def test_fade_in(self):
        """The login cover (with the logo) shows, then fades away by itself as at login."""
        self.ipc("test", "fadeIn")
        self.wait(lambda st: st["fadeIn"]["open"] and not st["fadeIn"]["fading"], "the login cover")
        self.ipc("test", "fadeInEnd")
        self.wait(lambda st: not st["fadeIn"]["open"], "the login cover to fade away", timeout=8)

    def test_welcome_glass_or_flat(self):
        """The Welcome window's "Glass or flat?" page: each sets the look alone (the glass sliders,
        the menu bar's and dock's too), leaving the theme and accent chosen on the page before."""
        for key in ("glassOpacity", "glassGloss", "barOpacity", "dockOpacity", "accentBoldness", "themeMode", "lightMode", "accentFromWallpaper", "accent"):
            self.keep_setting(key)
        self.config("themeMode", "light")
        self.config("accentFromWallpaper", "false")
        self.config("accent", "#e8a6b5")
        self.ipc("welcome", "page", "3")
        st = self.wait(lambda st: st["welcome"]["open"] and st["welcome"]["page"] == 3, "the Glass or flat page")
        self.assertEqual(st["welcome"]["pages"], 8)
        self.ipc("welcome", "look", "Liquid Glass")
        self.s.settle(0.6)
        self.assertEqual((self.setting("glassOpacity"), self.setting("barOpacity"), self.setting("dockOpacity")), ("0.5", "0.75", "0.6"))
        self.ipc("welcome", "look", "Metro Flat")
        self.s.settle(0.6)
        self.assertEqual((self.setting("glassOpacity"), self.setting("glassGloss"), self.setting("barOpacity")), ("1", "0", "1"))
        self.assertEqual(self.setting("accentBoldness"), "0.4")
        # what was chosen before stays
        self.assertEqual((self.setting("themeMode"), self.setting("accentFromWallpaper"), self.setting("accent")),
                         ("light", "false", "#e8a6b5"))
        self.ipc("welcome", "close")
        self.wait(lambda st: not st["welcome"]["open"], "the welcome to close")

    def test_welcome_pointer_and_code_font_in_apps(self):
        """The switch under "Glass or flat?": Slate's pointer and code font in your other apps
        too. Off until chosen, and then nothing of yours is written (it used to be, at every
        start); on, both settings go on and the X11 default pointer is written; off again (in
        Settings, one at a time) and Slate takes it away. The window shows what's set when
        it's opened again."""
        index = os.path.join(self.s.env["HOME"], ".icons", "default", "index.theme")
        for key in ("pointerInApps", "codeFontInApps"):
            self.keep_setting(key)
            self.config(key, "false")
        self.keep_setting("cursorTheme")
        self.config("cursorTheme", "Adwaita")       # (a pointer by name, whatever the session's own is)
        self.s.settle(2.5)          # (the themes are applied a moment after a change)
        self.assertFalse(os.path.exists(index), "the pointer was written into other apps' settings unasked")
        self.ipc("welcome", "page", "3")
        st = self.wait(lambda st: st["welcome"]["open"] and st["welcome"]["page"] == 3, "the Glass or flat page")
        self.assertFalse(st["welcome"]["inApps"])
        self.ipc("welcome", "inApps", "true")
        self.wait(lambda st: st["welcome"]["inApps"], "the switch to go on")
        self.assertEqual((self.setting("pointerInApps"), self.setting("codeFontInApps")), ("true", "true"))
        self.wait(lambda st: os.path.exists(index), "the pointer to reach other apps", timeout=10)
        self.ipc("welcome", "close")
        self.wait(lambda st: not st["welcome"]["open"], "the welcome to close")
        # Settings → Input → Pointer in your apps, off: put back (here, there was none)
        self.config("pointerInApps", "false")
        self.wait(lambda st: not os.path.exists(index), "the pointer to be taken out of other apps again", timeout=10)
        # ...and the welcome's switch stands for both, so it's off again
        self.ipc("welcome", "page", "3")
        st = self.wait(lambda st: st["welcome"]["open"] and st["welcome"]["page"] == 3, "the Glass or flat page")
        self.assertFalse(st["welcome"]["inApps"])
        self.ipc("welcome", "close")
        self.wait(lambda st: not st["welcome"]["open"], "the welcome to close")
        errors = self.s.new_log_errors()
        self.assertFalse(errors, errors[0][:200] if errors else "")

    def test_welcome_meets_nova(self):
        """The Welcome window introduces Nova on a page of its own, and its button opens
        Settings → Assistant without switching the assistant on (that switch shows the risks
        first; the welcome never switches it on itself)."""
        for key in ("welcomeShown", "assistantEnabled", "assistantRisksAccepted"):
            self.keep_setting(key)
        self.addCleanup(lambda: self.ipc("settings", "close"))
        self.config("welcomeShown", "false")
        self.ipc("welcome", "page", "6")
        st = self.wait(lambda st: st["welcome"]["open"] and st["welcome"]["page"] == 6, "Nova's page")
        self.assertFalse(st["assistant"]["enabled"])
        self.ipc("welcome", "assistant")
        st = self.wait(lambda st: not st["welcome"]["open"] and st["settings"]["open"]
                       and st["settings"]["section"] == "assistant", "Settings → Assistant")
        self.assertEqual(self.setting("welcomeShown"), "true", "leaving for Settings finishes the welcome")
        self.s.settle(0.5)
        st = self.s.state()
        self.assertFalse(st["assistant"]["enabled"], "the welcome switched the assistant on")
        self.assertEqual(st["asking"], "", "the welcome asked about the assistant itself")
        self.assertEqual((self.setting("assistantEnabled"), self.setting("assistantRisksAccepted")), ("false", "0"))

    def test_without_a_login_service(self):
        """A computer with neither systemd nor elogind (seatd alone, say): nothing can suspend,
        restart or shut down for Slate, so those aren't offered (bin/slate-init, Config.system)."""
        self.addCleanup(lambda: self.ipc("test", "system", ""))
        self.ipc("test", "system", "")
        self.wait(lambda st: st["system"]["suspend"] == "yes", "a computer with a login service")
        self.ipc("launcher", "open")
        self.wait(lambda st: st["launcher"]["open"], "the launcher")
        self.ipc("launcher", "search", "suspend")
        st = self.wait(lambda st: st["launcher"]["query"] == "suspend", "the search")
        self.assertIn("Suspend", st["launcher"]["results"])
        self.ipc("test", "system", "none")
        self.wait(lambda st: st["system"]["logind"] == "none" and "Suspend" not in st["launcher"]["results"], "Suspend to go from the results")
        self.ipc("launcher", "search", "restart")
        st = self.wait(lambda st: st["launcher"]["query"] == "restart", "the search")
        self.assertNotIn("Restart", st["launcher"]["results"])
        self.ipc("launcher", "search", "lock")
        st = self.wait(lambda st: st["launcher"]["query"] == "lock", "the search")
        self.assertIn("Lock", st["launcher"]["results"], "locking needs no login service")
        self.ipc("launcher", "close")


class MediaFullscreen(LiveCase):
    """Something playing full screen holds off the screensaver and the screen-off timer, under
    Security's Wait while media plays, even when the player never asks the screen to stay
    awake (Plezy doesn't: the screensaver came on mid-episode. Bug, 2026-11-19). A pretend
    player (fake_mpris.py) belongs to a foot window by its app id; music in the background,
    another app full screen, or the switch off doesn't count."""
    KEY = "slate-test-video"

    def setUp(self):
        super().setUp()
        self.keep_setting("idleRespectInhibitors")
        self.keep_setting("screensaverMinutes")
        self.keep_setting("idleScreenOffMinutes")
        self.config("idleRespectInhibitors", "true")
        self.config("screensaverMinutes", 5)
        self.config("idleScreenOffMinutes", 20)
        self.addCleanup(self.close_windows)

    def close_windows(self):
        for c in self.s.hyprctl("clients", json_out=True):
            if c["class"].startswith(self.KEY):
                self.s.hyprctl("eval", "hl.dispatch(hl.dsp.window.close({ window = [=[address:%s]=] }))" % c["address"])

    def open_window(self, app_id):
        self.s.hyprctl("eval", 'hl.exec_cmd("foot --app-id %s")' % app_id)
        for _ in range(100):
            c = next((c for c in self.s.hyprctl("clients", json_out=True) if c["class"] == app_id), None)
            if c:
                return c["address"]
            self.s.settle(0.1)
        self.fail(f"the {app_id} window didn't open")

    def fullscreen(self, address, on=True):
        if on:
            self.s.hyprctl("eval", "hl.dispatch(hl.dsp.window.fullscreen({ mode = 'fullscreen', action = 'set', window = [=[address:%s]=] }))" % address)
        else:
            self.s.hyprctl("eval", "hl.dispatch(hl.dsp.window.fullscreen_state({ internal = 0, client = 0, window = [=[address:%s]=] }))" % address)

    def held(self, st):
        return st["mediaFullscreen"] and not st["screensaver"]["watching"] and not st["lock"]["screenOffWatching"]

    def counting(self, st):
        return not st["mediaFullscreen"] and st["screensaver"]["watching"] and st["lock"]["screenOffWatching"]

    def test_a_player_full_screen_holds_off_the_idle_timers(self):
        self.play("--desktop-entry", self.KEY)
        video = self.open_window(self.KEY)
        # Playing in a window: still counting
        self.steady(lambda: self.counting(self.s.state()))
        self.assertTrue(self.counting(self.s.state()), "a player in a window held off the timers")
        # Full screen: held off
        self.fullscreen(video)
        self.wait(self.held, "the timers held off with the player full screen")
        # Wait while media plays off: counting again
        self.config("idleRespectInhibitors", "false")
        self.wait(self.counting, "the timers counting with Wait while media plays off")
        self.config("idleRespectInhibitors", "true")
        self.wait(self.held, "held off again")
        # Out of full screen: counting again
        self.fullscreen(video, on=False)
        self.wait(self.counting, "the timers counting once it's out of full screen")

    def test_another_app_full_screen_doesnt_count(self):
        """Music playing (a player with no window of its own) while some other app is full
        screen: you could be away, so the timers count."""
        self.play("--desktop-entry", self.KEY + "-music")
        other = self.open_window(self.KEY + "-game")
        self.fullscreen(other)
        st = self.steady(self.s.state, floor=0.6)
        self.assertTrue(self.counting(st), "music behind another full-screen app held off the timers")
