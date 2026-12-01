"""data/tabler-icons.json (the icon picker's names, tools/make-tabler-index.py) joined to the font
it names: every icon it lists is one the bundled font really draws, so nothing offered shows as a
blank box."""
import json
import re
import struct

import slate
from slate import Case


def font_codepoints(path):
    """The characters a TrueType font maps, read from its cmap (formats 4 and 12)."""
    data = open(path, "rb").read()
    tables = {}
    for i in range(struct.unpack(">H", data[4:6])[0]):
        tag, _, offset, _ = struct.unpack(">4sIII", data[12 + 16 * i:28 + 16 * i])
        tables[tag] = offset
    cmap = tables[b"cmap"]
    have = set()
    for i in range(struct.unpack(">H", data[cmap + 2:cmap + 4])[0]):
        _, _, sub = struct.unpack(">HHI", data[cmap + 4 + 8 * i:cmap + 12 + 8 * i])
        at = cmap + sub
        fmt = struct.unpack(">H", data[at:at + 2])[0]
        if fmt == 12:
            groups = struct.unpack(">I", data[at + 12:at + 16])[0]
            for g in range(groups):
                start, end, _ = struct.unpack(">III", data[at + 16 + 12 * g:at + 28 + 12 * g])
                have.update(range(start, end + 1))
        elif fmt == 4:
            segs = struct.unpack(">H", data[at + 6:at + 8])[0] // 2
            ends = struct.unpack(">%dH" % segs, data[at + 14:at + 14 + 2 * segs])
            starts = struct.unpack(">%dH" % segs, data[at + 16 + 2 * segs:at + 16 + 4 * segs])
            for s, e in zip(starts, ends):
                if s != 0xFFFF:
                    have.update(range(s, e + 1))
    return have


class TablerIcons(Case):
    def test_every_named_icon_is_in_the_font(self):
        rows = json.loads(slate.read("shell", "data", "tabler-icons.json"))
        have = font_codepoints(slate.path("shell", "fonts", "tabler.ttf"))
        self.assertGreater(len(rows), 5000)
        missing = [r for r in rows if int(r[0], 16) not in have]
        self.assertEqual(missing, [], "names for icons the font doesn't have")
        names = [r[1] for r in rows]
        self.assertEqual(len(names), len(set(names)), "a name listed twice")
        self.assertTrue(all(re.fullmatch(r"[0-9a-f]{4,5}", r[0]) and re.fullmatch(r"[a-z0-9-]+", r[1]) for r in rows))
        # (search words: what someone would type, not just the name)
        self.assertIn("cog", dict((r[1], r[2]) for r in rows)["settings"])
