#!/usr/bin/env python3
"""Render an app icon as a "phone app" tile for Slate's dock, launcher and bar.

Usage: appicon.py --tile <app-id-or-class> <out.png> <pixels> [--shape S] [--fill|--whole] [--theme T]
       appicon.py --tile-all <dir> <pixels> [--shape S] [--fill|--whole] [--theme T]   (every installed app)
       appicon.py --preview <dir> <pixels>   (one app in every shape and style, for Settings)
       appicon.py --colours <dir> <out.json> (each drawn icon's main colour, for tiles in it)
       appicon.py --tile-files <dir>/flathub <pixels>   (Slate Software: "<app id>\t<icon file>"
                  lines on stdin, each drawn from that picture into <id>.png in the style of
                  the folder above, unless it's there already; their colours in colours.json)

Settings → Icons → App icons:
  --shape  tile (default: a rounded square), squircle, circle, square, or original
           (the icon as the app ships it, with no tile)
  --fill   cut away theme drop shadows and empty margins, enlarge square icons a
           little so their own border is cropped, and grow other shapes to fill the tile on
           their main colour (for original: just trimmed and grown to fill the image)
  --whole  the whole icon, smaller, with nothing behind it: Slate draws the tile behind in
           the theme's colour (IconPlate.qml), so it follows the theme. Original: untouched.
           Slate's default (Settings → Icons → App icons) is tile with --whole
  --theme  the icon theme to draw from (Settings → Icons → Icon theme), then the themes it
           builds on, then the usual ones. Without it: the one GTK apps use
           (gtk-3.0/settings.ini). Slate keeps each theme's tiles in tiles/themes/<T>/<style>

Each tile is drawn at 4× and scaled down for smooth edges (render_tile). Slate caches the
tiles in ~/.cache/slate/tiles, a folder per style.
"""
import functools
import os
import subprocess
import sys
import tempfile

from PIL import Image, ImageDraw

# --- Look ---
ZOOM = 1.18          # --fill, square icons: size relative to the tile (>1 = their own border is cropped)
FILL = 1.0           # --fill, other shapes: longest side relative to the tile (see SHAPE_FILL)
INNER_FILL = (0x2A, 0x31, 0x3C, 255)   # the tile's colour behind an icon with no main colour
SS = 4               # supersampling for smooth edges

def data_dirs():
    """Where the desktop keeps shared data, most personal first: XDG_DATA_HOME, then
    XDG_DATA_DIRS (the standard: NixOS has nothing in /usr/share, and /usr/local/share
    counts everywhere), with Flatpak's exports: yours and everyone's, where Flatpak keeps them
    (FLATPAK_USER_DIR and FLATPAK_SYSTEM_DIR move them, for Flatpak too; the tests do)."""
    home = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
    user = os.environ.get("FLATPAK_USER_DIR") or os.path.join(home, "flatpak")
    system = os.environ.get("FLATPAK_SYSTEM_DIR") or "/var/lib/flatpak"
    out = [home, os.path.join(user, "exports", "share"), os.path.join(system, "exports", "share")]
    for d in (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":"):
        if d and d not in out:
            out.append(d)
    return out


APP_DIRS = [os.path.join(d, "applications") for d in data_dirs()]
ICON_BASES = [os.path.join(d, "icons") for d in data_dirs()]
# The usual themes, after the chosen one and those it builds on (see theme_chain)
THEMES = ["Papirus-Dark", "Papirus", "hicolor", "breeze-dark", "breeze", "Adwaita"]


def theme_index(theme):
    """A theme's index.theme, as {section: {key: value}}, from the first place it's installed
    (with that folder), or ({}, None)."""
    for base in ICON_BASES:
        path = os.path.join(base, theme, "index.theme")
        if os.path.isfile(path):
            out, section = {}, None
            try:
                with open(path, encoding="utf-8", errors="ignore") as fh:
                    for line in fh:
                        line = line.strip()
                        if line.startswith("[") and line.endswith("]"):
                            section = out.setdefault(line[1:-1], {})
                        elif section is not None and "=" in line:
                            k, v = line.split("=", 1)
                            section.setdefault(k.strip(), v.strip())
            except OSError:
                continue
            return out, os.path.join(base, theme)
    return {}, None


def gtk_icon_theme():
    """The icon theme GTK apps use (Settings → Icons → Icon theme sets it), or ""."""
    cfg = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
    try:
        with open(os.path.join(cfg, "gtk-3.0", "settings.ini"), encoding="utf-8") as fh:
            for line in fh:
                k, _, v = line.partition("=")
                if k.strip() == "gtk-icon-theme-name":
                    return v.strip()
    except OSError:
        pass
    return ""


def theme_chain(first):
    """The themes to look in, in order: the chosen one, every theme it builds on (Inherits,
    breadth first: Slate's folder-colour theme builds on your Papirus, Papirus on breeze and
    hicolor), then the usual ones."""
    out, todo = [], [first] if first else []
    while todo:
        t = todo.pop(0)
        if not t or t in out:
            continue
        out.append(t)
        idx, _ = theme_index(t)
        todo += [x.strip() for x in idx.get("Icon Theme", {}).get("Inherits", "").split(",")]
    return out + [t for t in THEMES if t not in out]


CHAIN = THEMES                 # (set in main: theme_chain of the theme asked for)


@functools.lru_cache(maxsize=None)
def app_dirs(theme):
    """Where a theme keeps its app icons, biggest first: the folders its index.theme lists
    for Applications (each theme lays them out its own way: 64x64/apps in Papirus,
    apps/48 in Breeze, scalable/apps in Adwaita), in every place it's installed. Themes
    with no index say nothing: the usual size/apps layout is tried for them."""
    idx, _ = theme_index(theme)
    head = idx.get("Icon Theme", {})
    names = [d.strip() for d in (head.get("Directories", "") + "," + head.get("ScaledDirectories", "")).split(",") if d.strip()]
    found = []
    for d in names:
        sec = idx.get(d, {})
        if sec.get("Context", "").lower() not in ("applications", "apps"):
            continue
        try:
            size = int(sec.get("Size", "0")) * int(sec.get("Scale", "1") or 1)
        except ValueError:
            size = 0
        if sec.get("Type", "").lower() == "scalable":
            size = max(size, 4096)
        found.append((size, d))
    rel = [d for _, d in sorted(found, key=lambda x: -x[0])] or [os.path.join(z, "apps") for z in SIZES]
    return [os.path.join(base, theme, r) for base in ICON_BASES for r in rel if os.path.isdir(os.path.join(base, theme, r))]
SIZES = ["scalable", "1024x1024", "512x512", "256x256", "128x128", "96x96", "64x64",
         "48x48", "32x32", "24x24", "22x22", "16x16"]


# Reverse-domain prefixes shared by many unrelated apps: an app ID starting with one of
# these is never matched to another app just by the prefix
SHARED_PREFIXES = {"org.gnome", "org.kde", "org.freedesktop", "org.gtk", "com.github", "io.github",
                   "com.gitlab", "io.gitlab", "org.gitlab", "net.sourceforge", "app.drey", "page.tesk",
                   "io.elementary", "com.system76", "org.mozilla", "com.belmoussaoui", "de.haeckerfelix"}


@functools.lru_cache(maxsize=None)
def desktop_files():
    """Every installed .desktop file, and the same by lower-case name (a later folder in
    APP_DIRS wins a name). Listed once per run: --tile-all looks up every app."""
    files = []
    for d in APP_DIRS:
        if os.path.isdir(d):
            files += [os.path.join(d, f) for f in os.listdir(d) if f.endswith(".desktop")]
    by_name = {os.path.basename(f)[:-8].lower(): f for f in files}
    return files, by_name


@functools.lru_cache(maxsize=None)
def wm_classes(path):
    """Every StartupWMClass= value in a .desktop file (any section), lower case."""
    found = set()
    try:
        with open(path, encoding="utf-8", errors="ignore") as fh:
            for line in fh:
                if line.lower().startswith("startupwmclass="):
                    found.add(line.split("=", 1)[1].strip().lower())
    except OSError:
        pass
    return frozenset(found)


def desktop_icon(cls):
    """Find the Icon= value from the app's .desktop file."""
    want = cls.lower()
    files, by_name = desktop_files()
    candidates = [by_name.get(want), by_name.get(want.split(".")[-1])]
    parts = want.split(".")
    if not any(candidates) and len(parts) >= 3 and ".".join(parts[:2]) not in SHARED_PREFIXES:
        # Same reverse-domain prefix, e.g. org.godotengine.Editor -> org.godotengine.Godot
        # (not for prefixes many unrelated apps share, like org.gnome or io.github)
        prefix = ".".join(parts[:2]) + "."
        candidates += [f for n, f in sorted(by_name.items()) if n.startswith(prefix)]
    if not any(candidates):
        candidates += [f for f in files if want in wm_classes(f)]   # match StartupWMClass
    for f in filter(None, candidates):
        icon = entry_value(f, "Icon")
        if icon:
            return icon
    return None


def entry_value(path, key):
    """Read a key from a .desktop file's [Desktop Entry] section (None if it isn't there)."""
    return entry_values(path).get(key)


@functools.lru_cache(maxsize=None)
def entry_values(path):
    """A .desktop file's [Desktop Entry] keys (the first of each), read once per run.

    Parsed by hand because some generated files (e.g. EmuDeck's) indent every
    line, which a standard INI parser misreads."""
    vals, section = {}, None
    try:
        with open(path, encoding="utf-8", errors="ignore") as fh:
            for line in fh:
                line = line.strip()
                if line.startswith("["):
                    section = line
                elif section == "[Desktop Entry]" and "=" in line:
                    k, v = line.split("=", 1)
                    vals.setdefault(k, v.strip())
    except OSError:
        pass
    return vals


@functools.lru_cache(maxsize=None)
def find_icon_file(name):
    """The icon file for an icon name, from the themes in CHAIN (in order), then pixmaps."""
    if os.path.isabs(name):
        if os.path.isfile(name):
            return name
        # Points at a file that isn't there (e.g. a theme that isn't installed):
        # look its name up in the themes instead
        name = os.path.splitext(os.path.basename(name))[0]
    for theme in CHAIN:
        for d in app_dirs(theme):
            for ext in ("svg", "png"):
                p = os.path.join(d, f"{name}.{ext}")
                if os.path.isfile(p):
                    return p
    for ext in ("svg", "png"):
        for d in data_dirs():
            p = os.path.join(d, "pixmaps", f"{name}.{ext}")
            if os.path.isfile(p):
                return p
    return None


def flat_svg(path):
    """Return the SVG with its faint black/white layers removed.

    Icon themes like Papirus add depth with extra layers: black at ~20% opacity for
    shadows and white at 10-20% for the highlight along the top edge. Real artwork
    uses solid colours, so anything black or white and at most 35% opaque goes."""
    import xml.etree.ElementTree as ET
    ET.register_namespace("", "http://www.w3.org/2000/svg")
    root = ET.parse(path).getroot()
    mono = ("#000", "#000000", "black", "#fff", "#ffffff", "white")

    def num(v):
        try:
            return float(v)
        except (TypeError, ValueError):
            return 1.0

    def faint(el):
        p = dict(el.attrib)
        for part in el.attrib.get("style", "").split(";"):
            if ":" in part:
                k, v = part.split(":", 1)
                p[k.strip()] = v.strip()
        op = num(p.get("opacity"))
        fill = p.get("fill", "#000000").lower()
        stroke = p.get("stroke", "none").lower()
        if fill != "none":
            return fill in mono and op * num(p.get("fill-opacity")) <= 0.35
        if stroke != "none":
            return stroke in mono and op * num(p.get("stroke-opacity")) <= 0.35
        return False

    for parent in root.iter():
        for child in list(parent):
            if child.tag.split("}")[-1] in ("path", "circle", "rect", "ellipse", "polygon") and faint(child):
                parent.remove(child)
    return ET.tostring(root)


def load_icon(path, px):
    if path.endswith(".svg"):
        try:
            data, src = flat_svg(path), "-"
        except Exception:  # unusual SVG: render it untouched
            data, src = None, path
        png = subprocess.run(["rsvg-convert", "-w", str(px), "-h", str(px), "-a", src],
                             input=data, capture_output=True, check=True).stdout
        from io import BytesIO
        img = Image.open(BytesIO(png)).convert("RGBA")
    else:
        img = Image.open(path).convert("RGBA")
    if max(img.size) > px:
        img.thumbnail((px, px), Image.LANCZOS)
    if max(img.size) < px:
        scale = px / max(img.size)
        img = img.resize((round(img.width * scale), round(img.height * scale)), Image.LANCZOS)
    return img


def pixels(img):
    # getdata() is deprecated in newer Pillow
    return img.get_flattened_data() if hasattr(img, "get_flattened_data") else img.getdata()


def remove_shadow(icon):
    """Drop the soft drop shadow many icon themes (e.g. Papirus) put under icons.

    The shadow is dark and mostly see-through (about 20% opaque); real artwork is
    either solid or brightly coloured, so it is left alone."""
    import numpy as np
    a = np.asarray(icon).copy()
    lum = 0.299 * a[..., 0] + 0.587 * a[..., 1] + 0.114 * a[..., 2]
    a[(a[..., 3] < 102) & (lum < 60), 3] = 0
    return Image.fromarray(a, "RGBA")


def trim(icon):
    """Cut away the transparent margin around the icon's artwork."""
    bbox = icon.getchannel("A").point(lambda a: 255 if a > 24 else 0).getbbox()
    return icon.crop(bbox) if bbox else icon


def is_square(icon):
    """True if the artwork already fills a square (e.g. a rounded-square app icon)."""
    w, h = icon.size
    if not (0.9 <= w / h <= 1.1):
        return False
    a = icon.getchannel("A").resize((64, 64))
    solid = sum(1 for v in pixels(a) if v > 200)
    return solid / (64 * 64) >= 0.88


def main_colour(icon):
    """Most common solid colour in the icon, used to fill around non-square shapes."""
    small = icon.resize((48, 48))
    counts = {}
    for r, g, b, a in pixels(small):
        if a > 200:
            key = (r // 16, g // 16, b // 16)
            counts[key] = counts.get(key, 0) + 1
    if not counts:
        return INNER_FILL
    r, g, b = max(counts, key=counts.get)
    return (r * 16 + 8, g * 16 + 8, b * 16 + 8, 255)


def accent_colour(icon):
    """The colour an icon reads as: its most common strong colour, so a white or dark outline
    doesn't win over the colour that fills it; for a mostly grey icon, its most common colour.
    Returns "#rrggbb", or "" for an empty image."""
    import colorsys
    small = icon.convert("RGBA").resize((48, 48))
    strong, every, opaque = {}, {}, 0
    for r, g, b, a in pixels(small):
        if a <= 200:
            continue
        opaque += 1
        h, l, s = colorsys.rgb_to_hls(r / 255, g / 255, b / 255)
        key = (r // 24, g // 24, b // 24)
        for counts in ([every, strong] if s > 0.3 and 0.15 < l < 0.85 else [every]):
            n, sr, sg, sb = counts.get(key, (0, 0, 0, 0))
            counts[key] = (n + 1, sr + r, sg + g, sb + b)
    if not opaque:
        return ""
    # Strong colours win when there's a fair amount of them (8% of the icon)
    pool = strong if sum(v[0] for v in strong.values()) >= opaque * 0.08 else every
    n, sr, sg, sb = max(pool.values(), key=lambda v: v[0])
    return "#%02x%02x%02x" % (sr // n, sg // n, sb // n)


def colours(tile_dir, out):
    """Write each drawn icon's colour (accent_colour) to out as JSON, by its file name. Icons
    already listed (and unchanged) are kept, so running it again only reads new ones."""
    import json
    try:
        with open(out) as f:
            known = json.load(f)
    except (OSError, ValueError):
        known = {}
    found = {}
    for f in sorted(os.listdir(tile_dir)):
        if not f.endswith(".png"):
            continue
        path = os.path.join(tile_dir, f)
        stamp = int(os.path.getmtime(path))
        name = f[:-4]
        old = known.get(name)
        if isinstance(old, dict) and old.get("t") == stamp:
            found[name] = old
            continue
        try:
            found[name] = {"c": accent_colour(Image.open(path)), "t": stamp}
        except Exception as e:  # one broken file shouldn't stop the rest
            print(f"{f}: {e}", file=sys.stderr)
    tmp = out + ".tmp"
    with open(tmp, "w") as f:
        json.dump(found, f, separators=(",", ":"))
    os.replace(tmp, out)


# Slate's own windows (Settings, Nova, Software, Notes): their icon is Slate's, in Slate's own
# folder, so it's never looked for in the icon themes (where only the person who installed
# Slate had a copy)
_ICONS = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "icon")
OWN_ICONS = {"slate-settings": os.path.join(_ICONS, "settings-512.png"),
             "slate-software": os.path.join(_ICONS, "software-512.png"),
             "slate-notes": os.path.join(_ICONS, "notes-512.png")}


def icon_for(cls):
    if not cls:
        return None
    if cls in OWN_ICONS and os.path.isfile(OWN_ICONS[cls]):
        return OWN_ICONS[cls]
    name = desktop_icon(cls) or cls
    return find_icon_file(name) or find_icon_file(cls.lower()) \
        or find_icon_file(cls.split(".")[-1].lower())


TILE_RADIUS = 0.225  # tile (rounded square): corner radius as a share of the tile size
SHAPES = ("tile", "squircle", "circle", "square", "original")
# How much of the tile other shapes grow to when filling it: less for round shapes, whose
# edges cut further in
SHAPE_FILL = {"tile": 1.0, "squircle": 0.94, "circle": 0.84, "square": 1.0}
WHOLE_SIZE = 0.72    # --whole: the icon's size within its tile (the tile itself is drawn by Slate)


@functools.lru_cache(maxsize=None)
def shape_mask(S, shape):
    """The tile's outline, white on black, S×S. Made once per size and shape (only ever used
    as a mask, never changed)."""
    m = Image.new("L", (S, S), 0)
    d = ImageDraw.Draw(m)
    box = (0, 0, S - 1, S - 1)
    if shape == "circle":
        d.ellipse(box, fill=255)
    elif shape == "square":
        d.rectangle(box, fill=255)
    elif shape == "squircle":
        # Superellipse |x|^n + |y|^n = 1: rounder corners than a rounded square, no flat-to-curve join
        import math
        n, r, c, pts = 4.5, (S - 1) / 2, (S - 1) / 2, []
        for i in range(720):
            t = 2 * math.pi * i / 720
            ct, st = math.cos(t), math.sin(t)
            pts.append((c + r * math.copysign(abs(ct) ** (2 / n), ct), c + r * math.copysign(abs(st) ** (2 / n), st)))
        d.polygon(pts, fill=255)
    else:
        d.rounded_rectangle(box, radius=TILE_RADIUS * S, fill=255)
    return m


def scaled(icon, target):
    scale = target / max(icon.size)
    return icon.resize((max(1, round(icon.width * scale)), max(1, round(icon.height * scale))), Image.LANCZOS)


def render_tile(icon_path, px, shape="tile", fill=True):
    """The app's tile, filling the whole image (dock, launcher, switcher, bar)."""
    S = px * SS
    out = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    if shape == "original":
        # No tile: the icon itself, trimmed and grown to fill (--fill) or as it comes
        if icon_path:
            icon = load_icon(icon_path, S)
            if fill:
                icon = scaled(trim(remove_shadow(icon)), S)
            out.alpha_composite(icon, ((S - icon.width) // 2, (S - icon.height) // 2))
        return out.resize((px, px), Image.LANCZOS)
    tile = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    # (whole icons: Slate draws the tile behind, in the theme's colour, even with no icon found)
    background = INNER_FILL if fill else None
    icon = None
    if icon_path:
        if fill:
            icon = trim(remove_shadow(load_icon(icon_path, px * 2)))
            if is_square(icon):
                icon = scaled(icon, S * ZOOM)          # crop its own border
            else:
                background = main_colour(icon)
                icon = scaled(icon, S * SHAPE_FILL.get(shape, FILL))
        else:
            icon = scaled(trim(load_icon(icon_path, px * 2)), S * WHOLE_SIZE)
    if background:
        ImageDraw.Draw(tile).rectangle((0, 0, S - 1, S - 1), fill=background)
    if icon:
        tile.alpha_composite(icon, ((S - icon.width) // 2, (S - icon.height) // 2))
    out.paste(tile, (0, 0), shape_mask(S, shape))
    return out.resize((px, px), Image.LANCZOS)


def tile_main(app, out, px, shape="tile", fill=True):
    icon = icon_for(app)
    img = render_tile(icon, px, shape, fill)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(out), suffix=".tmp")
    os.close(fd)
    img.save(tmp, format="PNG")
    os.replace(tmp, out)
    # Drawn without its icon (not installed yet, or put somewhere shared later on): marked, so
    # the next --tile-all tries again rather than keeping the placeholder for good
    mark = out + ".placeholder"
    if icon:
        if os.path.exists(mark):
            os.remove(mark)
    else:
        open(mark, "w").close()


def tile_all(out_dir, px, shape="tile", fill=True):
    """Draw a tile for every installed app that doesn't have one yet, or has only a placeholder
    (drawn before its icon could be found)."""
    seen = set()
    for d in APP_DIRS:
        if not os.path.isdir(d):
            continue
        for f in sorted(os.listdir(d)):
            if not f.endswith(".desktop"):
                continue
            app = f[:-8]
            if app in seen:
                continue
            seen.add(app)
            safe = "".join(c if (c.isascii() and c.isalnum()) or c in "._-" else "_" for c in app)
            out = os.path.join(out_dir, safe + ".png")
            # (Slate's own are drawn every time: one or two, and a tile drawn before this knew
            # where to find them stays right from then on)
            if os.path.isfile(out) and not os.path.exists(out + ".placeholder") and app not in OWN_ICONS:
                continue
            try:
                tile_main(app, out, px, shape, fill)
            except Exception as e:  # one broken icon shouldn't stop the rest
                print(f"{app}: {e}", file=sys.stderr)


PREVIEW_APPS = ["firefox", "org.mozilla.firefox", "chromium", "google-chrome", "kitty",
                "org.gnome.Nautilus", "org.kde.dolphin", "steam", "spotify-launcher"]


def preview(out_dir, px):
    """One installed app drawn in every shape, filled and whole: <shape>-fill.png, <shape>-whole.png,
    and its main colour (accent_colour) in colour.txt."""
    path = next((p for p in (icon_for(a) for a in PREVIEW_APPS) if p), None)
    os.makedirs(out_dir, exist_ok=True)
    for shape in SHAPES:
        for fill in (True, False):
            img = render_tile(path, px, shape, fill)
            img.save(os.path.join(out_dir, f"{shape}-{'fill' if fill else 'whole'}.png"), format="PNG")
    # Its colour, for the preview of Tiles in the icon's colour
    with open(os.path.join(out_dir, "colour.txt"), "w") as f:
        f.write(accent_colour(render_tile(path, px, "original", False)) + "\n")


def style(args):
    """--shape S and --fill / --whole, from the end of the command line."""
    shape, fill = "tile", True
    if "--shape" in args:
        i = args.index("--shape")
        if i + 1 < len(args) and args[i + 1] in SHAPES:
            shape = args[i + 1]
    if "--whole" in args:
        fill = False
    return shape, fill


def tile_files(out_dir, px, lines):
    """Slate Software's icons for apps not installed yet (no desktop entry or theme icon to go
    by): each drawn from the picture Flathub's catalog has for it, in the style of the tiles
    folder out_dir sits in (tiles/<style>/flathub), as the dock draws installed apps."""
    import re
    shape, fill = style_of_folder(os.path.dirname(os.path.normpath(out_dir))) or ("tile", True)
    os.makedirs(out_dir, exist_ok=True)
    for line in lines:
        app, _, icon = line.rstrip("\n").partition("\t")
        if not re.fullmatch(r"[A-Za-z0-9._-]+", app) or not os.path.isfile(icon):
            continue
        out = os.path.join(out_dir, app + ".png")
        if os.path.exists(out):
            continue
        try:
            img = render_tile(icon, px, shape, fill)
            fd, tmp = tempfile.mkstemp(dir=out_dir, suffix=".tmp")
            os.close(fd)
            img.save(tmp, format="PNG")
            os.replace(tmp, out)
        except Exception as e:  # one broken picture shouldn't stop the rest
            print(f"{app}: {e}", file=sys.stderr)
    # Their colours, as --colours notes the dock's (for tiles in each icon's colour)
    colours(out_dir, os.path.join(out_dir, "colours.json"))


def style_of_folder(folder):
    """Slate keeps each style's icons in its own folder (tiles/<shape>[-whole], or tiles itself
    for the default), so a folder's name says which style belongs in it. That wins over the
    command line, so a drawing started a moment before a style change can never put icons of
    the old style in the new style's folder."""
    name = os.path.basename(os.path.normpath(folder))
    whole = name.endswith("-whole")
    shape = name[:-len("-whole")] if whole else name
    if shape in SHAPES:
        return shape, not whole
    if name == "tiles":
        return "tile", True
    return None


def theme_of_folder(folder):
    """The icon theme a tiles folder is for (tiles/themes/<theme>/<style>), or None."""
    parts = os.path.normpath(folder).split(os.sep)
    if len(parts) >= 3 and parts[-3] == "themes":
        return parts[-2]
    return None


def theme_arg(args):
    """--theme T from the command line, or None."""
    if "--theme" in args:
        i = args.index("--theme")
        if i + 1 < len(args):
            return args[i + 1]
    return None


def main():
    global CHAIN
    args = sys.argv[1:]
    shape, fill = style(args)
    # The theme to draw from: the tiles folder's (as for the style), else --theme, else GTK's
    folder = args[1] if len(args) >= 2 and args[0] == "--tile-all" else os.path.dirname(args[2]) if len(args) >= 3 and args[0] == "--tile" else ""
    CHAIN = theme_chain((theme_of_folder(folder) if folder else None) or theme_arg(args) or gtk_icon_theme())
    if len(args) >= 3 and args[0] == "--preview":
        preview(args[1], int(args[2]))
        return
    if len(args) >= 3 and args[0] == "--colours":
        colours(args[1], args[2])
        return
    if len(args) >= 3 and args[0] == "--tile-all":
        shape, fill = style_of_folder(args[1]) or (shape, fill)
        tile_all(args[1], int(args[2]), shape, fill)
        return
    if len(args) >= 3 and args[0] == "--tile-files":
        tile_files(args[1], int(args[2]), sys.stdin)
        return
    if len(args) >= 4 and args[0] == "--tile":
        shape, fill = style_of_folder(os.path.dirname(args[2])) or (shape, fill)
        tile_main(args[1], args[2], int(args[3]), shape, fill)
        return
    sys.exit(__doc__)

if __name__ == "__main__":
    main()
