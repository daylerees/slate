"""session/dialog/hyprland-dialog: Slate's stand-in for Hyprland's own dialog program. The
questions Slate knows (an app not responding, a two-button permission, in Hyprland's English)
are asked in Slate's window and answered with the button's label, as Hyprland's own does; the
rest, and everything while Slate isn't there, goes to Hyprland's real hyprland-dialog, found
further along PATH. Slate here is a stand-in `slate ipc` (SLATE_COMMAND) answering from a file."""
import json
import os
import sys

import slate
from slate import Case, run
from stubs import Stubs

SCRIPT = slate.path("shell", "session", "dialog", "hyprland-dialog")
ANR = ["--title", "Application Not Responding", "--text",
       "An application Inbox - org.gnome.Evolution is not responding.\nWhat do you want to do with it?",
       "--buttons", "Terminate;Wait"]
SCREEN = ["--title", "Permission request", "--text",
          "An application <b>/usr/bin/obs</b> is trying to capture your screen.<br/><br/>Do you want to allow it to?",
          "--buttons", "Deny;Allow"]

SLATE = """#!%s
import json, os, sys
d = %r
args = sys.argv[1:]
open(os.path.join(d, "calls"), "a").write(json.dumps(args) + "\\n")
if os.path.exists(os.path.join(d, "gone")):
    print("Target not found.")
    sys.exit(0)
if args[3:4] == ["answer"]:
    n = len(open(os.path.join(d, "calls")).read().splitlines())
    print(open(os.path.join(d, "answer")).read() if n >= 3 else "waiting")
"""


class HyprDialog(Case):
    scratch = True

    def setUp(self):
        super().setUp()
        self.s = Stubs(self.h)
        self.d = os.path.join(self.h.dir, "slate-stand-in")
        os.makedirs(self.d)
        fake = os.path.join(self.d, "slate")
        with open(fake, "w") as f:
            f.write(SLATE % (sys.executable, self.d))
        os.chmod(fake, 0o755)
        # (Hyprland's real one, further along PATH than the stand-in's own folder)
        self.s.add("hyprland-dialog", stdout="HYPRLANDS-OWN\n")
        self.env = dict(self.s.env, SLATE_COMMAND=fake,
                        PATH=os.path.dirname(SCRIPT) + ":" + self.s.env["PATH"])

    def go(self, args, answer=None):
        if answer is not None:
            with open(os.path.join(self.d, "answer"), "w") as f:
                f.write(answer)
        code, out = run([SCRIPT, *args], env=self.env, timeout=30)
        self.assertEqual(code, 0, out)
        return out

    def asked(self):
        with open(os.path.join(self.d, "calls")) as f:
            first = json.loads(f.readline())
        self.assertEqual(first[2:4], ["hyprdialog", "ask"])
        return json.loads(first[5])

    def test_not_responding(self):
        self.assertEqual(self.go(ANR, "1"), "Wait\n")
        self.assertEqual(self.asked(), {"kind": "notResponding", "app": "Inbox"})
        os.remove(os.path.join(self.d, "calls"))
        self.assertEqual(self.go(ANR, "0"), "Terminate\n")

    def test_a_permission_in_plain_words(self):
        self.assertEqual(self.go(SCREEN, "1"), "Allow\n")
        self.assertEqual(self.asked(), {"kind": "permission",
                                        "text": "An application /usr/bin/obs is trying to capture your screen.\n\nDo you want to allow it to?"})

    def test_no_answer_prints_nothing(self):
        self.assertEqual(self.go(ANR, "none"), "")

    def test_the_rest_goes_to_hyprlands_own(self):
        three = SCREEN[:-1] + ["Deny;Allow and remember;Allow once"]
        other_language = ["--title", "Programmet svarer ikke"] + ANR[2:]
        for args in (three, other_language, ["--nonsense"], []):
            with self.subTest(args=args):
                self.assertEqual(self.go(args, "1"), "HYPRLANDS-OWN\n")
                self.assertEqual(self.s.calls("hyprland-dialog")[-1], args)
        self.assertFalse(os.path.exists(os.path.join(self.d, "calls")), "Slate wasn't asked")

    def test_without_slate(self):
        open(os.path.join(self.d, "gone"), "w").close()
        self.assertEqual(self.go(ANR, "1"), "HYPRLANDS-OWN\n")
        self.assertEqual(self.s.calls("hyprland-dialog"), [ANR])

    def test_only_the_stand_in_in_its_folder(self):
        self.assertEqual(os.listdir(os.path.dirname(SCRIPT)), ["hyprland-dialog"],
                         "the folder goes first on everyone's PATH in the session: nothing else may be in it")
