"""A network's login in Slate's window (NetworkLogin.qml), as scripts/nm-agent.py asks for it: a
password typed hidden and handed back once, not kept in the window afterwards, Cancel as a no,
and a question NetworkManager stops asking closed."""
import json

from live import LiveCase


class NetworkLogin(LiveCase):
    def ask(self, qid, **spec):
        self.ipc("netlogin", "ask", qid, json.dumps(spec))
        return self.wait(lambda st: st["power"]["open"], "the question", timeout=8)["power"]

    def answer(self, qid):
        return json.loads(self.ipc("netlogin", "answer", qid).strip())

    def test_a_password_typed_hidden(self):
        power = self.ask("w1", kind="work", field="password", network="eduroam", again=False)
        self.assertEqual(power["title"], "Password for eduroam")
        self.press("correct horse")
        self.wait(lambda st: st["power"]["open"] and self.ipc("test", "typed") == "correct horse", "the typing")
        self.assertTrue(self.ipc("test", "inputHidden") == "true", "a password shows as dots")
        self.press_until(lambda st: not st["power"]["open"], "Enter to connect", "-k", "Return")
        self.assertEqual(self.answer("w1"), {"yes": True, "text": "correct horse"})
        self.assertEqual(self.ipc("test", "typed"), "", "not kept in the window afterwards")

    def test_a_username_isnt_hidden_and_cancel_is_a_no(self):
        power = self.ask("u1", kind="work", field="username", network="eduroam", again=False)
        self.assertEqual(power["title"], "Sign in to eduroam")
        self.assertEqual(self.ipc("test", "inputHidden"), "false")
        self.ipc("power", "cancel")
        self.assertEqual(self.answer("u1"), {"yes": False})

    def test_taken_back(self):
        self.ask("v1", kind="vpn", field="password", network="Office", again=False)
        self.ipc("netlogin", "withdraw", "v1")
        self.wait(lambda st: not st["power"]["open"], "the question taken back")
