"""Notes (shell/notes/): Slate's notes and todo lists, an app of its own. `slate notes` starts it
as its own Quickshell process, beside Slate rather than inside it, with its own app id
(slate-notes), floating in the middle of the screen; a second `slate notes` brings the open one
forward rather than starting another. It draws in Slate's look from the theme file Slate keeps
(Config.appTheme → ~/.cache/slate/app-theme.json), and follows it as the theme changes."""
import json
import os
import re
import shutil
import subprocess

from live import LiveCase


class NotesBase(LiveCase):
    def notes_dir(self):
        return os.path.join(self.s.slate_dir, "notes")

    def notes(self, *args):
        """`slate notes`, as the launcher runs it."""
        code, out = self.s.run([os.path.join(self.s.slate_dir, "bin", "slate"), "notes", *args])
        self.assertEqual(code, 0, out)

    def state(self):
        """Notes' own state (its `notes` IPC target), or None while it isn't running."""
        code, out = self.s.run(["qs", "-p", self.notes_dir(), "ipc", "call", "notes", "state"])
        try:
            return json.loads(out) if code == 0 else None
        except ValueError:
            return None

    def instances(self):
        code, out = self.s.run(["qs", "list", "-p", self.notes_dir()])
        return len(re.findall(r"Process ID:", out)) if code == 0 else 0

    def window(self):
        return [c for c in self.s.hyprctl("clients", json_out=True) if c.get("class") == "slate-notes" and c.get("mapped")]

    def setUp(self):
        super().setUp()
        self.addCleanup(self.quit)

    def keep_notes_config(self):
        """Notes' own setting (where its folder is) and its state (open folders, the last note,
        Write or Read) put back as they were; the test starts with no state."""
        conf = os.path.join(self.s.env.get("XDG_CONFIG_HOME") or os.path.join(self.s.env["HOME"], ".config"), "slate", "notes.json")
        state = os.path.join(self.s.env.get("XDG_STATE_HOME") or os.path.join(self.s.env["HOME"], ".local", "state"), "slate", "notes.json")
        for f in (conf, state):
            code, old = self.s.run(["cat", f])
            if code == 0:
                self.addCleanup(self.s.run, ["sh", "-c", 'printf %s "$1" > "$0"', f, old])
            else:
                self.addCleanup(self.s.run, ["rm", "-f", f])
        self.s.run(["rm", "-f", state])
        self.conf = conf

    def quit(self):
        self.s.run(["qs", "-p", self.notes_dir(), "ipc", "call", "notes", "close"])
        self.wait(lambda _: self.instances() == 0, "Notes to quit")

    def open(self):
        self.notes()
        self.wait(lambda _: (self.state() or {}).get("shown") and self.window(), "Notes open")
        return self.state()



class Notes(NotesBase):
    def test_your_notes_go_in_documents_unless_you_choose(self):
        """With no folder chosen, Notes in your Documents folder (as your system names it, else
        ~/Documents), made private; Documents made too when it isn't there."""
        self.keep_notes_config()
        self.s.run(["rm", "-f", self.conf])
        code, docs = self.s.run(["sh", "-c", 'd=$(xdg-user-dir DOCUMENTS 2>/dev/null); [ -n "$d" ] && [ "$d" != "$HOME" ] && echo "$d" || echo "$HOME/Documents"'])
        want = docs.strip().rstrip("/") + "/Notes"
        code, before = self.s.run(["test", "-e", want])
        if code != 0:
            self.addCleanup(self.s.run, ["rm", "-rf", want])
        self.open()
        self.wait(lambda _: (self.state() or {}).get("root") == want and self.state()["ready"], f"Notes using {want}")
        code, out = self.s.run(["stat", "-c", "%a", want])
        self.assertEqual(out.strip(), "700")

    def test_it_opens_on_its_own_floating_in_the_middle(self):
        self.open()
        w = self.window()
        self.assertEqual(len(w), 1, w)
        self.assertTrue(w[0]["floating"], "Notes didn't float")
        self.assertEqual(w[0]["title"], "Notes")
        # (its own program: Slate's process is still the one it was, and Notes' is another)
        self.assertTrue(self.s.alive(), "Slate went with it")
        self.assertEqual(self.instances(), 1)
        # (centred on the screen it opened on)
        mon = [m for m in self.s.hyprctl("monitors", json_out=True) if m["id"] == w[0]["monitor"]][0]
        mid_x = w[0]["at"][0] + w[0]["size"][0] / 2 - mon["x"]
        mid_y = w[0]["at"][1] + w[0]["size"][1] / 2 - mon["y"]
        self.assertLess(abs(mid_x - mon["width"] / 2), 40, f"not centred across: {w[0]['at']} {w[0]['size']}")
        self.assertLess(abs(mid_y - mon["height"] / 2), 60, f"not centred down: {w[0]['at']} {w[0]['size']}")

    def test_a_second_launch_brings_it_forward(self):
        self.open()
        # Something else gets the focus, then Notes is launched again
        self.s.hyprctl("dispatch", "function() hl.dispatch(hl.dsp.focus({ workspace = 2 })) end")
        self.wait(lambda _: self.s.hyprctl("activeworkspace", json_out=True)["id"] == 2, "on workspace 2")
        self.notes()
        self.wait(lambda _: (self.s.hyprctl("activewindow", json_out=True) or {}).get("class") == "slate-notes",
                  "Notes brought forward")
        self.assertEqual(self.instances(), 1, "a second launch started another Notes")
        self.assertEqual(len(self.window()), 1)

    def test_it_follows_the_theme(self):
        for k in ("accent", "accentFromWallpaper", "roundedElements"):
            self.keep_setting(k)
        self.config("accentFromWallpaper", "false")      # (the accent chosen, not the wallpaper's)
        self.config("accent", "#e89f8f")
        self.config("roundedElements", "true")
        before = self.open()
        self.assertTrue(before["rounded"])
        self.config("roundedElements", "false")
        self.wait(lambda _: (self.state() or {}).get("rounded") is False, "Notes' corners to go square")
        self.config("accent", "#8fd0c8")
        self.wait(lambda _: (self.state() or {}).get("accent") not in (None, before["accent"]), "Notes' accent to follow Slate's")

    def test_it_follows_the_accessibility_settings(self):
        """Settings → Accessibility reaches Notes through the theme file: Text size, Reduce motion,
        Reduce transparency and High contrast."""
        for k in ("textScale", "reduceMotion", "reduceTransparency", "highContrast", "glassOpacity"):
            self.keep_setting(k)
        self.config("glassOpacity", "0.8")
        self.open()
        # (Slate writes the theme a moment after a setting changes: Notes may open just before)
        self.wait(lambda _: (self.state() or {}).get("glass"), "glass on to start with")
        before = self.state()
        self.config("textScale", "1.3")
        self.config("reduceMotion", "true")
        self.config("reduceTransparency", "true")
        self.wait(lambda _: (self.state() or {}).get("textScale") == 1.3 and self.state()["animScale"] == 0
                  and not self.state()["glass"], "larger text, no motion and no see-through in Notes")
        self.config("highContrast", "true")
        self.wait(lambda _: (self.state() or {}).get("text") != before["text"], "Notes' words in high contrast")

    def test_closing_it_leaves_slate_running(self):
        self.open()
        pid = self.s.slate_pid()
        self.s.run(["qs", "-p", self.notes_dir(), "ipc", "call", "notes", "close"])
        self.wait(lambda _: self.instances() == 0 and not self.window(), "Notes closed")
        self.assertEqual(self.s.slate_pid(), pid, "Slate restarted or went with Notes")
        self.assertTrue(self.s.alive())

    def test_it_logs_no_errors(self):
        self.open()
        self.s.settle(1)
        code, out = self.s.run(["qs", "log", "-p", self.notes_dir()])
        bad = [l for l in out.splitlines() if re.search(r"\b(ERROR|WARN)\b", l) and "qml" in l.lower()]
        self.assertEqual(bad, [], "Notes logged problems")


class NotesFolder(NotesBase):
    """A Notes folder of the test's own, chosen the way Change… chooses one, and what the tests
    of folders, reading and lists share."""

    def setUp(self):
        super().setUp()
        code, out = self.s.run(["mktemp", "-d", "-t", "notes-test.XXXXXX"])
        self.root = os.path.join(out.strip(), "My notes")
        self.addCleanup(self.s.run, ["rm", "-rf", out.strip()])
        self.keep_notes_config()
        self.open()
        self.notes_call("useFolder", self.root)
        self.until(lambda st: st.get("root") == self.root and st.get("ready") and st.get("watching"), "the test's Notes folder in use, and watched")

    def notes_call(self, fn, *args):
        code, out = self.s.run(["qs", "-p", self.notes_dir(), "ipc", "call", "notes", fn, *[str(a) for a in args]])
        self.assertNotIn("not found", out.lower(), out)
        return out

    def path(self, *parts):
        return os.path.join(self.root, *parts)

    def put(self, rel, text):
        """A note written by another app."""
        self.s.run(["sh", "-c", 'mkdir -p "$(dirname "$0")" && printf %s "$1" > "$0"', self.path(rel), text])

    def cat(self, rel):
        code, out = self.s.run(["cat", self.path(rel)])
        return out if code == 0 else None

    def mode(self, rel):
        code, out = self.s.run(["stat", "-c", "%a", self.path(rel)])
        return out.strip()

    KEYS = {"Return", "Escape", "Right", "Left", "Up", "Down", "Delete", "Tab", "Home", "End", "F2", "BackSpace", "space", "Menu"}

    def until(self, cond, what, timeout=8):
        """Wait for cond() on Notes' own state, saying what that was if it doesn't come."""
        import time
        end = time.time() + timeout
        while time.time() < end:
            if cond(self.st()):
                return self.st()
            self.s.settle(0.15)
        st = self.st()
        st.pop("sounds", None)
        code, log = self.s.run(["qs", "log", "-p", self.notes_dir()])
        tail = "\n".join(l for l in log.splitlines()[-12:])
        self.fail(f"timed out waiting for {what}; Notes' state was: {json.dumps(st)[:900]}\nNotes' log ends:\n{tail}")

    def keys(self, *keys, gap=150):
        """The keys typed for real (wtype), into whichever window has the keyboard: Notes'."""
        if not shutil.which("wtype"):
            self.skipTest("wtype isn't installed")
        # (into Notes: its window given the keyboard first, as it is when you click it)
        if not self.st().get("active"):
            self.s.hyprctl("dispatch", 'function() hl.dispatch(hl.dsp.focus({ window = "class:^(slate-notes)$" })) end')
            self.until(lambda st: st.get("active"), "Notes' window with the keyboard")
        args = ["wtype", "-s", "1000"]          # (a moment for its keymap, as the keyboard tests wait)
        for k in keys:
            if k.startswith("alt+"):
                args += ["-M", "alt", "-k", k[4:], "-m", "alt", "-s", str(gap)]
            elif k.startswith("ctrl+") and k[5:] in self.KEYS:
                args += ["-M", "ctrl", "-k", k[5:], "-m", "ctrl", "-s", str(gap)]
            elif k.startswith("ctrl+"):
                args += ["-M", "ctrl", "-k", k[5:], "-m", "ctrl", "-s", str(gap)]
            elif k in self.KEYS:
                args += ["-k", k, "-s", str(gap)]
            else:
                args += [k, "-s", str(gap)]           # (words, typed)
        p = subprocess.Popen(args, env=self.s.env, stderr=subprocess.PIPE, text=True)
        self.addCleanup(p.kill)
        _, err = p.communicate(timeout=30)
        self.assertEqual(p.returncode, 0, f"wtype {args}: {err}")

    def st(self):
        return self.state() or {}



class NotesFiles(NotesFolder):
    """Notes' folders and notes (scripts/notes.py does the file work: tests/unit/test_notes.py)."""

    def test_the_folder_is_made_private_and_chosen_for_next_time(self):
        self.assertEqual(self.mode(""), "700")
        code, out = self.s.run(["cat", self.conf])
        self.assertEqual(json.loads(out)["folder"], self.root, "the chosen folder wasn't remembered")

    def test_a_note_made_in_another_app_shows_up(self):
        self.put("From elsewhere.md", "hello\n")
        self.until(lambda st: "From elsewhere.md" in st.get("items", []), "the note in the sidebar")
        self.put("Deep/er/Nested.md", "x")
        self.until(lambda st: "Deep/er/Nested.md" in st.get("items", []), "a note made in new folders")

    def test_writing_saves_by_itself(self):
        self.put("Diary.md", "Day one\n")
        self.until(lambda st: "Diary.md" in st.get("items", []), "the note listed")
        self.notes_call("open", "Diary.md")
        self.until(lambda st: st.get("draft") == "Day one\n", "the note open")
        self.notes_call("type", "Day one\nDay two\n")
        self.until(lambda st: self.cat("Diary.md") == "Day one\nDay two\n", "what was typed saved to the file", timeout=6)
        self.until(lambda st: not st["dirty"] and not st["saving"], "saved")
        self.assertEqual(self.mode("Diary.md"), "644", "Notes changed the permissions of a note it didn't make")

    def test_a_new_note_by_keyboard_is_a_private_file_named_as_typed(self):
        self.keys("ctrl+n")
        self.until(lambda st: st.get("renaming") == "Untitled.md", "the new note's name ready to type")
        self.assertEqual(self.mode("Untitled.md"), "600")
        self.keys("Groceries", "Return")
        self.until(lambda st: "Groceries.md" in st.get("items", []), "the note renamed as typed")
        self.until(lambda st: st.get("current") == "Groceries.md", "the open note following its new name")
        self.assertIsNone(self.cat("Untitled.md"))
        self.assertEqual(self.mode("Groceries.md"), "600")

    def test_a_new_folder_and_a_note_inside_it(self):
        # (New folder from the list's menu, by keyboard: the menu key, then Down to it. Its own
        # shortcut, Ctrl+Shift+N, can't be typed here: wtype's keymap gives Shift and a letter no key)
        self.keys("ctrl+f", "Escape", "Escape")
        self.until(lambda st: st.get("focus") == "tree", "the list with the keyboard")
        self.keys("Menu")
        self.until(lambda st: st.get("menu"), "the list's menu open")
        self.keys("Down", "Down", "Down", "Return")     # (New note, New todo list, New folder)
        self.until(lambda st: st.get("renaming") == "New folder", "the new folder's name ready to type")
        self.keys("Work", "Return")
        self.until(lambda st: "Work" in st.get("items", []), "the folder renamed")
        self.assertEqual(self.mode("Work"), "700")
        self.notes_call("select", "Work")
        self.keys("ctrl+n")
        self.until(lambda st: st.get("renaming") == "Work/Untitled.md", "a new note inside the chosen folder")
        self.keys("Return")
        self.until(lambda st: "Work/Untitled.md" in st.get("rows", []), "the folder opened to show it")

    def test_folders_open_and_close_by_keyboard(self):
        self.put("Home/Inside.md", "x")
        self.until(lambda st: "Home" in st.get("items", []), "the folder listed")
        self.assertNotIn("Home/Inside.md", self.st()["rows"], "a closed folder showed what's inside it")
        self.notes_call("select", "Home")
        self.keys("ctrl+f", "Escape", "Escape")          # (the search, then down into the list)
        self.until(lambda st: st.get("focus") == "tree", "the list with the keyboard")
        self.keys("Right")
        self.until(lambda st: "Home/Inside.md" in st.get("rows", []), "Right opened the folder")
        self.keys("Right")
        self.until(lambda st: st.get("selected") == "Home/Inside.md", "Right again went into it")
        self.keys("Left", "Left")
        self.until(lambda st: "Home/Inside.md" not in st.get("rows", []), "Left went up and closed it")
        self.assertEqual(self.st()["selected"], "Home")

    def test_a_change_made_elsewhere_while_writing_asks_which_to_keep(self):
        self.put("Shared.md", "theirs, first\n")
        self.until(lambda st: "Shared.md" in st.get("items", []), "the note listed")
        self.notes_call("open", "Shared.md")
        self.until(lambda st: st.get("draft") == "theirs, first\n", "the note open")
        # (written to, and changed in another app before Notes' save a moment later)
        self.notes_call("type", "mine\n")
        self.put("Shared.md", "theirs, changed\n")
        self.until(lambda st: st.get("conflict"), "Notes asking which to keep")
        self.assertEqual(self.cat("Shared.md"), "theirs, changed\n", "Notes wrote over the other app's change")
        self.notes_call("type", "mine, still\n")
        self.s.settle(1.5)
        self.assertEqual(self.cat("Shared.md"), "theirs, changed\n", "Notes saved while it was asking")

    def test_moving_to_the_waste_basket_asks_first(self):
        if not self.s.run(["sh", "-c", "command -v gio"])[0] == 0:
            self.skipTest("gio isn't installed")
        self.put("Old.md", "x")
        self.until(lambda st: "Old.md" in st.get("items", []), "the note listed")
        self.notes_call("select", "Old.md")
        self.keys("ctrl+f", "Escape", "Escape")
        self.until(lambda st: st.get("focus") == "tree", "the list with the keyboard")
        self.keys("Delete")
        self.until(lambda st: "Waste Basket" in st.get("asking", ""), "Notes asking first")
        self.assertIn("attention", self.st()["sounds"])
        self.assertEqual(self.cat("Old.md"), "x", "removed before it was asked")
        self.keys("Return")
        self.until(lambda st: "Old.md" not in st.get("items", []) and self.cat("Old.md") is None, "the note in the Waste Basket")

    def test_search_finds_words_in_notes(self):
        self.put("Shopping.md", "- [ ] Oat milk\n")
        self.put("Other.md", "nothing\n")
        self.until(lambda st: len(st.get("items", [])) == 2, "both notes listed")
        self.notes_call("search", "oat")
        self.until(lambda st: st.get("found") == ["Shopping.md"], "the note with the word found")

    def test_another_folder_shows_its_own_notes(self):
        self.put("In the first.md", "x")
        self.until(lambda st: "In the first.md" in st.get("items", []), "the first folder's note")
        other = self.root + " (other)"
        self.addCleanup(self.s.run, ["rm", "-rf", other])
        self.s.run(["sh", "-c", 'mkdir -p "$0" && printf x > "$0/Elsewhere.md"', other])
        self.notes_call("useFolder", other)
        self.until(lambda st: st.get("items") == ["Elsewhere.md"], "the other folder's notes")
        self.assertEqual(self.mode(""), "700")
        code, out = self.s.run(["stat", "-c", "%a", other])
        self.assertEqual(out.strip(), "755", "Notes changed the permissions of a folder it didn't make")


class NotesReading(NotesFolder):
    """Writing in Markdown and reading it drawn (notes/Reader.qml, through safe_markdown.py
    --notes: tests/unit/test_safe_markdown.py ForNotes)."""

    def open_note(self, rel, text):
        self.put(rel, text)
        self.until(lambda st: rel in st.get("items", []), "the note listed")
        self.notes_call("select", rel)
        self.keys("ctrl+f", "Escape", "Escape", "Return")       # (to the list, then Enter opens it)
        self.until(lambda st: st.get("current") == rel and st.get("draft") == text and st.get("focus") == "editor",
                   "the note open, with the keyboard in it")

    def test_ctrl_e_switches_and_it_stays_for_every_note(self):
        """Write | Read is one choice for all of Notes: it stays as you move between notes, and
        the next time Notes opens."""
        self.open_note("Plan.md", "# Plan\n\nSome words, so it's a note rather than a list.\n\n- [ ] milk\n- [x] bread\n")
        self.keys("ctrl+e")
        self.until(lambda st: st.get("reading") and st.get("blocks", 0) >= 2 and st.get("focus") == "reader", "the note drawn")
        self.put("Other.md", "plain\n")
        self.until(lambda st: "Other.md" in st.get("items", []), "the other note listed")
        self.notes_call("open", "Other.md")
        self.until(lambda st: st.get("current") == "Other.md" and st.get("reading"), "the other note read too")
        # (closed and opened again: still reading, on the note it was on)
        self.s.settle(0.8)                                    # (its state saved, half a second after a change)
        self.quit()
        self.open()
        self.until(lambda st: st.get("current") == "Other.md" and st.get("reading"), "still reading after opening again")
        self.keys("ctrl+e")
        self.until(lambda st: not st.get("reading") and st.get("focus") == "editor", "back to writing")
        self.notes_call("open", "Plan.md")
        self.until(lambda st: st.get("current") == "Plan.md" and not st.get("reading"), "every note written again")

    def test_a_box_ticked_in_the_reading_view_changes_the_note(self):
        self.open_note("Shopping.md", "Shopping\n\n- [ ] milk\n- [x] bread\n")
        self.keys("ctrl+e")
        self.until(lambda st: st.get("reading") and st.get("blocks", 0) >= 2, "the note drawn")
        # (by keyboard: Tab to the first box, Space ticks it)
        self.keys("Tab", "space")
        self.until(lambda _: self.cat("Shopping.md") == "Shopping\n\n- [x] milk\n- [x] bread\n", "milk ticked in the file", timeout=6)
        self.notes_call("tick", 3)
        self.until(lambda _: self.cat("Shopping.md") == "Shopping\n\n- [x] milk\n- [ ] bread\n", "bread unticked in the file", timeout=6)

    def test_ctrl_b_makes_words_bold(self):
        self.open_note("Bold.md", "")
        self.keys("ctrl+b", "hi")
        self.until(lambda _: self.cat("Bold.md") == "**hi**", "the words between bold marks, saved", timeout=6)


class NotesLists(NotesFolder):
    """Todo lists (notes/TodoView.qml; notes.py todo: tests/unit/test_notes.py TodoLists): a note
    of checkboxes, worked in as a checklist, written back as plain Markdown."""

    def new_list(self, name):
        self.keys("ctrl+t")
        self.until(lambda st: st.get("renaming") == "Todo list.md" and st.get("list"), "a new list, its name ready to type")
        self.keys(name, "Return")
        self.until(lambda st: st.get("current") == name + ".md" and st.get("focus") == "Something to do"
                   or (st.get("current") == name + ".md" and st.get("focus") == "Empty item"), "the list named, the keyboard in its first item")

    def test_a_new_list_is_typed_into_and_saved_as_markdown(self):
        self.new_list("Shopping")
        # (Enter finishes an item and leaves the keyboard in Add an item, for the next)
        self.keys("milk", "Return")
        self.until(lambda st: st.get("focus") == "add", "Enter going on to Add an item")
        self.keys("bread", "Return", "eggs", "Return")
        self.until(lambda _: self.cat("Shopping.md") == "- [ ] milk\n- [ ] bread\n- [ ] eggs\n", "the list saved as Markdown", timeout=6)
        self.until(lambda st: st.get("focus") == "add", "the keyboard still in Add an item after adding")
        self.until(lambda st: st.get("todo") == ["- milk", "- bread", "- eggs"] and "Shopping.md:3" in st.get("counts", []),
                   "three left, in the sidebar too")
        self.assertEqual(self.mode("Shopping.md"), "600")

    def test_tick_hide_done_and_whats_left(self):
        self.put("Jobs.md", "# Today\n\n- [ ] wash up\n- [ ] post\n- [x] bins\n")
        self.until(lambda st: "Jobs.md:2" in st.get("counts", []), "the list and its count")
        self.notes_call("select", "Jobs.md")
        self.keys("ctrl+f", "Escape", "Escape", "Return")
        self.until(lambda st: st.get("list") and st.get("todo") == ["- wash up", "- post", "x bins"] and st.get("focus") == "add",
                   "the list open, the keyboard in Add an item")
        self.keys("Up", "Up", "ctrl+Return")          # (to "post", then Ctrl+Enter ticks it)
        self.until(lambda _: self.cat("Jobs.md") == "# Today\n\n- [ ] wash up\n- [x] post\n- [x] bins\n", "post ticked in the file", timeout=6)
        self.until(lambda st: st.get("left") == 1 and "Jobs.md:1" in st.get("counts", []), "one left")
        self.keys("Down", "Down", "add this")          # (Add an item, at the end)
        self.keys("Return")
        self.until(lambda _: self.cat("Jobs.md") == "# Today\n\n- [ ] wash up\n- [x] post\n- [x] bins\n- [ ] add this\n",
                   "the new item at the end", timeout=6)
        self.assertEqual(self.st()["focus"], "add", "adding an item took the keyboard out of Add an item")

    def test_reorder_and_remove_by_keyboard(self):
        self.put("Order.md", "- [ ] one\n- [ ] two\n- [ ] three\n")
        self.until(lambda st: "Order.md" in st.get("items", []), "the list listed")
        self.notes_call("select", "Order.md")
        self.keys("ctrl+f", "Escape", "Escape", "Return")
        self.until(lambda st: st.get("focus") == "add", "the list open")
        self.keys("Up", "Up", "Up", "alt+Down")        # (on "one", moved down past "two")
        self.until(lambda _: self.cat("Order.md") == "- [ ] two\n- [ ] one\n- [ ] three\n", "one moved down", timeout=6)
        self.keys("End", "BackSpace", "BackSpace", "BackSpace", "BackSpace")   # (emptied, then taken away)
        self.until(lambda _: self.cat("Order.md") == "- [ ] two\n- [ ] three\n", "the emptied item removed", timeout=6)

    def test_a_note_doesnt_turn_into_a_list_while_its_written(self):
        self.put("Draft.md", "words\n")
        self.until(lambda st: "Draft.md" in st.get("items", []), "the note listed")
        self.notes_call("open", "Draft.md")
        self.until(lambda st: st.get("current") == "Draft.md" and not st.get("list"), "the note open as a note")
        self.notes_call("type", "- [ ] only boxes now\n")
        self.until(lambda st: "Draft.md:1" in st.get("counts", []), "the sidebar seeing a list")
        self.assertFalse(self.st()["list"], "the note turned into a checklist while it was being written")


class NotesKeyboard(NotesFolder):
    """Everything in Notes works by keyboard: anything that takes a click takes the keyboard too,
    in every view (NotesWindow.unreachable, as Settings' and the panels' checks do), Tab walks the
    window, and Escape or Ctrl+L leaves the editor (which keeps Tab for indenting)."""

    def fill(self):
        self.put("Work/Plan.md", "# Plan\n\nWords, and [a link](https://example.org).\n\n- [ ] a box\n")
        self.put("Shopping.md", "- [ ] milk\n- [x] bread\n")
        self.until(lambda st: {"Work", "Work/Plan.md", "Shopping.md"} <= set(st.get("items", [])), "the notes listed")

    def test_everything_that_takes_a_click_takes_the_keyboard(self):
        self.fill()
        views = [
            ("the sidebar, a note being written", lambda: self.notes_call("open", "Work/Plan.md"), lambda st: st.get("current") == "Work/Plan.md" and not st.get("reading")),
            ("a note being read", lambda: self.keys("ctrl+e"), lambda st: st.get("reading") and st.get("blocks", 0) >= 3),
            ("a todo list", lambda: self.notes_call("open", "Shopping.md"), lambda st: st.get("list") and len(st.get("todo", [])) == 2),
            ("a row's menu", lambda: self.notes_call("menu", "Shopping.md"), lambda st: st.get("menu")),
            ("the folder browser", lambda: (self.keys("Escape"), self.notes_call("chooseFolder")), lambda st: st.get("choosingFolder")),
            ("a question", lambda: (self.keys("Escape"), self.notes_call("ask", "Shopping.md")), lambda st: st.get("asking")),
        ]
        problems = {}
        for name, do, shown in views:
            do()
            st = self.until(shown, name)
            if st.get("unreachable"):
                problems[name] = st["unreachable"]
        self.assertEqual(problems, {}, "things that take a click but not the keyboard")

    def test_tab_walks_the_window(self):
        self.fill()
        self.notes_call("open", "Work/Plan.md")
        self.until(lambda st: st.get("current") == "Work/Plan.md", "the note open")
        self.keys("ctrl+f")
        self.until(lambda st: st.get("focus") == "search", "the search with the keyboard")
        seen = []
        for _ in range(12):
            self.keys("Tab")
            f = self.st().get("focus")
            seen.append(f)
            if f == "editor":
                break
        self.assertEqual(seen[-1], "editor", f"Tab didn't reach the note: {seen}")
        for stop in ("New note", "New list", "New folder", "tree", "Change…", "Write", "Read", "Close"):
            self.assertIn(stop, seen, f"Tab passed {stop} by: {seen}")

    def test_escape_and_ctrl_l_leave_the_note(self):
        self.fill()
        self.notes_call("select", "Work")
        self.keys("ctrl+l")
        self.until(lambda st: st.get("focus") == "tree", "Ctrl+L to the sidebar")
        self.keys("Right", "Down", "Return")
        self.until(lambda st: st.get("current") == "Work/Plan.md" and st.get("focus") == "editor", "the note open, by keyboard")
        self.keys("Tab")
        self.until(lambda st: st.get("focus") == "editor" and "\t" in st.get("draft", ""), "Tab indenting in the note, not leaving it")
        self.keys("Escape")
        self.until(lambda st: st.get("focus") == "tree" and st.get("selected") == "Work/Plan.md", "Escape out of the note, to its row")
        self.notes_call("open", "Shopping.md")
        self.keys("ctrl+l", "Return")
        self.until(lambda st: st.get("list") and st.get("focus") == "add", "a list open, by keyboard")
        self.keys("Escape")
        self.until(lambda st: st.get("focus") == "tree", "Escape out of the list")
