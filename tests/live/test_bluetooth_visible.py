"""This computer visible to Bluetooth devices nearby while Bluetooth's panel or Settings page is
open (Radios.qml makes it so, and hides it as they close): each says when it's open
(Config.btViewOpen), whether or not there's an adapter. (The test session has no Bluetooth
adapter, so what Radios.qml does with it is tried on a real one.)"""
from live import LiveCase


class BluetoothVisible(LiveCase):
    def test_the_panel_says_when_its_open(self):
        self.assertFalse(self.s.state()["btViewOpen"])
        self.ipc("bar", "panel", "bluetooth")
        self.wait(lambda st: st["btViewOpen"], "the panel open counted")
        self.ipc("popout", "close")
        self.wait(lambda st: not st["btViewOpen"], "the panel closed, no longer counted")

    def test_the_settings_page_says_when_its_open(self):
        self.addCleanup(lambda: self.ipc("settings", "close"))
        self.ipc("settings", "page", "bluetooth")
        self.wait(lambda st: st["btViewOpen"], "the page open counted", timeout=15)
        self.ipc("settings", "page", "general")
        self.wait(lambda st: not st["btViewOpen"], "another page: no longer counted")
        self.ipc("settings", "page", "bluetooth")
        self.wait(lambda st: st["btViewOpen"], "back on it", timeout=15)
        self.ipc("settings", "close")
        self.wait(lambda st: not st["btViewOpen"], "Settings closed: no longer counted")
