"""Bluetooth's pairing questions in Slate's window (BluetoothPairing.qml), as scripts/bt-agent.py
asks them over IPC: each kind worded for its device, a PIN typed and handed back once, Cancel
as a no, and a question BlueZ takes back closed."""
import json

from live import LiveCase


class BluetoothPairing(LiveCase):
    def ask(self, qid, **spec):
        self.ipc("btpair", "ask", qid, json.dumps(spec))
        return self.wait(lambda st: st["power"]["open"], "the question", timeout=8)["power"]

    def answer(self, qid):
        return json.loads(self.ipc("btpair", "answer", qid).strip())

    def test_confirming_a_code_and_cancelling(self):
        power = self.ask("c1", kind="confirm", device="Keychron K2", code="123456")
        self.assertEqual(power["title"], "Pair with Keychron K2?")
        self.assertEqual(power["shown"], "123456", "the code on a tile of its own, not only in the words")
        self.assertEqual(self.ipc("btpair", "answer", "c1").strip(), "waiting")
        self.ipc("power", "cancel")
        self.assertEqual(self.answer("c1"), {"yes": False})

    def test_a_pin_typed(self):
        power = self.ask("p1", kind="pin", device="Keychron K2")
        self.assertEqual(power["title"], "Pair with Keychron K2")
        # (typed until it's all in the box, each time over what's there: on a slow machine the
        # digits went before the box had the keyboard, and Enter on an empty PIN does nothing.
        # It failed now and then on CI, waiting for Enter to pair)
        self.press_until(lambda st: st["power"]["typed"] == 4, "the PIN in the box", "-M", "ctrl", "a", "-m", "ctrl", "0000")
        self.press_until(lambda st: not st["power"]["open"], "Enter to pair", "-k", "Return")
        self.assertEqual(self.answer("p1"), {"yes": True, "text": "0000"})
        self.assertEqual(self.answer("p1"), {"yes": False}, "handed back once, not kept")

    def test_a_code_to_type_and_taken_back(self):
        power = self.ask("d1", kind="display", device="Keychron K2", code="314159")
        self.assertEqual(power["title"], "Type this code on Keychron K2")
        self.assertEqual(power["shown"], "314159")
        self.ipc("btpair", "withdraw", "d1")
        self.wait(lambda st: not st["power"]["open"], "the question taken back")
