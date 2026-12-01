#!/usr/bin/env python3
"""Make shell/data/tabler-icons.json: the name and search words of every icon in Slate's
bundled icon font (shell/fonts/tabler.ttf), for the icon picker (IconPicker.qml).

The font keeps no glyph names (95282f8 stripped them), so they come from the Tabler release
it was made from, 3.34.1: its stylesheet names each icon's codepoint, and its icons.json gives
each icon's tags. Joined to the font by codepoint: only icons the font really has are listed.
Both files are read as data (nothing downloaded is run) and are pinned by their checksums.

  tools/make-tabler-index.py            fetch, check and write the list
  tools/make-tabler-index.py --check    say whether the list matches the font (no fetching)
  tools/make-tabler-index.py --pin      print the checksums of the files there now

Output: a JSON list of [codepoint (hex), name, "tag tag …"], sorted by name.
"""
import hashlib
import json
import os
import re
import sys
import urllib.request

from fontTools.ttLib import TTFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FONT = os.path.join(ROOT, "shell", "fonts", "tabler.ttf")
OUT = os.path.join(ROOT, "shell", "data", "tabler-icons.json")
VERSION = "3.34.1"
SOURCES = {
    "css": ("https://cdn.jsdelivr.net/npm/@tabler/icons-webfont@%s/dist/tabler-icons.css" % VERSION,),
    "icons": ("https://cdn.jsdelivr.net/npm/@tabler/icons@%s/icons.json" % VERSION,),
}
# (pinned: a changed file at the same address is refused. --pin prints what's there now)
CSS_SHA256 = "0a204906953f5a8edf5ab713610f03d9e4d2bf7f426e9d7c6b523efc4ef38fee"
ICONS_SHA256 = "4c69e3b6c06b7b5c3588e761dd103c71b30e2207a8efdceeca5c8a15b998cfb8"


def font_codepoints():
    return set(TTFont(FONT).getBestCmap())


def fetch(url, want):
    with urllib.request.urlopen(url, timeout=60) as r:
        data = r.read()
    got = hashlib.sha256(data).hexdigest()
    if want and got != want:
        sys.exit("make-tabler-index: %s isn't the file it was pinned to (%s, expected %s)" % (url, got, want))
    return data, got


def build(css, icons):
    names = {int(c, 16): n for n, c in
             re.findall(r'\.ti-([a-z0-9-]+):before\s*\{\s*content:\s*"\\([0-9a-f]+)"', css)}
    tags = {name: " ".join(str(t) for t in (info.get("tags") or [])) for name, info in icons.items()}
    have = font_codepoints()
    rows = []
    for cp, name in names.items():
        if cp not in have:
            continue
        base = name[:-len("-filled")] if name.endswith("-filled") else name
        rows.append(["%x" % cp, name, tags.get(base, "")])
    rows.sort(key=lambda r: r[1])
    return rows


def main():
    if "--check" in sys.argv:
        rows = json.load(open(OUT))
        have = font_codepoints()
        missing = [r for r in rows if int(r[0], 16) not in have]
        print("%d icons, %d not in the font" % (len(rows), len(missing)))
        sys.exit(1 if missing else 0)
    pin = "--pin" in sys.argv
    css, css_sum = fetch(SOURCES["css"][0], "" if pin else CSS_SHA256)
    icons, icons_sum = fetch(SOURCES["icons"][0], "" if pin else ICONS_SHA256)
    if pin:
        print("CSS_SHA256 = %r\nICONS_SHA256 = %r" % (css_sum, icons_sum))
        return
    rows = build(css.decode("utf-8"), json.loads(icons))
    with open(OUT, "w") as f:
        f.write("[\n" + ",\n".join(json.dumps(r, separators=(",", ":")) for r in rows) + "\n]\n")
    print("%d icons written to %s" % (len(rows), os.path.relpath(OUT, ROOT)))


if __name__ == "__main__":
    main()
