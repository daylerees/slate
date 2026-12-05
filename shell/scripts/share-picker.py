#!/usr/bin/env python3
"""Slate's screen-sharing picker: what Hyprland's desktop portal (xdg-desktop-portal-hyprland)
runs when an app asks to share your screen, once Settings → Screenshots → Slate's screen-sharing
picker is on (that setting puts bin/slate-share-picker in the portal's xdph.conf: `setup` below).

  share-picker.py [--allow-token]    pick: asks the running Slate to show its picker
                                     (SharePicker.qml), waits, and prints the choice
  share-picker.py setup on <picker>  name <picker> in xdph.conf (one marked line), and restart
                                     the portal so it reads it
  share-picker.py setup off          take that line out again

The portal's side (XDPH 1.5): the windows and screens it offers are in XDPH_WINDOW_SHARING_LIST
(`<id>[HC>]<class>[HT>]<title>[HE>]<Hyprland address, decimal>[HA>]`, one after another) and
XDPH_OUTPUT_SHARING_LIST (`<length of name>:<name>:<x>:<y>:<w>:<h>;`). `--allow-token` means
"remember" starts ticked. The answer is one line on stdout:
`[SELECTION]<r if it may be remembered>/screen:<name>`, `…/window:<id>` or
`…/region:<screen>@<x>,<y>,<w>,<h>`; nothing printed is a cancel.

When Slate isn't running (Hyprland on its own, or Slate restarting), Hyprland's own picker is run
in its place, so sharing still works.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import time
import uuid

SLATE_DIR = os.environ.get("SLATE_DIR") or os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
IPC_TIMEOUT = 5
ANSWER_TIMEOUT = 300           # seconds: no answer by then is a cancel
MARK = "# Slate's screen-sharing picker (Settings → Screenshots). Slate takes this line out when it's off"
KEY = "screencopy:custom_picker_binary"


class NotRunning(Exception):
    pass


# ---- The portal's lists ----------------------------------------------------------------------

def windows(text):
    """XDPH_WINDOW_SHARING_LIST as [{id, cls, title, address}], address in hex as Hyprland
    writes it ("" when the portal didn't know it)."""
    out = []
    pattern = re.compile(r"(.*?)\[HC>\](.*?)\[HT>\](.*?)\[HE>\](.*?)\[HA>\]", re.S)
    for m in pattern.finditer(text or ""):
        wid, cls, title, addr = m.groups()
        if not wid.isdigit():
            continue
        try:
            address = "%x" % int(addr) if int(addr) else ""
        except ValueError:
            address = ""
        out.append({"id": int(wid), "cls": cls, "title": title, "address": address})
    return out


def screens(text):
    """XDPH_OUTPUT_SHARING_LIST as [{name, x, y, w, h}] (the name comes with its length, so it
    may hold anything)."""
    out, rest = [], text or ""
    while rest:
        n, _, rest = rest.partition(":")
        if not n.isdigit() or len(rest) < int(n):
            break
        name, rest = rest[:int(n)], rest[int(n):]
        if not rest.startswith(":"):
            break
        fields, _, rest = rest[1:].partition(";")
        nums = fields.split(":")
        try:
            x, y, w, h = (int(v) for v in nums)
        except ValueError:
            continue
        if w > 0 and h > 0:
            out.append({"name": name, "x": x, "y": y, "w": w, "h": h})
    return out


def selection(answer, offered):
    """Slate's answer as the line the portal reads, or "" for a cancel (or anything that isn't
    one of the choices offered). The answer: {"kind": "screen"|"window"|"region", "remember":
    bool, ...}."""
    try:
        a = json.loads(answer)
    except ValueError:
        return ""
    if not isinstance(a, dict):
        return ""
    flags = "r" if a.get("remember") is True else ""
    kind = a.get("kind")
    names = {s["name"] for s in offered["screens"]}
    if kind == "screen" and a.get("name") in names:
        return "[SELECTION]%s/screen:%s" % (flags, a["name"])
    if kind == "window" and a.get("id") in {w["id"] for w in offered["windows"]}:
        return "[SELECTION]%s/window:%d" % (flags, a["id"])
    if kind == "region" and a.get("name") in names:
        try:
            x, y, w, h = (int(a[k]) for k in ("x", "y", "w", "h"))
        except (KeyError, TypeError, ValueError):
            return ""
        if x >= 0 and y >= 0 and w > 0 and h > 0:
            return "[SELECTION]%s/region:%s@%d,%d,%d,%d" % (flags, a["name"], x, y, w, h)
    return ""


# ---- Asking Slate ----------------------------------------------------------------------------

def ipc(*args):
    cmd = os.environ.get("SLATE_COMMAND")
    words = [str(a) for a in args]
    argv = [cmd, "ipc", "call", *words] if cmd else ["qs", "-p", SLATE_DIR, "ipc", "call", *words]
    try:
        p = subprocess.run(argv, capture_output=True, text=True, timeout=IPC_TIMEOUT)
    except (OSError, subprocess.SubprocessError):
        raise NotRunning() from None
    out = p.stdout.rstrip("\n")
    # (qs ipc says so, and still exits 0, when the target or function isn't there: an older
    # Slate, or one still starting)
    if p.returncode != 0 or re.search(r"(Target|Function) not found|No running instances", out + p.stderr):
        raise NotRunning()
    return out


def pick(allow_token):
    offered = {"windows": windows(os.environ.get("XDPH_WINDOW_SHARING_LIST", "")),
               "screens": screens(os.environ.get("XDPH_OUTPUT_SHARING_LIST", ""))}
    qid = uuid.uuid4().hex[:16]
    spec = dict(offered, remember=bool(allow_token))
    ipc("share", "pick", qid, json.dumps(spec))
    until, waited = time.monotonic() + ANSWER_TIMEOUT, 0.0
    while True:
        try:
            a = ipc("share", "answer", qid)
        except NotRunning:              # Slate reloaded: the question went with it
            return ""
        if a not in ("", "waiting"):
            return selection(a, offered)
        if time.monotonic() > until:
            try:
                ipc("share", "withdraw", qid)
            except NotRunning:
                pass
            return ""
        pause = 0.1 if waited < 3 else 0.5
        time.sleep(pause)
        waited += pause


def hyprlands_own(argv):
    """Hyprland's own picker, in Slate's place (Slate isn't there to ask)."""
    own = shutil.which("hyprland-share-picker")
    if not own:
        return 1
    os.execv(own, [own, *argv])


# ---- Naming the picker in xdph.conf ----------------------------------------------------------

def conf_path():
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config")
    return os.path.join(base, "hypr", "xdph.conf")


def without_ours(text):
    """xdph.conf without Slate's two lines (the mark and the one after it)."""
    lines, out, skip = text.splitlines(keepends=True), [], False
    for line in lines:
        if skip:
            skip = False
            if line.strip().startswith(KEY):
                continue
        if line.strip() == MARK:
            skip = True
            continue
        out.append(line)
    return "".join(out)


def someone_elses(text):
    """A picker the file names that isn't Slate's (set by you, or another desktop's)."""
    for line in without_ours(text).splitlines():
        s = line.split("#", 1)[0].strip()
        if re.match(r"^(screencopy:)?custom_picker_binary\s*=", s):
            return True
    return False


def setup(on, picker=None):
    """0: done (or nothing to do); 3: the file already names a picker of its own, left alone."""
    path = conf_path()
    try:
        with open(path, encoding="utf-8") as fh:
            text = fh.read()
    except FileNotFoundError:
        text = None
    if on and text is not None and someone_elses(text):
        print("xdph.conf already names a screen-sharing picker of its own; Slate left it alone", file=sys.stderr)
        return 3
    if text is None and not on:
        return 0
    new = without_ours(text or "")
    if on:
        if new and not new.endswith("\n"):
            new += "\n"
        new += "%s\n%s = %s\n" % (MARK, KEY, picker)
    if new == (text or ""):
        return 0
    os.makedirs(os.path.dirname(path), exist_ok=True)
    if text is not None and not os.path.exists(path + ".bak-slate"):
        shutil.copy2(path, path + ".bak-slate")      # (once: what it was before Slate's first edit)
    tmp = path + ".tmp-slate"
    with open(tmp, "w", encoding="utf-8") as fh:
        fh.write(new)
    os.replace(tmp, path)
    restart_portal()
    return 0


def restart_portal():
    """The portal reads its file as it starts: started again (with systemd, only if it's running
    and not held stopped by Private Mode). Without systemd it's stopped, and D-Bus starts it again
    the next time an app asks."""
    quiet = {"stdout": subprocess.DEVNULL, "stderr": subprocess.DEVNULL, "timeout": 20, "check": False}
    try:
        if shutil.which("systemctl") and subprocess.run(["systemctl", "--user", "show-environment"], **quiet).returncode == 0:
            subprocess.run(["systemctl", "--user", "try-restart", "xdg-desktop-portal-hyprland.service"], **quiet)
        else:
            subprocess.run(["pkill", "-u", str(os.getuid()), "-f", r"^([^ ]*/)?\.?xdg-desktop-portal-hyprland(-wrapped)?( |$)"], **quiet)
    except (OSError, subprocess.SubprocessError):
        pass


def main(argv):
    if argv[:1] == ["setup"]:
        if argv[1:2] == ["on"] and len(argv) == 3:
            return setup(True, argv[2])
        if argv[1:2] == ["off"]:
            return setup(False)
        print(__doc__, file=sys.stderr)
        return 2
    allow = "--allow-token" in argv
    try:
        line = pick(allow)
    except NotRunning:
        return hyprlands_own(argv)
    if line:
        print(line, flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
