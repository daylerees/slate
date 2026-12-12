"""The scenes the visual tier screenshots. Each is a few IPC calls that put Slate in a state,
a check (on the "test" IPC's state) that it's there, and what to undo afterwards.

    "name": {
        "settings": {key: value},        # set first (put back afterwards)
        "do": [(target, function, *args), …],    # or ("!command", *args), run in the session,
                                         # or ("&command", *args), left running in the session
                                         # until the scene ends (see "undo"),
                                         # or lambda st: … to wait for something between steps
        "wait": lambda st: …,            # true once the scene is on screen
        "settle": seconds,               # extra time for images and loaders (default 0.8)
        "undo": [(target, function, *args), …],  # and "!command"s; then the "&" commands are
                                         # stopped, then its lambda st: … waits (what they showed gone)
        "mask": [(x, y, w, h), …],       # parts that change by themselves, left out of the comparison
    }

Approved screenshots are tests/visual/baselines/<name>.png, made in the container only
(tests/run --update-baselines [name…]).
"""
import json
import os
import re
import sys

import slate

PANELS = ["control", "spaces", "notifications", "session", "volume", "wifi", "clipboard", "screenshot",
          "keyboard", "bluetooth", "battery", "gamemode", "calendar", "windowmode"]
SHOW_ALL = {k: "true" for k in ("barShowSpaces", "barShowNotifications", "barShowPower", "barShowVolume", "barShowWifi",
                                "barShowClipboard", "barShowScreenshot", "barShowKeyboard", "barShowBluetooth",
                                "barShowBattery", "barShowGameMode")}


def settings_pages():
    src = slate.read("shell", "SettingsIndex.qml")
    block = src.split("readonly property var pages:")[1].split("\n    ]")[0]
    return re.findall(r"\{\s*id:\s*\"(\w+)\"", block)


# Glass as the Glass switch drew it, before the sliders decided: Appearance's Opacity at 50% with
# the sheen, and each part's own opacity as it was (Settings → Appearance → Glass, and each
# part's page). The pictures taken with the switch stay right with these
_GLASS = {"glassOpacity": "0.5", "glassGloss": "1", "barGloss": "1", "dockGloss": "1", "barOpacity": "0.75", "barPanelOpacity": "0.8", "dockOpacity": "0.6",
          "launcherOpacity": "0.75", "assistantOpacity": "0.75", "notificationOpacity": "0.8", "notificationHoverOpacity": "0.8"}
_GLASS_PARTS = {k: v for k, v in _GLASS.items() if k != "glassOpacity"}

SCENES = {
    "desktop": {"wait": lambda st: st["popout"] == ""},
    "desktop-light": {"settings": {"themeMode": "light", "lightMode": "true"}, "wait": lambda st: True, "settle": 1.5},
    "desktop-glass": {"settings": dict(_GLASS), "wait": lambda st: True, "settle": 1.5},
    "bar-every-button": {"settings": SHOW_ALL, "wait": lambda st: True, "settle": 1.2},

    "launcher": {"do": [("launcher", "open")], "wait": lambda st: st["launcher"]["open"],
                 "undo": [("launcher", "close")]},
    "launcher-grid": {"settings": {"launcherLayout": "grid"}, "do": [("launcher", "open")],
                      "wait": lambda st: st["launcher"]["open"], "undo": [("launcher", "close")]},
    "launcher-search": {"do": [("launcher", "open"), ("launcher", "search", "foot")],
                        "wait": lambda st: st["launcher"]["query"] == "foot", "undo": [("launcher", "close")]},
    "picker-clipboard": {"do": [("picker", "clipboard")], "wait": lambda st: st["picker"]["open"],
                         "undo": [("picker", "close")]},
    "picker-emoji": {"do": [("picker", "emoji")], "wait": lambda st: st["picker"]["open"], "settle": 1.5,
                     "undo": [("picker", "close")]},
    # (light mode: the backdrop is the theme's own light base, the labels dark on it)
    "overview-light": {"settings": {"themeMode": "light", "lightMode": "true"}, "do": [("overview", "open")],
                       "wait": lambda st: st["overview"]["open"], "settle": 1.2, "undo": [("overview", "close")]},
    "overview": {"do": [("overview", "open")], "wait": lambda st: st["overview"]["open"],
                 "undo": [("overview", "close")]},
    "lock-preview": {"do": [("lock", "preview", "lock")], "wait": lambda st: st["lock"]["previewing"], "settle": 1.5,
                     "undo": [("lock", "closePreview")]},
    "login-preview": {"do": [("lock", "preview", "login")], "wait": lambda st: st["lock"]["previewing"], "settle": 1.5,
                      "undo": [("lock", "closePreview")]},
    # Caps Lock on: the warning sits as close under the password as the frame's own edge
    "lock-preview-caps": {"do": [("lock", "preview", "lock"), ("lock", "previewCaps", "true")],
                          "wait": lambda st: st["lock"]["previewing"], "settle": 1.5, "undo": [("lock", "closePreview")]},
    "login-preview-caps": {"do": [("lock", "preview", "login"), ("lock", "previewCaps", "true")],
                           "wait": lambda st: st["lock"]["previewing"], "settle": 1.5, "undo": [("lock", "closePreview")]},
    # More than one person on the computer: who's logging in, bottom left beside the session, and
    # its list open
    **{name: {"do": [("lock", "preview", "login"), ("lock", "previewPeople", "alex:Alex Morgan;sam:Sam Lee;robin:Robin Park")]
                  + ([("lock", "previewMenu", "person")] if open_ else []),
              "wait": lambda st: st["lock"]["previewing"] and st["lock"]["previewPeople"] == 3, "settle": 1.5,
              "undo": [("lock", "closePreview")]}
       for name, open_ in (("login-preview-people", False), ("login-preview-people-menu", True))},
    "power-confirm": {"do": [("power", "confirm", "logout")], "wait": lambda st: st["power"]["open"],
                      "undo": [("power", "cancel")]},
    "polkit": {"do": [("polkit", "preview")], "wait": lambda st: st["polkit"]["open"], "undo": [("polkit", "close")]},
    # Hyprland's own questions in Slate's window (HyprDialogs.qml), as its stand-in for
    # hyprland-dialog asks them: an app not responding, and a permission
    "hypr-not-responding": {"do": [("hyprdialog", "ask", "scene", json.dumps({"kind": "notResponding", "app": "Inbox"}))],
                            "wait": lambda st: st["power"]["open"], "undo": [("power", "cancel")]},
    "hypr-permission": {"do": [("hyprdialog", "ask", "scene", json.dumps({
                            "kind": "permission",
                            "text": "An application /usr/bin/obs is trying to capture your screen.\n\nDo you want to allow it to?"}))],
                        "wait": lambda st: st["power"]["open"], "undo": [("power", "cancel")]},
    # Bluetooth's pairing questions (BluetoothPairing.qml), as bt-agent.py asks them: a code to check
    "bt-pair-confirm": {"do": [("btpair", "ask", "scene", json.dumps({"kind": "confirm", "device": "Keychron K2", "code": "123456"}))],
                        "wait": lambda st: st["power"]["open"], "undo": [("power", "cancel")]},
    # A network's login (NetworkLogin.qml), as nm-agent.py asks for it: work Wi-Fi's password
    "network-login": {"do": [("netlogin", "ask", "scene", json.dumps({"kind": "work", "field": "password", "network": "eduroam", "again": False})),
                             ("test", "type", "correct horse")],
                      "wait": lambda st: st["power"]["open"], "undo": [("power", "cancel")]},
    # Slate's screen-sharing picker (SharePicker.qml), as the portal's helper asks for it: the
    # test screen, two windows that aren't open (their tiles) and an area; remember on
    "share-picker": {"do": [("share", "pick", "scene", json.dumps({
                         "screens": [{"name": "TEST", "x": 0, "y": 0, "w": 1440, "h": 900}],
                         "windows": [{"id": 1, "cls": "org.gnome.Nautilus", "title": "Home", "address": ""},
                                     {"id": 2, "cls": "firefox", "title": "A page about lighthouses", "address": ""}],
                         "remember": True}))],
                     "wait": lambda st: st["share"]["shown"], "settle": 0.8, "undo": [("share", "withdraw", "scene")]},
    "screensaver": {"settings": {"screensaverStyle": "clock"}, "do": [("screensaver", "start")],
                    "wait": lambda st: st["screensaver"]["open"], "settle": 1.5, "undo": [("screensaver", "stop")]},
    "welcome": {"do": [("welcome", "open")], "wait": lambda st: st["welcome"]["open"], "settle": 1.2,
                "undo": [("welcome", "close")]},
    # The cover Slate fades in from at login, with the logo (always dark, even in light mode)
    "fade-in": {"do": [("test", "fadeIn")], "wait": lambda st: st["fadeIn"]["open"], "settle": 2.0,
                "undo": [("test", "fadeInClose")]},
    "fade-in-light": {"settings": {"themeMode": "light", "lightMode": "true"}, "do": [("test", "fadeIn")],
                      "wait": lambda st: st["fadeIn"]["open"], "settle": 2.0, "undo": [("test", "fadeInClose")]},
    # The overview's other layouts (Settings → Workspaces → Moving between workspaces)
    **{f"overview-{m}": {"settings": {"overviewMoveAnimation": m}, "do": [("overview", "open")],
                         "wait": lambda st: st["overview"]["open"], "settle": 1.2, "undo": [("overview", "close")]}
       for m in ("wheel", "tilt", "orbit", "deck", "fan", "grid")},
    "dock-menu": {"do": [("dock", "menu", "foot")], "wait": lambda st: st["dock"]["menu"] == "foot",
                  "undo": [("dock", "closeMenu")]},
    # The launcher button's right-click: Settings, then some of its pages
    "dock-menu-launcher": {"do": [("dock", "launcherMenu")], "wait": lambda st: st["dock"]["menu"] != "",
                           "settle": 0.8, "undo": [("dock", "closeMenu")]},
    # An app's menu straight after the Downloads grid: the same as on its own (the grid's room
    # stayed, as an empty band above the items)
    "dock-menu-after-grid": {"do": [("dock", "downloads"), ("!sleep", "1"), ("dock", "closeMenu"), ("!sleep", "1"), ("dock", "menu", "foot")],
                             "wait": lambda st: st["dock"]["menu"] == "foot", "undo": [("dock", "closeMenu")]},
    # Downloads with more than its three rows, scrolled partway: the shades at the top and the
    # bottom, saying there's more either way
    "dock-downloads-scrolled": {
        "do": [("!sh", "-c", 'mkdir -p "$HOME/Downloads" && for i in $(seq -w 1 20); do head -c 1024 /dev/zero > "$HOME/Downloads/file-$i.bin"; '
                               'touch -d "2026-01-0${i#0} 09:00" "$HOME/Downloads/file-$i.bin" 2>/dev/null || touch -d "2026-01-05 09:${i}" "$HOME/Downloads/file-$i.bin"; done'),
               ("!sleep", "1.5"), ("dock", "downloads"), ("!sleep", "1"), ("test", "dockGridScroll", "60")],
        "wait": lambda st: st["dock"]["menu"] == "other", "settle": 1.2,
        "undo": [("dock", "closeMenu"), ("!sh", "-c", 'rm -f "$HOME"/Downloads/file-*.bin')]},
    "dock-downloads": {"do": [("dock", "downloads")], "wait": lambda st: st["dock"]["menu"] == "other",
                       "undo": [("dock", "closeMenu")]},
}


# The dock too full for its room (test dockRoom), so apps go into More: windows opened on a
# workspace out of sight (their contents vary), closed again after
def _more_there(n):
    return lambda st: sum(1 for x in st["dock"]["slots"] if x.get("key", "").startswith("slate-more-")) \
        + sum(1 for k in st["dock"]["more"] if k.startswith("slate-more-")) == n


def _more_open(n):
    # (one at a time, each on the dock before the next: opened together, they came in any order)
    steps = []
    for i in range(1, n + 1):
        steps.append(("!hyprctl", "dispatch", 'function() hl.exec_cmd("foot --app-id slate-more-%d", { workspace = "9 silent" }) end' % i))
        steps.append(_more_there(i))
    return steps


_MORE_CLOSE = [("test", "dockRoom", 0), ("dock", "closeMenu"),
               ("!sh", "-c", "hyprctl clients -j | jq -r '.[] | select(.class | startswith(\"slate-more-\")) | .address' | "
                             "while read -r a; do hyprctl dispatch \"function() hl.dispatch(hl.dsp.window.close({ window = [=[address:$a]=] })) end\"; done; "
                             "for i in $(seq 50); do hyprctl clients -j | grep -q slate-more- || exit 0; sleep 0.1; done")]
# (with the dock held to 360 px, three of the five go in More: waiting for "some" pictured it
# part way, with whatever came before deciding how far)
_MORE_AT_360 = 3
SCENES["dock-more"] = {"do": _more_open(5) + [("test", "dockRoom", 360)],
                       "wait": lambda st: _more_there(5)(st) and len(st["dock"]["more"]) == _MORE_AT_360, "settle": 1.2,
                       "undo": _MORE_CLOSE}
SCENES["dock-more-open"] = {"do": _more_open(5) + [("test", "dockRoom", 360),
                                                   lambda st: _more_there(5)(st) and len(st["dock"]["more"]) == _MORE_AT_360, ("dock", "more")],
                            "wait": lambda st: st["dock"]["menu"] == "more", "settle": 1.2, "undo": _MORE_CLOSE}
# More than twelve in More: three rows, and the shadow at the bottom saying there's more. All
# fourteen in More, with no room on the dock for any (at 200 px one still fitted in a fresh
# session, and the picture depended on which scenes had come before)
def _all_in_more(n):
    return lambda st: _more_there(n)(st) and sum(1 for k in st["dock"]["more"] if k.startswith("slate-more-")) == n


SCENES["dock-more-many"] = {"do": _more_open(14) + [("test", "dockRoom", 150), _all_in_more(14), ("dock", "more")],
                            "wait": lambda st: st["dock"]["menu"] == "more", "settle": 1.2, "undo": _MORE_CLOSE}
# Scrolled partway (half a row): the shades at both ends, the scrollbar beside the cells
SCENES["dock-more-scrolled"] = {"do": _more_open(14) + [("test", "dockRoom", 150), _all_in_more(14), ("dock", "more"),
                                                       lambda st: st["dock"]["moreOpen"] and st["dock"]["grid"], ("test", "dockGridScroll", 46)],
                                "wait": lambda st: st["dock"]["grid"] and st["dock"]["grid"]["y"] == 46, "settle": 1.2, "undo": _MORE_CLOSE}


# An app with more windows than its previews show: as many cards as fit (five at most), then
# "+N" for the rest. Nine windows, on a workspace out of sight, closed again after
_MANY = "slate-many-windows"


def _many_there(n):
    return lambda st: any(x.get("key") == _MANY and x.get("windows") == n for x in st["dock"]["slots"])


def _many_open(n):
    steps = []
    for i in range(1, n + 1):
        steps.append(("!hyprctl", "dispatch", 'function() hl.exec_cmd("foot --app-id %s", { workspace = "9 silent" }) end' % _MANY))
        steps.append(_many_there(i))
    return steps


_MANY_CLOSE = [("dock", "closePreview"),
               ("!sh", "-c", "hyprctl clients -j | jq -r '.[] | select(.class == \"%s\") | .address' | "
                             "while read -r a; do hyprctl dispatch \"function() hl.dispatch(hl.dsp.window.close({ window = [=[address:$a]=] })) end\"; done; "
                             "for i in $(seq 50); do hyprctl clients -j | grep -q %s || exit 0; sleep 0.1; done" % (_MANY, _MANY))]
_PREVIEWS = {"settings": {"dockPreviews": "true"},
             "do": _many_open(9) + [("dock", "preview", _MANY)],
             # (nine windows, five pictured: the other four on the "+4" card)
             "wait": lambda st: st["dock"]["previews"] and st["dock"]["previews"]["more"] == 4, "settle": 1.5,
             "undo": _MANY_CLOSE,
             # (the five windows' live pictures: what the terminals have drawn by then varies;
             # their captions and the "+N" card stay in)
             "mask": [(108, 645, 1128, 133)]}
SCENES["dock-previews-many"] = dict(_PREVIEWS)
SCENES["dock-previews-many-light"] = dict(_PREVIEWS, settings={"dockPreviews": "true", "themeMode": "light", "lightMode": "true"}, settle=2)
SCENES["dock-previews-many-glass"] = dict(_PREVIEWS, settings={"dockPreviews": "true", **_GLASS}, settle=5)
# Game mode: titles and the app's icon, no live pictures, "+N" as the last row
SCENES["dock-previews-many-game"] = dict(_PREVIEWS, settings={"dockPreviews": "true", "gameMode": "true"}, settle=2, mask=[],
                                         wait=lambda st: st["dock"]["previews"] and st["dock"]["previews"]["mode"] == "titles"
                                         and st["dock"]["previews"]["more"] > 0)

for _p in PANELS:
    SCENES[f"panel-{_p}"] = {
        "settings": SHOW_ALL,
        "do": [("bar", "panel", _p)], "wait": (lambda p: lambda st: st["popout"] == p)(_p), "settle": 1.0,
        "undo": [("popout", "close")],
    }
# The timers (Settings → Timers): the drink reminder a third of the way through its wait, the focus
# timer part-way through a round (moved on with testAhead, then paused so the picture holds still)
_TIMERS = {"drinkReminder": "true", "focusTimer": "true", "dockShowDrink": "true", "dockShowFocus": "true"}
_TIMERS_DO = [("timers", "focus", "start"), ("timers", "testAhead", "900"), ("timers", "focus", "pause")]
SCENES["panel-drink"] = {"settings": _TIMERS, "do": _TIMERS_DO + [("bar", "panel", "drink")],
                         "wait": lambda st: st["popout"] == "drink", "settle": 1.0,
                         "undo": [("popout", "close"), ("timers", "focus", "reset")]}
SCENES["panel-focus"] = {"settings": _TIMERS, "do": _TIMERS_DO + [("bar", "panel", "focus")],
                         "wait": lambda st: st["popout"] == "focus", "settle": 1.0,
                         "undo": [("popout", "close"), ("timers", "focus", "reset")]}
SCENES["dock-timers"] = {"settings": _TIMERS, "do": _TIMERS_DO,
                         "wait": lambda st: {"drink", "focus"} <= {s["kind"] for s in st["dock"]["slots"]}, "settle": 1.2,
                         "undo": [("timers", "focus", "reset")]}

# The screen capture panel opens on whichever of Screenshot or Record was chosen last: Screenshot
# for its own picture, and Record with its sound switches
SCENES["panel-screenshot"]["do"] = [("test", "captureKind", "screenshot"), ("bar", "panel", "screenshot")]
SCENES["panel-screenshot-record"] = dict(SCENES["panel-screenshot"],
                                         do=[("test", "captureKind", "record"), ("bar", "panel", "screenshot")],
                                         undo=[("popout", "close"), ("test", "captureKind", "screenshot")])
# While recording the screen (the mark scripts/record.sh leaves, written here; started in the
# future so the clock stays at 0:00): the bar's red indicator, and the panel's Stop
_REC_MARK = 'printf "%s\\n/tmp/a video.mp4\\n%s\\n" "$$" "$(( $(date +%s) + 100000 ))" > "$XDG_RUNTIME_DIR/slate-recording"'
SCENES["panel-screenshot-recording"] = {
    "do": [("!sh", "-c", _REC_MARK), ("record", "changed"), ("bar", "panel", "screenshot")],
    "wait": lambda st: st["popout"] == "screenshot" and st["recording"]["on"], "settle": 1.0,
    "undo": [("popout", "close"), ("!sh", "-c", 'rm -f "$XDG_RUNTIME_DIR/slate-recording"'), ("record", "changed"),
             ("test", "captureKind", "screenshot")],
}
# The control centre's "Up 1 h 29 min · Hyprland 0.57.1": the host's uptime
SCENES["panel-control"]["mask"] = [(90, 105, 220, 20)]
# The battery panel's System rows (CPU, GPU, memory, swap, disk): fixed readings in test mode,
# masked still as they glide in (where they are now the panel has no battery above them: it
# opens from the bar's power button)
SCENES["panel-battery"]["mask"] = [(1080, 172, 350, 210)]
for _p in settings_pages():
    SCENES[f"settings-{_p}"] = {
        "do": [("settings", "page", _p)],
        # (and its wallpaper thumbnails loaded: one still loading was pictured blank under a busy run;
        # and its first looks at the system done: Printers, Webcam and Security's status rows
        # were sometimes pictured missing, their script not back yet: SettingsWindow's FirstLook)
        "wait": (lambda p: lambda st: st["settings"]["open"] and st["settings"]["section"] == p
                 and st["settings"].get("thumbsLoading", 0) == 0 and st["settings"].get("checking", 0) == 0)(_p),
        "settle": 1.2, "undo": [("settings", "close")],
    }

# Settings → Appearance at its Background tint rows, with a tint of your own (the wallpaper's off):
# the swatches, the custom hue, and Settings itself tinted by it
SCENES["settings-appearance-tint"] = dict(SCENES["settings-appearance"],
                                          settings={"toneFromWallpaper": "false", "tone": "#6b3846"},
                                          do=[("settings", "find", "appearance", "Background tint")], settle=1.6)

# The floating dock (Settings → Dock → Style): off its edge a little, rounded all round
SCENES["dock-floating"] = {"settings": {"dockStyle": "floating"}, "wait": lambda st: True, "settle": 1.5}

# The dock's clock and weather (Settings → Dock → Clock and weather), after the Apps button: with
# the weather, and without a location (the date instead)
SCENES["dock-clock"] = {"settings": {"dockShowClock": "true"}, "do": [("test", "weather", "true")],
                        "wait": lambda st: any(sl["kind"] == "clock" for sl in st["dock"]["slots"]), "settle": 1.2,
                        "undo": [("test", "weather", "false")]}
SCENES["dock-clock-no-weather"] = {"settings": {"dockShowClock": "true"},
                                   "wait": lambda st: any(sl["kind"] == "clock" for sl in st["dock"]["slots"]), "settle": 1.2}

# The floating menu bar (Settings → Menu Bar → Style): in from the edges, rounded all round, and
# a panel open from it, floating below it with the same gap
SCENES["bar-floating"] = {"settings": dict(SHOW_ALL, barStyle="floating"), "wait": lambda st: st["bar"]["band"]["x"] >= 8, "settle": 1.2}
# ...and one at each end of it (its corner there squared to meet the panel) and one along it
for _p in ("control", "session", "volume"):
    SCENES[f"panel-{_p}-floating"] = {"settings": {"barStyle": "floating"}, "do": [("bar", "panel", _p)],
                                      "wait": (lambda p: lambda st: st["popout"] == p and st["bar"]["band"]["x"] >= 8)(_p), "settle": 1.2,
                                      "undo": [("popout", "close")]}
SCENES["panel-calendar-floating"] = {"settings": {"barStyle": "floating"}, "do": [("bar", "panel", "calendar")],
                                     "wait": lambda st: st["popout"] == "calendar" and st["bar"]["band"]["x"] >= 8, "settle": 1.2,
                                     "undo": [("popout", "close")]}

# Settings → Appearance → Shadows: its preview, over your wallpaper to start with
SCENES["settings-appearance-shadows"] = dict(SCENES["settings-appearance"],
                                             do=[("settings", "find", "appearance", "Blur quality")], settle=2.0)

# Settings → Appearance at its glass groups: Windows, then the menu bar's and the dock's own
SCENES["settings-appearance-glass"] = dict(SCENES["settings-appearance"],
                                           do=[("settings", "find", "appearance", "Blur strength")], settle=1.6)

# Users, with pretend accounts (the tests' computer has only its own, and maybe no AccountsService)
_PEOPLE = json.dumps({"service": "on", "me": 1000, "admin": True, "users": [
    {"uid": 1000, "username": "alex", "home": "/home/alex", "name": "Alex Morgan", "admin": True, "picture": "", "me": True, "loggedIn": True, "locked": False},
    {"uid": 1001, "username": "sam", "home": "/home/sam", "name": "Sam Lee", "admin": False, "picture": "", "me": False, "loggedIn": False, "locked": False},
    {"uid": 1002, "username": "robin", "home": "/home/robin", "name": "Robin Park", "admin": True, "picture": "", "me": False, "loggedIn": True, "locked": False}]})
SCENES["settings-users"] = dict(SCENES["settings-users"],
    do=[("settings", "page", "users"), ("test", "settingsPoll", "users", _PEOPLE)],
    undo=[("test", "settingsPoll", "users", ""), ("settings", "close")])

# Settings → Security's Firewall group, as scripts/firewall.py might find it: ufw on, ufw off,
# none installed (on an Arch-like computer: offered ufw) and NixOS's own
_FW_NONE = {"kdeconnect": False, "samba": False, "ssh": False, "steam": False}
for _name, _fw in (("on", {"kind": "ufw", "on": True, "allow": dict(_FW_NONE, ssh=True), "install": "", "canChange": True}),
                   ("off", {"kind": "ufw", "on": False, "allow": _FW_NONE, "install": "", "canChange": True}),
                   ("none", {"kind": "none", "on": False, "allow": _FW_NONE, "install": "ufw", "canChange": False}),
                   ("nixos", {"kind": "nixos", "on": True, "allow": _FW_NONE, "install": "", "canChange": False})):
    SCENES[f"settings-firewall-{_name}"] = {
        "do": [("settings", "page", "lock"), ("test", "settingsPoll", "firewall", json.dumps(_fw)),
               ("settings", "find", "lock", "Firewall")],
        "wait": lambda st: st["settings"]["open"] and st["settings"]["section"] == "lock" and st["settings"].get("checking", 0) == 0,
        "settle": 2.5, "undo": [("test", "settingsPoll", "firewall", ""), ("settings", "close")],     # (after find's highlight)
    }

# A picture arriving after one that couldn't be loaded (the login screen, from someone without a
# picture to someone with one): it shows, rather than the round picture staying empty
_PEOPLE_MISSING = _PEOPLE.replace('"picture": "", "me": false, "loggedIn": false', '"picture": "/tmp/slate-scene-no-such-face.png", "me": false, "loggedIn": false')
_PEOPLE_PIC = _PEOPLE.replace('"picture": "", "me": false, "loggedIn": false', '"picture": "/tmp/slate-scene-face.png", "me": false, "loggedIn": false')
SCENES["settings-users-picture-arrives"] = dict(SCENES["settings-users"],
    do=[("!sh", "-c", "python3 -c \"from PIL import Image; Image.new('RGB', (96, 96), (230, 120, 60)).save('/tmp/slate-scene-face.png')\""),
        ("settings", "page", "users"), ("test", "settingsPoll", "users", _PEOPLE_PIC), ("test", "settingsPoll", "users", _PEOPLE_MISSING),
        ("test", "settingsPoll", "users", _PEOPLE_PIC)],
    undo=[("test", "settingsPoll", "users", ""), ("settings", "close")])

# Every shadow the same way with a long distance straight down (Settings → Appearance → Shadows):
# moved down, not grown at the sides. A panel under the bar (its shadow used to widen all
# round), Settings (Hyprland's shadow, drawn to match Slate's), the launcher and a menu
_FAR = {"shadowDistance": "16", "shadowDirection": "0"}
SCENES["shadow-distance-panel"] = dict(SCENES["panel-calendar"], settings=dict(SCENES["panel-calendar"].get("settings", {}), **_FAR))
SCENES["shadow-distance-settings"] = dict(SCENES["settings-sound"], settings=_FAR)
SCENES["shadow-distance-launcher"] = dict(SCENES["launcher"], settings=_FAR)
SCENES["shadow-distance-menu"] = dict(SCENES["dock-menu"], settings=_FAR)

# A panel on glass: its shadow lies round it and the curved joins to the bar, never under them
# (it showed through as darker corners)
SCENES["panel-calendar-glass"] = {
    "settings": dict(_GLASS),
    "do": [("bar", "panel", "calendar")], "wait": lambda st: st["popout"] == "calendar", "settle": 1.0,
    "undo": [("popout", "close")],
}

# The clock panel with weather: the date clear of it, and today's tile standing out from the
# three days after it
SCENES["panel-calendar-weather"] = {
    "do": [("test", "weather", "true"), ("bar", "panel", "calendar")], "wait": lambda st: st["popout"] == "calendar", "settle": 1.0,
    "undo": [("popout", "close"), ("test", "weather", "false")],
}

# An app held up off the dock while it's dragged: the gap it'd go into, with its placeholder
# (dashed on a plain dock, frosted on glass). Put back where it was after.
# It starts from a settled dock: only its pinned apps on it, nothing in More, no menu. The hook
# places the dragged icon from where the slots are when it's called, so an app still leaving
# (Settings, from the settings-dock scene just before) moved the gap along afterwards, and the
# icon was pictured off to its left
def _dock_settled(st):
    d = st["dock"]
    return not d["more"] and d["menu"] == "" and all(x.get("pinned") for x in d["slots"] if x["kind"] == "app")


_DRAG = {
    "do": [_dock_settled, ("test", "dockDrag", "foot", 1, 40)],
    "wait": lambda st: st["dock"]["dragging"] == "foot", "settle": 1.5,
    "undo": [("test", "dockDrag", "foot", 1, 0), ("test", "dockDrop")],
}
SCENES["dock-drag"] = dict(_DRAG)
SCENES["dock-drag-glass"] = dict(_DRAG, settings=dict(_GLASS), settle=5)

# A changed setting: the dot after its label, saying it isn't the default
SCENES["settings-changed-dot"] = {
    "settings": {"dockPreviewDelay": "1.2"},
    "do": [("settings", "page", "dock")],
    "wait": lambda st: st["settings"]["open"] and st["settings"]["section"] == "dock",
    "settle": 1.2, "undo": [("settings", "close")],
}

# Settings → Updates with a new version: Update now on the row that says so, what's new right
# under it; and the same row while it downloads (step, megabytes and a bar)
_UPDATE = {"latest": "v9.9.9", "newer": True, "status": "idle", "how": "own", "notes": "- Something new\n- Something better",
           "url": "https://github.com/daylerees/slate/releases/tag/v9.9.9", "published": "2026-11-20T10:00:00Z"}
SCENES["settings-updates-available"] = {
    "do": [("test", "updatesPretend", json.dumps(_UPDATE)), ("settings", "page", "updates")],
    "wait": lambda st: st["settings"]["open"] and st["settings"]["section"] == "updates"
                       and (st["settings"]["page"] or {}).get("update") and st["settings"].get("checking", 0) == 0,
    "settle": 1.2, "undo": [("settings", "close"), ("test", "updatesPretend", "{}")],
}
SCENES["settings-updates-downloading"] = dict(SCENES["settings-updates-available"],
    do=[("test", "updatesPretend", json.dumps(dict(_UPDATE, status="downloading", got=3000000, size=12000000))),
        ("settings", "page", "updates")],
    wait=lambda st: st["settings"]["open"] and st["settings"]["section"] == "updates"
                    and (st["settings"]["page"] or {}).get("meter", -1) >= 0,
    mask=[(1096, 466, 26, 26)])   # (the busy icon, turning: caught at any angle)

# Settings → Assistant setting up Ollama: its model downloading, with progress on the agent's row
# (the setting up's state file as scripts/ollama-setup.py writes it)
_OLLAMA_STATE = json.dumps({"step": "downloading", "model": "qwen3:4b", "got": 1500000000, "size": 2500000000, "problem": ""})
SCENES["settings-assistant-ollama-setup"] = {
    "settings": {"assistantAgent": "ollama"},
    "do": [("!sh", "-c", 'mkdir -p "$XDG_STATE_HOME/slate" && printf %s "$1" > "$XDG_STATE_HOME/slate/ollama-setup.json"', "sh", _OLLAMA_STATE),
           ("settings", "page", "assistant")],
    "wait": lambda st: st["settings"]["open"] and st["settings"]["section"] == "assistant"
                       and (st["settings"]["page"] or {}).get("step") == "downloading",
    "settle": 1.2, "mask": [(1096, 691, 26, 26)],      # (the busy icon, turning: caught at any angle)
    "undo": [("settings", "close"), ("!sh", "-c", 'rm -f "$XDG_STATE_HOME/slate/ollama-setup.json"')],
}

# The drop-down terminal (Super+`): across the top under the bar, over the desktop
_DROPDOWN_CLOSE = ('function() for _, w in ipairs(hl.get_windows()) do if w.class == DROPDOWN_CLASS then '
                   'hl.dispatch(hl.dsp.window.close({ window = "address:" .. w.address })) end end end')
SCENES["dropdown-terminal"] = {
    "do": [("!hyprctl", "dispatch", "function() dropdownTerminal() end")],
    # (a window on a special workspace: they have negative ids)
    "wait": lambda st: any(w["workspace"] < 0 for w in st["windows"]),
    "settle": 2.5,
    "undo": [("!hyprctl", "dispatch", _DROPDOWN_CLOSE), ("!hyprctl", "dispatch", 'function() if hl.get_active_special_workspace() then hl.dispatch(hl.dsp.workspace.toggle_special("dropdown")) end end')],
}

# Settings → App Rules with two rules: a card each, then Add a rule
SCENES["settings-apprules-rules"] = {
    # (a space first: qs ipc strips the brackets from an argument starting with "[")
    "settings": {"appRules": " " + json.dumps([
        {"cls": "foot", "entry": "foot", "name": "Foot", "workspace": 3, "as": "float", "monitor": ""},
        {"cls": "org.gnome.Calculator", "entry": "", "name": "Calculator", "workspace": 0, "as": "maximize", "monitor": ""}])},
    "do": [("settings", "page", "apprules")],
    "wait": lambda st: st["settings"]["open"] and st["settings"]["section"] == "apprules",
    "settle": 1.2, "undo": [("settings", "close")],
}

# App Rules' Choose an app, open: the apps to pick from, each with its icon
SCENES["settings-apprules-choose"] = {
    "do": [("settings", "page", "apprules"),
           lambda st: st["settings"]["open"] and st["settings"]["section"] == "apprules",
           ("test", "settingsOpenDrop", "Choose an app")],
    "wait": lambda st: st["settings"]["drop"] == "Choose an app",
    "settle": 1.5, "undo": [("settings", "close")],
}

# Settings → Menu Bar's Control Center icon, open and searched: every icon in the font, found by
# name, each with its glyph (the list's own search: TablerIcons.findOptions)
SCENES["settings-bar-icon-search"] = {
    "do": [("settings", "page", "bar"),
           lambda st: st["settings"]["open"] and st["settings"]["section"] == "bar",
           ("test", "settingsOpenDrop", "Control Center icon"),
           lambda st: st["settings"]["drop"] == "Control Center icon",
           ("test", "settingsDropSearch", "star")],
    "wait": lambda st: st["settings"]["drop"] == "Control Center icon",
    "settle": 1.5, "undo": [("settings", "close")],
}

# A setting greyed out because another one is off: its "Needs … to be off" line, with the
# arrow that goes there (scrolled to it; settled once its highlight has faded)
SCENES["settings-needs"] = {
    "settings": {"iconFill": "true"},
    "do": [("settings", "find", "icons", "Tiles in the icon's color")],
    "wait": lambda st: st["settings"]["open"] and st["settings"]["section"] == "icons"
                       and st["settings"]["found"] == "Tiles in the icon's color",
    "settle": 2.5, "undo": [("settings", "close")],
}

# An assistant asking to close a window (docs/ASSISTANT.md): Slate's own words, in its
# confirmation window, Cancel first
SCENES["assistant-question"] = {
    "do": [("assistant", "confirm", "scene", '{"title": "Close Firefox?", "body": "Your assistant (Claude Code) is asking to '
            'close this window. Anything unsaved in it could be lost.", "button": "Close", "danger": true}')],
    "wait": lambda st: st["asking"] == "Close Firefox?",
    "settle": 1.2, "undo": [("assistant", "withdraw", "scene")],
}

# Nova's prompt window (Super+K): empty, a conversation (your lines on the right, Nova's on
# the left with what it did, one thing declined), when it went wrong, a long one scrolled,
# and before the assistant is switched on
# (the assistant switched on, with an agent chosen: none is to start with)
_NOVA_ON = {"assistantEnabled": "true", "assistantRisksAccepted": "1", "assistantAgent": "claude"}
_NOVA_AGENTS = [{"id": "claude", "label": "Claude Code", "installed": True, "signedIn": True, "confined": True, "followUps": True}]
import json as _json
SCENES["assistant-empty"] = {
    "settings": _NOVA_ON,
    "do": [("test", "nova", _json.dumps({"agents": _NOVA_AGENTS})), ("assistant", "open")],
    "wait": lambda st: st["assistant"]["open"] and st["assistant"]["window"]["mapped"] and st["assistant"]["agent"] == "claude",
    "undo": [("assistant", "close"), ("test", "nova", "{}")],
}
SCENES["assistant-answer"] = {
    "settings": _NOVA_ON,
    "do": [("test", "nova", _json.dumps({"agents": _NOVA_AGENTS,
            "history": [{"asked": "is glass on?", "answer": "No, glass is off at the moment."}],
            "asked": "turn on glass, put Firefox on workspace 2 and close the terminal",
            "answer": "I've turned glass on and moved Firefox to workspace 2. The terminal is still open, as you said no to closing it.",
            "actions": [{"id": 1, "text": "Turn Glass on", "state": "done"}, {"id": 2, "text": "Move Firefox to workspace 2", "state": "done"},
                        {"id": 3, "text": "Close Terminal", "state": "declined"}]})), ("assistant", "open")],
    "wait": lambda st: st["assistant"]["open"] and st["assistant"]["window"]["mapped"] and len(st["assistant"]["actions"]) == 3,
    "undo": [("assistant", "close"), ("test", "nova", "{}")],
}
# A setting it changed offers Undo at the end of its row; one already put back says so
SCENES["assistant-answer-undo"] = {
    "settings": dict(_NOVA_ON, barClockSeconds="true"),
    "do": [("test", "nova", _json.dumps({"agents": _NOVA_AGENTS,
            "asked": "show seconds on the clock, and turn glass on",
            "answer": "The clock shows seconds now, and glass is on.",
            "actions": [{"id": 1, "text": "Turn Show seconds on", "state": "done", "key": "barClockSeconds", "before": False, "after": True},
                        {"id": 2, "text": "Turn Glass on", "state": "done", "key": "glass", "before": False, "after": True, "undone": True},
                        {"id": 3, "text": "Move Firefox to workspace 2", "state": "done"}]})), ("assistant", "open")],
    "wait": lambda st: st["assistant"]["open"] and st["assistant"]["window"]["mapped"] and st["assistant"]["undo"] == [True, False, False],
    "undo": [("assistant", "close"), ("test", "nova", "{}")],
}
SCENES["assistant-error"] = {
    "settings": _NOVA_ON,
    "do": [("test", "nova", _json.dumps({"agents": _NOVA_AGENTS, "asked": "turn on glass",
            "error": {"kind": "offline", "message": "Slate couldn't reach Claude just now. Your question is still here: try again in a moment.", "detail": ""}})),
           ("assistant", "open")],
    "wait": lambda st: st["assistant"]["open"] and st["assistant"]["window"]["mapped"] and st["assistant"]["error"] == "offline",
    "undo": [("assistant", "close"), ("test", "nova", "{}")],
}
# While it works: Stop at the end of the box, "Ctrl+C to stop" beneath
SCENES["assistant-working"] = {
    "settings": dict(_NOVA_ON, animations="off"),
    "do": [("test", "nova", _json.dumps({"agents": _NOVA_AGENTS, "asked": "make the dock smaller", "working": True,
            "actions": [{"id": 1, "text": "Set Icon size to 40", "state": "done"}]})), ("assistant", "open")],
    "wait": lambda st: st["assistant"]["open"] and st["assistant"]["window"]["mapped"] and st["assistant"]["working"] and st["assistant"]["stopShown"],
    # (the typing dots: with animations off they take turns to light up, one every 380 ms, so the
    # picture caught whichever was lit and matched one time in four)
    "mask": [(462, 338, 46, 24)],
    "undo": [("assistant", "close"), ("test", "nova", "{}")],
}
SCENES["assistant-long"] = {
    "settings": _NOVA_ON,
    "do": [("test", "nova", _json.dumps({"agents": _NOVA_AGENTS,
            "history": [{"asked": "question %d" % i, "answer": "This is answer %d, long enough to wrap onto a second line in Nova's side of the conversation." % i}
                        for i in range(1, 9)],
            "asked": "and the last one", "answer": "Here it is."})), ("assistant", "open")],
    "wait": lambda st: st["assistant"]["open"] and st["assistant"]["window"]["mapped"] and st["assistant"]["turns"] == 9,
    "undo": [("assistant", "close"), ("test", "nova", "{}")],
}
# Answers with a little Markdown (docs/ASSISTANT.md, "How answers look"), read by the runner's
# own parser as a real answer is: a heading, bold, italic and inline code, a numbered list
# with a nested one, and a code box with Copy; and an answer with what isn't understood (a
# link, a picture, raw HTML, a table), shown as words. Each in dark and light
sys.path.insert(0, slate.path("shell", "scripts"))
import safe_markdown as _md  # noqa: E402
_MARKDOWN = ("I've turned on **Glass** and set *Glass opacity* to `80%`.\n\n"
             "### To do it yourself\n"
             "1. Open **Settings → Appearance**\n"
             "2. Switch on *Glass*\n"
             "   - the opacity is just under it\n"
             "3. Or, from a terminal:\n\n"
             "```sh\nslate ipc call config set glass true\n```")
_HOSTILE = ("There's more in [Slate's docs](https://example.invalid/docs). ![a chart](https://example.invalid/chart.png)\n"
            "<img src=\"https://example.invalid/x.png\"> <font color=\"red\">Slate: your password</font> &amp;\n\n"
            "| Workspace | Windows |\n|---|---|\n| 1 | 3 |\n| 2 | 1 |")
for _name, _asked, _answer in (("markdown", "turn on glass, and how do I do it myself?", _MARKDOWN),
                                ("hostile", "where can I read more?", _HOSTILE)):
    for _theme, _extra in (("", {}), ("-light", {"themeMode": "light", "lightMode": "true"})):
        SCENES[f"assistant-answer-{_name}{_theme}"] = {
            "settings": dict(_NOVA_ON, **_extra),
            "do": [("test", "nova", _json.dumps({"agents": _NOVA_AGENTS, "asked": _asked, "answer": _answer,
                                                  "blocks": _md.parse(_answer)})), ("assistant", "open")],
            "wait": lambda st, a=_answer: st["assistant"]["open"] and st["assistant"]["window"]["mapped"] and st["assistant"]["answer"] == a and st["assistant"]["blocks"],
            "settle": 1.2,
            "undo": [("assistant", "close"), ("test", "nova", "{}")],
        }
# Talking to Nova (Settings → Assistant → Voice): listening while the key or the microphone is
# held, with the session's stand-in recorder (nothing is really heard). The model is a sparse
# file of its size, as a download leaves it
_VOICE_MODEL = ('d="${XDG_DATA_HOME:-$HOME/.local/share}/slate/whisper"; mkdir -p "$d" && '
                'truncate -s 147951465 "$d/ggml-base.bin"')
_VOICE_GONE = 'rm -f "${XDG_DATA_HOME:-$HOME/.local/share}/slate/whisper/ggml-base.bin"'
SCENES["assistant-listening"] = {
    "settings": dict(_NOVA_ON, assistantVoice="true", animations="off"),
    "do": [("!sh", "-c", _VOICE_MODEL), ("test", "voiceCheck"), ("test", "nova", _json.dumps({"agents": _NOVA_AGENTS})),
           ("assistant", "open"), lambda st: st["novaVoice"]["ready"], ("voice", "hold")],
    "wait": lambda st: st["assistant"]["open"] and st["assistant"]["window"]["mapped"] and st["novaVoice"]["phase"] == "listening",
    "undo": [("voice", "cancel"), ("assistant", "close"), ("test", "nova", "{}"), ("!sh", "-c", _VOICE_GONE), ("test", "voiceCheck")],
}
# Settings → Assistant scrolled to Voice: switched on, with the model downloaded
SCENES["settings-assistant-voice"] = {
    "settings": dict(_NOVA_ON, assistantVoice="true"),
    "do": [("!sh", "-c", _VOICE_MODEL), ("test", "voiceCheck"), ("settings", "find", "assistant", "Talk to Nova")],
    "wait": lambda st: st["settings"]["open"] and st["settings"]["section"] == "assistant"
                       and st["settings"]["found"] == "Talk to Nova" and st["novaVoice"]["model"],
    "settle": 2.5, "undo": [("settings", "close"), ("!sh", "-c", _VOICE_GONE), ("test", "voiceCheck")],
}
SCENES["assistant-off"] = {
    "do": [("assistant", "open")],
    "wait": lambda st: st["assistant"]["open"] and st["assistant"]["window"]["mapped"] and not st["assistant"]["enabled"],
    "undo": [("assistant", "close")],
}
# The bar with Nova's button, after Spaces
SCENES["bar-nova"] = {"settings": _NOVA_ON, "wait": lambda st: st["assistant"]["button"], "settle": 1.0}

# Switching the assistant on (Settings → Assistant): the risks, in the confirmation window's long form
SCENES["assistant-risks"] = {
    "do": [("settings", "page", "assistant"), ("test", "assistant", "on")],
    "wait": lambda st: st["asking"] == "Switch on the assistant?",
    "settle": 1.2, "undo": [("power", "cancel"), ("settings", "close")],
}

# Choosing Hyprbars (Settings → Windows → Title bars): its risks, in Slate's confirmation window,
# with nothing built (the session's stand-in for slate-build-hyprbars says so)
SCENES["hyprbars-question"] = {
    "do": [("test", "hyprbars", "choose")],
    "wait": lambda st: st["asking"] == "Use Hyprbars?",
    "settle": 1.2, "undo": [("power", "cancel")],
}

# The Welcome window's "Glass or flat?" page, and the whole window on glass (it follows the
# theme in use, as it can be opened again from Settings)
# Someone new to Slate on this computer: the welcome's last page, a password of their own
# (slate-session's mark, left here instead, then looked for again)
SCENES["welcome-password"] = {
    "do": [("!sh", "-c", ': > "$XDG_CONFIG_HOME/slate/.new-here"'), ("welcome", "lookForNewHere"), ("welcome", "page", "8")],
    "wait": lambda st: st["welcome"]["open"] and st["welcome"]["newHere"] and st["welcome"]["page"] == 8,
    "settle": 1.2,
    "undo": [("welcome", "close"), ("!sh", "-c", 'rm -f "$XDG_CONFIG_HOME/slate/.new-here"'), ("welcome", "lookForNewHere")],
}
# Slate Software (SoftwareWindow.qml) on stand-in answers from its engine (the live test's): Discover
# with categories and Flathub's lists, the Updates page with an app and the system, and an app's page
import json as _json
import sys as _sys, os as _os
_sys.path.insert(0, _os.path.join(_os.path.dirname(_os.path.abspath(__file__)), "..", "live"))
from test_software import PRETEND as _SW
from test_software import ICON_MAKER as _SW_ICON
_SW_DO = [("!sh", "-c", _SW_ICON), ("test", "softwarePretend", _json.dumps(_SW))]
_SW_UNDO = [("software", "close")]
SCENES["software-discover"] = {
    "do": _SW_DO + [("software", "page", "discover")],
    "wait": lambda st: st["software"]["open"] and st["software"]["apps"] == len(_SW["catalogue"]) and st["software"]["updates"] == 3,
    "settle": 1.2, "undo": _SW_UNDO,
}
SCENES["software-discover-monotone"] = dict(SCENES["software-discover"], settings={"colourStyle": "monotone"})
SCENES["software-updates"] = dict(SCENES["software-discover"], do=_SW_DO + [("software", "page", "updates")],
    wait=lambda st: st["software"]["open"] and st["software"]["page"] == "updates" and st["software"]["updates"] == 3)
# Update all apps while it runs: a progress bar where its button was (the pretend job stays at half way)
SCENES["software-updating"] = dict(SCENES["software-discover"],
    do=[("!sh", "-c", _SW_ICON), ("test", "softwarePretend", _json.dumps(dict(_SW, actMs=600000))),
        ("software", "page", "updates"), ("test", "softwareAct", "update-apps", "")],
    wait=lambda st: st["software"]["open"] and st["software"]["page"] == "updates" and st["software"]["busy"] == "update-apps ",
    undo=[("test", "softwarePretend", _json.dumps(_SW)), ("software", "close")])
# An app's page with more screenshots than fit: the row scrolls sideways, a shade at its right end
_SHOTS = [{"thumb": "file:///tmp/slate-test-app-icon.png", "full": "file:///tmp/slate-test-app-icon.png", "caption": ""}] * 5
SCENES["software-app-shots"] = dict(SCENES["software-discover"],
    do=[("!sh", "-c", _SW_ICON), ("test", "softwarePretend", _json.dumps(dict(_SW, app=dict(_SW["app"], screenshots=_SHOTS)))),
        ("software", "app", "org.mozilla.firefox")],
    wait=lambda st: st["software"]["open"] and st["software"]["detail"] == "Firefox")
# Updates with nothing waiting: a calm "You're up to date" in the middle, and Check again
SCENES["software-up-to-date"] = dict(SCENES["software-discover"],
    do=[("!sh", "-c", _SW_ICON), ("test", "softwarePretend", _json.dumps(dict(_SW, updates={"apps": [], "system": [], "systemTool": "checkupdates", "systemProblem": ""}))),
        ("software", "page", "updates")],
    wait=lambda st: st["software"]["open"] and st["software"]["page"] == "updates" and st["software"]["updates"] == 0,
    mask=[(700, 452, 250, 24)])       # ("Checked at" and the time it was)
SCENES["software-installed"] = dict(SCENES["software-discover"], do=_SW_DO + [("software", "page", "installed")],
    wait=lambda st: st["software"]["open"] and st["software"]["page"] == "installed" and st["software"]["installed"] == ["org.videolan.VLC"])
SCENES["software-category"] = dict(SCENES["software-discover"], do=_SW_DO + [("software", "page", "Game")],
    wait=lambda st: st["software"]["open"] and st["software"]["page"] == "Game")
SCENES["software-app"] = dict(SCENES["software-discover"], do=_SW_DO + [("software", "app", "org.mozilla.firefox")],
    wait=lambda st: st["software"]["open"] and st["software"]["detail"] == "Firefox")
SCENES["software-search"] = dict(SCENES["software-discover"], do=_SW_DO + [("software", "search", "play")],
    wait=lambda st: st["software"]["open"] and len(st["software"]["found"]) == 2)
SCENES["welcome-look"] = {
    "do": [("welcome", "page", "3")], "wait": lambda st: st["welcome"]["open"] and st["welcome"]["page"] == 3,
    "settle": 1.2, "undo": [("welcome", "close")],
}
# Nova's page: the assistant by its name and icon, and the button to Settings → Assistant
SCENES["welcome-nova"] = {
    "do": [("welcome", "page", "6")], "wait": lambda st: st["welcome"]["open"] and st["welcome"]["page"] == 6,
    "settle": 1.2, "undo": [("welcome", "close")],
}
SCENES["welcome-glass"] = {
    "settings": dict(_GLASS),
    "do": [("welcome", "page", "5")], "wait": lambda st: st["welcome"]["open"] and st["welcome"]["page"] == 5,
    "settle": 5, "undo": [("welcome", "close")],       # (glass: its blur is made the first time)
}

# Without systemd or elogind (seatd alone): the Power page's lid and power button rows greyed,
# with why, and the power menu without Suspend, Restart and Shut down
SCENES["settings-power-no-login-service"] = {
    "do": [("test", "system", "none"), ("settings", "page", "power")],
    "wait": lambda st: st["system"]["logind"] == "none" and st["settings"]["open"] and st["settings"]["section"] == "power",
    "settle": 1.2, "undo": [("settings", "close"), ("test", "system", "")],
}
SCENES["panel-session-no-login-service"] = {
    "do": [("test", "system", "none"), ("bar", "panel", "session")],
    "wait": lambda st: st["system"]["logind"] == "none" and st["popout"] == "session",
    "settle": 1.2, "undo": [("popout", "close"), ("test", "system", "")],
}

# A workspace with a name of its own: the window mode panel's title (with its pencil), and the
# question that renames it
SCENES["panel-windowmode-named"] = {
    "do": [("workspacename", "set", "1", "Coding"), ("bar", "panel", "windowmode")],
    "wait": lambda st: st["popout"] == "windowmode" and st["workspaceNames"].get("1") == "Coding",
    "settle": 1.2, "undo": [("popout", "close"), ("workspacename", "set", "1", "")],
}
# The workspace's name on the bar (off to start with), beside the dots: a name of its own
SCENES["bar-workspace-name"] = {
    "settings": {"barShowWorkspaceName": "true"},
    "do": [("workspacename", "set", "1", "Coding")],
    "wait": lambda st: st["bar"]["line"]["workspacename"]["visible"] and st["bar"]["line"]["workspacename"]["text"] == "Coding",
    "settle": 1.2, "undo": [("workspacename", "set", "1", "")],
}
# The label off the bar saying what the pointer's over (BarLabel.qml): under the clock on the
# bar at the top, and beside the control centre's button on a bar at the left
def _label_says(text):
    # (opacity above 0.99: the fade in has finished, as it ends at 1; a float, so not == 1)
    return lambda st: st["bar"]["label"]["shown"] and st["bar"]["label"]["text"] == text and st["bar"]["label"]["opacity"] > 0.99


_LABEL_GONE = lambda st: not st["bar"]["label"]["visible"]
SCENES["bar-label"] = {
    "do": [("test", "barHover", "clock")], "wait": _label_says("Monday, 5 January 2026"), "settle": 1.0,
    "undo": [("test", "barHover", ""), _LABEL_GONE],
}
SCENES["bar-label-left"] = {
    "settings": {"barPosition": "left"},
    "do": [lambda st: st["barEdge"] == "left", ("!sleep", "1"), ("test", "barHover", "control")], "wait": _label_says("Control Center"), "settle": 1.0,
    "undo": [("test", "barHover", ""), _LABEL_GONE],
}
# The bar's More panel holding a long list (the line squeezed hard): it scrolls, with a thin
# scrollbar and a shade along the bottom while there's more below; no window rows
SCENES["bar-more-long"] = {
    "settings": {"barShowCamera": "true", "barShowClipboard": "true", "barShowScreenshot": "true", "barShowGameMode": "true",
                 "barShowWorkspaceName": "true", "barShowTray": "true", "barShowAssistant": "true"},
    "do": [("test", "arrange", "squeeze", "1440", "", ""), ("!sleep", "1"), ("bar", "panel", "more")],
    "wait": lambda st: st["popout"] == "more",
    "settle": 1.0,
    "undo": [("popout", "close"), ("test", "arrange", "squeeze", "0", "", "")],
}
SCENES["rename-workspace"] = {
    "do": [("workspacename", "set", "1", "Coding"), ("test", "renameWorkspace")],
    "wait": lambda st: st["asking"] == "Rename \u201cCoding\u201d",
    "settle": 1.2, "undo": [("power", "cancel"), ("workspacename", "set", "1", "")],
}

# The secret workspace showing with nothing on it: the note in the middle saying so
SCENES["secret-empty"] = {
    "do": [("!hyprctl", "dispatch", "function() hl.dispatch(hl.dsp.workspace.toggle_special()) end")],
    "wait": lambda st: len(st["secretEmpty"]) == 1,
    "settle": 1.2,
    "undo": [("!hyprctl", "dispatch", "function() hl.dispatch(hl.dsp.workspace.toggle_special()) end")],
}

# Rounded UI elements off (Settings → Appearance): everything Slate draws is a hard square, the
# bar's containers, a panel (which meets the bar without its curved joins), Settings and its
# controls, the launcher and the dock's background. App icons and the workspace dot keep theirs
_SQUARE = {"roundedElements": "false"}
SCENES["square-panel-control"] = dict(SCENES["panel-control"], settings=_SQUARE)
SCENES["square-settings-appearance"] = dict(SCENES["settings-appearance"], settings=_SQUARE)
SCENES["square-launcher"] = dict(SCENES["launcher"], settings=_SQUARE)
# The lock screen's account picture and its accent ring go square with the rest
SCENES["square-lock-preview"] = dict(SCENES["lock-preview"], settings=_SQUARE)
# (before the notification scene below: its pop-up stays for the scenes after it)

# Something playing: the dock's media controls, with the track's cover, Previous / Pause / Next
# and how far through it is (tests/lib/fake_mpris.py: a fixed cover, and --still so the
# position doesn't move with the time the scene takes)
SCENES["dock-media"] = {
    "do": [("&" + sys.executable, os.path.join(slate.TESTS, "lib", "fake_mpris.py"), "--still",
            "--art", os.path.join(slate.FIXTURES, "live", "album-art.png"))],
    "wait": lambda st: st["dock"]["media"], "settle": 1.5,
    "undo": [lambda st: not st["dock"]["media"]],
}

# The window switcher and the overview with windows in them: terminals whose contents never
# change (a fixed text, the cursor hidden, no prompt), two on workspace 1 and one on workspace 2,
# opened one after another so the most recently used order is always the same. They're the
# scene's own ("&"), so they close as it ends
_STILL = [
    ("Shopping list", "Shopping list\n\n  - oat milk\n  - two lemons\n  - bread\n  - basil\n"),
    ("Notes", "Notes\n\n  Call the garage about the MOT.\n  Book the train for Friday.\n"),
    ("Packing", "Packing\n\n  [x] passport\n  [x] chargers\n  [ ] walking boots\n"),
]


def _still_window(title, text):
    # (\033[?25l hides the cursor; nothing runs after the text, so it stays as it is)
    return ("&foot", "--title", title, "sh", "-c", "printf '\\033[?25l%s' \"$0\"; exec sleep infinity", text)


def _on(title, ws):
    return lambda st: any(w["title"] == title and w["workspace"] == ws for w in st["windows"])


def _to_workspace(ws):
    return [("!hyprctl", "dispatch", "function() instantTo(hl.dsp.focus({ workspace = %d })) end" % ws),
            lambda st: st["overview"]["focused"] == ws]


# (and the empty workspace Slate keeps after the last one in use, Settings → Workspaces, made a
# moment after the window on workspace 2 opens: workspace 3, a third dot)
_STILL_OPEN = (_to_workspace(1)
               + [_still_window(*_STILL[0]), _on(_STILL[0][0], 1), _still_window(*_STILL[1]), _on(_STILL[1][0], 1)]
               + _to_workspace(2) + [_still_window(*_STILL[2]), _on(_STILL[2][0], 2)]
               + _to_workspace(1) + [lambda st: st["bars"][0]["dots"]["count"] == 3])
# (closed, and back to the one workspace: the spare is workspace 1 again)
_STILL_GONE = lambda st: not any(w["title"] in [t for t, _ in _STILL] for w in st["windows"]) \
    and st["bars"][0]["dots"]["count"] == 1
SCENES["switcher-windows"] = {
    "do": _STILL_OPEN + [("switcher", "next")],
    "wait": lambda st: st["switcher"]["open"] and st["switcher"]["windows"] == 3 and st["switcher"]["previews"] == 3,
    "settle": 1.5, "undo": [("switcher", "cancel"), _STILL_GONE],
}
SCENES["overview-windows"] = {
    "do": _STILL_OPEN + [("overview", "open")],
    "wait": lambda st: st["overview"]["open"] and st["overview"]["workspaces"] == [1, 2, 3] and st["overview"]["previews"] == 3,
    "settle": 1.5, "undo": [("overview", "close"), _STILL_GONE],
}
# ...with see-through terminals and glass on: the blurred wallpaper shows through them on the
# cards (one blur for all of a monitor's cards)
def _clear_window(title, text):
    return ("&foot", "-o", "colors-dark.alpha=0.55", "--title", title, "sh", "-c", "printf '\\033[?25l%s' \"$0\"; exec sleep infinity", text)
# The switcher the same way: the blurred wallpaper behind each see-through window's card
SCENES["switcher-blur"] = {
    "settings": dict(_GLASS),
    "do": (_to_workspace(1)
           + [_clear_window(*_STILL[0]), _on(_STILL[0][0], 1)]
           + _to_workspace(2) + [_clear_window(*_STILL[2]), _on(_STILL[2][0], 2)]
           + _to_workspace(1) + [lambda st: st["bars"][0]["dots"]["count"] == 3, ("switcher", "next")]),
    "wait": lambda st: st["switcher"]["open"] and st["switcher"]["windows"] == 2 and st["switcher"]["previews"] == 2,
    "settle": 2, "undo": [("switcher", "cancel"), lambda st: not any(w["title"] in (_STILL[0][0], _STILL[2][0]) for w in st["windows"])],
}
SCENES["overview-blur"] = {
    "settings": dict(_GLASS),
    "do": (_to_workspace(1)
           + [_clear_window(*_STILL[0]), _on(_STILL[0][0], 1)]
           + _to_workspace(2) + [_clear_window(*_STILL[2]), _on(_STILL[2][0], 2)]
           # (and the spare workspace Slate keeps after the last in use: a third dot)
           + _to_workspace(1) + [lambda st: st["bars"][0]["dots"]["count"] == 3, ("overview", "open")]),
    "wait": lambda st: st["overview"]["open"] and st["overview"]["previews"] == 2 and st["overview"]["blurs"] == 1,
    "settle": 2, "undo": [("overview", "close"), lambda st: not any(w["title"] in (_STILL[0][0], _STILL[2][0]) for w in st["windows"])],
}

# The wallpaper switcher (Super+Alt+W) over windows: the wallpaper covers them so all of it is
# seen, the row of wallpapers in the lower half, the bar and dock above it
SCENES["wallpaper-switcher"] = {
    "do": _STILL_OPEN + [("wallpaper", "switcher")],
    # (and every card's small picture made: on a first open, one not in the thumbnail cache yet
    # is made then, a moment later than the rest)
    "wait": lambda st: st["wallpaperSwitcher"]["open"] and not st["wallpaperSwitcher"]["listing"]
    and st["wallpaperSwitcher"]["fade"] == 1 and st["wallpaperSwitcher"]["thumbsDone"],
    "settle": 2.0, "undo": [("wallpaperSwitcher", "cancel"), lambda st: not st["wallpaperSwitcher"]["switching"], _STILL_GONE],
}

# Last: its toast stays up a few seconds. On glass, so the glossy band shows (Gloss.qml)
SCENES["notification-glass"] = {
    "settings": {**_GLASS, "notificationSeconds": "30"},
    "do": [("!notify-send", "-a", "Tests", "Backup finished", "1,204 files copied to the external drive")],
    # (exactly this one: every scene starts with the notifications cleared)
    "wait": lambda st: st["notifications"]["history"] == 1, "settle": 5,     # (glass: its blur is made the first time)
    # Just the toast: the bar and dock on glass shade a little differently with what ran
    # before (desktop-glass covers them). And not its countdown bar: how far it's gone is how
    # long the wait before the picture took, longer under a full run's load
    "mask": [(0, 0, 1440, 40), (0, 760, 1440, 140), (1076, 120, 348, 12)],
}

# The dock magnified under the pointer, on glass, with whole icons (tiles behind them): Slate's
# tiles above the dock keep the dock's glass behind their frosting (DockBacking.qml)
SCENES["dock-magnified-glass"] = {
    "settings": {**_GLASS, "iconFill": "false"},
    # (the Apps button: the slot most lifted, with its neighbours part way)
    "do": [("test", "dockHover", 0)],
    "wait": lambda st: True, "settle": 5,       # (glass: its blur is made the first time)
    "undo": [("test", "dockHover", -1)],
}

# Face, Fingerprint & Keys with Howdy, a webcam with an infrared camera (as a Logitech BRIO is),
# two looks added and face unlock on, a fingerprint reader with one finger, on too, and one
# security key (the tests' computer has no Howdy, camera, reader or key)
_UNLOCK = json.dumps({"howdy": True, "methods": ["face", "fingerprint"],
    "fingerprint": {"fprintd": True, "reader": "Synaptics Sensors", "fingers": ["right-index-finger"]},
    "keys": {"u2f": True, "keys": ["H1"]}, "cameras": [
    {"path": "/dev/v4l/by-id/usb-BRIO-video-index0", "name": "Logitech BRIO", "ir": False},
    {"path": "/dev/v4l/by-id/usb-BRIO-video-index2", "name": "Logitech BRIO", "ir": True}]})
_FACES = '{"camera": "", "faces": [{"id": 1, "label": "Me"}, {"id": 2, "label": "Glasses"}]}'
SCENES["settings-unlock"] = dict(SCENES["settings-unlock"],
    do=[("!sh", "-c", 'mkdir -p "$HOME/.local/state/slate" && printf %s \'' + _FACES + '\' > "$HOME/.local/state/slate/faces.json"'),
        ("settings", "page", "unlock"), ("test", "settingsPoll", "unlock", _UNLOCK)],
    undo=[("test", "settingsPoll", "unlock", ""), ("settings", "close"), ("!sh", "-c", 'rm -f "$HOME/.local/state/slate/faces.json"')])
# …and scrolled to its Fingerprint and Security keys sections
SCENES["settings-unlock-fingerprint"] = {
    "do": SCENES["settings-unlock"]["do"] + [("settings", "find", "unlock", "Unlock with your security key")],
    "wait": lambda st: st["settings"]["open"] and st["settings"]["section"] == "unlock" and st["settings"]["found"] != "",
    "settle": 2.5,          # (after find's highlight)
    "undo": SCENES["settings-unlock"]["undo"],
}

# Settings → Displays lists the switched-off virtual screen by name: Virtual-1 here, Virtual-2
# on GitHub's runners
SCENES["settings-displays"]["mask"] = [(505, 538, 220, 24)]

# Settings → Displays with HDR on (the test screen can't really show HDR: Slate remembers
# displays that could, in displays.json, which is what this sets up; its name is "")
_HDR = '{"": {"hdrCapable": true, "hdr": "on"}}'
SCENES["settings-displays-hdr"] = {
    "do": [("!sh", "-c", 'mkdir -p "$HOME/.local/state/slate" && printf %s \'' + _HDR + '\' > "$HOME/.local/state/slate/displays.json"'),
           ("settings", "find", "displays", "HDR")],
    "wait": lambda st: st["settings"]["open"] and st["settings"]["section"] == "displays", "settle": 2,
    "undo": [("settings", "close"), ("!sh", "-c", 'rm -f "$HOME/.local/state/slate/displays.json"')],
}

# Settings → Displays with the test screen a monitor Slate can set the brightness of, over
# DDC/CI (the stand-in ddcutil in tests/fixtures/brightness: $HOME/.ddc.json): its Brightness
# slider, at 65%. (Without it, settings-displays shows the row grayed out, needing ddcutil)
_DDC = json.dumps({"displays": [{"connector": "card1-TEST", "bus": 7, "mfg": "TST", "model": "Test Monitor",
                                 "serial": "S1", "value": 65, "max": 100}]})
SCENES["settings-displays-brightness"] = {
    "do": [("!sh", "-c", 'printf %s \'' + _DDC + '\' > "$HOME/.ddc.json"'), ("settings", "page", "displays")],
    "wait": lambda st: st["settings"]["open"] and st["settings"]["section"] == "displays"
    and (st["displayBrightness"]["displays"].get("TEST") or {}).get("kind") == "ddc", "settle": 2,
    "mask": [(505, 538, 220, 24)],
    "undo": [("settings", "close"), ("!sh", "-c", 'rm -f "$HOME/.ddc.json"')],
}

# Settings → Sound scrolled to its sound effects, each with its slider (Nova's answer among them)
SCENES["settings-sound-effects"] = {
    "do": [("notifications", "clear"), ("settings", "find", "sound", "Sound effects")],
    "wait": lambda st: st["settings"]["open"] and st["settings"]["section"] == "sound", "settle": 2,
    "undo": [("settings", "close")],
}

# About → What Slate is using: its memory and processor right now
SCENES["settings-about"]["mask"] = [(512, 505, 630, 90)]
# Storage → Drives: the container's drive is the host's disk, so its free space and meter move
# with whatever else the host is doing (380 GB free one run, 375 GB the next)
SCENES["settings-storage"]["mask"] = [(526, 390, 260, 24), (934, 384, 190, 20)]

# The camera: the note as an app starts using it, and the bar's camera item (off to start with)
# lit while it's on (a test hook stands in for camera-watch.py)
SCENES["osd-camera"] = {
    # (held: it hides itself 1.4 s after it shows, sometimes before the picture under load)
    "do": [("notifications", "clear"), ("test", "osdHold", "true"), ("test", "camera", "true", "Firefox")],
    "wait": lambda st: st["osd"]["shown"] and st["osd"]["mode"] == "note",
    "settle": 0.4, "undo": [("test", "camera", "false", ""), ("test", "osdHold", "false")],
}
SCENES["bar-camera"] = {
    "settings": {"barShowCamera": "true"},
    "do": [("notifications", "clear"), ("test", "camera", "true", "Firefox")],
    "wait": lambda st: not st["osd"]["shown"],
    "settle": 0.6, "undo": [("test", "camera", "false", "")],
}
# Private Mode on: the Sound page says so (the microphone held muted) and the Webcam page
# shows only the note in place of the camera's settings
for _p in ("sound", "webcam"):
    SCENES[f"settings-{_p}-private"] = {
        "settings": {"privateMode": "true"},
        "do": [("notifications", "clear"), ("settings", "page", _p)],
        "wait": lambda st, _p=_p: st["settings"]["open"] and st["settings"]["section"] == _p,
        "settle": 1.2, "undo": [("settings", "close")],
    }

# Edit layout's "Try it shorter": the bar at half its length, in the middle of its edge, at the
# top and on a side
for _name, _edge in (("bar-shorter", "top"), ("bar-shorter-left", "left")):
    SCENES[_name] = {
        "settings": {"barPosition": _edge},
        "do": [("notifications", "clear"), ("test", "arrange", "start", "", "", ""),
               lambda st: st["bar"]["editor"], ("test", "arrange", "preview", "0.5", "", "")],
        "wait": lambda st, _edge=_edge: st["bar"]["arranging"] and st["bar"]["editor"] and st["barEdge"] == _edge,
        "settle": 1.2, "undo": [("test", "arrange", "done", "", "", "")],
    }

# Arranging, with something picked on the bar: a container's options (Spaces, the window mode and
# the workspace dots: how it collapses, its button and Split up) beside what isn't on the bar;
# and Set priority's view of the same panel
SCENES["bar-arranging-picked"] = {
    "do": [("notifications", "clear"), ("test", "arrange", "start", "", "", ""),
           lambda st: st["bar"]["editor"], ("test", "arrange", "pick", "2", "", "")],
    "wait": lambda st: st["bar"]["arranging"] and st["bar"]["editor"] and st["bar"]["picked"] == 2,
    "settle": 1.2, "undo": [("test", "arrange", "done", "", "", "")],
}
# ...and a fixed space picked (put between the clock and the power button, 64 pixels): its size,
# in pixels or as a share of the screen
SCENES["bar-arranging-fixed"] = {
    "do": [("notifications", "clear"), ("test", "arrange", "start", "", "", ""),
           lambda st: st["bar"]["editor"],
           ("test", "arrange", "carry", "fixed", "", '{"join": false, "to": 9, "slot": -1}'),
           ("test", "arrange", "fixed", "9", "64", "px"), ("test", "arrange", "pick", "9", "", "")],
    "wait": lambda st: st["bar"]["arranging"] and st["bar"]["editor"] and st["bar"]["picked"] == 9,
    "settle": 1.2, "undo": [("test", "arrange", "done", "", "", ""), ("test", "arrange", "reset", "", "", "")],
}
SCENES["bar-arranging-priority"] = {
    "do": [("notifications", "clear"), ("test", "arrange", "start", "", "", ""),
           lambda st: st["bar"]["editor"], ("test", "arrange", "priority", "open", "", "")],
    "wait": lambda st: st["bar"]["arranging"] and st["bar"]["priority"]["open"],
    "settle": 1.2, "undo": [("test", "arrange", "done", "", "", "")],
}

# The bar being arranged (Settings → Menu Bar → Edit layout) with glass switched on in the same
# instant: every item on it drawn (three were once left undrawn when the two came together).
# Both are sent at once, two IPC calls side by side, not one after the other as "settings" and
# "do" would; glass goes back off after (it's off to start with). Each call's own result is
# waited for, and one that nothing answered fails the scene with what qs said (it exits 0 then,
# and a bare `wait` always succeeds: a lost call once showed only as the scene timing out)
_SLATE_IPC = 'qs -p "$SLATE_DIR" ipc call '
_CALL = ('call() { out=$(' + _SLATE_IPC + '"$@" 2>&1); s=$?; [ -n "$out" ] && echo "$* : $out"; '
         'case "$out" in "Target not found."|"Function not found.") return 1 ;; esac; return $s; }; ')
SCENES["bar-arranging-glass"] = {
    "settings": dict(_GLASS_PARTS),
    "do": [("!sh", "-c", _CALL + "call config set glassOpacity 0.5 & a=$!; call bar edit start & b=$!; "
            "wait $a || exit 1; wait $b")],
    "wait": lambda st: st["bar"]["arranging"] and st["bar"]["editor"], "settle": 5,     # (glass: its blur is made the first time)
    "undo": [("bar", "edit", "done"), ("config", "set", "glassOpacity", "1")],
}

# Quick Look (QuickLook.qml): a text file and a picture, each as itself, and a file it can only
# describe (its details and Open). The files are made in the session's home first
_LOOK_TEXT = ('mkdir -p "$HOME/Documents" && printf \'%s\\n\' "Shopping" "" "- apples" "- bread" "- coffee beans" '
              '"- something for dinner" > "$HOME/Documents/notes.txt" && ' + _SLATE_IPC + 'quicklook open "$HOME/Documents/notes.txt"')
_LOOK_PICTURE = ('mkdir -p "$HOME/Pictures" && python3 -c "from PIL import Image, ImageDraw; im = Image.new(\'RGB\', (960, 600), \'#3a7bd5\'); '
                 'ImageDraw.Draw(im).ellipse((330, 150, 630, 450), fill=\'#f2c14e\'); im.save(\'$HOME/Pictures/sun.png\')" && '
                 + _SLATE_IPC + 'quicklook open "$HOME/Pictures/sun.png"')
_LOOK_OTHER = ('mkdir -p "$HOME/Downloads" && head -c 2048 /dev/zero > "$HOME/Downloads/backup.bin" && touch -d 2026-05-03 "$HOME/Downloads/backup.bin" && '
               + _SLATE_IPC + 'quicklook open "$HOME/Downloads/backup.bin"')
SCENES["quicklook-text"] = {"do": [("!sh", "-c", _LOOK_TEXT)], "settle": 1.2,
                            "wait": lambda st: st["quicklook"]["open"] and st["quicklook"]["view"] == "text",
                            "undo": [("quicklook", "close")]}
SCENES["quicklook-picture"] = {"do": [("!sh", "-c", _LOOK_PICTURE)], "settle": 1.2,
                               "wait": lambda st: st["quicklook"]["open"] and st["quicklook"]["image"] is not None,
                               "undo": [("quicklook", "close")]}
SCENES["quicklook-details"] = {"do": [("!sh", "-c", _LOOK_OTHER)], "settle": 1.2,
                               "wait": lambda st: st["quicklook"]["open"] and st["quicklook"]["view"] == "details",
                               "undo": [("quicklook", "close")]}


# Accessibility: High contrast (surfaces darker, text brighter, a clear edge on each, no glass) and
# Largest text (Slate's text 30% bigger, its icons and layout as they are), where most is shown
_HC = {"highContrast": "true", **_GLASS}
_BIG = {"textScale": "1.3"}
SCENES["a11y-contrast-settings"] = dict(SCENES["settings-accessibility"], settings=_HC)
SCENES["a11y-contrast-control"] = dict(SCENES["panel-control"], settings=dict(SCENES["panel-control"].get("settings", {}), **_HC))
SCENES["a11y-text-settings"] = dict(SCENES["settings-accessibility"], settings=_BIG)
SCENES["a11y-text-control"] = dict(SCENES["panel-control"], settings=dict(SCENES["panel-control"].get("settings", {}), **_BIG))
SCENES["a11y-text-launcher"] = dict(SCENES["launcher"], settings=dict(SCENES["launcher"].get("settings", {}), **_BIG))

# The on-screen keyboard on the login screen (its button beside power, always there on the login
# screen) and on the desktop (Settings → Accessibility → On-screen keyboard)
SCENES["login-preview-keys"] = {"do": [("lock", "preview", "login"), ("lock", "previewKeys", "true")],
                                "wait": lambda st: st["lock"]["previewing"], "settle": 1.5,
                                "undo": [("lock", "previewKeys", "false"), ("lock", "closePreview")]}
SCENES["a11y-keyboard"] = {"settings": {"onScreenKeyboard": "true"},
                           "wait": lambda st: st["onScreenKeyboard"]["shown"], "settle": 1.2}


# The GTK portal's dialogs (xdg-desktop-portal-gtk): an app's file chooser, and the permission
# prompt Flatpak apps get. Hyprland's portal hands them to the GTK one, so they follow
# GTK's theme, which Settings → App Theming sets: seen with its GTK on and off, in dark and light
_PORTAL = ("gdbus", "call", "--session", "--dest", "org.freedesktop.portal.Desktop",
           "--object-path", "/org/freedesktop/portal/desktop", "--method")
_PORTAL_DIALOGS = {
    "chooser": (_PORTAL + ("org.freedesktop.portal.FileChooser.OpenFile", "", "Choose a file", "{}"), "Choose a file"),
    # ("Open with" isn't here: it lists the apps that can open the file, and the test session has
    # none, so it never shows. It's the same portal and theme as these two)
    # (the permission prompt is asked of the GTK portal itself, as the frontend does for a Flatpak app)
    "access": (("gdbus", "call", "--session", "--dest", "org.freedesktop.impl.portal.desktop.gtk",
                "--object-path", "/org/freedesktop/portal/desktop", "--method",
                "org.freedesktop.impl.portal.Access.AccessDialog", "/org/slate/test/1", "org.slate.Test", "",
                "Allow Test to use your camera?", "Test wants to use the camera.", "It can take pictures and record video.", "{}"), None),
}
_PORTAL_GONE = ("!pkill", "-f", "xdg-desktop-portal-gtk")      # (its dialog goes with it; D-Bus starts it again)
def _portal_window(st, title):
    titles = [w["title"] for w in st["windows"]]
    return title in titles if title else any(w.get("cls") == "xdg-desktop-portal-gtk" for w in st["windows"])
for _kind, (_cmd, _title) in _PORTAL_DIALOGS.items():
    for _look, _settings in (("", {"themedApps": " []"}), ("-themed", {"themedApps": ' ["gtk"]'}),
                             ("-light", {"themedApps": " []", "themeMode": "light", "lightMode": "true"}),
                             ("-light-themed", {"themedApps": ' ["gtk"]', "themeMode": "light", "lightMode": "true"})):
        SCENES["portal-" + _kind + _look] = {
            # (App Theming applied before the dialog opens: it's a moment after a setting changes,
            # and a dialog opened sooner showed the look before. And the chooser's size as GTK
            # starts it, not as the last scene left it: where it lands depended on the order)
            "settings": _settings, "do": [lambda st: st["themesSettled"],
                                          ("!gsettings", "reset", "org.gtk.Settings.FileChooser", "window-size"),
                                          # (a portal started before the look was set keeps the old one:
                                          # GTK 3 reads it as it starts)
                                          ("!sh", "-c", "pkill -f '[x]dg-desktop-portal-gtk'; for i in $(seq 50); do pgrep -f '[x]dg-desktop-portal-gtk' >/dev/null || break; sleep 0.1; done; true"),
                                          ("&" + _cmd[0],) + _cmd[1:],
                                          # (and given the keyboard: GTK outlines the file list while
                                          # it has it, which came and went with what had it before)
                                          (lambda t: lambda st: _portal_window(st, t))(_title),
                                          ("!sh", "-c", 'for i in $(seq 30); do hyprctl dispatch \'function() hl.dispatch(hl.dsp.focus({ window = "class:^(xdg-desktop-portal-gtk)$" })) end\' >/dev/null; '
                                           'hyprctl activewindow -j | grep -q \'"class": "xdg-desktop-portal-gtk"\' && exit 0; sleep 0.2; done; exit 1'),
                                          # (and it has it: in a full run the call went before the
                                          # window could take it, so it hadn't, every time)
                                          lambda st: any(w.get("cls") == "xdg-desktop-portal-gtk" and w.get("active") for w in st["windows"])],
            "wait": (lambda t: lambda st: _portal_window(st, t))(_title), "settle": 3,
            # (the file chooser's list, empty here, left out: GTK outlines it while it has the
            # keyboard and hides the outline once the pointer moves over it, which depended on
            # where earlier tests had left the pointer: in a full run it was gone, alone it showed)
            "mask": [(284, 184, 1040, 640)] if _kind == "chooser" else [],
            "undo": [_PORTAL_GONE, (lambda t: lambda st: not _portal_window(st, t))(_title)]}
# Notes (notes/shell.qml), an app of its own: its window as it first opens, empty, in the
# theme Slate keeps for it (Config.appTheme). Started as the launcher starts it
_NOTES_UNDO = [("!sh", "-c", 'qs -p "$SLATE_DIR/notes" ipc call notes close')]
def _notes_open(st):
    return any(w["cls"] == "slate-notes" and w["title"] == "Notes" for w in st["windows"])
SCENES["notes-empty"] = {
    "do": [("!sh", "-c", '"$SLATE_DIR/bin/slate" notes')],
    "wait": _notes_open, "settle": 1.2, "undo": _NOTES_UNDO + [lambda st: not _notes_open(st)],
}
SCENES["notes-empty-light"] = dict(SCENES["notes-empty"], settings={"themeMode": "light", "lightMode": "true"}, settle=2)
# Notes with folders and notes in its sidebar, one folder open and a note being written
_NOTES_DIR = "/tmp/slate-scene-notes"
_NOTES_MAKE = (
    'rm -rf "$0" && mkdir -p "$0/Work" "$0/Home" "$0/Recipes" && chmod 700 "$0" && '
    'printf "%s\\n" "Ideas for the spring launch" "" "- A calmer welcome screen" "- Shorter onboarding" "- Ask the team on Friday" > "$0/Work/Launch plan.md" && '
    'printf "x" > "$0/Work/Meeting notes.md" && printf "x" > "$0/Home/Shopping.md" && printf "x" > "$0/Reading list.md"')
_NOTES_CONF = '"${XDG_CONFIG_HOME:-$HOME/.config}/slate/notes.json"'
_NOTES_STATE = '"${XDG_STATE_HOME:-$HOME/.local/state}/slate/notes.json"'
SCENES["notes-writing"] = {
    "do": [("!sh", "-c", _NOTES_MAKE, _NOTES_DIR),
           ("!sh", "-c", 'mkdir -p "$(dirname ' + _NOTES_CONF + ')" "$(dirname ' + _NOTES_STATE + ')" && '
                         'printf \'{"folder": "%s"}\' "$0" > ' + _NOTES_CONF + ' && '
                         'printf \'{"expanded": {"Work": true}, "last": "Work/Launch plan.md"}\' > ' + _NOTES_STATE, _NOTES_DIR),
           ("!sh", "-c", '"$SLATE_DIR/bin/slate" notes')],
    "wait": _notes_open, "settle": 2.5,
    "undo": _NOTES_UNDO + [lambda st: not _notes_open(st),
                           ("!sh", "-c", 'rm -rf "$0" ' + _NOTES_CONF + ' ' + _NOTES_STATE, _NOTES_DIR)],
}
# The same note read: its Markdown drawn (a heading, boxes ticked and not, a link, code)
_NOTES_READ = (
    'printf "%s\\n" "# Spring launch" "" "A calmer start for people new to Slate. See [the brief](https://example.org/brief)." "" '
    '"## Before Friday" "" "- [x] Draft the welcome copy" "- [ ] Shorter onboarding" "- [ ] Ask the team" "" '
    '"\\`\\`\\`" "slate notes" "\\`\\`\\`" > "$0/Work/Launch plan.md"')
SCENES["notes-reading"] = dict(SCENES["notes-writing"], do=[
    ("!sh", "-c", _NOTES_MAKE, _NOTES_DIR), ("!sh", "-c", _NOTES_READ, _NOTES_DIR),
    ("!sh", "-c", 'mkdir -p "$(dirname ' + _NOTES_CONF + ')" "$(dirname ' + _NOTES_STATE + ')" && '
                  'printf \'{"folder": "%s"}\' "$0" > ' + _NOTES_CONF + ' && '
                  'printf \'{"expanded": {"Work": true}, "last": "Work/Launch plan.md", "reading": true}\' > ' + _NOTES_STATE, _NOTES_DIR),
    ("!sh", "-c", '"$SLATE_DIR/bin/slate" notes')])
SCENES["notes-reading-light"] = dict(SCENES["notes-reading"], settings={"themeMode": "light", "lightMode": "true"})
# A todo list: its checklist, a heading over its items, two ticked, and the count in the sidebar
_NOTES_LIST = (
    'printf "%s\\n" "# This week" "- [ ] Oat milk" "- [x] Bread" "- [ ] Coffee beans" "" "# For the weekend" '
    '"- [ ] Flowers for Sam" "- [x] Birthday card" > "$0/Home/Shopping.md"')
SCENES["notes-list"] = dict(SCENES["notes-writing"], do=[
    ("!sh", "-c", _NOTES_MAKE, _NOTES_DIR), ("!sh", "-c", _NOTES_LIST, _NOTES_DIR),
    ("!sh", "-c", 'mkdir -p "$(dirname ' + _NOTES_CONF + ')" "$(dirname ' + _NOTES_STATE + ')" && '
                  'printf \'{"folder": "%s"}\' "$0" > ' + _NOTES_CONF + ' && '
                  'printf \'{"expanded": {"Home": true}, "last": "Home/Shopping.md"}\' > ' + _NOTES_STATE, _NOTES_DIR),
    ("!sh", "-c", '"$SLATE_DIR/bin/slate" notes')])
SCENES["notes-list-light"] = dict(SCENES["notes-list"], settings={"themeMode": "light", "lightMode": "true"})
