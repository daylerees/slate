#!/usr/bin/env python3
"""Notes' files (notes/shell.qml): every note is a Markdown file and every folder a real folder,
in your Notes folder (~/Documents/Notes unless you chose another). Notes asks this for everything it does
on disk, so nothing outside that folder is ever read, written or removed.

    notes.py ensure <root>                  make the folder (only you can open it) if it's missing
    notes.py tree <root>                    every folder and note, as JSON, folders first
    notes.py read <root> <note>             a note's text
    notes.py write <root> <note> [mtime]    save stdin as the note (atomically); with mtime, only if
                                            it hasn't changed since (exit 3 if it has)
    notes.py new <root> <folder> note|list|folder <title> a new note, todo list or folder; prints its path
    notes.py rename <root> <path> <title>   prints the new path
    notes.py move <root> <path> <folder>    into another folder ("" is the top); prints the new path
    notes.py trash <root> <path>            to the Waste Basket (gio trash)
    notes.py search <root> <words>          notes whose title or text has them, as JSON
    notes.py watch <root>                   a line ("changed") whenever anything in it changes
    notes.py where                          where your Notes folder is: the one chosen in Notes
                                            (~/.config/slate/notes.json), else Notes in your Documents
    notes.py add-item <root> <list> <words> an item added to the todo list with that name (any case;
                                            "shopping" finds "Shopping list"), or to a new list by that
                                            name when there's none; says only whether it made one
    notes.py add-note <root> <title> < text a new note with that title and text
    notes.py todo < text                    the text as a todo list, as JSON: {"list": bool, "eol",
                                            "lines": [{"item": true, "indent", "marker", "done", "text",
                                            "raw"} | {"item": false, "raw"}]} (Notes writes it back
                                            itself: a line it hasn't changed, as it was)
    notes.py tick <line> < text             the text with the box on that line (from 0) ticked or
                                            unticked ("- [ ] milk" ⇄ "- [x] milk"); any other line
                                            leaves it as it was

A todo list is a note of checkboxes ("- [ ] milk", "- [x] bread"): at least one, and nothing else
but headings and blank lines. `tree` says which notes are, with how many are left; `new … list`
makes one (one empty item, so it is one from the start).

Paths are relative to the root, with "/" between folders. A path that leaves the root (an
absolute path, "..", a link) is refused. New folders are 0700 and new notes 0600, whatever the
umask: notes are personal. Errors go to stderr in Slate's words, with exit status 1.
"""
import ctypes
import json
import os
import re
import select
import struct
import subprocess
import sys
import tempfile
import time

EXT = ".md"
MAX_TITLE = 100
MAX_SEARCH = 50


class Refused(Exception):
    pass


# ---- Where things are ---------------------------------------------------------------------
def root_of(arg):
    if not arg or not os.path.isabs(arg):
        raise Refused("Notes needs the whole path of its folder.")
    return os.path.realpath(arg)


def inside(root, rel, must_exist=True):
    """The full path of `rel` in root, refusing anything that leaves it: an absolute path, "..",
    or a link anywhere along the way (a link could point out of the folder)."""
    rel = rel or ""
    if "\0" in rel or rel.startswith("/"):
        raise Refused("That isn't a place in your Notes folder.")
    parts = [p for p in rel.split("/") if p not in ("", ".")]
    if any(p == ".." for p in parts):
        raise Refused("That isn't a place in your Notes folder.")
    path = root
    for p in parts:
        path = os.path.join(path, p)
        if os.path.islink(path):
            raise Refused("Notes doesn't follow links out of your Notes folder.")
    if must_exist and not os.path.lexists(path):
        raise Refused("Notes couldn't find that note. It may have been moved or removed.")
    return path


def rel_of(root, path):
    return os.path.relpath(path, root).replace(os.sep, "/") if path != root else ""


def clean_title(title):
    """A title as a file name: no slashes, no leading dot (hidden), nothing invisible, not too long."""
    t = re.sub(r"[\x00-\x1f\x7f/\\]", "-", str(title or "")).strip()
    t = re.sub(r"\s+", " ", t).lstrip(".").strip()
    if t.lower().endswith(EXT):
        t = t[: -len(EXT)].rstrip()
    return t[:MAX_TITLE].rstrip() or "Untitled"


def free_name(folder, title, ext):
    """title+ext in folder, or "title 2", "title 3"… if that's taken."""
    name, n = title + ext, 2
    while os.path.lexists(os.path.join(folder, name)):
        name = f"{title} {n}{ext}"
        n += 1
    return os.path.join(folder, name)


def private_dir(path):
    os.mkdir(path, 0o700)
    os.chmod(path, 0o700)


# ---- Commands -----------------------------------------------------------------------------
def ensure(root):
    if not os.path.isdir(root):
        os.makedirs(os.path.dirname(root), exist_ok=True)
        private_dir(root)
    return {"root": root}


def tree(root):
    """Every folder and note, depth first: each folder's folders, then its notes, by name."""
    out = []

    def walk(folder, depth):
        try:
            entries = list(os.scandir(folder))
        except OSError:
            return
        entries = [e for e in entries if not e.name.startswith(".") and not e.is_symlink()]
        dirs = sorted((e for e in entries if e.is_dir(follow_symlinks=False)), key=lambda e: e.name.lower())
        notes = sorted((e for e in entries if e.is_file(follow_symlinks=False) and e.name.lower().endswith(EXT)),
                       key=lambda e: e.name.lower())
        for d in dirs:
            out.append({"path": rel_of(root, d.path), "name": d.name, "kind": "folder", "depth": depth})
            walk(d.path, depth + 1)
        for n in notes:
            st = n.stat(follow_symlinks=False)
            kind = {}
            if st.st_size <= MAX_LIST_READ:
                try:
                    with open(n.path, encoding="utf-8", errors="replace", newline="") as f:
                        t = todo(f.read())
                    if t["list"]:
                        kind = {"list": True, "left": sum(1 for l in t["lines"] if l["item"] and not l["done"])}
                except OSError:
                    pass
            # (the time as text: in nanoseconds it's too big for QML's numbers, which rounded it,
            # and every save then looked like a change made elsewhere)
            out.append({"path": rel_of(root, n.path), "name": n.name[: -len(EXT)], "kind": "note", "depth": depth,
                        "mtime": str(st.st_mtime_ns), "size": st.st_size, **kind})

    walk(root, 0)
    return out


def read(root, rel):
    path = inside(root, rel)
    with open(path, encoding="utf-8", errors="replace", newline="") as f:
        return f.read()


def write(root, rel, text, expect=None):
    path = inside(root, rel, must_exist=False)
    if not os.path.isdir(os.path.dirname(path)):
        raise Refused("Notes couldn't save: its folder has gone.")
    exists = os.path.lexists(path)
    if expect is not None and exists and str(os.stat(path).st_mtime_ns) != str(expect):
        return None                                   # changed since it was read
    mode = (os.stat(path).st_mode & 0o777) if exists else 0o600
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".notes-", suffix=".tmp")
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="") as f:
            f.write(text)
            f.flush()
            os.fsync(f.fileno())
        os.chmod(tmp, mode)
        os.replace(tmp, path)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise
    return {"path": rel_of(root, path), "mtime": str(os.stat(path).st_mtime_ns)}


def new(root, folder_rel, kind, title):
    folder = inside(root, folder_rel)
    if not os.path.isdir(folder):
        raise Refused("Notes can only make things inside a folder.")
    title = clean_title(title)
    if kind == "folder":
        path = free_name(folder, title, "")
        private_dir(path)
    elif kind in ("note", "list"):
        path = free_name(folder, title, EXT)
        fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        os.fchmod(fd, 0o600)
        if kind == "list":
            os.write(fd, NEW_LIST.encode())
        os.close(fd)
    else:
        raise Refused("Notes can make a note, a todo list or a folder.")
    return {"path": rel_of(root, path)}


def rename(root, rel, title):
    path = inside(root, rel)
    if path == root:
        raise Refused("Your Notes folder itself can't be renamed here.")
    ext = EXT if os.path.isfile(path) else ""
    title = clean_title(title)
    if os.path.basename(path) == title + ext:
        return {"path": rel_of(root, path)}
    dest = free_name(os.path.dirname(path), title, ext)
    os.rename(path, dest)
    return {"path": rel_of(root, dest)}


def move(root, rel, folder_rel):
    path = inside(root, rel)
    folder = inside(root, folder_rel)
    if path == root:
        raise Refused("Your Notes folder itself can't be moved here.")
    if not os.path.isdir(folder):
        raise Refused("Notes can only move things into a folder.")
    if os.path.isdir(path) and (folder == path or folder.startswith(path + os.sep)):
        raise Refused("A folder can't go inside itself.")
    if os.path.dirname(path) == folder:
        return {"path": rel_of(root, path)}
    base = os.path.basename(path)
    ext = EXT if os.path.isfile(path) else ""
    dest = free_name(folder, base[: -len(ext)] if ext else base, ext)
    os.rename(path, dest)
    return {"path": rel_of(root, dest)}


def trash(root, rel):
    path = inside(root, rel)
    if path == root:
        raise Refused("Your Notes folder itself can't be removed here.")
    try:
        r = subprocess.run(["gio", "trash", "--", path], capture_output=True, text=True, timeout=30)
    except FileNotFoundError:
        raise Refused("Notes couldn't move it to the Waste Basket: gio isn't installed (it comes with GLib).")
    if r.returncode != 0:
        raise Refused("Notes couldn't move it to the Waste Basket. It's still where it was.")
    return {"path": rel}


def search(root, words):
    """Notes whose title or text has every word (any case), with a line of text around the
    first match for the list."""
    want = [w.lower() for w in str(words or "").split() if w]
    if not want:
        return []
    out = []
    for item in tree(root):
        if item["kind"] != "note":
            continue
        try:
            text = read(root, item["path"])
        except (OSError, Refused):
            continue
        hay = (item["name"] + "\n" + text).lower()
        if not all(w in hay for w in want):
            continue
        snippet = ""
        low = text.lower()
        at = min((low.find(w) for w in want if low.find(w) >= 0), default=-1)
        if at >= 0:
            start = text.rfind("\n", 0, at) + 1
            end = text.find("\n", at)
            line = text[start: end if end >= 0 else len(text)].strip()
            snippet = line if len(line) <= 120 else line[max(0, at - start - 40):][:120].strip()
        out.append({"path": item["path"], "name": item["name"], "snippet": snippet})
        if len(out) >= MAX_SEARCH:
            break
    return out


# ---- Where the folder is, and adding (for assistants: scripts/slate-mcp.py's notes tool) ------
def where():
    """The Notes folder: the one chosen in Notes, else Notes in your Documents folder (as your
    system names it, else ~/Documents). Notes itself asks this too, so the two never differ."""
    home = os.path.expanduser("~")
    conf = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.join(home, ".config"), "slate", "notes.json")
    try:
        with open(conf, encoding="utf-8") as f:
            folder = json.load(f).get("folder")
        if isinstance(folder, str) and os.path.isabs(folder):
            return folder.rstrip("/") or "/"
    except (OSError, ValueError, AttributeError):
        pass
    docs = ""
    try:
        docs = subprocess.run(["xdg-user-dir", "DOCUMENTS"], capture_output=True, text=True, timeout=5).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        pass
    if not docs.startswith("/") or docs.rstrip("/") == home:
        docs = os.path.join(home, "Documents")
    return os.path.join(docs.rstrip("/"), "Notes")


MAX_WORDS = 500


def one_line(words):
    """Words for an item: one line, no invisible characters, not too long."""
    t = re.sub(r"[\x00-\x1f\x7f]+", " ", str(words or ""))
    return re.sub(r"\s+", " ", t).strip()[:MAX_WORDS]


def list_key(name):
    """A list's name as said: any case, and "shopping list" is "Shopping"."""
    k = re.sub(r"\s+", " ", str(name or "")).strip().lower()
    k = re.sub(r"^(my|the) ", "", k)
    k = re.sub(r" ?(todo|to-do|to do)? ?list$", "", k).strip()
    return k


def add_item(root, name, words):
    """The words as a new item at the end of the list with that name, or of a new list by that
    name. Only whether it made one comes back: never what's in the list, or any other title."""
    words = one_line(words)
    if not words:
        raise Refused("There was nothing to add.")
    if not clean_title(name) or not list_key(name):
        raise Refused("Say which list to add it to.")
    ensure(root)
    want = list_key(name)
    found = [i for i in tree(root) if i["kind"] == "note" and i.get("list") and list_key(i["name"]) == want]
    if len(found) > 1:
        raise Refused("There's more than one list with that name, so Notes didn't guess. "
                      "The person can add it in Notes.")
    if found:
        rel = found[0]["path"]
        text = read(root, rel)
        t = todo(text)
        eol = t["eol"]
        lines = [l["raw"] for l in t["lines"]]
        # (an empty last item, as a new list has, is filled rather than left above it)
        if lines and t["lines"][-1]["item"] and not t["lines"][-1]["text"].strip() and not t["lines"][-1]["done"]:
            lines[-1] = t["lines"][-1]["indent"] + t["lines"][-1]["marker"] + " [ ] " + words
        else:
            lines.append("- [ ] " + words)
        write(root, rel, eol.join(lines) + eol)
        return {"made": False}
    # (named as said, less "my" or "the", with a capital: "my shopping list" is "Shopping list")
    title = re.sub(r"^(my|the)\s+", "", re.sub(r"\s+", " ", str(name)).strip(), flags=re.I)
    rel = new(root, "", "list", title[:1].upper() + title[1:])["path"]
    write(root, rel, "- [ ] " + words + "\n")
    return {"made": True}


def add_note(root, title, text):
    """A new note with that title (a number after it if it's taken) and text."""
    ensure(root)
    rel = new(root, "", "note", title)["path"]
    body = str(text or "")
    write(root, rel, body if body.endswith("\n") or body == "" else body + "\n")
    return {"made": True}


# ---- Todo lists --------------------------------------------------------------------------------
ITEM = re.compile(r"^([ \t]*)([-*+]|\d{1,9}[.)])[ \t]+\[([ xX])\](?:[ \t](.*))?$")
LIST_HEADING = re.compile(r"^[ \t]{0,3}#{1,6}([ \t]|$)")
NEW_LIST = "- [ ] \n"
MAX_LIST_READ = 512 * 1024


def todo(text):
    """The note as a todo list: each line an item (its indent, marker, done, words) or kept as
    it is; and whether it is a list (a box at least, and only headings and blank lines besides)."""
    eol = "\r\n" if "\r\n" in text else "\n"
    body = text[:-len(eol)] if text.endswith(eol) else text
    lines, items, others = [], 0, 0
    for raw in body.split(eol) if body else []:
        m = ITEM.match(raw)
        if m:
            lines.append({"item": True, "indent": m.group(1), "marker": m.group(2), "done": m.group(3) != " ",
                          "text": m.group(4) or "", "raw": raw})
            items += 1
        else:
            lines.append({"item": False, "raw": raw})
            if raw.strip() and not LIST_HEADING.match(raw):
                others += 1
    return {"list": items > 0 and others == 0, "eol": eol, "lines": lines}


# ---- Ticking a box -----------------------------------------------------------------------------
BOX = re.compile(r"^(\s*(?:[-*+]|\d{1,9}[.)])[ \t]+\[)([ xX])(\])")


def tick(text, line):
    """The text with the checkbox on that line turned over; everything else, line endings
    included, exactly as it was."""
    lines = text.split("\n")
    if not (0 <= line < len(lines)):
        return text
    m = BOX.match(lines[line])
    if not m:
        return text
    lines[line] = m.group(1) + (" " if m.group(2) != " " else "x") + lines[line][m.end(2):]
    return "\n".join(lines)


# ---- Watching: inotify, every folder inside -------------------------------------------------
IN_MODIFY, IN_ATTRIB, IN_CLOSE_WRITE = 0x2, 0x4, 0x8
IN_MOVED_FROM, IN_MOVED_TO, IN_CREATE, IN_DELETE = 0x40, 0x80, 0x100, 0x200
IN_DELETE_SELF, IN_MOVE_SELF, IN_ISDIR, IN_ONLYDIR = 0x400, 0x800, 0x40000000, 0x01000000
WATCHED = IN_CLOSE_WRITE | IN_MOVED_FROM | IN_MOVED_TO | IN_CREATE | IN_DELETE | IN_DELETE_SELF | IN_MOVE_SELF | IN_ATTRIB


def watch(root, quiet=0.3):
    libc = ctypes.CDLL(None, use_errno=True)
    fd = libc.inotify_init1(os.O_CLOEXEC)
    if fd < 0:
        raise Refused("Notes couldn't watch its folder, so changes made elsewhere show up when it opens again.")
    wds = {}

    def add(path):
        wd = libc.inotify_add_watch(fd, os.fsencode(path), WATCHED | IN_ONLYDIR)
        if wd >= 0:
            wds[wd] = path

    def add_all():
        add(root)
        for d, dirs, _ in os.walk(root):
            dirs[:] = [x for x in dirs if not x.startswith(".") and not os.path.islink(os.path.join(d, x))]
            for x in dirs:
                add(os.path.join(d, x))

    add_all()
    print("ready", flush=True)
    pending = False
    while True:
        r, _, _ = select.select([fd], [], [], quiet if pending else None)
        if not r:
            pending = False
            print("changed", flush=True)
            continue
        data = os.read(fd, 65536)
        i = 0
        while i < len(data):
            wd, mask, _, length = struct.unpack_from("iIII", data, i)
            name = data[i + 16: i + 16 + length].rstrip(b"\0").decode("utf-8", "replace")
            i += 16 + length
            if mask & IN_ISDIR and mask & (IN_CREATE | IN_MOVED_TO) and wd in wds:
                add_all()                              # (a new folder, or one moved in, with its own inside)
            if name.startswith(".notes-"):            # (our own temporary file while saving)
                continue
            pending = True


def stdin_text():
    """What came in, exactly: text-mode stdin turns \\r\\n into \\n, and a note written elsewhere
    then had every line ending changed by a save or a tick."""
    return sys.stdin.buffer.read().decode("utf-8", "replace")


# ---- Running it -------------------------------------------------------------------------------
def main(argv):
    if len(argv) < 2 and argv[:1] not in (["todo"], ["where"]):
        print(__doc__.strip(), file=sys.stderr)
        return 2
    cmd, args = argv[0], argv[1:]
    if cmd == "where":
        print(where())
        return 0
    if cmd == "todo":
        print(json.dumps(todo(stdin_text()), ensure_ascii=False))
        return 0
    if cmd == "tick":
        try:
            line = int(args[0])
        except ValueError:
            raise Refused("Notes couldn't tell which box that was.")
        out = tick(stdin_text(), line)
        sys.stdout.buffer.write(out.encode("utf-8"))
        return 0
    root = root_of(args[0])
    if cmd == "ensure":
        out = ensure(root)
    elif cmd == "add-item" and len(args) == 3:
        out = add_item(root, args[1], args[2])
    elif cmd == "add-note" and len(args) == 2:
        out = add_note(root, args[1], stdin_text())
    elif not os.path.isdir(root):
        raise Refused("Your Notes folder isn't there. Notes makes it again when it opens.")
    elif cmd == "tree":
        out = tree(root)
    elif cmd == "read" and len(args) == 2:
        sys.stdout.buffer.write(read(root, args[1]).encode("utf-8"))
        return 0
    elif cmd == "write" and len(args) in (2, 3):
        out = write(root, args[1], stdin_text(), args[2] if len(args) == 3 and args[2] != "" else None)
        if out is None:
            print(json.dumps({"conflict": True}))
            return 3
    elif cmd == "new" and len(args) == 4:
        out = new(root, args[1], args[2], args[3])
    elif cmd == "rename" and len(args) == 3:
        out = rename(root, args[1], args[2])
    elif cmd == "move" and len(args) == 3:
        out = move(root, args[1], args[2])
    elif cmd == "trash" and len(args) == 2:
        out = trash(root, args[1])
    elif cmd == "search" and len(args) == 2:
        out = search(root, args[1])
    elif cmd == "add-item" and len(args) == 3:
        out = add_item(root, args[1], args[2])
    elif cmd == "add-note" and len(args) == 2:
        out = add_note(root, args[1], stdin_text())
    elif cmd == "watch":
        watch(root)
        return 0
    else:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    print(json.dumps(out, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except Refused as e:
        print(str(e), file=sys.stderr)
        sys.exit(1)
    except OSError as e:
        print(f"Notes couldn't do that: {e.strerror or e}.", file=sys.stderr)
        sys.exit(1)
    except KeyboardInterrupt:
        sys.exit(0)
