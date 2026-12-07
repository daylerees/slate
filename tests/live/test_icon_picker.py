"""Choosing the Control Center button's icon (Settings → Menu Bar → Control Center icon, and the
arranging panel): any of the icon font's ~6,000, in a dropdown typed to find one by name (TablerIcons.qml)."""
import json

from live import LiveCase


class ControlCenterIcon(LiveCase):
    def setUp(self):
        super().setUp()
        self.keep_setting("barControlIcon")

    def test_the_chosen_icon_reaches_the_bar(self):
        self.assertEqual(self.s.state()["bars"][0]["controlIcon"], 0, "Slate's mark isn't the default")
        self.config("barControlIcon", "ec45")          # a rocket
        self.wait(lambda st: st["bars"][0]["controlIcon"] == 0xEC45, "the rocket on the bar")
        self.config("barControlIcon", "")
        self.wait(lambda st: st["bars"][0]["controlIcon"] == 0, "Slate's mark again")

    def test_a_nothing_read_at_start(self):
        """The list is big (450 KB): read the first time a picker is shown, not as Slate starts
        (the arranging panel's hidden pickers read it at every start). Whether it was asked for
        while Slate started, so it holds whatever ran before in this session: counting reads, it
        failed in a full run after another test had opened the Menu Bar page's picker."""
        self.assertEqual(self.ipc("test", "iconWantedAtStart"), "false", "the icon list was asked for as Slate started")

    def test_searched_by_name_and_by_what_people_call_it(self):
        found = None
        for _ in range(20):
            found = json.loads(self.ipc("test", "iconSearch", "rocket"))
            if found["names"]:
                break
            self.s.settle(0.2)
        self.assertEqual(found["names"][0], "rocket", found)
        # (by what it shows, too: its tags, as the rocket's "spaceship")
        self.assertIn("rocket", json.loads(self.ipc("test", "iconSearch", "spaceship"))["names"])
        self.assertEqual(json.loads(self.ipc("test", "iconSearch", "nothingcalledthis"))["names"], [])
        self.assertEqual(json.loads(self.ipc("test", "iconSearch", "star"))["reads"], 1, "the list was read more than once")

    def test_choosing_in_settings(self):
        self.addCleanup(lambda: self.ipc("settings", "close"))
        self.ipc("settings", "page", "bar")
        self.wait(lambda st: st["settings"]["section"] == "bar", "Settings → Menu Bar")
        # A dropdown of every icon, Slate's own first, each with its glyph
        self.assertEqual(self.ipc("test", "settingsOpenDrop", "Control Center icon"), "open")
        self.wait(lambda st: st["settings"]["drop"] == "Control Center icon", "its list open")
        # Typed: what matches, best first, by name and by what people call it
        self.assertEqual(json.loads(self.ipc("test", "settingsDropSearch", "rocket"))[0], "Rocket")
        self.assertIn("Rocket", json.loads(self.ipc("test", "settingsDropSearch", "spaceship")))
        # (and Slate's own, which isn't one of the font's icons, is found by its name too)
        self.assertEqual(json.loads(self.ipc("test", "settingsDropSearch", "slate"))[:1], ["Slate's own"])
        self.assertEqual(json.loads(self.ipc("test", "settingsDropSearch", "default"))[:1], ["Slate's own"])
