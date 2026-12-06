"""The login screen logs in through greetd: a wrong password is refused, the right one
starts the chosen session. Runs the real login screen (built from greeter/files, like
slate-greeter-install) in the test session, against a fake greetd."""
import json
import os
import re
import shutil
import socket
import struct
import subprocess
import threading
import time

import slate
from live import LiveCase
from session import IPC_MISSED, OUTPUT, in_container, log_errors

PASSWORD = "correct horse"
BROKEN = "lose the connection"
CODE = "123456"                    # the second question's answer, with the password "second"
REFUSED = {"type": "error", "error_type": "error", "description": "unable to send message: Connection refused (os error 111)"}


class FakeGreetd(threading.Thread):
    """greetd's IPC: a 4-byte native-endian length, then JSON. Asks for a password, accepts
    PASSWORD, and records every request. Like the real greetd, a refused password ends the
    attempt there and then, so cancelling it afterwards gets "Connection refused" (the login
    screen used to show that instead of "That password didn't match"). BROKEN plays greetd losing its
    worker partway through an attempt: a real connection problem."""

    # A face (as pam_howdy does, ahead of the password in Slate's own greetd service): None for
    # none; "you" lets you in; "not you" gives way to the password. It takes face_wait seconds
    face = None
    face_wait = 0.0

    def __init__(self, path):
        super().__init__(daemon=True)
        self.path = path
        self.requests = []
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.bind(path)
        self.sock.listen(4)

    def run(self):
        while True:
            try:
                conn, _ = self.sock.accept()
            except OSError:
                return
            threading.Thread(target=self.serve, args=(conn,), daemon=True).start()

    def serve(self, conn):
        ended = False       # the attempt was refused, so greetd's worker for it is gone
        looking = False     # the face's message is out, waiting for its (empty) answer
        with conn:
            while True:
                head = conn.recv(4)
                if len(head) < 4:
                    return
                (n,) = struct.unpack("=I", head)
                body = b""
                while len(body) < n:
                    chunk = conn.recv(n - len(body))
                    if not chunk:
                        return
                    body += chunk
                req = json.loads(body)
                self.requests.append(req)
                t = req.get("type")
                if t == "post_auth_message_response" and req.get("response") == "second":
                    reply = {"type": "auth_message", "auth_message_type": "visible", "auth_message": "One-time code: "}
                elif t == "post_auth_message_response" and req.get("response") == CODE:
                    reply = {"type": "success"}
                elif t == "create_session" and self.face:
                    reply, looking = {"type": "auth_message", "auth_message_type": "info",
                                      "auth_message": "Attempting facial authentication"}, True
                elif t == "post_auth_message_response" and looking:
                    time.sleep(self.face_wait)
                    looking = False
                    reply = ({"type": "success"} if self.face == "you"
                             else {"type": "auth_message", "auth_message_type": "secret", "auth_message": "Password:"})
                elif t == "create_session":
                    reply = {"type": "auth_message", "auth_message_type": "secret", "auth_message": "Password:"}
                elif t == "post_auth_message_response" and req.get("response") == PASSWORD:
                    reply = {"type": "success"}
                elif t == "post_auth_message_response" and req.get("response") == BROKEN:
                    reply = REFUSED
                elif t == "post_auth_message_response":
                    reply = {"type": "error", "error_type": "auth_error", "description": "pam_authenticate: AUTH_ERR"}
                    ended = True
                elif t == "cancel_session" and ended:
                    reply, ended = REFUSED, False
                else:
                    reply = {"type": "success"}
                data = json.dumps(reply).encode()
                conn.sendall(struct.pack("=I", len(data)) + data)

    def stop(self):
        self.sock.close()

    def of_type(self, t):
        return [r for r in self.requests if r.get("type") == t]


def build_greeter(dest):
    """The login screen's files, laid out as slate-greeter-install installs them."""
    src = slate.SHELL
    for line in open(os.path.join(src, "greeter", "files")):
        parts = re.sub(r"#.*", "", line).split()
        if len(parts) < 2 or parts[0] in ("-", "+"):
            continue
        name, file = parts[0], parts[1]
        os.makedirs(os.path.dirname(os.path.join(dest, name)) or dest, exist_ok=True)
        shutil.copy(os.path.join(src, file), os.path.join(dest, name))


class LoginScreen(LiveCase):
    def test_login(self):
        h = self.s.h
        code = os.path.join(h.dir, "slate-greeter")      # (as installed: Config.isLoginScreen goes by the name)
        build_greeter(code)
        data = os.path.join(h.dir, "greeter-data")
        os.makedirs(data)
        # (the icon font beside your look, as slate-greeter-sync puts it there)
        os.makedirs(os.path.join(data, "fonts"))
        shutil.copy(slate.path("shell", "fonts", "tabler.ttf"), os.path.join(data, "fonts", "tabler.ttf"))
        sessions = os.path.join(h.dir, "share", "wayland-sessions")
        os.makedirs(sessions)
        with open(os.path.join(sessions, "slate.desktop"), "w") as f:
            f.write("[Desktop Entry]\nName=Slate\nExec=slate-session --test\nDesktopNames=Hyprland\n")
        sock = os.path.join(self.s.h.runtime, "greetd.sock")
        greetd = FakeGreetd(sock)
        greetd.start()
        self.addCleanup(greetd.stop)

        env = dict(self.s.env, GREETD_SOCK=sock, SLATE_GREETER_TEST="1", SLATE_GREETER_DATA=data,
                   XDG_DATA_DIRS=os.path.join(h.dir, "share"), USER="tester")
        log = open(os.path.join(self.s.out, "login-screen.log"), "w")
        p = subprocess.Popen(["qs", "-p", code], env=env, stdout=log, stderr=subprocess.STDOUT)
        self.addCleanup(lambda: p.poll() is None and p.kill())

        def ipc(*a):
            return slate.run(["qs", "-p", code, "ipc", "call", "greeter"] + list(a), env=env)

        for _ in range(100):
            if p.poll() is not None:
                self.fail(f"the login screen exited ({p.returncode}); see tests/out/live/login-screen.log")
            if "greeter" in slate.run(["qs", "-p", code, "ipc", "show"], env=env)[1]:
                break
            time.sleep(0.2)
        else:
            self.fail("the login screen didn't start")
        time.sleep(1)       # its session list

        with self.subTest("wrong password"):
            ipc("submit", "not it")
            # (under load the answer can be slow to reach greetd: wait for it, don't index an empty list)
            for _ in range(150):
                if greetd.of_type("post_auth_message_response"):
                    break
                time.sleep(0.1)
            self.assertTrue(greetd.of_type("post_auth_message_response"), "the password never reached greetd")
            time.sleep(0.5)
            self.assertEqual(greetd.of_type("post_auth_message_response")[0]["response"], "not it")
            self.assertFalse(greetd.of_type("start_session"), "started a session with the wrong password")
            self.assertIsNone(p.poll(), "the login screen quit after a wrong password")
            # (greetd's reply to Quickshell's cancel comes after the refusal: give it time)
            time.sleep(0.5)
            self.assertEqual(ipc("message")[1].strip(), "That password didn't match")

        with self.subTest("a real connection problem"):
            ipc("submit", BROKEN)
            for _ in range(50):
                if any(r.get("response") == BROKEN for r in greetd.of_type("post_auth_message_response")):
                    break
                time.sleep(0.1)
            time.sleep(1)
            shown = ipc("message")[1].strip()
            self.assertTrue(shown.startswith("Slate couldn't reach the login service"), shown)
            self.assertNotIn("os error", shown)
            self.assertFalse(greetd.of_type("start_session"))

        with self.subTest("a second question"):
            n = len(greetd.of_type("post_auth_message_response"))
            ipc("submit", "second")
            for _ in range(50):
                if ipc("asking")[1].strip() == "yes":
                    break
                time.sleep(0.1)
            self.assertEqual(ipc("asking")[1].strip(), "yes", "greetd's second question wasn't shown")
            self.assertEqual(ipc("message")[1].strip(), "One-time code:")
            self.assertEqual(len(greetd.of_type("post_auth_message_response")), n + 1,
                             "the password was sent again as the answer to the second question")
            # Escape: back to a fresh password, the attempt ended
            ipc("cancel")
            time.sleep(0.5)
            self.assertEqual(ipc("asking")[1].strip(), "no")
            self.assertEqual(ipc("message")[1].strip(), "")
            # again, answered wrongly: refused as a wrong password is, and the answer was sent
            ipc("submit", "second")
            for _ in range(50):
                if ipc("asking")[1].strip() == "yes":
                    break
                time.sleep(0.1)
            ipc("submit", "not the code")
            time.sleep(1)
            self.assertEqual(greetd.of_type("post_auth_message_response")[-1]["response"], "not the code")
            self.assertEqual(ipc("asking")[1].strip(), "no")
            self.assertEqual(ipc("message")[1].strip(), "That password didn't match")
            self.assertFalse(greetd.of_type("start_session"))

        with self.subTest("right password"):
            ipc("submit", PASSWORD)
            for _ in range(60):
                if greetd.of_type("start_session"):
                    break
                time.sleep(0.1)
            starts = greetd.of_type("start_session")
            self.assertTrue(starts, "no session was started")
            self.assertEqual(starts[0]["cmd"], ["slate-session", "--test"])
            self.assertIn("XDG_SESSION_DESKTOP=slate", starts[0].get("env", []))
            self.assertEqual(greetd.of_type("create_session")[-1]["username"], "tester")

        with open(os.path.join(self.s.out, "greetd-requests.json"), "w") as f:
            json.dump(greetd.requests, f, indent=1)

        with self.subTest("no errors logged"):
            log.flush()
            errors = log_errors(open(log.name, encoding="utf-8", errors="replace").read())
            # (greetd answers a cancelled attempt with "success", which Quickshell, having already
            # ended it on its side, logs as unexpected: it happens when Escape ends a question)
            errors = [e for e in errors if 'unexpected greetd response "{\\"type\\": \\"success\\"}"' not in e]
            self.assertFalse(errors, errors[0][:200] if errors else "")

        with self.subTest("asks for nothing it hasn't got"):
            # (the login screen's copy has no scripts but its own, no sounds and no fonts/: on the
            # author's machine it tried to run the keyboard and app icon helpers, load the icon
            # font from its own folder and play the click, every login)
            text = re.sub(r"\x1b\[[0-9;]*m", "", open(log.name, encoding="utf-8", errors="replace").read())
            missing = [l.strip() for l in text.splitlines()
                       if re.search(r"Process failed to start|Cannot load font|QSoundEffect", l)]
            self.assertFalse(missing, missing[0][:200] if missing else "")


class HostLights(LiveCase):
    def test_the_hosts_keyboard_lights_arent_seen(self):
        """The container shares the host's /sys, and the lock and login screens read the Caps
        Lock light from it: turning Caps Lock on during a run changed their screenshots. The
        lights are hidden (tests/run), so nothing on the host can show through."""
        if not in_container():
            self.skipTest("only in the test container")
        self.assertEqual(os.listdir("/sys/class/leds"), [])


class ChoosingWho(LiveCase):
    """With more than one person on the computer, the login screen lists them all (people with
    a normal account only), starts on the one whose desktop it was synced from, and logs in
    whoever's chosen."""
    def test_pick_someone_else(self):
        h = self.s.h
        code = os.path.join(h.dir, "greeter-people")
        build_greeter(code)
        data = os.path.join(h.dir, "greeter-people-data")
        os.makedirs(data)
        with open(os.path.join(data, "user.json"), "w") as f:
            json.dump({"user": "sam", "name": "Sam Lee"}, f)
        passwd = os.path.join(h.dir, "passwd")
        with open(passwd, "w") as f:
            f.write("root:x:0:0:root:/root:/bin/bash\n"
                    "daemon:x:2:2:daemon:/:/usr/bin/nologin\n"
                    "alex:x:1000:1000:Alex Morgan,,,:/home/alex:/bin/bash\n"
                    "sam:x:1001:1001:Sam Lee:/home/sam:/bin/zsh\n"
                    "robin:x:1002:1002::/home/robin:/bin/bash\n"
                    "builder:x:1003:1003:Build bot:/home/builder:/usr/bin/false\n")
        sessions = os.path.join(h.dir, "share-people", "wayland-sessions")
        os.makedirs(sessions)
        with open(os.path.join(sessions, "slate.desktop"), "w") as f:
            f.write("[Desktop Entry]\nName=Slate\nExec=slate-session --test\nDesktopNames=Hyprland\n")
        sock = os.path.join(h.runtime, "greetd-people.sock")
        greetd = FakeGreetd(sock)
        greetd.start()
        self.addCleanup(greetd.stop)
        env = dict(self.s.env, GREETD_SOCK=sock, SLATE_GREETER_TEST="1", SLATE_GREETER_DATA=data,
                   SLATE_GREETER_PASSWD=passwd, XDG_DATA_DIRS=os.path.join(h.dir, "share-people"), USER="tester")
        log = open(os.path.join(self.s.out, "login-screen-people.log"), "w")
        p = subprocess.Popen(["qs", "-p", code], env=env, stdout=log, stderr=subprocess.STDOUT)
        self.addCleanup(lambda: p.poll() is None and p.kill())

        def ipc(*a):
            return slate.run(["qs", "-p", code, "ipc", "call", "greeter"] + list(a), env=env)[1].strip()

        for _ in range(100):
            if p.poll() is not None:
                self.fail(f"the login screen exited ({p.returncode}); see tests/out/live/login-screen-people.log")
            if ipc("people").startswith("["):
                break
            time.sleep(0.2)
        for _ in range(50):
            if json.loads(ipc("people") or "[]") and ipc("user") == "sam":
                break
            time.sleep(0.1)
        self.assertEqual(json.loads(ipc("people")), ["alex", "sam", "robin"], "system accounts and ones without a shell are left out")
        self.assertEqual(ipc("user"), "sam", "it didn't start on the person it was synced from")

        ipc("pick", "2")
        self.assertEqual(ipc("user"), "robin")
        ipc("submit", PASSWORD)
        for _ in range(60):
            if greetd.of_type("start_session"):
                break
            time.sleep(0.1)
        made = greetd.of_type("create_session")
        self.assertTrue(made, "nobody was logged in")
        self.assertEqual(made[-1].get("username"), "robin", "the wrong person was logged in")
        self.assertTrue(greetd.of_type("start_session"))


class EachPersonsLook(LiveCase):
    """Each person's own look on the login screen: picking them shows it, from their own folder
    in people/ (kept by their own Slate), only when that folder is really theirs; otherwise the
    shared look."""
    def test_look_follows_the_person(self):
        import pwd
        me = pwd.getpwuid(os.getuid()).pw_name          # (the folders here are all this account's)
        h = self.s.h
        code = os.path.join(h.dir, "slate-greeter-looks")      # (named as the real one is: Config knows the login screen by it)
        build_greeter(code)
        data = os.path.join(h.dir, "greeter-looks-data")
        os.makedirs(os.path.join(data, "people"))
        # (the icon font in the login screen's own folder, as slate-greeter-sync puts it, and not
        # in anyone's look: on the author's machine it was looked for in their look, and missed)
        os.makedirs(os.path.join(data, "fonts"))
        shutil.copy(slate.path("shell", "fonts", "tabler.ttf"), os.path.join(data, "fonts", "tabler.ttf"))
        def look(where, accent):
            os.makedirs(where, exist_ok=True)
            with open(os.path.join(where, "settings.json"), "w") as f:
                json.dump({"accent": accent, "accentFromWallpaper": False}, f)
        look(data, "#111111")                                              # the shared look
        look(os.path.join(data, "people", me), "#22aa44")                  # really theirs
        look(os.path.join(data, "people", "robin"), "#ee0000")             # named robin, but not robin's
        with open(os.path.join(data, "user.json"), "w") as f:
            json.dump({"user": me, "name": "Me"}, f)
        passwd = os.path.join(h.dir, "passwd-looks")
        with open(passwd, "w") as f:
            f.write(f"{me}:x:1000:1000:Me:/home/{me}:/bin/bash\nrobin:x:1002:1002:Robin:/home/robin:/bin/bash\n")
        sessions = os.path.join(h.dir, "share-looks", "wayland-sessions")
        os.makedirs(sessions)
        with open(os.path.join(sessions, "slate.desktop"), "w") as f:
            f.write("[Desktop Entry]\nName=Slate\nExec=slate-session --test\nDesktopNames=Hyprland\n")
        env = dict(self.s.env, SLATE_GREETER_TEST="1", SLATE_GREETER_DATA=data, SLATE_GREETER_PASSWD=passwd,
                   XDG_DATA_DIRS=os.path.join(h.dir, "share-looks"), USER=me)
        log = open(os.path.join(self.s.out, "login-screen-looks.log"), "w")
        p = subprocess.Popen(["qs", "-p", code], env=env, stdout=log, stderr=subprocess.STDOUT)
        self.addCleanup(lambda: p.poll() is None and p.kill())

        def ipc(*a):
            return slate.run(["qs", "-p", code, "ipc", "call", "greeter"] + list(a), env=env)[1].strip()

        def seen():
            try:
                return json.loads(ipc("look"))
            except ValueError:
                return {}

        def until(check, what):
            for _ in range(100):
                if p.poll() is not None:
                    self.fail(f"the login screen exited ({p.returncode}); see tests/out/live/login-screen-looks.log")
                if check():
                    return
                time.sleep(0.2)
            self.fail(f"{what}: {seen()}")

        until(lambda: seen().get("accent") == "#22aa44", "your own look, to start with")
        self.assertEqual(seen()["dir"], os.path.join(data, "people", me))
        ipc("pick", "1")       # robin: their folder isn't theirs, so the shared look
        until(lambda: seen().get("accent") == "#111111", "the shared look for someone whose folder isn't theirs")
        self.assertEqual(seen()["dir"], data)
        ipc("pick", "0")
        until(lambda: seen().get("accent") == "#22aa44", "your own look again")
        log.flush()
        text = re.sub(r"\x1b\[[0-9;]*m", "", open(log.name, encoding="utf-8", errors="replace").read())
        fonts = [l.strip() for l in text.splitlines() if "Cannot load font" in l]
        self.assertFalse(fonts, fonts[0][:200] if fonts else "")


class AnotherWayIn(LiveCase):
    """A face, a finger or a key on the login screen (Settings → Face, Fingerprint & Keys): Slate's
    own greetd service runs them before the password. greetd has one conversation, so the login
    screen starts it by itself as soon as there's someone to log in, shows what the method's
    waiting for, and keeps a password typed meanwhile for when it comes to the password. The
    password always works."""

    def start(self, face, wait=0.0, methods=("face",)):
        h = self.s.h
        code = os.path.join(h.dir, "greeter-another-way")
        if os.path.exists(code):
            shutil.rmtree(code)
        build_greeter(code)
        data = os.path.join(h.dir, "greeter-another-way-data")
        os.makedirs(data, exist_ok=True)
        sessions = os.path.join(h.dir, "share-another-way", "wayland-sessions")
        os.makedirs(sessions, exist_ok=True)
        with open(os.path.join(sessions, "slate.desktop"), "w") as f:
            f.write("[Desktop Entry]\nName=Slate\nExec=slate-session --test\nDesktopNames=Hyprland\n")
        unlock = os.path.join(h.dir, "slate-greetd")
        with open(unlock, "w") as f:
            f.write("#%PAM-1.0\n" + "".join(f"# slate-unlock: {m}\nauth sufficient pam_{m}.so\n" for m in methods)
                    + "auth include greetd\n")
        sock = os.path.join(h.runtime, "greetd-another-way.sock")
        if os.path.exists(sock):
            os.remove(sock)
        self.greetd = FakeGreetd(sock)
        self.greetd.face, self.greetd.face_wait = face, wait
        self.greetd.start()
        self.addCleanup(self.greetd.stop)
        self.env = dict(self.s.env, GREETD_SOCK=sock, SLATE_GREETER_TEST="1", SLATE_GREETER_DATA=data,
                        SLATE_GREETER_UNLOCK=unlock, XDG_DATA_DIRS=os.path.join(h.dir, "share-another-way"), USER="tester")
        self.code = code
        self.log = open(os.path.join(self.s.out, "login-screen-another-way.log"), "w")
        p = subprocess.Popen(["qs", "-p", code], env=self.env, stdout=self.log, stderr=subprocess.STDOUT)
        self.addCleanup(lambda: p.poll() is None and p.kill())
        for _ in range(100):
            if p.poll() is not None:
                self.fail(f"the login screen exited ({p.returncode}); see tests/out/live/login-screen-another-way.log")
            # (a real answer: while it's starting, qs ipc says "Target not found." and still exits
            # 0, which once let a test go on early and read that as the login screen's state)
            if self.ipc("user") not in IPC_MISSED | {""}:
                break
            time.sleep(0.2)
        else:
            self.fail("the login screen didn't start; see tests/out/live/login-screen-another-way.log")

    def ipc(self, *a):
        return slate.run(["qs", "-p", self.code, "ipc", "call", "greeter"] + list(a), env=self.env)[1].strip()

    def until(self, check, what, timeout=10):
        for _ in range(int(timeout / 0.1)):
            if check():
                return
            time.sleep(0.1)
        self.fail(f"timed out waiting for {what}; state {self.ipc('state')}, requests {self.greetd.requests}")

    def test_your_face_lets_you_in_without_typing(self):
        self.start("you", wait=1.0)
        self.until(lambda: self.ipc("hint") == "Looking for your face… or type your password", "it to look for your face")
        self.until(lambda: self.greetd.of_type("start_session"), "your session to start")
        self.assertFalse([r for r in self.greetd.of_type("post_auth_message_response") if r.get("response")],
                         "a password was sent")

    def test_it_looks_only_once_youve_seen_the_login_screen(self):
        """It waits for the window's first frame, then a moment more, before it starts: on a cold
        boot the first frame came late, so the face matched (or gave up) before the login screen
        had ever shown, and all you saw was black and then your desktop."""
        self.start("you", wait=1.0)
        self.until(lambda: self.greetd.of_type("create_session"), "it to start looking")
        state = json.loads(self.ipc("state"))
        self.assertGreater(state.get("shownAt", 0), 0, "it started before the login screen was drawn")
        self.assertGreaterEqual(state["autoStartedAt"] - state["shownAt"], 1000,
                                "it started without a moment to see the login screen")

    def test_not_you_then_the_password(self):
        self.start("not you")
        self.until(lambda: json.loads(self.ipc("state"))["wantsPassword"], "it to come to the password")
        self.assertEqual(self.ipc("hint"), "")
        self.ipc("submit", PASSWORD)
        self.until(lambda: self.greetd.of_type("start_session"), "your session to start")
        self.assertEqual([r.get("response") for r in self.greetd.of_type("post_auth_message_response")][-1], PASSWORD)

    def test_a_password_typed_while_it_looks(self):
        """Typed before the face gives up: kept, and given once it comes to the password, not
        sent as the face's answer, and the attempt isn't started again."""
        self.start("not you", wait=2.0)
        self.until(lambda: self.ipc("hint") != "", "it to start looking")
        self.ipc("submit", PASSWORD)
        self.until(lambda: self.greetd.of_type("start_session"), "your session to start", timeout=15)
        self.assertEqual(len(self.greetd.of_type("create_session")), 1, "the attempt was started again")
        answers = [r.get("response") for r in self.greetd.of_type("post_auth_message_response")]
        self.assertEqual(answers[-1], PASSWORD)
        self.assertNotIn(PASSWORD, answers[:-1], "the password went to the face")

    def test_a_wrong_password_after_it(self):
        self.start("not you")
        self.until(lambda: json.loads(self.ipc("state"))["wantsPassword"], "it to come to the password")
        self.ipc("submit", "not it")
        self.until(lambda: self.ipc("message") == "That password didn't match", "the password refused")
        self.assertFalse(self.greetd.of_type("start_session"))

    def test_nothing_changes_without_one(self):
        """No methods on for the login screen: nothing starts until a password's typed, as before."""
        self.start(None, methods=())
        time.sleep(1.5)
        self.assertFalse(self.greetd.of_type("create_session"), "an attempt started with nothing to look for")
        self.ipc("submit", PASSWORD)
        self.until(lambda: self.greetd.of_type("start_session"), "your session to start")


class KeepsItsWindow(LiveCase):
    """A screen coming or going doesn't remake the login screen's window on the others: its
    windows were made from a list built afresh each time the screens changed, so every one was
    closed and made again, a second of black just after the login screen first showed (a screen
    settling as it starts up). Hyprland's own record of the window says whether it's the same one."""
    EXTRA = "TESTEXTRA"

    def windows(self):
        """{screen: [the login screen's window's address]}, from Hyprland."""
        out = {}
        for mon, v in self.s.hyprctl("layers", json_out=True).items():
            out[mon] = [l["address"] for lv in v.get("levels", {}).values() for l in lv if l.get("namespace") == "slate-greeter"]
        return out

    def test_another_screen_doesnt_remake_the_window(self):
        h = self.s.h
        code = os.path.join(h.dir, "slate-greeter-keeps")
        build_greeter(code)
        data = os.path.join(h.dir, "greeter-keeps-data")
        os.makedirs(os.path.join(data, "fonts"))
        shutil.copy(slate.path("shell", "fonts", "tabler.ttf"), os.path.join(data, "fonts", "tabler.ttf"))
        sock = os.path.join(h.runtime, "greetd-keeps.sock")
        greetd = FakeGreetd(sock)
        greetd.start()
        self.addCleanup(greetd.stop)
        env = dict(self.s.env, GREETD_SOCK=sock, SLATE_GREETER_TEST="1", SLATE_GREETER_DATA=data, USER="tester")
        log = open(os.path.join(self.s.out, "login-screen-keeps.log"), "w")
        p = subprocess.Popen(["qs", "-p", code], env=env, stdout=log, stderr=subprocess.STDOUT)
        self.addCleanup(lambda: p.poll() is None and p.kill())

        def until(check, what):
            for _ in range(100):
                if p.poll() is not None:
                    self.fail(f"the login screen exited ({p.returncode}); see tests/out/live/login-screen-keeps.log")
                got = check()
                if got:
                    return got
                time.sleep(0.2)
            self.fail(f"timed out waiting for {what}: {self.windows()}")

        first = until(lambda: self.windows().get(OUTPUT), "its window")
        self.addCleanup(lambda: self.s.hyprctl("output", "remove", self.EXTRA))
        self.s.hyprctl("output", "create", "headless", self.EXTRA)
        until(lambda: self.windows().get(self.EXTRA), "a window on the new screen")
        time.sleep(1)
        self.assertEqual(self.windows().get(OUTPUT), first, "the first screen's window was made again")
        self.s.hyprctl("output", "remove", self.EXTRA)
        time.sleep(1.5)
        self.assertEqual(self.windows().get(OUTPUT), first, "a screen going made the others' windows again")
