#!/usr/bin/env bash
# Slate installer. Run from the Slate folder as your normal user (it asks for sudo when
# it needs it):
#
#   ./install.sh                  install everything (asks before each system change)
#   ./install.sh --yes            same, without questions (yes to each). Without it, a question that
#                                 can't be asked (no terminal to answer in) is skipped, as a no
#   ./install.sh --login-screen   also make Slate's login screen the system's (greetd). Optional
#                                 and off by default; it can also be installed later from
#                                 Settings → Lock & Idle. See docs/LOCK-AND-LOGIN.md for the risks
#   ./install.sh --no-deps        skip installing packages (you've done it yourself)
#   ./install.sh --link           link ~/.config/slate to this folder (for development: Slate then
#                                 runs from here for you, with your files in here too)
#   ./install.sh --update         just put this version of Slate in place, keeping your files, with
#                                 no questions or sudo (Settings → Updates runs this); stops with
#                                 code 3 if it needs new packages or more (run it in full then)
#   ./install.sh --uninstall      remove Slate (keeps packages and your settings backup, and lists
#                                 what else it leaves, with how to remove each)
#
# What it does:
#   1. installs the packages Slate needs (packaging/<distro>.txt), and sets up Flathub for Slate
#      Software where the distro's flatpak package doesn't
#   2. checks Hyprland (0.57+, Lua config) and Quickshell (0.3+) are new enough
#   3. installs the bundled Geist and Geist Mono fonts for your other apps, unless already there
#   4. puts Slate in /usr/local/share/slate, once for everyone on the computer (needs sudo), with
#      the `slate` command, the Settings icon and Slate Cursors; your own files (settings, Hyprland
#      tweaks, your QML) stay in ~/.config/slate. Offers Papirus-Dark as your icon theme if you
#      haven't picked one of your own
#   5. adds "Slate" to your login screen's session list (two small files, needs sudo), and
#      puts Slate's root helpers in /usr/local/libexec/slate (root-owned: what Slate later
#      runs with your password is never a script in your home)
#   6. optionally (--login-screen) switches greetd to Slate's login screen
#   And gets Flathub's list of apps, so Slate Software isn't empty the first time
# Anything that reaches your other desktops (packages, services, the icon theme) is asked first,
# and ~/.config/hypr is not changed: pick "Slate" at login to use it.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")" && pwd)
DEST="${XDG_CONFIG_HOME:-$HOME/.config}/slate"    # your own files: settings.json, hypr/, user/
CODE=/usr/local/share/slate                         # Slate's code, for everyone on the computer
# (the tests' own, in a scratch folder: only under the tests, so they never reach the real one)
[ "${SLATE_TEST:-}" != 1 ] || [ -z "${SLATE_TEST_CODE:-}" ] || CODE=$SLATE_TEST_CODE
SYS=/usr/local                                      # where for_everyone puts the rest, for everyone
[ "${SLATE_TEST:-}" != 1 ] || [ -z "${SLATE_TEST_SYS:-}" ] || SYS=$SLATE_TEST_SYS
BIN_LINK="$HOME/.local/bin/slate"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/slate"   # what the installer remembers between runs
HELPERS=/usr/local/libexec/slate      # Slate's root helpers (shell/bin/slate-helpers-install)
HYPR_MIN="0.57"
QS_MIN="0.3"

YES=0; DEPS=1; LINK=0; LOGIN=0; UNINSTALL=0; UPDATE=0
for a in "$@"; do
    case "$a" in
        --update) UPDATE=1; DEPS=0 ;;
        -y|--yes) YES=1 ;;
        --no-deps) DEPS=0 ;;
        --link) LINK=1 ;;
        --login-screen) LOGIN=1 ;;
        --uninstall) UNINSTALL=1 ;;
        # (the comments at the top, up to the "set" line)
        -h|--help) sed -n '2,/^set /{/^set /d;s/^# \{0,1\}//;p}' "$0"; exit 0 ;;
        *) echo "Unknown option: $a (see ./install.sh --help)" >&2; exit 1 ;;
    esac
done

# ---- Output helpers ------------------------------------------------------------------
if [ -t 1 ]; then B=$'\e[1m'; G=$'\e[32m'; Y=$'\e[33m'; R=$'\e[31m'; N=$'\e[0m'; else B=; G=; Y=; R=; N=; fi
step() { echo; echo "${B}==> $*${N}"; }
ok()   { echo "  ${G}✓${N} $*"; }
warn() { echo "  ${Y}!${N} $*"; }
die()  { echo "${R}Slate's installer couldn't carry on:${N} $*" >&2; exit 1; }
# ask "Question?" → 0 for yes. Enter means yes. --update never asks (always no), --yes never asks
# (always yes). A question that can't be asked, because there's no terminal to answer in (run
# from a script, or over a pipe), is a no and says so: silence is never taken as a yes to sudo
# or to changing something of yours.
NO_TERMINAL_SAID=0
ask() {
    [ "$UPDATE" -eq 1 ] && return 1
    [ "$YES" -eq 1 ] && return 0
    local r=""
    if ! { : </dev/tty; } 2>/dev/null || ! read -r -p "  $1 [Y/n] " r </dev/tty; then
        if [ "$NO_TERMINAL_SAID" -eq 0 ]; then
            warn "Skipped \"$1\": there's no terminal to answer in. ./install.sh --yes answers yes to everything."
        else warn "Skipped \"$1\" (no terminal to answer in)"; fi
        NO_TERMINAL_SAID=1
        return 1
    fi
    case "$r" in [nN]*) return 1 ;; *) return 0 ;; esac
}
have() { command -v "$1" >/dev/null 2>&1; }
# version_ge 0.57.1 0.57 → true
version_ge() { [ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -1)" = "$2" ]; }

# Where your Slate runs from: your own copy or link in ~/.config/slate (an install from before
# Slate was installed for everyone, or --link), else the copy for everyone (the rule is
# session/slate-session's)
code_in_use() {
    if [ -f "$DEST/session/hypr/hyprland.lua" ]; then echo "$DEST"; else echo "$CODE"; fi
}

# code_is_yours: $CODE is your own (made so on purpose, to change Slate without a password, as
# on a computer only you use for working on Slate): it's then changed as you, never with sudo
code_is_yours() { [ -d "$CODE" ] && [ ! -L "$CODE" ] && [ -w "$CODE" ] && [ "$(stat -c %u "$CODE")" = "$(id -u)" ]; }

# for_everyone: what someone new needs that isn't in Slate's code folder, for everyone on the
# computer (with sudo): the `slate` command, Slate Settings' icon and desktop entry, Slate
# Cursors and the Geist fonts for their other apps. Links into $CODE wherever they can be, so an
# update brings them along. (The installer's own person gets these in their home as well.)
for_everyone() {
    sudo mkdir -p "$SYS/bin" "$SYS/share/applications" "$SYS/share/icons" "$SYS/share/fonts/slate"
    sudo ln -sfn "$CODE/bin/slate" "$SYS/bin/slate"
    local s f a
    # (Settings, and Notes: an app of Slate's own that runs on its own)
    for a in settings notes; do
        [ -f "$CODE/data/slate-$a.desktop" ] || continue
        sed "s|@SLATE@|$CODE/bin/slate|" "$CODE/data/slate-$a.desktop" | sudo tee "$SYS/share/applications/slate-$a.desktop" >/dev/null
        for s in 512 256 128 64 48 32 16; do
            sudo install -D -m 644 "$CODE/assets/icon/$a-$s.png" "$SYS/share/icons/hicolor/${s}x${s}/apps/slate-$a.png"
        done
    done
    sudo ln -sfn "$CODE/cursors/Slate-Cursors" "$SYS/share/icons/Slate-Cursors"
    for f in "$CODE"/fonts/Geist*-Variable.ttf; do [ ! -f "$f" ] || sudo ln -sfn "$f" "$SYS/share/fonts/slate/"; done
    { have fc-cache && sudo fc-cache -f "$SYS/share/fonts/slate"; } >/dev/null 2>&1 || true
    { have gtk-update-icon-cache && sudo gtk-update-icon-cache -q -t "$SYS/share/icons/hicolor"; } >/dev/null 2>&1 || true
    ok "For everyone: the slate command, the Settings icon, Slate Cursors and the Geist fonts"
}

# not_for_everyone: for_everyone's, taken away (with the copy for everyone, by --uninstall)
not_for_everyone() {
    sudo rm -f "$SYS/bin/slate" "$SYS/share/applications/slate-settings.desktop" "$SYS/share/applications/slate-notes.desktop" \
        "$SYS/share/icons/Slate-Cursors" "$SYS"/share/icons/hicolor/*/apps/slate-settings.png "$SYS"/share/icons/hicolor/*/apps/slate-notes.png
    sudo rm -rf "$SYS/share/fonts/slate"
}

# Is this Slate running? Only Slate's own copy counts (the one started from its folder, which is
# how bin/slate finds it too): `qs` is Quickshell, and other shells run on it as well, so "a qs
# is running" on another desktop says nothing about Slate.
slate_running() {
    have qs || return 1
    local dir
    dir=$("$(code_in_use)/bin/slate" dir 2>/dev/null) || return 1
    [ -n "$(qs list -p "$dir" 2>/dev/null | sed -n 's/^ *Process ID: *//p')" ]
}

[ "$(id -u)" -ne 0 ] || die "it's running as root. Run it as your normal user (it asks for sudo when it needs it)."
[ "$UPDATE" -eq 1 ] || have sudo || die "sudo isn't installed, and the system steps need it."

# ---- Uninstall ------------------------------------------------------------------------
if [ "$UNINSTALL" -eq 1 ]; then
    step "Removing Slate"
    if [ -f /usr/share/wayland-sessions/slate.desktop ]; then
        sudo rm -f /usr/share/wayland-sessions/slate.desktop /usr/local/bin/slate-session && ok "Removed the Slate login session"
    fi
    if [ -f /etc/greetd/config.toml.before-slate ]; then
        sudo cp -f /etc/greetd/config.toml.before-slate /etc/greetd/config.toml && ok "greetd is back to its previous login screen (from the next reboot)"
    fi
    # Slate's root helpers, and the rule that let Private Mode switch the camera without a
    # password (and the camera back on first, if Private Mode had it off)
    if [ -d "$HELPERS" ] || [ -e "$HELPERS-private-camera" ]; then
        if ask "Remove Slate's root helpers from $HELPERS (uses sudo)?"; then
            [ ! -e /run/udev/rules.d/72-slate-private-camera.rules ] || [ ! -x "$HELPERS/slate-private-camera" ] \
                || sudo "$HELPERS/slate-private-camera" on || true
            # (and Slate's own PAM service for unlocking without the password: the lock screen's alone)
            sudo rm -rf "$HELPERS" "$HELPERS-private-camera" /etc/polkit-1/rules.d/49-slate-private-camera.rules /etc/pam.d/slate-lock \
                && ok "Removed Slate's root helpers"
        fi
    fi
    SLATE=$(code_in_use)
    # (slate stop first: it stops what would start Slate again after a crash, too)
    [ -x "$SLATE/bin/slate" ] && "$SLATE/bin/slate" stop >/dev/null 2>&1 || true
    have qs && qs kill -p "$SLATE" >/dev/null 2>&1 || true
    [ -L "$BIN_LINK" ] && rm "$BIN_LINK" && ok "Removed the slate command"
    data="${XDG_DATA_HOME:-$HOME/.local/share}"
    rm -f "$data/applications/slate-settings.desktop" "$data"/icons/hicolor/*/apps/slate-settings.png \
        "$data/applications/slate-notes.desktop" "$data"/icons/hicolor/*/apps/slate-notes.png
    [ -L "$data/icons/Slate-Cursors" ] && rm "$data/icons/Slate-Cursors" && ok "Removed Slate Cursors"
    # The pointer and the code font in other apps: put back as they were, so they aren't left
    # pointing at things Slate was providing
    if [ -f "$SLATE/scripts/apply-theme.py" ]; then
        python3 "$SLATE/scripts/apply-theme.py" --undo-own 2>/dev/null | grep -q "^switched off" && ok "Pointer and code font in your apps put back" || true
    fi
    # Slate's screen-sharing picker: its line out of Hyprland's portal settings (xdph.conf), so
    # sharing goes back to Hyprland's own picker rather than one that's gone
    if [ -f "$SLATE/scripts/share-picker.py" ]; then
        python3 "$SLATE/scripts/share-picker.py" setup off >/dev/null 2>&1 || true
    fi
    # Folder colour: back to the icon theme it was made from (removes Slate-Icons)
    [ -x "$SLATE/scripts/folder-colour.py" ] && "$SLATE/scripts/folder-colour.py" default >/dev/null 2>&1 && ok "Folder icons back to the icon theme's own"
    # The icon theme the installer replaced with Papirus-Dark: back to what it was, unless you've
    # since picked another one (then it's yours, and left alone)
    if [ -f "$STATE_DIR/previous-icon-theme" ] && have gsettings; then
        was=$(head -n1 "$STATE_DIR/previous-icon-theme") || was=""
        now=$(gsettings get org.gnome.desktop.interface icon-theme 2>/dev/null | tr -d "'") || now=""
        if [ "$now" = "Papirus-Dark" ]; then
            case "$was" in
                "") gsettings reset org.gnome.desktop.interface icon-theme && ok "Icon theme back to your desktop's own" ;;
                *[!A-Za-z0-9._\ -]*) warn "Slate couldn't read the icon theme it kept, so yours is left as it is" ;;
                *) gsettings set org.gnome.desktop.interface icon-theme "$was" && ok "Icon theme back to $was" ;;
            esac
        fi
        rm -f "$STATE_DIR/previous-icon-theme"
    fi
    b=""
    if [ -L "$DEST" ]; then rm "$DEST" && ok "Removed the link $DEST"
    elif [ -d "$DEST" ]; then
        b="$DEST.removed-$(date +%Y%m%d-%H%M%S)"; mv "$DEST" "$b" && ok "Moved $DEST to $b (your settings are in there; delete it when you're sure)"
    fi
    # The version before this one, kept by an install from before Slate was installed for everyone
    if [ -d "$DEST.previous" ] && ask "Delete the older copy of Slate kept in $DEST.previous too?"; then
        rm -rf "$DEST.previous" && ok "Deleted $DEST.previous"
    fi
    # The copy for everyone: only when asked, since anyone else on the computer loses Slate too
    if [ -f "$CODE/shell.qml" ] && ask "Remove Slate for everyone on this computer, from $CODE (uses sudo)? Anyone else who uses it loses it too."; then
        yours=0; code_is_yours && yours=1
        if [ "$yours" = 1 ]; then rm -rf "$CODE" "$CODE.previous" 2>/dev/null || sudo rm -rf "$CODE" "$CODE.previous"
        else sudo rm -rf "$CODE" "$CODE.previous"; fi
        [ -d "$CODE" ] || ok "Removed $CODE"
        # (and what was put beside it for everyone: never put there for a copy of yours)
        [ "$yours" = 1 ] || not_for_everyone
    fi
    # What's left, and how to remove each. None of it is deleted here: other apps may be using
    # the fonts and the icon theme, and nothing marks them as Slate's rather than yours.
    left=()
    [ -z "$b" ] || left+=("Your settings and Slate's files: rm -r $b")
    [ ! -d "$HELPERS" ] || left+=("Slate's root helpers: sudo rm -r $HELPERS /etc/polkit-1/rules.d/49-slate-private-camera.rules /etc/pam.d/slate-lock")
    [ ! -d "$DEST.previous" ] || left+=("The older copy of Slate: rm -r $DEST.previous")
    [ ! -f "$CODE/shell.qml" ] || left+=("Slate for everyone on this computer: sudo rm -r $CODE $CODE.previous")
    for d in "$DEST".before-shared*; do [ ! -d "$d" ] || left+=("Your copy of Slate from before it was installed for everyone: rm -r $d"); done
    fontdir="$data/fonts/Geist"
    [ ! -d "$fontdir" ] || left+=("The Geist and Geist Mono fonts (your other apps may use them): rm -r $fontdir && fc-cache -f")
    cur=""
    if have gsettings; then cur=$(gsettings get org.gnome.desktop.interface icon-theme 2>/dev/null | tr -d "'") || true; fi
    case "$cur" in Papirus*|ePapirus*)
        left+=("Your icon theme is $cur. If Slate's installer chose it and you'd like another, pick one in your desktop's settings, or: gsettings set org.gnome.desktop.interface icon-theme <name>") ;;
    esac
    for d in "$STATE_DIR" "${XDG_CACHE_HOME:-$HOME/.cache}/slate"; do
        [ ! -e "$d" ] || left+=("Slate's saved state: rm -r $d")
    done
    left+=("The packages Slate needed (other apps may use them): your package manager removes them")
    echo; echo "Slate is removed. Log out of Slate if you're in it. These were left as they are:"
    for l in "${left[@]}"; do echo "  - $l"; done
    exit 0
fi

# ---- Which distro ---------------------------------------------------------------------
. /etc/os-release 2>/dev/null || true
family=""
for id in ${ID:-} ${ID_LIKE:-}; do
    case "$id" in
        # (Artix says it's like Arch, but has no systemd: its own list, so before "arch")
        artix) family=artix ;;
        void) family=void ;;
        gentoo) family=gentoo ;;
        arch|cachyos|endeavouros|manjaro|garuda) family=arch ;;
        debian|ubuntu|linuxmint|pop|elementary|zorin) family=debian ;;
        fedora|rhel|centos|nobara|ultramarine) family=fedora ;;
        opensuse*|suse|sles) family=opensuse ;;
        nixos) family=nixos ;;
    esac
    [ -n "$family" ] && break
done
echo "${B}Slate installer${N}  ·  ${PRETTY_NAME:-unknown system}${family:+ ($family family)}"

# ---- 1. Packages ----------------------------------------------------------------------
# packaging/<family>.txt: one package per line; "# comment"; a line starting with "?" is
# optional (skipped if the distro doesn't have it)
read_list() { grep -v '^\s*\(#\|$\)' "$ROOT/packaging/$1.txt" | sed 's/\s*#.*//'; }

install_arch() {   # install_arch [list: arch (the default) or artix]
    local req=() opt=() p
    while read -r p; do case "$p" in \?*) opt+=("${p#\?}") ;; *) req+=("$p") ;; esac; done < <(read_list "${1:-arch}")
    sudo pacman -S --needed --noconfirm "${req[@]}"
    for p in "${opt[@]}"; do
        if pacman -Si "$p" >/dev/null 2>&1; then sudo pacman -S --needed --noconfirm "$p" || warn "Couldn't install $p"
        elif have paru; then paru -S --needed --noconfirm "$p" || warn "Couldn't install $p (AUR)"
        elif have yay; then yay -S --needed --noconfirm "$p" || warn "Couldn't install $p (AUR)"
        else warn "$p isn't in the official repos; install it from the AUR if you want it"; fi
    done
}
# Artix: Arch's way, then each service's package for the init system in use (OpenRC, runit,
# dinit or s6), which is what lets that init system start it (networkmanager-openrc…)
install_artix() {
    install_arch artix
    local init svc
    init=$("$ROOT/shell/bin/slate-init" info | sed -n 's/^init=//p')
    case "$init" in openrc|runit|dinit|s6) ;; *) warn "Couldn't tell which init system this is; install your services' own packages (networkmanager-<init>…) yourself"; return 0 ;; esac
    for svc in elogind networkmanager bluez cups greetd; do
        pacman -Q "$svc" >/dev/null 2>&1 || continue
        if pacman -Si "$svc-$init" >/dev/null 2>&1; then sudo pacman -S --needed --noconfirm "$svc-$init" || warn "Couldn't install $svc-$init"; fi
    done
}
# Void: one at a time, so a package Void names differently (or doesn't have) is reported
# rather than stopping the rest
install_void() {
    local p name failed=()
    sudo xbps-install -S
    while read -r p; do
        name=${p#\?}
        xbps-query "$name" >/dev/null 2>&1 && continue
        if ! sudo xbps-install -y "$name" >/dev/null 2>&1; then
            case "$p" in \?*) warn "$name isn't available here; skipped" ;; *) failed+=("$name") ;; esac
        fi
    done < <(read_list void)
    [ "${#failed[@]}" -eq 0 ] || warn "Couldn't install: ${failed[*]}. Slate needs these: find Void's name for each (xbps-query -Rs <name>) and install it. Hyprland comes from a third-party repository (docs/INSTALL.md)."
}
# Ubuntu's own Hyprland is too old; this PPA (a third-party repository) has current releases
HYPR_PPA="ppa:cppiber/hyprland"
# The third-party repositories installing the packages would add, in plain words, so they're
# seen before the question is answered (nothing when there are none, or they're there already)
third_party_repos() {
    local repos=() p list
    case "$family" in
        debian)
            if { [ "${ID:-}" = ubuntu ] || [[ " ${ID_LIKE:-} " == *" ubuntu "* ]]; } && ! grep -rqs cppiber/hyprland /etc/apt/sources.list.d/; then
                repos+=("$HYPR_PPA (a current Hyprland; Ubuntu's own is too old)")
            fi ;;
        fedora)
            while read -r p; do case "$p" in copr:*) repos+=("the ${p#copr:} COPR") ;; esac; done < <(read_list fedora) ;;
    esac
    [ "${#repos[@]}" -gt 0 ] || return 0
    list=$(printf '%s, ' "${repos[@]}")
    if [ "${#repos[@]}" -eq 1 ]; then echo "  This adds a third-party repository: ${list%, }"
    else echo "  This adds third-party repositories: ${list%, }"; fi
    echo "  (run by neither your distro nor Slate; Hyprland or Quickshell come from there)"
}
install_debian() {
    local req=() opt=() p
    while read -r p; do case "$p" in \?*) opt+=("${p#\?}") ;; *) req+=("$p") ;; esac; done < <(read_list debian)
    if [ "${ID:-}" = ubuntu ] || [[ " ${ID_LIKE:-} " == *" ubuntu "* ]]; then
        # ($HYPR_PPA, named by third_party_repos before the question; 26.04 and newer)
        if ! grep -rqs cppiber/hyprland /etc/apt/sources.list.d/; then
            sudo apt-get update
            sudo DEBIAN_FRONTEND=noninteractive apt-get install -y software-properties-common
            sudo add-apt-repository -y "$HYPR_PPA"
        fi
    fi
    sudo apt-get update
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "${req[@]}"
    for p in "${opt[@]}"; do
        if apt-cache show "$p" >/dev/null 2>&1; then sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "$p" || warn "Couldn't install $p"
        else warn "$p isn't available here; skipped"; fi
    done
}
install_fedora() {
    local req=() opt=() copr=() p
    while read -r p; do
        case "$p" in copr:*) copr+=("${p#copr:}") ;; \?*) opt+=("${p#\?}") ;; *) req+=("$p") ;; esac
    done < <(read_list fedora)
    have dnf || die "dnf wasn't found, and Fedora's packages are installed with it."
    sudo dnf install -y dnf-plugins-core >/dev/null 2>&1 || true
    for p in "${copr[@]}"; do sudo dnf -y copr enable "$p"; done
    # Fedora Workstation's tuned-ppd does power-profiles-daemon's job (and conflicts with it)
    if rpm -q tuned-ppd >/dev/null 2>&1; then
        local keep=(); for p in "${opt[@]}"; do [ "$p" = power-profiles-daemon ] || keep+=("$p"); done; opt=("${keep[@]}")
    fi
    sudo dnf install -y "${req[@]}"
    for p in "${opt[@]}"; do sudo dnf install -y "$p" >/dev/null 2>&1 || warn "$p isn't available here; skipped"; done
}
install_opensuse() {
    local req=() opt=() p
    while read -r p; do case "$p" in \?*) opt+=("${p#\?}") ;; *) req+=("$p") ;; esac; done < <(read_list opensuse)
    sudo zypper --non-interactive install "${req[@]}"
    for p in "${opt[@]}"; do sudo zypper --non-interactive install "$p" >/dev/null 2>&1 || warn "$p isn't available here; skipped"; done
}

# One package, by the distro's package manager (for the extras below)
install_one() {
    case "$family" in
        arch|artix) sudo pacman -S --needed --noconfirm "$1" ;;
        void) sudo xbps-install -y "$1" ;;
        debian) sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "$1" ;;
        fedora) sudo dnf install -y "$1" ;;
        opensuse) sudo zypper --non-interactive install "$1" ;;
    esac
}
# A terminal and a file manager: Slate's shortcuts, dock and desktop menu open them. Only
# offered when you have none of the usual ones (yours is used if you do; Settings → Default
# Apps picks between several).
#   ensure_one <what> <package to offer> <commands that count…>
ensure_one() {
    local what=$1 pkg=$2 c; shift 2
    for c in "$@"; do have "$c" && return 0; done
    if ask "There's no $what installed (Slate's shortcuts and dock open one). Install $pkg?"; then
        install_one "$pkg" && ok "Installed $pkg" || warn "Couldn't install $pkg"
    else warn "No $what: the shortcuts that open one won't do anything until you install one"; fi
}
# Bluetooth and NetworkManager are installed but not always switched on (Arch leaves them
# off); the Bluetooth and Wi-Fi panels are empty without them. Another network service
# already running (iwd on its own, systemd-networkd, connman) is left alone, with a note.
enable_services() {
    # Without systemd Slate doesn't switch services on for you (each init system has its own
    # way): it says which aren't running, with the command for yours (bin/slate-init)
    if [ ! -d /run/systemd/system ]; then
        local init="$ROOT/shell/bin/slate-init" svc hint rc info
        for svc in bluetooth network; do
            # (1 is "not running", the answer looked for: caught here, or `set -e` would take
            # it for a failure and end the installer on the spot, without a word)
            rc=0; "$init" service-active "$svc" || rc=$?
            [ "$rc" -eq 1 ] || continue
            hint=$("$init" service-hint "$svc")
            warn "The $svc service isn't running (Slate's $([ "$svc" = network ] && echo Wi-Fi || echo Bluetooth) panel needs it)${hint:+. To switch it on: $hint}"
        done
        # (read in full first: `grep -q` leaving at the first match would cut slate-init off
        # mid-answer, which `pipefail` counts as a failure, and the warning would never show)
        info=$("$init" info) || true
        case $'\n'"$info"$'\n' in *$'\nlogind=none\n'*) warn "elogind isn't running: without it Slate can't suspend, restart or shut down, lock before sleep, or show password prompts. See docs/INSTALL.md (Without systemd)." ;; esac
        return 0
    fi
    have systemctl || return 0
    local want=() other
    if systemctl cat bluetooth.service >/dev/null 2>&1 && ! systemctl is-enabled --quiet bluetooth.service 2>/dev/null; then
        want+=(bluetooth.service)
    fi
    if systemctl cat NetworkManager.service >/dev/null 2>&1 && ! systemctl is-active --quiet NetworkManager.service; then
        other=""
        for s in systemd-networkd iwd connman wicked netctl; do systemctl is-active --quiet "$s" 2>/dev/null && other="$s"; done
        if [ -n "$other" ]; then warn "$other runs your network; Slate's Wi-Fi panel needs NetworkManager (switch over yourself if you want it)"
        else want+=(NetworkManager.service); fi
    fi
    [ "${#want[@]}" -eq 0 ] && return 0
    if ask "Switch on ${want[*]} (for Slate's Bluetooth and Wi-Fi panels)?"; then
        sudo systemctl enable --now "${want[@]}" && ok "Switched on ${want[*]}" || warn "Couldn't switch on ${want[*]}"
    fi
}

# Releases too old for Slate's Hyprland 0.57+ / Quickshell 0.3+ (see docs/INSTALL.md)
too_old=""
case "${ID:-}" in
    ubuntu) version_ge "${VERSION_ID:-0}" 26.04 || too_old="Ubuntu ${VERSION_ID:-} (needs 26.04 or newer)" ;;
    debian) [ -n "${VERSION_ID:-}" ] && [ "${VERSION_ID%%.*}" -le 13 ] && too_old="Debian ${VERSION_ID} (needs testing or sid)" ;;
    fedora) version_ge "${VERSION_ID:-0}" 44 || too_old="Fedora ${VERSION_ID:-} (needs 44 or newer)" ;;
    opensuse-leap) too_old="openSUSE Leap (needs Tumbleweed)" ;;
esac
if [ -n "$too_old" ]; then
    warn "$too_old: its Hyprland and/or Quickshell are too old for Slate. See docs/INSTALL.md."
    # An answer given when installing is kept, so --update (which can't ask) carries on too
    # instead of failing every time on a release you've already said you'd like to try
    tried="$STATE_DIR/try-anyway"
    if [ "$UPDATE" -eq 1 ] && [ -f "$tried" ]; then
        ok "Carrying on: you chose to try Slate here when you installed it"
    elif ask "Try anyway?"; then
        if [ "$UPDATE" -eq 0 ]; then (umask 077; mkdir -p "$STATE_DIR" && echo "$too_old" > "$tried") || true; fi
    else
        exit 1
    fi
fi

# --update: this version may need packages the last one didn't. If any are missing, stop
# (code 3) so the full installer can be run instead.
# Slate Software's apps come from Flathub: set up for everyone along with the packages, where the
# distro's flatpak package doesn't do it itself (Arch's does)
add_flathub() {
    have flatpak || return 0
    if ! flatpak remotes --columns=name 2>/dev/null | grep -qx flathub; then
        if sudo flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo; then
            ok "Flathub set up, for Slate Software's apps"
        else warn "Couldn't set up Flathub; Slate Software says how when you open it"; fi
    fi
    # Flatpak's folder for everyone's apps, made now: Flatpak only makes it on its first install,
    # and Slate's launcher only sees new apps in folders that were there when Slate started
    local apps=/var/lib/flatpak/exports/share/applications
    [ -d "$apps" ] || sudo mkdir -p "$apps" || warn "Couldn't make $apps; the first app you install from Software shows after a restart"
}
# ...and its list of apps got now: Flatpak only gets it on its first update or install, so Slate
# Software was empty on a new computer. (Software gets it itself too, if it's still missing.)
# Through Flatpak's own helper, as you: no password
fetch_flathub_apps() {
    have flatpak || return 0
    local said
    # (it says "progress" only when it got it: already there, or no Flathub, is a plain "ok")
    if said=$(python3 "$1/scripts/software.py" fetch-catalog --if-missing 2>/dev/null); then
        case "$said" in *progress*) ok "Flathub's list of apps, for Slate Software" ;; esac
    else warn "Couldn't get Flathub's list of apps just now (offline?); Slate Software gets it when you open it"; fi
}

needs_installer() { echo; warn "$*"; warn "Run ./install.sh from this version of Slate to finish updating."; exit 3; }
if [ "$UPDATE" -eq 1 ]; then
    step "1. Packages"
    sys="$ROOT/shell/bin/slate-system"
    missing=$(bash "$sys" --check | sed -n 's/^package //p' | paste -sd ' ')
    # Updating from inside Slate: install them now, with Slate's password prompt
    if [ -n "$missing" ] && [ -n "${WAYLAND_DISPLAY:-}" ] && have pkexec; then
        echo "  Installing the packages this version needs: $missing"
        bash "$sys" --fix --packages && missing=$(bash "$sys" --check | sed -n 's/^package //p' | paste -sd ' ')
    fi
    [ -z "$missing" ] || needs_installer "This version needs packages you don't have: $missing"
    ok "Everything this version needs is installed"
fi

if [ "$DEPS" -eq 1 ]; then
    step "1. Packages"
    case "$family" in
        arch|artix|void|debian|fedora|opensuse)
            echo "  Slate needs these packages (packaging/$family.txt):"
            read_list "$family" | tr '\n' ' ' | fold -s -w 76 | sed 's/^/    /'; echo
            third_party_repos
            if ask "Install them now (uses sudo)?"; then "install_$family"; ok "Packages installed"
            else warn "Skipped; install them yourself before using Slate"; fi
            ensure_one "terminal" kitty kitty foot alacritty ghostty wezterm konsole gnome-terminal kgx ptyxis xfce4-terminal
            ensure_one "file manager" nautilus nautilus dolphin thunar nemo pcmanfm pcmanfm-qt caja
            add_flathub
            enable_services ;;
        nixos)
            warn "On NixOS, add the packages in packaging/nixos.nix to your configuration, rebuild, then run: ./install.sh --no-deps"
            exit 1 ;;
        gentoo)
            echo "  On Gentoo, Slate leaves emerge to you (USE flags, overlays and build time are yours to choose)."
            echo "  It needs these (packaging/gentoo.txt; a ? marks the optional ones):"
            read_list gentoo | tr '\n' ' ' | fold -s -w 76 | sed 's/^/    /'; echo
            warn "Emerge them (Hyprland 0.57+ from hyproverlay, Quickshell from GURU; see docs/INSTALL.md), then run: ./install.sh --no-deps"
            exit 1 ;;
        *)
            warn "Slate doesn't know this distro; install the packages listed in docs/INSTALL.md yourself, then run: ./install.sh --no-deps"
            exit 1 ;;
    esac
fi

# ---- 2. Hyprland and Quickshell -------------------------------------------------------
step "2. Checking Hyprland and Quickshell"
problems=0
if have Hyprland; then
    hv=$(Hyprland --version 2>/dev/null | grep -oP 'Hyprland \K[0-9]+\.[0-9]+(\.[0-9]+)?' | head -1 || true)
    # Some environments refuse to run Hyprland outside a session; ask the package manager instead
    if [ -z "$hv" ]; then
        hv=$({ pacman -Q hyprland 2>/dev/null | awk '{print $2}'; dpkg-query -W -f='${Version}' hyprland 2>/dev/null; rpm -q --qf '%{VERSION}' hyprland 2>/dev/null; } | grep -oP '^[0-9]+\.[0-9]+(\.[0-9]+)?' | head -1 || true)
    fi
    if [ -n "$hv" ] && version_ge "$hv" "$HYPR_MIN"; then ok "Hyprland $hv"
    else warn "Hyprland ${hv:-(unknown version)} is too old: Slate needs $HYPR_MIN or newer (the Lua config). See docs/INSTALL.md"; problems=1; fi
    have start-hyprland || { warn "start-hyprland (Hyprland's launcher) wasn't found; the Slate session needs it"; problems=1; }
else
    warn "Hyprland isn't installed. See docs/INSTALL.md for your distro"; problems=1
fi
if have qs; then
    qv=$(qs --version 2>/dev/null | grep -oP 'Quickshell \K[0-9]+\.[0-9]+(\.[0-9]+)?' | head -1 || true)
    if [ -n "$qv" ] && version_ge "$qv" "$QS_MIN"; then ok "Quickshell $qv"
    else warn "Quickshell ${qv:-(unknown version)} is too old: Slate needs $QS_MIN or newer"; problems=1; fi
else
    warn "Quickshell isn't installed."
    if { [ "$family" = debian ] || [ "$family" = opensuse ]; } && ask "Your distro doesn't package Quickshell 0.3. Build it from source now (about 5–10 minutes)?"; then
        "$ROOT/packaging/build-quickshell.sh" && ok "Quickshell built and installed" || { warn "Quickshell couldn't be built"; problems=1; }
    else
        warn "See docs/INSTALL.md for your distro"; problems=1
    fi
fi
if [ "$problems" -ne 0 ]; then
    [ "$UPDATE" -eq 1 ] && needs_installer "Some requirements are missing (above)."
    echo
    ask "Some requirements are missing (above). Carry on and put Slate in place anyway?" || exit 1
fi

# ---- 3. Fonts -------------------------------------------------------------------------
# Geist, Geist Mono and the Tabler icons ship with Slate in shell/fonts, and Slate loads them
# itself. Geist and Geist Mono are also installed for your other apps (terminals use Geist Mono
# when it's the code font), each unless it's installed already from elsewhere. Slate's own copy
# is kept up to date on every install and update.
step "3. Fonts"
fontdir="${XDG_DATA_HOME:-$HOME/.local/share}/fonts/Geist"
fonts_changed=0
for fam in "Geist" "Geist Mono"; do
    file=${fam// /}                                   # Geist / GeistMono
    # installed from somewhere other than Slate's copy? (a package, or fonts you added)
    # (not `grep -q`: it leaves at the first match, fc-list is cut off, and `pipefail` then
    # calls the whole check a failure, so a font that is installed would be installed again)
    if fc-list : family file 2>/dev/null | grep -vE "^$fontdir/$file-(Italic-)?Variable\.ttf:" | grep -iE "(: |,)$fam(,|$)" >/dev/null; then
        ok "$fam is installed"; continue
    fi
    mkdir -p "$fontdir"
    for f in "$ROOT"/shell/fonts/"$file"-*Variable.ttf; do
        dest="$fontdir/$(basename "$f")"
        cmp -s "$f" "$dest" && continue
        # copy then move, so apps with the old file open never see a half-written font
        cp "$f" "$dest.tmp" && mv -f "$dest.tmp" "$dest"
        fonts_changed=1
    done
    ok "$fam: installed (bundled with Slate) in $fontdir"
done
if [ "$fonts_changed" -eq 1 ]; then
    cp "$ROOT"/shell/fonts/Geist-LICENSE.txt "$fontdir/"
    fc-cache -f "$fontdir" >/dev/null 2>&1 || true
fi
ok "Icon font: bundled with Slate"

# ---- 4. Slate itself ------------------------------------------------------------------
# Slate's code goes in $CODE, once for everyone on the computer, owned by root so nothing running
# as one person can change what another runs. Your own files stay in ~/.config/slate ($DEST):
#   settings.json (Slate's settings), hypr/ (your Hyprland tweaks) and user/ (your own QML)
# --link instead makes ~/.config/slate a link to this checkout (for development): the code and
# your files are then one folder, and Slate runs from there for you.
step "4. Slate"
KEEP=(settings.json hypr user)     # (the same list as KEEP in shell/scripts/update.py)

# stage_code <dir>: this version of Slate, ready to put in place, made in <dir>
stage_code() {
    local d=$1
    cp -a "$ROOT/shell" "$d"
    # Python's caches from running the scripts in this checkout, and a checkout's own files
    # (when it's been --link'ed) aren't part of Slate
    find "$d" -name __pycache__ -prune -exec rm -rf {} +
    local k; for k in "${KEEP[@]}"; do rm -rf "${d:?}/$k"; done
    rm -f "$d/.manifest" "$d"/*.bak*
    # The package lists, so Slate can tell when a version needs packages you don't have
    mkdir -p "$d/packaging" && cp "$ROOT"/packaging/*.txt "$d/packaging/"
    # Its version (a release's, or this checkout's) and a fingerprint of each of its files, so
    # Settings → Updates can tell which have been changed before an update replaces them
    [ -f "$d/VERSION" ] || { v=$(git -C "$ROOT" describe --tags 2>/dev/null || true); [ -z "$v" ] || echo "$v" > "$d/VERSION"; }
    chmod +x "$d"/bin/* "$d"/scripts/*.sh "$d"/scripts/*.py "$d"/greeter/run-greeter.sh "$d"/session/slate-session 2>/dev/null || true
    (cd "$d" && find . -type f ! -path '*/.*' ! -path '*/__pycache__/*' ! -path ./VERSION -printf '%P\0' \
        | sort -z | xargs -0 sha256sum) > "$d/.manifest"
}

# place_code <staged>: put it in $CODE. Root's (the usual): with sudo, made root's and readable
# by everyone, the version before kept in $CODE.previous. Yours: replaced in place, as you.
place_code() {
    local new=$1
    if code_is_yours; then
        find "$CODE" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
        cp -a "$new/." "$CODE/"
        ok "Put Slate in $CODE (a folder of yours, so no password)"
        return 0
    fi
    sudo rm -rf "$CODE.new"
    sudo cp -a "$new" "$CODE.new"
    sudo chown -R root:root "$CODE.new"
    sudo chmod -R u+rwX,go+rX,go-w "$CODE.new"
    if [ -d "$CODE" ]; then sudo rm -rf "$CODE.previous"; sudo mv "$CODE" "$CODE.previous"; fi
    sudo mv "$CODE.new" "$CODE"
    ok "Put Slate in $CODE, for everyone on this computer"
}

# your_folder: ~/.config/slate holding only your files. A copy of Slate of your own from before
# it was installed for everyone (its code in there too), or a --link to a checkout, is moved
# aside whole, and your files are brought back from it.
your_folder() {
    local from="" b=""
    if [ -L "$DEST" ]; then
        from=$(readlink -f "$DEST"); rm "$DEST"
    elif [ -f "$DEST/shell.qml" ]; then
        b="$DEST.before-shared"; [ ! -e "$b" ] || b="$b-$(date +%Y%m%d-%H%M%S)"
        mv "$DEST" "$b"; from=$b
    fi
    mkdir -p "$DEST"
    [ -n "$from" ] || return 0
    local k; for k in "${KEEP[@]}"; do [ ! -e "$from/$k" ] || cp -a "$from/$k" "$DEST/"; done
    if [ -n "$b" ]; then ok "Your own copy of Slate is now kept in $b (your settings and tweaks stay in $DEST)"
    else ok "Your settings and tweaks copied into $DEST from $from"; fi
}

mkdir -p "$(dirname "$DEST")"
if [ "$LINK" -eq 1 ]; then
    if [ -L "$DEST" ] && [ "$(readlink -f "$DEST")" = "$ROOT/shell" ]; then
        ok "$DEST already links to this folder"
    else
        # (your own files, held a moment while the link goes in: in the runtime folder, yours
        # alone, never /tmp. The same rule as bin/slate's)
        RUNTIME="${XDG_RUNTIME_DIR:-}"
        [ -n "$RUNTIME" ] || { RUNTIME="${XDG_STATE_HOME:-$HOME/.local/state}/slate/run"; mkdir -p "$RUNTIME" && chmod 700 "$RUNTIME"; }
        keep=$(mktemp -d "$RUNTIME/slate-link.XXXXXX")
        for k in "${KEEP[@]}"; do [ -e "$DEST/$k" ] && cp -a "$DEST/$k" "$keep/"; done
        if [ -e "$DEST" ] || [ -L "$DEST" ]; then
            b="$DEST.before-link"; rm -rf "$b"; mv "$DEST" "$b"; ok "Moved what was in $DEST to $b"
        fi
        ln -s "$ROOT/shell" "$DEST"; ok "Linked $DEST -> $ROOT/shell"
        for k in "${KEEP[@]}"; do [ -e "$keep/$k" ] && [ ! -e "$DEST/$k" ] && cp -a "$keep/$k" "$DEST/"; done
        rm -rf "$keep"; ok "Kept your settings and your own tweaks"
    fi
else
    # (an update from Settings has no password to give: when the copy for everyone is root's,
    # it needs installing in full, which asks for one)
    if [ "$UPDATE" -eq 1 ] && ! code_is_yours; then
        echo "  This version is installed for everyone on the computer, which needs your password: run ./install.sh"
        exit 3
    fi
    code_is_yours || [ "$UPDATE" -eq 1 ] \
        || ask "Install Slate for everyone on this computer, in $CODE (uses sudo)? Your settings stay yours, in $DEST." \
        || die "Slate wasn't installed. Run ./install.sh again when you're ready."
    staged=$(mktemp -d)
    stage_code "$staged/slate"
    place_code "$staged/slate"
    rm -rf "$staged"
    # (a copy for everyone that's yours is a computer of yours for working on Slate: what the others
    # need beside it is asked about, since it needs sudo, and never on an update)
    if [ "$UPDATE" -eq 0 ]; then
        if ! code_is_yours || ask "Make the slate command, Slate Settings' icon, the cursors and fonts available to everyone on this computer (uses sudo)?"; then
            for_everyone
        fi
    fi
    your_folder
fi
SLATE=$(code_in_use)          # where your Slate runs from now
[ "$UPDATE" -eq 1 ] || fetch_flathub_apps "$SLATE"
# Files for your own tweaks, with instructions in them, where they don't exist yet
sh "$SLATE/scripts/user-files.sh" "$DEST" >/dev/null && ok "Your own tweaks go in $DEST/hypr and $DEST/user (instructions inside)"
mkdir -p "$(dirname "$BIN_LINK")"
ln -sfn "$SLATE/bin/slate" "$BIN_LINK"; ok "The slate command: $BIN_LINK"
# Slate Settings' and Notes' window icons: a (hidden) desktop entry each plus the icon in the
# user's icon theme
data="${XDG_DATA_HOME:-$HOME/.local/share}"
mkdir -p "$data/applications"
for a in settings notes; do
    [ -f "$SLATE/data/slate-$a.desktop" ] || continue
    sed "s|@SLATE@|$SLATE/bin/slate|" "$SLATE/data/slate-$a.desktop" > "$data/applications/slate-$a.desktop"
    for s in 512 256 128 64 48 32 16; do
        install -D -m 644 "$SLATE/assets/icon/$a-$s.png" "$data/icons/hicolor/${s}x${s}/apps/slate-$a.png"
    done
done
have gtk-update-icon-cache && gtk-update-icon-cache -q -t "$data/icons/hicolor" 2>/dev/null || true
ok "Settings and Notes icons and desktop entries"
# Slate Cursors (the session's mouse cursor): linked where Hyprland and apps look for themes
mkdir -p "$data/icons"
ln -sfn "$SLATE/cursors/Slate-Cursors" "$data/icons/Slate-Cursors"; ok "Slate Cursors"
# Floating windows' title bars are Slate's own, with nothing to build. Hyprbars (the optional
# Hyprland plugin for them) is built only when chosen: Settings → Windows → Title bars, or
# `slate build-hyprbars`. A build that's already there is left as it is.
# Icon theme: Papirus-Dark (its coloured folders back Settings → Appearance → Folder colour),
# offered when you haven't picked an icon theme of your own. Asked, never just done: the icon
# theme is one setting shared by every desktop you log in to, not only Slate.
if [ "$UPDATE" -eq 0 ] && have gsettings && { [ -d /usr/share/icons/Papirus-Dark ] || [ -d /run/current-system/sw/share/icons/Papirus-Dark ]; }; then
    cur=$(gsettings get org.gnome.desktop.interface icon-theme 2>/dev/null | tr -d "'") || true
    case "$cur" in
        ""|Adwaita|AdwaitaLegacy|hicolor|default|gnome|breeze|breeze-dark|Yaru*|elementary)
            if ask "Use Papirus-Dark icons? Slate's Folder color setting needs it, and it changes the icon theme for GTK and Qt apps on your other desktops too."; then
                # What it was, so --uninstall can put it back
                (umask 077; mkdir -p "$STATE_DIR" && printf '%s\n' "$cur" > "$STATE_DIR/previous-icon-theme") || true
                "$SLATE/scripts/folder-colour.py" --icon-theme Papirus-Dark \
                    && ok "Icon theme: Papirus-Dark${cur:+ (was $cur)}" || warn "Slate couldn't set the icon theme to Papirus-Dark"
            else
                ok "Icon theme: keeping yours${cur:+ ($cur)}. To change it later: Settings → Icons → Icon theme"
            fi ;;
        Papirus*|ePapirus*|Slate-Icons) ok "Icon theme: $cur" ;;
        *) ok "Icon theme: keeping yours ($cur); Papirus-Dark is installed if you want it (Folder color needs it)" ;;
    esac
fi
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) warn "~/.local/bin isn't on your PATH; add it to use the slate command in a terminal" ;; esac
# --update: the login session's two files are copied into place as root. If this version
# changed them, put the new ones there now (Slate's password prompt, before Slate restarts),
# or say how to
if [ "$UPDATE" -eq 1 ]; then
    # (`grep -x … >/dev/null`, not `grep -q`: see the fonts step)
    if "$SLATE/bin/slate-system" --check | grep -x session >/dev/null; then
        if [ -n "${WAYLAND_DISPLAY:-}" ] && have pkexec && "$SLATE/bin/slate-system" --fix >/dev/null 2>&1; then
            ok "Updated the login session"
        else
            warn "This version changes the login session; to finish: $SLATE/bin/slate-system --fix"
        fi
    fi
fi
# If Slate is running (updating from inside it), restart it on the new code. Only then: on
# another desktop `slate restart` would start Slate over it.
if [ -n "${WAYLAND_DISPLAY:-}" ] && slate_running; then "$SLATE/bin/slate" restart && ok "Restarted Slate"; fi
if [ "$UPDATE" -eq 1 ]; then
    echo; echo "${G}${B}Slate is updated.${N}"
    exit 0
fi

# ---- 5. Login session -----------------------------------------------------------------
step "5. \"Slate\" on the login screen"
# (NixOS manages /usr/share and /etc itself: the session and the login screen are set up in its
# configuration, and the two helpers below have nowhere to write)
if [ "$family" = nixos ]; then
    warn "On NixOS, add the Slate session in your configuration (services.displayManager.sessionPackages) rather than here. See docs/INSTALL.md (NixOS)."
else
    echo "  Adds two files: /usr/local/bin/slate-session and /usr/share/wayland-sessions/slate.desktop"
    echo "  and Slate's root helpers in $HELPERS, owned by root: what Slate runs with your"
    echo "  password later (packages, this session, the login screen, Private Mode's camera switch)"
    echo "  is then never a script in your home, which anything running as you could change"
fi
# The helpers are copied by shell/bin/slate-helpers-install, which then runs the one named from
# its root-owned place. It's run from this release ($ROOT), not from $DEST: this is the folder
# you chose to run the installer from, so sudo trusts nothing it wasn't already trusting, where
# $DEST is a well-known path that has sat in your home since it was copied.
if [ "$family" = nixos ]; then :
elif ask "Add the Slate session (uses sudo)?"; then
        # (its two files are taken from this checkout, which is yours: the copy for everyone is root's)
    sudo "$ROOT/shell/bin/slate-helpers-install" "$ROOT/shell" slate-session-install "$ROOT/shell" | sed 's/^/  /'
else
    warn "Skipped. Later: run ./install.sh again"
fi

# ---- 6. Slate's login screen (optional) -----------------------------------------------
if [ "$LOGIN" -eq 1 ]; then
    step "6. Slate's login screen (greetd)"
    if [ "$family" = nixos ]; then
        warn "On NixOS, set greetd up in your configuration (services.greetd) rather than here. See docs/INSTALL.md (NixOS)."
    elif ! have greetd && [ ! -x /usr/bin/greetd ] && [ ! -x /usr/sbin/greetd ]; then
        warn "greetd isn't installed; install it, then run: ./install.sh --login-screen"
    else
        echo "  This replaces your computer's login screen with Slate's (greetd). If it breaks, it can"
        echo "  stop you logging in: each copy is tested before it's installed and a basic fallback is"
        echo "  kept, and from a text console (Ctrl+Alt+F3) this puts your old one back:"
        echo "    sudo $HELPERS/slate-greeter-install --revert"
        echo "  Changes to Slate and updates to Hyprland, Quickshell or greetd can need it updated;"
        echo "  Slate asks when (each update needs your password)."
        if ask "Switch the login screen to Slate's (uses sudo)?"; then
            sudo "$ROOT/shell/bin/slate-helpers-install" "$ROOT/shell" slate-greeter-install | sed 's/^/  /'
            echo "  If your distro used another display manager (GDM, SDDM, LightDM), switch to greetd:"
            echo "    sudo systemctl disable <your-dm> && sudo systemctl enable greetd"
        fi
    fi
fi

echo
echo "${G}${B}Slate is installed.${N} Log out, pick \"Slate\" on the login screen, and log in."
echo "  Settings: Super+Z   ·   Apps: Super+Space   ·   Keys and more: docs/INSTALL.md"
echo "  Your own Hyprland tweaks (shortcuts, rules, monitors, startup apps): ~/.config/slate/hypr/"
