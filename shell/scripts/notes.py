#!/usr/bin/env python3
"""Notes' files (notes/shell.qml): every note is a Markdown file and every folder a real folder,
in your Notes folder (~/Documents/Notes unless you chose another). Notes asks this for everything it does
on disk, so nothing outside that folder is ever read, written or removed.

    notes.py ensure <root>                  make the folder (only you can open it) if it's missing
    notes.py tree <root>                    every folder and note, as JSON, folders first
    notes.py read <root> <note>             a note's text
    notes.py write <root> <note> [mtime]    save stdin as the note (atomically); with mtime, only if
                                            it hasn't changed since (exit 3 if it has)
    notes.py new <root> <folder> note|folder <title>      a new note or folder; prints its path
    notes.py rename <root> <path> <title>   prints the new path
    notes.py move <root> <path> <folder>    into another folder ("" is the top); prints the new path
    notes.py trash <root> <path>            to the Waste Basket (gio trash)
    notes.py search <root> <words>          notes whose title or text has them, as JSON
    notes.py watch <root>                   a line ("changed") whenever anything in it changes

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
            # (the time as text: in nanoseconds it's too big for QML's numbers, which rounded it,
            # and every save then looked like a change made elsewhere)
            out.append({"path": rel_of(root, n.path), "name": n.name[: -len(EXT)], "kind": "note", "depth": depth,
                        "mtime": str(st.st_mtime_ns), "size": st.st_size})

    walk(root, 0)
    return out


def read(root, rel):
    path = inside(root, rel)
    with open(path, encoding="utf-8", errors="replace") as f:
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
        with os.fdopen(fd, "w", encoding="utf-8") as f:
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
    elif kind == "note":
        path = free_name(folder, title, EXT)
        fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        os.fchmod(fd, 0o600)
        os.close(fd)
    else:
        raise Refused("Notes can make a note or a folder.")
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


# ---- Running it -------------------------------------------------------------------------------
def main(argv):
    if len(argv) < 2:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    cmd, args = argv[0], argv[1:]
    root = root_of(args[0])
    if cmd == "ensure":
        out = ensure(root)
    elif not os.path.isdir(root):
        raise Refused("Your Notes folder isn't there. Notes makes it again when it opens.")
    elif cmd == "tree":
        out = tree(root)
    elif cmd == "read" and len(args) == 2:
        sys.stdout.write(read(root, args[1]))
        return 0
    elif cmd == "write" and len(args) in (2, 3):
        out = write(root, args[1], sys.stdin.read(), args[2] if len(args) == 3 and args[2] != "" else None)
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
