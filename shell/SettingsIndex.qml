pragma Singleton

// Every Slate setting, for searching: Settings' All Settings page and the app launcher.
//  - curated: pages and settings with extra words to find them by ("dpi" finds Interface
//    size), kept by hand
//  - each setting's label, description and heading, read from SettingsWindow.qml
//    (scripts/settings-index.py), so new settings are found without adding them here
// search() ranks both together.

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    // Every Settings page, in order, each a tile on All Settings (the first page). The ones used
    // most are also down the sidebar; the rest (more: true) are reached from All Settings. A page
    // that belongs to another (parent: its id, linked from the top of it) goes back there, and
    // keeps that page lit in the sidebar.
    // SettingsWindow shows these; the launcher and search use the icons and names below.
    readonly property var pages: [
        { id: "general", label: "General", icon: 0xEB20, about: "Your account, location, night light and clipboard history", file: "GeneralPage" },
        { id: "appearance", label: "Appearance", icon: 0xEB01, about: "Theme, colors, glass, fonts, size and motion; wallpaper and icons from here", file: "AppearancePage" },
        { id: "wallpaper", label: "Wallpaper", icon: 0xEF56, more: true, parent: "appearance", about: "Your desktop picture: your own, Slate's, and changing by itself", file: "WallpaperPage" },
        { id: "icons", label: "Icons", icon: 0xF1D4, more: true, parent: "appearance", about: "The icon theme, folder colors, and how app icons look", file: "IconsPage" },
        { id: "displays", label: "Displays", icon: 0xEA89, about: "Resolution, scale, rotation and arranging your screens", file: "DisplaysPage" },
        { id: "input", label: "Input", icon: 0xEBD6, about: "Keyboard layouts, key repeat, the mouse and the touchpad", file: "InputPage" },
        { id: "sound", label: "Sound", icon: 0xEB51, about: "Speakers, microphones, volume and sound effects", file: "SoundPage" },
        { id: "power", label: "Power", icon: 0xEA38, more: true, about: "Power mode, the charging limit, the lid and the power button", file: "PowerPage" },
        { id: "windows", label: "Windows", icon: 0xEFE6, about: "Tiling, scrolling or floating, gaps, borders, focus and Super+Tab", file: "WindowsPage" },
        { id: "workspaces", label: "Workspaces", icon: 0xEDBA, about: "Switching, wrapping round, indicators and the overview", file: "WorkspacesPage" },
        { id: "notifications", label: "Notifications", icon: 0xEA35, more: true, about: "Where pop-ups go, how long they stay, Do Not Disturb", file: "NotificationsPage" },
        { id: "storage", label: "Storage", icon: 0xEA88, more: true, about: "How full your drives are, what's using the space, and freeing some", file: "StoragePage" },
        { id: "timers", label: "Timers", icon: 0xEA70, more: true, about: "A drink reminder and a focus timer, on the menu bar or the dock", file: "TimersPage" },
        { id: "accessibility", label: "Accessibility", icon: 0xEBA9, about: "Easier to see and use: a screen reader, zoom, contrast, text size, an on-screen keyboard", file: "AccessibilityPage" },
        { id: "wifi", label: "Network", icon: 0xF09F, about: "Your connection, wired and Wi-Fi, and networks to join", file: "WifiPage" },
        { id: "bluetooth", label: "Bluetooth", icon: 0xEA37, about: "Pairing and connecting devices", file: "BluetoothPage" },
        { id: "printers", label: "Printers", icon: 0xEB0E, more: true, about: "Adding printers, test pages, and scanning", file: "PrintersPage" },
        { id: "webcam", label: "Webcam", icon: 0xEA54, more: true, about: "The camera's picture: brightness, color, light and flicker", file: "WebcamPage" },
        { id: "bar", label: "Menu Bar", icon: 0xEAD7, more: true, about: "Position, auto-hide, and what it shows", file: "BarPage" },
        { id: "control", label: "Control Center", icon: 0xEB3F, more: true, about: "Its quick switches: which ones, and in what order", file: "ControlPage" },
        { id: "dock", label: "Dock", icon: 0xEAD3, more: true, about: "Position, auto-hide, icon size and magnification", file: "DockPage" },
        { id: "launcher", label: "Launcher", icon: 0xEB1C, more: true, about: "App descriptions and ordering by use", file: "LauncherPage" },
        { id: "spaces", label: "Spaces", icon: 0xEEF6, more: true, about: "Saved sets of workspaces, and how their windows are marked", file: "SpacesPage" },
        { id: "hotcorners", label: "Hot Corners", icon: 0xF7A0, more: true, about: "Actions for the corners of the screen", file: "HotCornersPage" },
        { id: "users", label: "Users", icon: 0xEBF2, more: true, about: "The people on this computer: adding, changing and removing accounts", file: "UsersPage" },
        { id: "lock", label: "Security", icon: 0xEAE2, more: true, about: "Locking, screen off and sleep when idle; the login screen and the firewall", file: "LockPage" },
        { id: "unlock", label: "Face, Fingerprint & Keys", icon: 0xEA9B, more: true, parent: "lock", about: "Unlocking the lock screen without typing your password", file: "UnlockPage" },
        { id: "screensaver", label: "Screensaver", icon: 0xEAF8, more: true, about: "A clock, your wallpaper, a slideshow or videos while you're away", file: "ScreensaverPage" },
        { id: "shortcuts", label: "Shortcuts", icon: 0xEA78, more: true, about: "Every keyboard shortcut, searchable", file: "ShortcutsPage" },
        { id: "apps", label: "Default Apps", icon: 0xEBB6, more: true, about: "Terminal, browser, files, editor and calculator", file: "AppsPage" },
        { id: "startup", label: "Startup Apps", icon: 0xEC45, more: true, about: "Apps that open when you log in", file: "StartupPage" },
        { id: "apprules", label: "App Rules", icon: 0xEFD6, more: true, about: "Where and how an app's windows open: a workspace, floating, full screen", file: "AppRulesPage" },
        { id: "datetime", label: "Region", icon: 0xEA70, more: true, about: "Time zone, the clock, and how dates and temperatures are written", file: "DateTimePage" },
        { id: "apptheming", label: "App Theming", icon: 0xEB01, more: true, parent: "appearance", about: "Other apps following Slate's colors: terminals, editors, GTK, Qt…", file: "AppThemingPage" },
        { id: "screenshots", label: "Screenshots", icon: 0xF201, more: true, about: "Where they're saved, their names, marking up, and recording", file: "ScreenshotsPage" },
        { id: "assistant", label: "Assistant", icon: 0xF014, more: true, about: "AI agents using Slate: what they may do and see", file: "AssistantPage" },
        { id: "updates", label: "Updates", icon: 0xEA96, more: true, about: "New versions of Slate: what's new, updating and going back", file: "UpdatesPage" },
        { id: "transfer", label: "Import & Export", icon: 0xF07A, more: true, about: "Your settings in one file, to keep or take to another computer", file: "TransferPage" },
        { id: "debug", label: "Debug", icon: 0xEA48, more: true, about: "Fixes for when something hasn't caught up", file: "DebugPage" },
        // About is always last
        { id: "about", label: "About", icon: 0xEAC5, more: true, about: "Slate's files, and restarting it", file: "AboutPage" }
    ]
    // Each page's file in settings/pages/ (without ".qml"), All Settings (overview) included:
    // what the window loads for it, and what settings-index.py reads
    function pageFile(id) {
        if (id === "overview") return "OverviewPage";
        const p = pages.find(x => x.id === id);
        return p ? p.file : "";
    }
    // Each page's icon and name by its id, All Settings (overview) included
    readonly property var pageIcons: {
        const icons = { overview: 0xEA03 };
        for (const p of pages) icons[p.id] = p.icon;
        return icons;
    }
    readonly property var pageNames: {
        const names = { overview: "All Settings" };
        for (const p of pages) names[p.id] = p.label;
        return names;
    }
    readonly property var curated: [
        // [name, page, extra search words]
        // The name is what's on the page, exactly: a setting's label (the words are then lent to
        // that row), one of the page's headings, or the page's own name. Anything else is a
        // second result that leads to the top of the page rather than to the setting, so other
        // ways of saying it go in the words (tests/static/test_consistency.py checks every name)
        ["General settings", "general", "settings preferences account"],
        ["Appearance", "appearance", "look theme colors style fonts colours"],
        ["Preset", "appearance", "theme presets look style liquid glass colors colours"],
        ["Debug", "debug", "troubleshooting troubleshoot fix problems resync sync login screen greeter"],
        ["Webcam", "webcam", "camera webcam video picture preview face call meeting"],
        ["Brightness", "webcam", "webcam camera picture light dark"],
        ["Contrast", "webcam", "webcam camera picture"],
        ["Color", "webcam", "webcam camera saturation vivid color colors colours"],
        ["Sharpness", "webcam", "webcam camera picture sharp soft"],
        ["Gain", "webcam", "webcam camera dim dark grain noise iso"],
        ["Gamma", "webcam", "webcam camera mid tones midtones"],
        ["Color temperature", "webcam", "webcam camera white balance warm cool color temperature kelvin"],
        ["Exposure", "webcam", "webcam camera bright dark shutter"],
        ["Backlight compensation", "webcam", "webcam camera backlit window behind"],
        ["Screensaver", "screensaver", "screen saver idle clock slideshow away burn-in oled"],
        ["App Theming", "apptheming", "theme other apps colors dark light accent gtk qt kde terminal editor colours"],
        ["Apps", "apptheming", "theme other apps app theming colors match follow install download get website homepage terminal editor colours"],
        ["Welcome", "about", "welcome introduction tour first start getting started setup onboarding"],
        ["Opacity", "appearance", "glass glassy liquid frosted translucent transparent see-through blur acrylic windows opacity"],
        ["Blur strength", "appearance", "glass blur strength frosted windows"],
        ["Gloss", "appearance", "glass glossy sheen shiny highlight windows"],
        ["Reserve space", "dock", "dock reserve space exclusive windows under overlap keep clear room"],
        ["Style", "dock", "dock floating attached detached rounded gap lift off the edge"],
        ["Clock and weather", "dock", "dock clock time weather temperature forecast widget date"],
        ["Style", "bar", "menu bar floating attached detached rounded gap inset island"],
        ["Shadow on hover", "appearance", "menu bar shadow hover pointer drop shadow"],
        ["Menu bar gloss", "appearance", "menu bar glass glossy sheen shiny highlight containers"],
        ["Dock gloss", "appearance", "dock glass glossy sheen shiny highlight icons tiles"],
        ["Fast blur", "appearance", "blur performance smooth lag xray wallpaper"],
        ["Blur quality", "appearance", "blur passes smooth performance"],
        ["Assistant", "assistant", "assistant ai agent agents claude chatgpt codex gemini copilot mcp server tools nova opencode goose antigravity ollama local model offline"],
        ["Let assistants use Slate", "assistant", "assistant ai agent switch on off enable allow mcp risks privacy"],
        ["Talk to Nova", "assistant", "voice speak talk speech dictate dictation microphone mic hold push to talk whisper transcribe nova assistant"],
        ["Speech model", "assistant", "voice speech model whisper download delete microphone talk nova"],
        ["Updates", "updates", "update upgrade new version release what's new check latest go back revert downgrade"],
        ["Check for updates", "updates", "update notification daily automatic new version"],
        ["Apps and this computer's system", "updates", "software flathub flatpak system packages pacman upgrade"],
        ["Tell me about app and system updates", "updates", "software notification daily flathub system packages"],
        ["Spaces", "spaces", "saved workspaces presets layouts sessions restore badges borders"],
        ["Theme", "appearance", "dark light auto automatic dark mode light mode appearance"],
        ["Accent color", "appearance", "color highlight"],
        ["Color", "appearance", "colorful monotone monochrome pastel variety colors colourful colours"],
        ["Interface font", "appearance", "typeface"],
        ["Code font in your apps", "appearance", "monospace monospaced typeface terminal editor other apps fontconfig geist mono undo put back"],
        ["Quick Look in Dolphin and Thunar", "apps", "quick look preview space file manager dolphin thunar menu right-click"],
        ["Interface size", "appearance", "scale scaling zoom bigger smaller text size font size dpi hidpi"],
        ["Rounded screen corners", "appearance", ""],
        ["Shadows", "appearance", "shadow drop shadow flat elevation depth"],
        ["Darkness", "appearance", "shadow opacity dark strength"],
        ["Softness", "appearance", "shadow blur soft hard edge"],
        ["Spread", "appearance", "shadow spread size grow"],
        ["Distance", "appearance", "shadow offset distance drop"],
        ["Direction", "appearance", "shadow angle direction light"],
        ["Rounded UI elements", "appearance", "square corners sharp hard edges radius rounding windows buttons panels"],
        ["Location", "general", "weather city town sunrise sunset"],
        ["Night Light", "general", "blue light warm schedule temperature"],
        ["Volume keys", "sound", "sound tick click audio feedback volume"],
        ["Notifications", "sound", "sound chime alert ding audio notifications volume"],
        ["Questions and warnings", "sound", "sound attention alert confirm confirmation password prompt warning critical urgent audio volume"],
        ["Nova's answer", "sound", "sound nova answer answered reply bloom chime audio volume"],
        ["Clicks", "sound", "sound click tap button feedback audio ui volume"],
        ["Switching", "sound", "sound swish whoosh workspace window switcher overview audio volume"],
        ["Welcome", "sound", "sound login startup chime audio session start volume"],
        ["Goodbye", "sound", "sound logout log off shutdown shut down restart reboot audio session end volume"],
        ["Sound effects", "sound", "sounds volume alert tick click quiet loud"],
        ["Sound", "sound", "audio speakers headphones output input microphone volume mute"],
        ["Play sound through", "sound", "output speakers headphones device audio"],
        ["Microphone", "sound", "input mic recording device"],
        ["Input", "input", "keyboard and mouse touchpad trackpad pointer typing layouts"],
        ["Add a layout", "input", "keyboard layout language qwerty azerty dvorak region"],
        ["Caps Lock key", "input", "capslock ctrl escape remap"],
        ["Num Lock on at login", "input", "numlock number pad keypad numpad numbers startup boot login screen"],
        ["Repeat delay", "input", "key repeat hold keyboard"],
        ["Repeat speed", "input", "key repeat rate hold keyboard"],
        ["Pointer speed", "input", "mouse touchpad trackpad sensitivity cursor speed"],
        ["Acceleration", "input", "mouse acceleration flat adaptive"],
        ["Natural scrolling", "input", "reverse scroll direction"],
        ["Pointer size", "input", "cursor size mouse pointer big large"],
        ["Pointer style", "input", "cursor theme pointer mouse arrow pack style look bibata adwaita"],
        ["Pointer in your apps", "input", "cursor theme pointer mouse other apps gtk kde qt x11 everywhere same match undo put back"],
        ["More pointer styles", "input", "install download cursor theme pack phinger apple macos bibata nordzy rose pine catppuccin get more pointers"],
        ["Tap to click", "input", "touchpad trackpad tap"],
        ["Ignore while typing", "input", "touchpad palm rejection disable while typing"],
        ["Touchpad gestures", "input", "touchpad trackpad gestures swipe three four fingers workspace overview pinch launcher"],
        ["Fingers", "input", "touchpad gestures swipe three four fingers"],
        ["Swipe left", "input", "touchpad gestures swipe left sideways switch workspace change next previous"],
        ["Swipe right", "input", "touchpad gestures swipe right sideways switch workspace change next previous"],
        ["Swipe up", "input", "touchpad gestures swipe up overview desktop launcher"],
        ["Swipe down", "input", "touchpad gestures swipe down show desktop launcher app grid overview"],
        ["Pinch in", "input", "touchpad gestures pinch in launcher app grid overview desktop"],
        ["Pinch out", "input", "touchpad gestures pinch out spread desktop launcher overview"],
        ["Power", "power", "battery lid power button suspend sleep performance"],
        ["Closing the lid", "power", "laptop lid suspend sleep close"],
        ["Power button", "power", "power key shut down suspend"],
        ["Charging limit", "power", "battery charge limit 80% full health threshold maximum"],
        ["On battery", "power", "power mode profile saver battery"],
        ["Plugged in", "power", "power mode profile performance charger"],
        ["Reopen your apps", "startup", "reopen your apps from last time restore session restart reboot log in login pick up where you left off windows workspaces"],
        ["Tiles in the icon's color", "icons", "icon tile background color colorful dock launcher plate match colour colourful"],
        ["Windows show", "workspaces", "overview live previews app icons windows cards thumbnails screenshots"],
        ["Windows show", "windows", "switcher alt tab super tab live previews app icons thumbnails"],
        ["Factory reset", "debug", "reset defaults start over wipe erase fresh install restore clear everything"],
        ["Import & Export", "transfer", "export import backup restore save settings file move transfer new computer copy migrate"],
        ["Export your settings", "transfer", "export backup save settings file"],
        ["Put back your settings from before", "transfer", "undo import restore previous settings before"],
        ["Shortcuts", "shortcuts", "keyboard shortcuts keybinds hotkeys keys"],
        ["Default Apps", "apps", "terminal browser file manager editor calculator default applications"],
        ["Startup Apps", "startup", "autostart login start open at login"],
        ["App Rules", "apprules", "window rules always open workspace float floating tile maximize maximized full screen fullscreen monitor app"],
        ["Region", "datetime", "date time zone timezone clock ntp automatic regional formats locale"],
        ["Time zone", "datetime", "timezone region clock"],
        ["Date format", "datetime", "date order day month year american british iso clock calendar"],
        ["Week starts on", "datetime", "week first day monday sunday saturday calendar"],
        ["Temperature", "datetime", "weather celsius fahrenheit degrees units"],
        ["Screenshots", "screenshots", "screenshot print screen capture folder"],
        ["Computer sound", "screenshots", "screen recording record video sound audio desktop system screencast"],
        ["Microphone", "screenshots", "screen recording record video mic voice audio screencast"],
        ["Animations", "appearance", "motion reduce motion speed fast off"],
        ["Focus follows the pointer", "windows", "focus follows mouse click to focus hover"],
        ["Title bars", "windows", "floating window title bar titlebar slate bars hyprbars decoration"],
        ["Hyprbars", "windows", "title bars plugin build rebuild retry remove reload hyprland update optional"],
        ["Title bar buttons", "windows", "close maximize buttons left right side floating maximise"],
        ["Wallpaper", "wallpaper", "background picture image desktop"],
        ["Slate's wallpapers", "wallpaper", "included bundled built in default backgrounds ember iris lagoon blossom fern cobalt ruby honey graphite mist gradient colorful green blue red yellow black white gray plain logo mark colourful grey"],
        ["Change wallpaper", "wallpaper", "automatically rotate shuffle slideshow timer login cycle background theme"],
        ["Menu Bar", "bar", "top bar panel status"],
        ["Control Center icon", "bar", "menu bar control centre center button icon symbol logo slate mark tabler choose change"],
        ["Panel blur", "appearance", "menu bar panels popouts glass blur frosted clear see through"],
        ["Panel opacity", "appearance", "menu bar panels popouts glass transparency transparent see-through opacity background"],
        ["Contents opacity", "appearance", "menu bar contents container items groups containers capsules pills transparency transparent see-through opacity"],
        ["Contents hover opacity", "appearance", "menu bar items groups containers hover pointer over transparency transparent see-through opacity"],
        ["Menu bar blur", "appearance", "menu bar glass blur frosted frosting clear see through"],
        ["Menu bar opacity", "appearance", "menu bar glass transparency transparent see-through clear opacity background"],
        ["Monochrome tray icons", "bar", "tray icons one color black white mono monotone colorful apps colour colourful"],
        ["Arrange the menu bar", "bar", "edit layout drag reorder order containers pool items show hide workspace name tray battery wifi volume notifications power clock time 24 hour 12 hour seconds date values text beside icons percentage network name collapse tuck away flexible space bluetooth keyboard layout game mode gaming"],
        ["Name when switching", "workspaces", "workspace name indicator switch super left right on-screen label"],
        ["Dock", "dock", "pinned apps magnification icon size auto-hide more too many apps overflow full"],
        ["Dock blur", "appearance", "dock glass blur frosted frosting clear see through"],
        ["Dock opacity", "appearance", "dock glass transparency transparent see-through clear opacity background"],
        ["Icon opacity", "appearance", "dock glass transparency transparent see-through icons foreground apps buttons opacity"],
        ["Tile opacity", "appearance", "dock glass transparency transparent see-through icons widgets buttons tiles opacity"],
        ["Window previews", "dock", "live preview thumbnails windows hover rest pointer peek"],
        ["Previews appear after", "dock", "window previews delay wait time instant immediately how long seconds hover"],
        ["Layout", "launcher", "launcher list grid icons view apps"],
        ["Columns", "launcher", "launcher grid icons across size"],
        ["Rows", "launcher", "launcher grid icons size"],
        ["Launcher settings", "launcher", "app search descriptions usage"],
        ["Window borders", "windows", "border outline frame width"],
        ["Dim inactive windows", "windows", "dimming darken focus unfocused"],
        ["Drop-down terminal", "windows", "dropdown quake guake yakuake scratchpad terminal console super backtick grave"],
        ["Height", "windows", "drop-down terminal dropdown how tall size"],
        ["Folder color", "icons", "folders nautilus dolphin files papirus icon color colour"],
        ["Icons", "icons", "icon theme pack app icons papirus breeze adwaita look"],
        ["More icon styles", "icons", "install download icon theme pack kora morewaita numix circle zafiro nordzy get more icons"],
        ["Shape", "icons", "app icons icon shape tile squircle circle round square original rounded"],
        ["Fill the shape", "icons", "app icons crop border shadow grow zoom whole margins"],
        ["Tint app icons", "icons", "icon color accent theme tint monochrome themed icons colour"],
        ["Workspace indicators", "workspaces", "dots shape circles squares rounded workspace"],
        ["Displays", "displays", "monitors screens resolution refresh rate hz scale scaling rotate rotation arrange arrangement main primary external"],
        ["Brightness", "displays", "screen monitor external dim dimmer brighter backlight ddc ddcutil slider"],
        ["Automatic brightness", "displays", "auto brightness adaptive ambient light sensor room dim bright screen keyboard backlight"],
        ["Default window mode", "windows", "tiling side stack scrolling stacking floating solo layout free move drag traditional desktop tile dwindle master columns strip monocle one window full per workspace maximized maximised"],
        ["Keep an empty workspace", "workspaces", "spare new blank extra dynamic workspaces gnome"],
        ["Window spacing", "windows", "gaps gap padding space between margin"],
        ["Space around a lone window", "windows", "gaps padding margin lone single solo full screen rounded corners"],
        ["Account", "general", "account picture avatar profile photo user face name"],
        ["Window switcher (Super+Tab)", "windows", "alt tab previews"],
        ["Workspace overview (Super+Down)", "workspaces", "overview workspaces super down cards"],
        ["Workspaces", "workspaces", "workspace switching animation slide fade crossfade wrap around empty overview indicators dots"],
        ["Workspace switching", "workspaces", "animation slide fade crossfade vertical transition effect"],
        ["Workspaces wrap around", "workspaces", "circular loop cycle last first ends"],
        ["Hot Corners", "hotcorners", "screen corners actions"],
        ["Quick switches", "control", "control center panel toggles tiles wi-fi bluetooth caffeine night light do not disturb performance airplane flight game mode mute microphone power saver glass charging limit hide dock menu bar floating clipboard private privacy camera order arrange drag swap centre aeroplane"],
        ["Notifications", "notifications", "pop-ups toasts position do not disturb history"],
        ["Glass", "launcher", "launcher glass blur opacity transparency see-through frosted app launcher window"],
        ["Glass", "assistant", "nova's window glass blur opacity transparency see-through frosted nova assistant window"],
        ["Glass", "notifications", "notification glass blur opacity hover transparency see-through frosted pop-ups toasts"],
        ["Security", "lock", "lock and idle locking lock screen screen off sleep suspend idle login screen password"],
        ["Lock screen", "lock", "password lock"],
        ["When you're away", "lock", "idle and sleep screen off suspend sleep idle timeout"],
        ["Login screen", "lock", "greeter greetd sign in install update switch back display manager"],
        ["Face, Fingerprint & Keys", "unlock", "face unlock howdy camera infrared ir windows hello recognize recognise biometric fingerprint security key unlock without password"],
        ["Unlock with your face", "unlock", "face howdy lock screen unlock biometric"],
        ["Face on the login screen", "unlock", "log in login screen greeter face fingerprint key sign in without password"],
        ["Unlock with your security key", "unlock", "security key yubikey fido u2f fido2 webauthn hardware token touch lock screen"],
        ["Unlock with your fingerprint", "unlock", "fingerprint finger reader fprintd touch id enroll biometric lock screen"],
        ["Firewall", "lock", "firewall ufw firewalld ports network blocking incoming connections security"],
        ["KDE Connect", "lock", "firewall phone gsconnect allow"],
        ["File sharing", "lock", "firewall samba smb windows share folders allow"],
        ["Remote login", "lock", "firewall ssh remote access allow"],
        ["Game streaming", "lock", "firewall steam remote play in-home streaming allow"],
        ["Wi-Fi", "wifi", "wireless network internet"],
        ["Network", "wifi", "connection internet ip address gateway dns link speed online offline"],
        ["Wired", "wifi", "ethernet cable lan socket network"],
        ["Bluetooth", "bluetooth", "devices headphones pair"],
        ["Storage", "storage", "storage disk space drive full free space hard drive ssd usage du df"],
        ["Empty the Waste Basket", "storage", "trash bin waste basket empty delete free space"],
        ["Clear old caches", "storage", "cache caches clear clean junk temporary thumbnails free space"],
        ["Warn when a drive is nearly full", "storage", "low disk space full warning notification"],
        ["Timers", "timers", "timer timers countdown reminder"],
        ["Drink reminder", "timers", "drink water hydrate hydration reminder glass thirsty"],
        ["Focus timer", "timers", "focus pomodoro timer concentrate work study break rounds productivity"],
        ["Do Not Disturb while focusing", "timers", "focus pomodoro quiet notifications silence"],
        ["Accessibility", "accessibility", "accessibility a11y vision seeing motion sickness disability help easier"],
        ["Reduce transparency", "accessibility", "transparent see-through solid opaque blur glass contrast"],
        ["Zoom", "accessibility", "zoom magnifier magnify enlarge bigger closer screen pointer low vision"],
        ["Zoom level", "accessibility", "zoom magnification how far times"],
        ["Follow the pointer", "accessibility", "zoom follow pointer mouse centre center smooth"],
        ["Screen reader", "accessibility", "screen reader orca blind read aloud speech narrator talk"],
        ["The menu bar and dock by keyboard", "accessibility", "keyboard navigation tab focus bar dock without a mouse arrow keys"],
        ["Trailing pointer", "accessibility", "pointer trail mouse trails cursor follow find track"],
        ["On-screen keyboard", "accessibility", "on-screen keyboard osk virtual touch screen tablet type without keyboard"],
        ["Locate the pointer", "accessibility", "find pointer cursor mouse where lost locate rings show"],
        ["High contrast", "accessibility", "contrast high visibility bold edges borders low vision readable"],
        ["Text size", "accessibility", "text size font bigger larger large print readable low vision"],
        ["Reduce motion", "accessibility", "animations movement sliding zooming vestibular dizzy fade calm"],
        ["Users", "users", "users people accounts account add person someone family guest administrator admin remove delete password username"],
        ["Printers", "printers", "printers and scanners print printer printing scanner scan scanning cups sane test page"],
        ["About Slate", "about", "version restart settings file"]
    ]

    // Settings' own rows, read when Slate starts
    property var rows: []
    Process {
        running: true
        command: [Quickshell.shellPath("scripts/settings-index.py"), Quickshell.shellPath("SettingsWindow.qml")]
        stdout: StdioCollector { onStreamFinished: { try { root.rows = JSON.parse(text); } catch (e) {} } }
    }

    // One list: { label, page, detail, group, words, row (true: a setting on its page, to
    // scroll to) }. A curated entry naming a row lends it its extra words instead.
    // The apps App theming can theme (scripts/apply-theme.py --apps), so search finds them by
    // name: their rows are only made when that page opens, so the scan above can't see them
    property var themeApps: []
    Process {
        running: true
        command: ["python3", Quickshell.shellPath("scripts/apply-theme.py"), "--apps"]
        stdout: StdioCollector { onStreamFinished: { try { root.themeApps = JSON.parse(text); } catch (e) {} } }
    }

    readonly property var entries: {
        const out = [], byKey = {};
        for (const a of themeApps)
            out.push({ label: a.label, page: "apptheming", detail: a.detail || "", group: "App Theming",
                       words: "theme colors colours " + a.id + (a.installed ? "" : " not installed"), row: true });
        for (const r of rows) {
            const e = { label: r.label, page: r.page, detail: r.detail || "", group: r.group || "", words: "", row: true };
            byKey[r.page + "|" + r.label.toLowerCase()] = e;
            out.push(e);
        }
        for (const c of curated) {
            const hit = byKey[c[1] + "|" + c[0].toLowerCase()];
            if (hit) hit.words += " " + c[2];
            else out.push({ label: c[0], page: c[1], detail: "", group: "", words: c[2], row: false });
        }
        return out;
    }

    // Ignore case and punctuation, so "wifi" finds "Wi-Fi"
    function norm(t) { return (t || "").toLowerCase().replace(/[^a-z0-9 ]+/g, "").replace(/\s+/g, " ").trim(); }
    // Each entry's text as search compares it, worked out once when the list changes rather
    // than for all ~400 entries on every keystroke (the launcher searches as you type too)
    readonly property var prepared: entries.map(e => {
        const n = norm(e.label);
        const more = norm(e.group + " " + (pageNames[e.page] || "") + " " + e.words + " " + e.detail);
        return { e: e, n: n, nWords: n.split(" "), more: more, moreWords: more.split(" "), page: norm(pageNames[e.page] || "") };
    })
    // Best matches first: the label starting with it, then a word in the label, then
    // anywhere in the label, then its heading, page, extra words or description
    function search(text, limit) {
        const q = norm(text);
        if (q.length < 2) return [];
        const hidden = l => Config.clickToFocus && l === "Focus follows the pointer";     // (Slate's title bars: always a click)
        return prepared.filter(p => !hidden(p.e.label)).map(p => {
            const n = p.n, more = p.more;
            let s = n.startsWith(q) ? 0 : p.nWords.some(w => w.startsWith(q)) ? 1 : n.includes(q) ? 2
                : p.moreWords.some(w => w.startsWith(q)) ? 3 : more.includes(q) ? 4 : -1;
            // Several words ("dock size"): each has to start a word somewhere
            if (s < 0 && q.includes(" ")) {
                const qs = q.split(" ");
                const inLabel = w => p.nWords.some(x => x.startsWith(w));
                if (qs.every(w => inLabel(w) || p.moreWords.some(x => x.startsWith(w))))
                    // (words scattered through the extras come after the whole phrase found
                    // there: "dark mode" is Theme's before High contrast's "darker … light mode")
                    s = qs.every(inLabel) ? 2.5 : 4.5;
            }
            // On the page it names ("wifi" → the Wi-Fi page before the bar's Wi-Fi switch)
            const home = p.page.startsWith(q) ? 0 : 1;
            return { e: p.e, s: s, home: home };
        }).filter(x => x.s >= 0)
          .sort((a, b) => a.s - b.s || a.home - b.home || a.e.label.length - b.e.label.length)
          .slice(0, limit || 50)
          .map(x => x.e);
    }
}
