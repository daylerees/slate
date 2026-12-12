"""scripts/notes.py: Notes' files. Every note is a Markdown file and every folder a real folder in
the Notes folder; nothing outside it is ever read, written or removed (links that point out are
refused), and what Notes makes is private (folders 0700, notes 0600) whatever the umask."""
import json
import os
import stat
import subprocess
import sys
import time

import slate
from slate import Case, run

SCRIPT = slate.path("shell", "scripts", "notes.py")


class Notes(Case):
    scratch = True

    def setUp(self):
        super().setUp()
        self.root = self.h("Notes")
        self.addCleanup(os.umask, os.umask(0o022))       # (an everyday umask: what Notes makes must be private anyway)

    def notes(self, *args, input=None, ok=True):
        code, out = run([sys.executable, SCRIPT, *args], env=self.h.env, input=input)
        if ok:
            self.assertEqual(code, 0, out)
        return code, out

    def js(self, *args, **kw):
        return json.loads(self.notes(*args, **kw)[1])

    def mode(self, *parts):
        return stat.S_IMODE(os.stat(os.path.join(self.root, *parts)).st_mode)

    def test_the_folder_is_made_private(self):
        self.js("ensure", self.root)
        self.assertTrue(os.path.isdir(self.root))
        self.assertEqual(self.mode(), 0o700)

    def test_a_folder_you_already_have_is_left_as_it_is(self):
        os.makedirs(self.root)
        os.chmod(self.root, 0o755)
        self.js("ensure", self.root)
        self.assertEqual(self.mode(), 0o755, "Notes changed the permissions of a folder it didn't make")

    def test_new_notes_and_folders_are_private_files_and_folders(self):
        self.js("ensure", self.root)
        f = self.js("new", self.root, "", "folder", "Work")["path"]
        self.assertEqual(f, "Work")
        self.assertEqual(self.mode("Work"), 0o700)
        n = self.js("new", self.root, "Work", "note", "Plan")["path"]
        self.assertEqual(n, "Work/Plan.md")
        self.assertEqual(self.mode("Work", "Plan.md"), 0o600)
        # (deeper: as deep as you like)
        self.js("new", self.root, "Work", "folder", "2027")
        self.assertEqual(self.js("new", self.root, "Work/2027", "note", "Q1")["path"], "Work/2027/Q1.md")

    def test_a_taken_name_gets_a_number(self):
        self.js("ensure", self.root)
        self.assertEqual(self.js("new", self.root, "", "note", "Ideas")["path"], "Ideas.md")
        self.assertEqual(self.js("new", self.root, "", "note", "Ideas")["path"], "Ideas 2.md")
        self.assertEqual(self.js("new", self.root, "", "note", "Ideas")["path"], "Ideas 3.md")

    def test_titles_are_made_safe_as_file_names(self):
        self.js("ensure", self.root)
        for title, want in [("a/b", "a-b.md"), ("../up", "-up.md"), (".hidden", "hidden.md"), ("", "Untitled.md"),
                            ("  lots   of space ", "lots of space.md"), ("Shopping.md", "Shopping.md"),
                            ("tab\there", "tab-here.md"), ("x" * 300, "x" * 100 + ".md")]:
            with self.subTest(title):
                path = self.js("new", self.root, "", "note", title)["path"]
                self.assertEqual(path, want)
                self.assertTrue(os.path.isfile(os.path.join(self.root, want)))

    def test_the_tree_has_folders_first_then_notes_and_nothing_hidden(self):
        self.js("ensure", self.root)
        for kind, folder, title in [("note", "", "b note"), ("note", "", "A note"), ("folder", "", "Zed"),
                                    ("folder", "", "alpha"), ("note", "alpha", "inside")]:
            self.js("new", self.root, folder, kind, title)
        with open(os.path.join(self.root, ".hidden.md"), "w") as f:
            f.write("x")
        with open(os.path.join(self.root, "picture.png"), "w") as f:
            f.write("x")
        t = self.js("tree", self.root)
        self.assertEqual([(i["path"], i["kind"], i["depth"]) for i in t], [
            ("alpha", "folder", 0), ("alpha/inside.md", "note", 1), ("Zed", "folder", 0),
            ("A note.md", "note", 0), ("b note.md", "note", 0)])
        self.assertEqual(t[1]["name"], "inside")

    def test_write_then_read_back(self):
        self.js("ensure", self.root)
        self.js("new", self.root, "", "note", "Hello")
        text = "# Hello\n\nSome *words*, \"quotes\" and ünïcödé.\n"
        out = self.js("write", self.root, "Hello.md", input=text)
        # (as text: a nanosecond time is too big for QML's numbers, and rounded it never matched)
        self.assertIsInstance(out["mtime"], str)
        self.assertEqual(out["mtime"], str(os.stat(os.path.join(self.root, "Hello.md")).st_mtime_ns))
        self.assertEqual([i["mtime"] for i in self.js("tree", self.root)], [out["mtime"]])
        self.assertEqual(self.notes("read", self.root, "Hello.md")[1], text)
        self.assertEqual(self.mode("Hello.md"), 0o600)
        self.assertEqual([n for n in os.listdir(self.root) if n.startswith(".")], [], "a temporary file was left")

    def test_line_endings_kept_as_written(self):
        """A note written on Windows (\\r\\n) saves and reads back with its own line endings."""
        self.js("ensure", self.root)
        self.js("new", self.root, "", "note", "Windows")
        subprocess.run([sys.executable, SCRIPT, "write", self.root, "Windows.md"], env=self.h.env, input=b"one\r\ntwo\r\n",
                       capture_output=True, timeout=20, check=True)
        with open(os.path.join(self.root, "Windows.md"), "rb") as f:
            self.assertEqual(f.read(), b"one\r\ntwo\r\n")
        # (as bytes: the test's own helper reads output as text, which turns \\r\\n into \\n)
        r = subprocess.run([sys.executable, SCRIPT, "read", self.root, "Windows.md"], env=self.h.env, capture_output=True, timeout=20)
        self.assertEqual(r.stdout, b"one\r\ntwo\r\n")

    def test_a_save_doesnt_overwrite_a_change_made_elsewhere(self):
        self.js("ensure", self.root)
        self.js("new", self.root, "", "note", "Shared")
        first = self.js("write", self.root, "Shared.md", input="mine\n")["mtime"]
        time.sleep(0.02)
        with open(os.path.join(self.root, "Shared.md"), "w") as f:
            f.write("changed in another app\n")
        code, out = self.notes("write", self.root, "Shared.md", first, input="mine again\n", ok=False)
        self.assertEqual(code, 3, out)
        self.assertTrue(json.loads(out)["conflict"])
        self.assertEqual(self.notes("read", self.root, "Shared.md")[1], "changed in another app\n")
        # ...and as it was read, it saves
        now = os.stat(os.path.join(self.root, "Shared.md")).st_mtime_ns
        self.js("write", self.root, "Shared.md", str(now), input="mine, after all\n")
        self.assertEqual(self.notes("read", self.root, "Shared.md")[1], "mine, after all\n")

    def test_rename_and_move(self):
        self.js("ensure", self.root)
        self.js("new", self.root, "", "folder", "Work")
        self.js("new", self.root, "", "folder", "Home")
        self.js("new", self.root, "", "note", "Plan")
        self.assertEqual(self.js("rename", self.root, "Plan.md", "Big plan")["path"], "Big plan.md")
        self.assertEqual(self.js("move", self.root, "Big plan.md", "Work")["path"], "Work/Big plan.md")
        self.assertEqual(self.js("move", self.root, "Work", "Home")["path"], "Home/Work")
        self.assertTrue(os.path.isfile(os.path.join(self.root, "Home", "Work", "Big plan.md")))
        self.assertEqual(self.js("move", self.root, "Home/Work/Big plan.md", "")["path"], "Big plan.md")
        self.assertEqual(self.js("rename", self.root, "Home", "House")["path"], "House")

    def test_a_folder_cant_go_inside_itself(self):
        self.js("ensure", self.root)
        self.js("new", self.root, "", "folder", "A")
        self.js("new", self.root, "A", "folder", "B")
        for dest in ("A", "A/B"):
            with self.subTest(dest):
                code, out = self.notes("move", self.root, "A", dest, ok=False)
                self.assertEqual(code, 1)
                self.assertIn("can't go inside itself", out)
        self.assertTrue(os.path.isdir(os.path.join(self.root, "A", "B")))

    def test_trash_goes_to_the_waste_basket(self):
        self.js("ensure", self.root)
        self.js("new", self.root, "", "note", "Old")
        code, out = self.notes("trash", self.root, "Old.md", ok=False)
        if code != 0 and "gio isn't installed" in out:
            self.skipTest("gio isn't installed")
        self.assertEqual(code, 0, out)
        self.assertFalse(os.path.exists(os.path.join(self.root, "Old.md")))
        trashed = os.path.join(self.h.data, "Trash", "files")
        self.assertIn("Old.md", os.listdir(trashed) if os.path.isdir(trashed) else [], "not in the Waste Basket")

    def test_nothing_outside_the_folder_is_touched(self):
        self.js("ensure", self.root)
        outside = self.h("outside")
        os.makedirs(outside)
        secret = os.path.join(outside, "secret.md")
        with open(secret, "w") as f:
            f.write("not yours to read\n")
        os.symlink(outside, os.path.join(self.root, "Linked"))
        os.symlink(secret, os.path.join(self.root, "Linked note.md"))
        attempts = [
            ("read", self.root, "../outside/secret.md"),
            ("read", self.root, secret),
            ("read", self.root, "Linked/secret.md"),
            ("read", self.root, "Linked note.md"),
            ("write", self.root, "Linked/secret.md"),
            ("write", self.root, "../outside/new.md"),
            ("new", self.root, "Linked", "note", "planted"),
            ("new", self.root, "..", "folder", "planted"),
            ("rename", self.root, "Linked note.md", "renamed"),
            ("move", self.root, "Linked", ""),
            ("move", self.root, "../outside", ""),
            ("trash", self.root, "Linked/secret.md"),
            ("trash", self.root, "Linked note.md"),
            ("trash", self.root, ""),
            ("rename", self.root, "", "Elsewhere"),
        ]
        for a in attempts:
            with self.subTest(a):
                code, out = self.notes(*a, input="planted\n", ok=False)
                self.assertNotEqual(code, 0, f"{a} was allowed: {out}")
                self.assertNotIn("not yours to read", out)
        with open(secret) as f:
            self.assertEqual(f.read(), "not yours to read\n")
        self.assertEqual(sorted(os.listdir(outside)), ["secret.md"])
        # (and the tree leaves the links out)
        self.assertEqual(self.js("tree", self.root), [])

    def test_search_finds_titles_and_text(self):
        self.js("ensure", self.root)
        self.js("new", self.root, "", "folder", "Home")
        self.js("new", self.root, "Home", "note", "Shopping")
        self.js("write", self.root, "Home/Shopping.md", input="- [ ] Milk\n- [ ] Bread\n")
        self.js("new", self.root, "", "note", "Milk ideas")
        self.js("new", self.root, "", "note", "Other")
        found = self.js("search", self.root, "milk")
        self.assertEqual(sorted(f["path"] for f in found), ["Home/Shopping.md", "Milk ideas.md"])
        shop = [f for f in found if f["path"] == "Home/Shopping.md"][0]
        self.assertEqual(shop["snippet"], "- [ ] Milk")
        self.assertEqual([f["path"] for f in self.js("search", self.root, "MILK bread")], ["Home/Shopping.md"])
        self.assertEqual(self.js("search", self.root, "   "), [])

    def test_watch_says_when_something_changes(self):
        self.js("ensure", self.root)
        self.js("new", self.root, "", "folder", "Work")
        p = self.spawn([sys.executable, SCRIPT, "watch", self.root], env=self.h.env, stdout=subprocess.PIPE, text=True)
        self.assertEqual(p.stdout.readline().strip(), "ready")

        def changed():
            self.assertEqual(p.stdout.readline().strip(), "changed")

        with open(os.path.join(self.root, "Work", "made elsewhere.md"), "w") as f:
            f.write("x")
        changed()
        # (a folder made after it started is watched too)
        os.makedirs(os.path.join(self.root, "New"))
        changed()
        with open(os.path.join(self.root, "New", "deeper.md"), "w") as f:
            f.write("x")
        changed()

    def test_a_missing_folder_says_so(self):
        code, out = self.notes("tree", self.root, ok=False)
        self.assertEqual(code, 1)
        self.assertIn("Notes folder isn't there", out)
        code, out = self.notes("tree", "relative/path", ok=False)
        self.assertEqual(code, 1)


class Tick(Case):
    """notes.py tick <line>: a box in the reading view ticked or unticked, that line alone changed."""

    def tick(self, text, line):
        code, out = run([sys.executable, SCRIPT, "tick", str(line)], input=text)
        self.assertEqual(code, 0, out)
        return out

    def test_each_kind_of_box(self):
        text = "- [ ] milk\n  - [x] nested\n* [ ] star\n+ [X] plus\n1. [ ] one\n2) [x] two\n"
        want = ["- [x] milk", "  - [ ] nested", "* [x] star", "+ [ ] plus", "1. [x] one", "2) [ ] two"]
        for n, line in enumerate(want):
            with self.subTest(line):
                out = self.tick(text, n).split("\n")
                self.assertEqual(out[n], line)
                self.assertEqual(out[:n] + out[n + 1:], text.split("\n")[:n] + text.split("\n")[n + 1:], "another line changed")

    def test_other_lines_are_left_alone(self):
        text = "Title\n\nnot - [ ] a box\n- buy [ ] later\n```\n- [ ] in code? still a line\n```"
        for n in (0, 1, 2, 3, 99, -1):
            with self.subTest(n):
                self.assertEqual(self.tick(text, n), text)

    def test_line_endings_and_words_kept(self):
        text = "- [ ] ünïcödé  **bold**  \r\n- [x] b\r\n".encode()
        r = subprocess.run([sys.executable, SCRIPT, "tick", "0"], input=text, capture_output=True, timeout=20)
        self.assertEqual(r.stdout, "- [x] ünïcödé  **bold**  \r\n- [x] b\r\n".encode())

    def test_a_line_that_isnt_a_number(self):
        code, out = run([sys.executable, SCRIPT, "tick", "two"], input="- [ ] a")
        self.assertEqual(code, 1)


class TodoLists(Case):
    """notes.py todo: what a todo list is (a note of checkboxes: at least one, and only headings
    and blank lines besides), each line as an item or kept as it is, with the line as typed so a
    line Notes doesn't change is written back exactly; tree's list flag and count; new … list."""
    scratch = True

    def todo(self, text):
        r = subprocess.run([sys.executable, SCRIPT, "todo"], input=text.encode(), capture_output=True, timeout=20)
        self.assertEqual(r.returncode, 0, r.stderr)
        return json.loads(r.stdout)

    def test_what_is_a_list(self):
        for text, want in [("- [ ] milk\n", True), ("# Shopping\n\n- [ ] milk\n- [x] bread\n", True),
                           ("## Today\n- [ ] a\n\n## Later\n* [X] b\n1. [ ] c\n", True), ("- [ ]\n", True),
                           ("- [ ] milk\nand some words\n", False), ("- milk\n- bread\n", False), ("", False),
                           ("# Only a heading\n", False), ("words - [ ] not at the start\n", False)]:
            with self.subTest(text):
                self.assertEqual(self.todo(text)["list"], want)

    def test_items_and_other_lines(self):
        t = self.todo("# Shopping\n\n- [ ] milk\n  - [x] oat\n1. [ ] bread\n- [ ]\n")
        self.assertEqual(t["eol"], "\n")
        self.assertEqual([(l["item"], l.get("indent"), l.get("marker"), l.get("done"), l.get("text"), l["raw"]) for l in t["lines"]], [
            (False, None, None, None, None, "# Shopping"), (False, None, None, None, None, ""),
            (True, "", "-", False, "milk", "- [ ] milk"), (True, "  ", "-", True, "oat", "  - [x] oat"),
            (True, "", "1.", False, "bread", "1. [ ] bread"), (True, "", "-", False, "", "- [ ]")])

    def test_lines_rejoin_as_they_were(self):
        """Every line's raw, joined with its line ending, is the note again: what Notes writes when
        nothing's changed (TodoView.serialize)."""
        for text in ("# A\r\n\r\n- [ ] one\r\n- [x] two\r\n", "- [ ]  two spaces\n\t- [ ] tab\n", "- [ ] no ending"):
            with self.subTest(text):
                t = self.todo(text)
                ends = text.endswith(t["eol"])
                self.assertEqual(t["eol"].join(l["raw"] for l in t["lines"]) + (t["eol"] if ends else ""), text)

    def test_tree_says_which_notes_are_lists_and_whats_left(self):
        root = self.h("Notes")
        run([sys.executable, SCRIPT, "ensure", root], env=self.h.env)
        for name, text in (("Shopping.md", "- [ ] milk\n- [x] bread\n- [ ] eggs\n"), ("Done.md", "- [x] all\n"), ("Plain.md", "words\n")):
            with open(os.path.join(root, name), "w") as f:
                f.write(text)
        code, out = run([sys.executable, SCRIPT, "tree", root], env=self.h.env)
        items = {i["path"]: i for i in json.loads(out)}
        self.assertEqual((items["Shopping.md"]["list"], items["Shopping.md"]["left"]), (True, 2))
        self.assertEqual((items["Done.md"]["list"], items["Done.md"]["left"]), (True, 0))
        self.assertNotIn("list", items["Plain.md"])

    def test_a_new_list_is_one_from_the_start(self):
        root = self.h("Notes")
        run([sys.executable, SCRIPT, "ensure", root], env=self.h.env)
        code, out = run([sys.executable, SCRIPT, "new", root, "", "list", "Shopping"], env=self.h.env)
        self.assertEqual(json.loads(out)["path"], "Shopping.md")
        with open(os.path.join(root, "Shopping.md")) as f:
            text = f.read()
        self.assertEqual(text, "- [ ] \n")
        self.assertTrue(self.todo(text)["list"])
        self.assertEqual(stat.S_IMODE(os.stat(os.path.join(root, "Shopping.md")).st_mode), 0o600)
