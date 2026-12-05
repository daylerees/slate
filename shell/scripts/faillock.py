#!/usr/bin/env python3
"""Wrong passwords before the lock and login screens make you wait, for Settings → Security
(pam_faillock: /etc/security/faillock.conf).

  faillock.py status                     {"deny", "interval", "unlock", "changed", "pam", "kind"}
                                         read as you, no password
  faillock.py set <deny> <interval> <unlock>
                                         change them (bin/slate-faillock, through slate-system
                                         --root: your password)
  faillock.py restore                    the file as it was before Slate changed it

kind: "ok" (Slate can change them), "nixos" (set in your configuration, security.pam) or "none"
(nothing on this computer uses pam_faillock, as on Debian and Ubuntu as they come: there's no
waiting to set). The numbers are pam_faillock's own defaults (3 tries in 15 minutes, then 10
minutes) where the file doesn't say, read as LockScreen.qml reads them. unlock 0 is "until an
administrator unlocks it", deny 0 "never".
"""
import glob
import json
import os
import re
import subprocess
import sys

DEFAULTS = {"deny": 3, "fail_interval": 900, "unlock_time": 600}
# (the tests: a scratch root instead of /, only in test mode)
ROOT = os.environ.get("SLATE_FAILLOCK_ROOT", "") if os.environ.get("SLATE_TEST") == "1" else ""
SLATE_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def at(path):
    return ROOT + path


def numbers(text):
    """deny, fail_interval and unlock_time from faillock.conf's text, as PAM would take them."""
    found = dict(DEFAULTS)
    for line in (text or "").splitlines():
        m = re.match(r"^(deny|fail_interval|unlock_time)\s*=\s*(\d{1,9}|never)$", line.split("#", 1)[0].strip())
        if not m:
            continue
        key, val = m.groups()
        if val == "never":
            if key == "unlock_time":
                found[key] = 0
        elif key != "fail_interval" or int(val) > 0:
            found[key] = int(val)
    return found


def uses_faillock():
    """Whether anything in /etc/pam.d asks pam_faillock (a line of its own, not a comment)."""
    for path in glob.glob(at("/etc/pam.d/*")):
        try:
            with open(path, encoding="utf-8", errors="replace") as fh:
                for line in fh:
                    if "pam_faillock" in line.split("#", 1)[0]:
                        return True
        except OSError:
            continue
    return False


def status():
    try:
        with open(at("/etc/security/faillock.conf"), encoding="utf-8", errors="replace") as fh:
            text = fh.read()
    except OSError:
        text = ""
    n = numbers(text)
    kind = "nixos" if os.path.exists(at("/etc/NIXOS")) else "ok" if uses_faillock() else "none"
    return {"deny": n["deny"], "interval": n["fail_interval"], "unlock": n["unlock_time"],
            "changed": os.path.exists(at("/etc/security/faillock.conf.slate-backup")), "pam": kind != "none",
            "kind": kind}


def root(*args):
    """bin/slate-faillock, as root (your password). Its exit code: 2 means it wouldn't take them."""
    return subprocess.run([os.path.join(SLATE_DIR, "bin", "slate-system"), "--root", "slate-faillock", *args],
                          check=False).returncode


def main(argv):
    if argv == ["status"]:
        print(json.dumps(status()))
        return 0
    if len(argv) == 4 and argv[0] == "set" and all(re.fullmatch(r"\d{1,6}", a) for a in argv[1:]):
        return root("set", *argv[1:])
    if argv == ["restore"]:
        return root("restore")
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
