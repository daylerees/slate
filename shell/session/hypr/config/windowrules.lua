-- Window rules: https://wiki.hypr.land/Configuring/Basics/Window-Rules/
-- Add your own in ~/.config/slate/hypr/rules.lua.

-- Floating windows remember their size
-- Windows that float by their own rule (calculators, Steam's small windows, dialogs, settings
-- tools, Slate's own): each such rule goes through alwaysFloats, which also gives them the tag
-- "slate-floats". A floating workspace marks the windows it floats "slate-floated", so going
-- back to tiling re-tiles only those, and it leaves these out (slateFloatsByItself): they were
-- marked too, and a calculator or the volume mixer came back tiled
local function alwaysFloats(rule)
    rule.tag = "+slate-floats"
    return hl.window_rule(rule)
end
function slateFloatsByItself(w)
    for _, t in ipairs(w and w.tags or {}) do
        if t == "slate-floats" or t == "slate-floats*" then return true end      -- (* a rule's tag)
    end
    return false
end

hl.window_rule({ match = { float = true }, persistent_size = true })

-- Picture-in-Picture
hl.window_rule({
    match             = { title = "^([Pp]icture[-\\s]?[Ii]n[-\\s]?[Pp]icture)(.*)$" },
    float             = true,
    keep_aspect_ratio = true,
    size              = { "max(monitor_w, monitor_h)*0.25", "min(monitor_w, monitor_h)*0.25" },
    pin               = true,
})

-- Games: Steam games and gamescope, fullscreen, each on a workspace of its own at the end (the
-- window.open below). A numbered one like any other, so it has a dot on the bar and Super+Left
-- and Right reach it: a named workspace ("name:gaming", as games once went to) sits outside
-- Hyprland's numbered ones, where its next and previous never go
local gamingApps = "^(steam_app.*|gamescope)$"

-- (loose on purpose: a tag is something an app sets about itself, and any that says "game" is one)
hl.window_rule({ match = { xdg_tag = "^(.*game.*)$" }, fullscreen_state = 2, content = "game", sync_fullscreen = true })
-- (Steam's Friends List: a small window of its own, floating beside the store rather than
-- squeezing it)
alwaysFloats({ match = { class = "^(steam)$", title = "^(Friends List)$" }, float = true })
-- (Steam's own small window while a game starts: floating where you are)
alwaysFloats({ match = { class = "^(steam)$", title = "^(Launching\\.{3})$" }, float = true, center = true })
hl.window_rule({
    match = {
        class         = gamingApps,
        title         = "^(.+)$",
        initial_title = "negative:^(.*\\\\home\\\\.*)$",
    },
    content          = "game",
    decorate         = false,
    fullscreen_state = 2,
    size             = { "monitor_w", "monitor_h" },
    sync_fullscreen  = true,
})
hl.window_rule({
    match = {
        class         = "^(steam_app.*)$",
        initial_title = "^$",
    },
    center           = true,
    float            = true,
    fullscreen       = false,
    fullscreen_state = 0,
})

-- A game's window to a workspace of its own, at the end (newWorkspace, workspaces.lua), and you
-- with it. A second window of the same game (a launcher's, then the game's) joins the first.
-- What makes a window a game: Steam's games and gamescope by their class, or the app saying so
-- itself (its content type)
function slateIsGame(w)
    local class = tostring(w and w.class or "")
    return class:find("^steam_app") ~= nil or class == "gamescope" or (w and w.content_type == "game") or false
end
hl.on("window.open", function(win)
    if not (win and win.address and slateIsGame(win)) then return end
    local target
    for _, w in ipairs(hl.get_windows()) do
        if w.address ~= win.address and w.mapped and w.class == win.class and w.workspace and w.workspace.id and w.workspace.id > 0 then
            target = w.workspace.id
            break
        end
    end
    target = target or newWorkspace(win.address)
    if win.workspace and win.workspace.id == target then return end
    hl.dispatch(hl.dsp.window.move({ workspace = target, window = "address:" .. win.address, follow = true }))
end)

-- Apps: launchers, Windows apps and chat on the main monitor (PRIMARY_MONITOR, when you've named
-- one in variables.lua: otherwise they open where you are); sizes for a few utilities
local primary = PRIMARY_MONITOR ~= "" and PRIMARY_MONITOR or nil
-- (a Windows program's floating windows under Wine or Proton, whatever it's called (its class is
-- its .exe): centred on the main monitor and never full screen, as launchers and installers
-- that open full screen by mistake otherwise cover everything. Its tiled windows are left be)
hl.window_rule({ match = { class = "^(.*\\.exe)$", float = true }, monitor = primary, center = true, fullscreen_state = 0 })
-- (loose on purpose: game launchers name themselves in many ways, faugus-launcher,
-- com.heroicgameslauncher.hgl, org.prismlauncher.PrismLauncher, minecraft-launcher, and there's
-- no list of them to keep)
alwaysFloats({ match = { class = "^(.*[Ll]auncher.*)$" }, float = true, monitor = primary })
if primary then hl.window_rule({ match = { class = "^(vesktop|discord)$" }, monitor = primary }) end
-- Calculators open small and floating: the ones offered as CALCULATOR (variables.lua) and a few
-- more, each by its windows' own class. By name, never "anything with calc in it": that caught
-- LibreOffice Calc (libreoffice-calc), and spreadsheets opened floating at a sixth of the screen.
-- A calculator added to variables.lua is added here too (tests/unit/test_window_rules.py checks)
local calculators = "^(org\\.gnome\\.Calculator|gnome-calculator|org\\.kde\\.kcalc|kcalc"
    .. "|qalculate-gtk|qalculate-qt|io\\.github\\.Qalculate.*|galculator|mate-calc"
    .. "|io\\.elementary\\.calculator|[Xx][Cc]alc)$"
alwaysFloats({ match = { class = calculators }, float = true, size = { "max(monitor_w, monitor_h)*0.17", "min(monitor_w, monitor_h)*0.43" } })
alwaysFloats({ match = { class = "^(org\\.kde\\.keditfiletype)$" }, float = true })
hl.window_rule({ match = { class = "^(org\\.kde\\.ark)$" }, size = { "max(monitor_w, monitor_h)*0.40", "min(monitor_w, monitor_h)*0.40" } })
alwaysFloats({ match = { class = "^(.*swash)$", title = "^(Swash)$" }, min_size = { "max(monitor_w, monitor_h)*0.35", "min(monitor_w, monitor_h)*0.35" }, float = true })
alwaysFloats({
    match = {
        class = "^(org\\.kde\\.dolphin)$",
        title = "negative:^(Moving.*|Create New.*|Extract.*|Compress.*|Copying.*|Progress.*|Configure.*|Properties.*|Choose\\sApplication.*)$",
    },
    float = true,
    size = { "max(monitor_w, monitor_h)*0.50", "min(monitor_w, monitor_h)*0.55" },
    move = {
        "max(20, min(cursor_x - (window_w*0.50), monitor_w - window_w + 20))", -- X axis clamping
        "max(20, min(cursor_y - 50, monitor_h - window_h + 20))" -- Y axis clamping
    },
})

-- Godot: never float the editor or the game it runs (tile them like normal windows)
hl.window_rule({ match = { class = "^([Gg]odot.*)$" }, tile = true })

-- Fully opaque: browsers, terminals (they handle their own transparency) and video players
local terminals = "^(" .. TERMINAL_CLASSES .. ")$"     -- (variables.lua)

hl.window_rule({ match = { class = "^(" .. BROWSER_CLASSES .. ")$" }, opacity = "1.0 override" })     -- (variables.lua)
hl.window_rule({ match = { class = terminals }, opacity = "1.0 override" })
-- (VLC and Plex under any of their names, vlc, org.videolan.VLC, Plex, tv.plex.PlexDesktop,
-- com.plexamp.Plexamp: the name on its own or after a dot, so not every class with "plex" or
-- "vlc" somewhere in it, which took in Perplexity's)
hl.window_rule({ match = { class = "^(mpv|org\\.kde\\.haruna|(.*\\.)?[Pp]lex.*|org\\.kde\\.gwenview|(.*\\.)?(vlc|VLC))$" }, opacity = "1.0 override" })

-- Slate's Settings window never dims when it isn't focused (Settings → Windows → Dim inactive
-- windows), so you can see a change you make in it take effect on another window
hl.window_rule({ name = "slate-settings-no-dim", match = { class = "^(slate-settings)$" }, no_dim = true })

-- Float settings and utility windows
local floatApps = {
    { class = "^(kvantummanager|qt[56]ct|nwg-look)$" },
    { class = "^(org\\.pulseaudio\\.pavucontrol|blueman-manager|nm-applet|nm-connection-editor)$" },
    { title = "^(Winetricks.*|Protontricks.*)$" },
}
for _, m in ipairs(floatApps) do alwaysFloats({ match = m, float = true }) end

-- Float and centre common dialogs (file pickers, prompts, progress)
local modalMatches = {
    { title = "^(Open|Authentication Required|Add Folder to Workspace|Choose Files|Save As|Confirm to replace files|File Operation Progress)$" },
    { initial_title = "^(Open File)$" },
    { class = "^([Xx]dg-desktop-portal-gtk)$" },
    { title = "^(File Upload|Choose wallpaper|Library)(.*)$" },
    -- (loose on purpose: kdialog, org.kde.kdialog, file-dialog and toolkits' own dialog
    -- classes, which have no list. By title, only one that is a dialog's ("Dialog", "Dialog -
    -- …"): "dialog" anywhere in it floated main windows, an editor on a file called dialog.qml)
    { class = "^(.*dialog.*)$" },
    { title = "^([Dd]ialog)( .*)?$" },
    { class = "^(hyprland-share-picker)$"},
}
for _, m in ipairs(modalMatches) do alwaysFloats({ match = m, float = true, center = true }) end

-- Keep floating windows (file pickers etc.) within the screen. Not the drop-down terminal, which
-- is placed across the screen on purpose (placeDropdown, below): the rule is applied again when
-- Slate's settings arrive, and squeezed it back to nine tenths of the width
hl.window_rule({ match = { float = true, class = "negative:" .. DROPDOWN_CLASS_RE }, max_size = { "monitor_w*0.90", "monitor_h*0.90" } })

-- Ignore apps asking to maximise themselves (tiling decides window sizes)
hl.window_rule({
    name  = "suppress-maximize-events",
    match = { class = ".*" },
    suppress_event = "maximize",
})

-- XWayland drag-and-drop: don't let the invisible drag window take focus
hl.window_rule({
    name  = "fix-xwayland-drags",
    match = {
        class      = "^$",
        title      = "^$",
        xwayland   = true,
        float      = true,
        fullscreen = false,
        pin        = false,
    },
    no_focus = true,
})

-- No border when a window is alone on the workspace (or maximized)
hl.window_rule({ name = "no-border-single", match = { float = false, workspace = "w[tv1]" }, border_size = 0 })
hl.window_rule({ name = "no-border-maximized", match = { float = false, workspace = "f[1]" }, border_size = 0 })
-- ...and square corners while it fills the screen: the fixed screen corners and bar
-- curves round it, so nothing moving shows past them during workspace slides. Slate
-- turns the lone-window one off when Settings → Windows pads lone windows, so they keep
-- their curves. Maximised windows always fill the screen.
SOLO_SQUARE_RULE = hl.window_rule({ name = "square-single", match = { float = false, workspace = "w[tv1]" }, rounding = 0 })
hl.window_rule({ name = "square-maximized", match = { float = false, workspace = "f[1]" }, rounding = 0 })
-- Every other window keeps its rounded corners, workspace switches included: padded lone
-- windows, windows sharing a workspace and floating ones sit inside their gaps, so their
-- corners never meet the screen's (they were squared for every slide once, and flickered)
-- No drop shadow on tiled windows: against the accent border it reads as a second,
-- dark outline. Floating windows keep theirs.
hl.window_rule({ name = "no-shadow-tiled", match = { float = false }, no_shadow = true })

-- Slate's overlays (launcher, switcher, overview, panels, menus, notifications…)
-- animate themselves, so Hyprland shouldn't add its own fade on top. Every layer Slate makes
-- (each WlrLayershell.namespace in its QML) is named here, and nothing that's gone
-- (tests/unit/test_window_rules.py checks both)
hl.layer_rule({
  name = "slate-overlays",
  match = { namespace = "^slate-(bar|bar-editor|bar-label|bar-dim|bar-drag|reloading|dock|dock-drag|dock-previews|launcher|switcher|overview|popout|tray-menu|desktop-menu|notifications|corners|hotcorner|osd|lock-preview|confirm|picker|polkit|share-picker|wallpaper|wallpaper-preview|wallpaper-switcher|space-badge|welcome|fade-in|fade-out|screensaver|titlebar|quicklook|locate-pointer|pointer-trail|osk)$" },
  no_anim = true,
})
-- Screenshots (scripts/screenshot.sh) freeze the screen with hyprpicker and choose with slurp
-- ("selection"), then take the picture from the frozen screen as soon as the chooser's gone:
-- both come and go at once, so the chooser's shade isn't still fading out in the picture
hl.layer_rule({ name = "screenshot-freeze", match = { namespace = "^(hyprpicker|selection)$" }, no_anim = true })
-- Slate's own title bars (TitleBar.qml) are a little see-through: what's behind them (windows
-- included) is blurred, but only where they're drawn (their layer covers the whole screen,
-- the rest of it clear)
hl.layer_rule({ name = "slate-titlebar-blur", match = { namespace = "^slate-titlebar$" }, blur = true, ignore_alpha = 0.3 })

-- Settings (Super+Z), Slate's own (by its app id and title: "Settings" alone is a title other
-- apps use): floats in the middle of the screen, at the size it asks for
-- (880×620 times the interface size), kept within the screen by the floating-window limit
-- above, and pinned: open, it stays with you on every workspace, as Nova does (below)
alwaysFloats({ match = { class = "^(slate-settings)$", title = "^(Settings)$" }, float = true, center = true, pin = true })
-- Software, Slate's: floats in the middle too, at its own size, but stays on its workspace (an app)
alwaysFloats({ match = { class = "^(slate-settings)$", title = "^(Software)$" }, float = true, center = true })
-- Notes, Slate's app of its own (notes/shell.qml, its own app id): the same as Software
alwaysFloats({ match = { class = "^(slate-notes)$" }, float = true, center = true })
-- One of Slate's own windows, by its title ("Settings", "Software"), as a window to hand a
-- dispatcher ("address:…"), or nil: a title alone would also find another app's "Settings"
function slateWindowAddress(title)
    for _, w in ipairs(hl.get_windows({})) do
        if w.class == "slate-settings" and w.title == title then return "address:" .. w.address end
    end
    return nil
end
-- Nova, Slate's assistant (Super+K, Assistant.qml): a window of Slate's own, by its app id and
-- title. Floats in the middle of the screen at the size it asks for (the size you last left
-- it at), pinned so it's on whichever workspace you're looking at. It has its own header to
-- drag it by and its own close button, so it gets no title bar of Slate's (TitleBar.qml), and
-- none is made room for above it (slateFitFloating, slateKeepUnderBar)
alwaysFloats({ name = "slate-nova", match = { class = "^(slate-settings)$", title = "^(Nova)$" }, float = true, center = true, pin = true })
function slateIsNova(w)
    return w ~= nil and w.class == "slate-settings" and w.title == "Nova"
end
-- Slate's own windows pinned to every workspace (Nova, Settings, its picture chooser): none
-- counts on a workspace (the same titles are Config.pinnedTitles)
SLATE_PINNED_TITLES = { ["Nova"] = true, ["Settings"] = true, ["Choose a picture"] = true }
function slateIsPinned(w)
    return w ~= nil and w.class == "slate-settings" and SLATE_PINNED_TITLES[w.title] == true
end
-- Choosing your account picture (Settings → General): a dialog of Slate's own, pinned with
-- Settings so it's never left behind it (pinned windows are drawn over the others)
alwaysFloats({ match = { class = "^(slate-settings)$", title = "^(Choose a picture)$" }, float = true, center = true, pin = true })

-- Window mode. Settings → Windows sets the default (WINDOW_MODE), and each workspace can have
-- its own (WORKSPACE_MODES[id], from the menu bar's workspace indicator): tiling, master (Side
-- Stack), scrolling, monocle (Stacking), solo or floating. Slate sets both, then calls
-- applyWorkspaceModes().
-- Floating: every new window opens floating and centred, like a traditional desktop (move with
-- Super+drag or the title bar). Done with a float rule for each workspace (1–30, then one for
-- the rest and one for the secret workspace), switched on where the mode is floating; windows
-- it floats are tagged "slate-floated", so going back to tiling only re-tiles those (apps and
-- dialogs that float anyway stay floating). The others are a layout, set per workspace.
WINDOW_MODE = WINDOW_MODE or "tiling"
WORKSPACE_MODES = WORKSPACE_MODES or {}
local LAYOUTS = { tiling = "dwindle", master = "master", scrolling = "scrolling", monocle = "monocle", floating = "dwindle", solo = "dwindle" }
local FLOAT_WS = {}
local function floatRule(name, ws)
    local r = hl.window_rule({ name = name, match = { class = ".*", workspace = ws }, float = true, center = true, tag = "+slate-floated" })
    r:set_enabled(false)
    return r
end
for i = 1, 30 do FLOAT_WS[i] = floatRule("float-ws-" .. i, tostring(i)) end
local FLOAT_REST = floatRule("float-ws-rest", "r[31-99999]")
local FLOAT_SPECIAL = floatRule("float-ws-special", "s[true]")
-- hyprbars' title bars only on floating windows (it's on for all of them otherwise). Only when
-- the plugin's loaded (hyprbars.lua, before this): without it Hyprland doesn't know the rule,
-- and reports a config error
if HYPRBARS_LOADED then
    pcall(hl.window_rule, { name = "hyprbars-tiled", match = { float = false }, ["hyprbars:no_bar"] = true })
end

-- The mode a workspace (by id) is in
function modeOf(id)
    return (id and WORKSPACE_MODES[id]) or WINDOW_MODE
end
-- The focused workspace's mode (Super+J, focusing left/right in binds.lua)
function activeMode()
    local ws = hl.get_active_workspace()
    return modeOf(ws and ws.id)
end

local layoutsSet = {}         -- workspaces given a layout of their own (to put back to the default)
function applyWorkspaceModes()
    local anyFloating = WINDOW_MODE == "floating"
    for i = 1, 30 do
        local floating = modeOf(i) == "floating"
        FLOAT_WS[i]:set_enabled(floating)
        anyFloating = anyFloating or floating
    end
    FLOAT_REST:set_enabled(WINDOW_MODE == "floating")
    FLOAT_SPECIAL:set_enabled(WINDOW_MODE == "floating")
    for id, mode in pairs(WORKSPACE_MODES) do
        if id > 30 and mode == "floating" then anyFloating = true end
    end
    -- Each workspace's layout: its own where it has one, else back to the default
    local default = LAYOUTS[WINDOW_MODE] or "dwindle"
    local now = {}
    for id, mode in pairs(WORKSPACE_MODES) do
        hl.workspace_rule({ workspace = tostring(id), layout = LAYOUTS[mode] or default })
        now[id] = true
    end
    for id in pairs(layoutsSet) do
        if not now[id] then hl.workspace_rule({ workspace = tostring(id), layout = default }) end
    end
    layoutsSet = now
    -- Title bars (hyprbars.lua) while any workspace floats, and not when Slate draws its own
    -- (SLATE_TITLEBARS, set by Slate before it calls this)
    if HYPRBARS_LOADED then pcall(hl.config, { plugin = { hyprbars = { enabled = anyFloating and not SLATE_TITLEBARS } } }) end
end

-- A floating window that's a dialog (a file picker, a save box, an app's settings): it stays
-- floating with its app when its workspace goes back to tiling or to Solo (or Columns, or
-- Scrolling). Hyprland doesn't say which windows are dialogs, so: the desktop's file picker (a
-- portal of its own), a short title that's a dialog's ("Open File", "Save As", "Print",
-- "Preferences": the word on its own, not "OpenSCAD" or a page called "Opening hours"), or a
-- window of an app that has one at least twice its size open (a browser's or a file manager's
-- second window is about the size of its first, so isn't one)
local DIALOG_TITLE = { "open", "save", "choose", "select", "print", "export", "import", "rename",
                       "upload", "attach", "insert", "properties", "preferences" }
local function areaOf(w)
    return (w.size and w.size.x and w.size.x * w.size.y) or (w.size and w.size[1] and w.size[1] * w.size[2]) or 0
end
function slateIsDialog(w, all)
    if not w.floating then return false end
    local class = string.lower(w.class or "")
    if class:find("portal") or class:find("kdialog") or class:find("zenity") or class:find("filechooser") then return true end
    local title = string.lower(w.title or "")
    if #title <= 40 then
        for _, word in ipairs(DIALOG_TITLE) do
            if title:find("^" .. word .. "%f[%A]") then return true end
        end
    end
    local area = areaOf(w)
    for _, o in ipairs(all) do
        if o.address ~= w.address and o.pid == w.pid and o.mapped and areaOf(o) >= 2 * area then return true end
    end
    return false
end
local isDialog = slateIsDialog

-- Float (or re-tile) the windows already open on the workspaces where `which(id)` is true, to
-- match their mode: after the mode's changed
local function convertWindows(which)
    for _, w in ipairs(hl.get_windows({})) do
        local id = w.workspace and w.workspace.id
        if id and which(id) and w.mapped and (w.fullscreen or 0) == 0 then
            local target = "address:" .. w.address
            local floating = modeOf(id) == "floating"
            if floating and not w.floating then
                hl.dispatch(hl.dsp.window.tag({ tag = "+slate-floated", window = target }))
                hl.dispatch(hl.dsp.window.float({ action = "enable", window = target }))
            end
        end
    end
    -- Back to tiling: only the windows Slate floated (dialogs stay floating with their apps)
    local all = hl.get_windows({})
    for _, w in ipairs(hl.get_windows({ tag = "slate-floated" })) do
        local id = w.workspace and w.workspace.id
        if id and which(id) and modeOf(id) ~= "floating" and not isDialog(w, all) then
            local target = "address:" .. w.address
            if w.floating and w.class ~= "slate-settings" then
                hl.dispatch(hl.dsp.window.float({ action = "disable", window = target }))
            end
            hl.dispatch(hl.dsp.window.tag({ tag = "-slate-floated", window = target }))
        end
    end
end

-- The usable part of a window's screen, in Hyprland's layout units: x, y, width, height. The
-- monitor less what's kept clear round its edges: the menu bar (Hyprland's `reserved`), and a
-- dock that always shows (SLATE_DOCK_ROOM at SLATE_DOCK_EDGE, from Slate: HyprlandLook.qml; 0
-- with Auto-hide). Used wherever a floating window is kept on screen (slateFitFloating,
-- slateKeepUnderBar, hyprbars.lua)
function slateUsableArea(w)
    local m = w.monitor
    local r = m.reserved or {}
    local scale = m.scale or 1
    local dock = tonumber(SLATE_DOCK_ROOM) or 0
    local left, top = (r.left or 0), (r.top or 0)
    local right, bottom = (r.right or 0), (r.bottom or 0)
    if SLATE_DOCK_EDGE == "left" then left = left + dock
    elseif SLATE_DOCK_EDGE == "right" then right = right + dock
    elseif SLATE_DOCK_EDGE == "top" then top = top + dock
    else bottom = bottom + dock end
    return m.x + left, m.y + top,
           math.floor(m.width / scale) - left - right,
           math.floor(m.height / scale) - top - bottom
end
-- The height of the title bar above a floating window: Slate's own, or hyprbars' (Nova has none
-- of Slate's)
function slateTitleBarHeight(w)
    if SLATE_TITLEBARS then return slateIsNova(w) and 0 or (SLATE_TITLEBAR_HEIGHT or 34) end
    if HYPRBARS_LOADED then
        local ok, h = pcall(hl.get_config, "plugin.hyprbars.bar_height")
        if ok and type(h) == "number" then return h end
    end
    return 0
end

-- Solo: one window per workspace, filling it (a lone tile does: workspaces.lua). A window that
-- lands on a Solo workspace already holding one (opened there, or moved there) goes on to a new
-- workspace of its own (newWorkspace, workspaces.lua), which is Solo too. Dialogs and other
-- floating windows stay with their app; only tiled windows count
local function soloTarget(id, movingAddr)
    local target = newWorkspace(movingAddr)
    -- (when only this workspace was Solo, rather than the default: the new one is too)
    if WORKSPACE_MODES[id] == "solo" and WINDOW_MODE ~= "solo" then
        WORKSPACE_MODES[target] = "solo"
        if SLATE then hl.exec_cmd(SLATE .. " ipc call workspacemode set " .. target .. " solo") end
    end
    return target
end
local function soloSpill(win)
    if not win or not win.workspace or win.floating then return end
    local id = win.workspace.id
    if not id or id <= 0 or modeOf(id) ~= "solo" then return end
    for _, w in ipairs(hl.get_workspace_windows(id) or {}) do
        if w.address ~= win.address and w.mapped and not w.floating then
            hl.dispatch(hl.dsp.window.move({ workspace = soloTarget(id, win.address), window = "address:" .. win.address }))
            return
        end
    end
end
hl.on("window.open", soloSpill)
-- A window opening on a floating workspace is marked as one Slate floated, so going back to
-- tiling re-tiles it. (The float rules above ask for the tag too, but it doesn't reach the
-- windows they float: those stayed floating when their workspace went back to tiling.)
--
-- And it's put right as it opens, three ways:
--  * Its workspace's mode, not the one in front. Hyprland's rules go by the workspace you're
--    looking at when a window appears, and a window can open on another (an app started on one
--    workspace whose window arrives after you've gone to the next). So a window landing on a
--    floating workspace from a tiled one is floated here, and one that was floated only
--    because a floating workspace was in front, landing on a tiled one, is tiled again.
--  * No bigger than nine tenths of the screen's usable part (less its title bar): only a
--    window that opens larger is made smaller.
--  * All of it on the screen: one that would hang off an edge is moved in.
-- Looked at again a moment later, as some apps set their size just after they appear.
function slateFitFloating(address)
    local target = "address:" .. address
    local w = hl.get_window(target)
    local m = w and w.monitor
    if not (w and w.mapped and w.floating and m) or (w.fullscreen or 0) ~= 0 then return end
    -- (not the drop-down terminal: it's placed across the screen on purpose, placeDropdown)
    if w.class == DROPDOWN_CLASS then return end
    -- (any floating window, on any workspace: a dialog over tiled windows, an app's file
    -- chooser, too. It was only those on floating workspaces, and a big one on a tiled workspace
    -- opened under the menu bar)
    -- (room for the title bar above it)
    local barH = slateTitleBarHeight(w)
    local ax, ay, aw, ah = slateUsableArea(w)
    ay, ah = ay + barH, ah - barH
    local x, y, sw, sh = w.at.x, w.at.y, w.size.x, w.size.y
    local nw, nh = math.min(sw, math.floor(aw * 0.9)), math.min(sh, math.floor(ah * 0.9))
    local nx, ny = x, y
    if nw ~= sw or nh ~= sh then
        -- (made smaller: centred again, as it would have been at that size)
        nx, ny = ax + math.floor((aw - nw) / 2), ay + math.floor((ah - nh) / 2)
    end
    nx = math.max(ax, math.min(nx, ax + aw - nw))
    ny = math.max(ay, math.min(ny, ay + ah - nh))
    if nw ~= sw or nh ~= sh then hl.dispatch(hl.dsp.window.resize({ x = nw, y = nh, window = target })) end
    if nx ~= x or ny ~= y then hl.dispatch(hl.dsp.window.move({ x = nx, y = ny, window = target })) end
end
-- A floating window dropped with its top above or under the menu bar (or past the bottom of
-- the screen's usable part) is moved back so its title bar is in view, below the bar: its own
-- title bar (Slate's, or hyprbars') counted in. Run when a drag ends (binds.lua: the left
-- button let go), whichever way it was moved: Super+drag, a title bar, an app's own.
-- Only up and down: sideways, part of a window off the edge is fine.
function slateKeepUnderBar(address)
    local target = "address:" .. address
    local w = hl.get_window(target)
    local m = w and w.monitor
    if not (w and w.mapped and w.floating and m) or (w.fullscreen or 0) ~= 0 then return end
    local barH = slateTitleBarHeight(w)
    local ax, ay, aw, ah = slateUsableArea(w)
    -- (the top of the window itself, below its title bar; and the lowest it may go: its
    -- title bar still in view above the bottom of the usable part, or a strip of it to grab)
    local top = ay + barH
    local bottom = ay + ah - math.max(barH, 40)
    local y = w.at.y
    local ny = math.max(top, math.min(y, bottom))
    if ny ~= y then hl.dispatch(hl.dsp.window.move({ x = w.at.x, y = ny, window = target })) end
end
hl.on("window.open", function(win)
    local id = win and win.workspace and win.workspace.id
    if not (id and win.address) then return end
    local target = "address:" .. win.address
    local w = hl.get_window(target) or win
    if (w.fullscreen or 0) ~= 0 then return end
    local wants = modeOf(id) == "floating"
    local front = hl.get_active_workspace()
    if wants and not w.floating then
        hl.dispatch(hl.dsp.window.tag({ tag = "+slate-floated", window = target }))
        hl.dispatch(hl.dsp.window.float({ action = "enable", window = target }))
    elseif not wants and w.floating and front and front.id and front.id ~= id and modeOf(front.id) == "floating"
        and w.class ~= "slate-settings" and not isDialog(w, hl.get_windows({})) then
        hl.dispatch(hl.dsp.window.float({ action = "disable", window = target }))
        hl.dispatch(hl.dsp.window.tag({ tag = "-slate-floated", window = target }))
        return
    end
    if not wants then
        -- (floating anyway, on a workspace that isn't: a dialog, a file chooser. Fitted too)
        if w.floating then
            slateFitFloating(win.address)
            local address = win.address
            hl.timer(function() slateFitFloating(address) end, { timeout = 350, type = "oneshot" })
        end
        return
    end
    -- (marked as one this workspace floated, unless it floats by its own rule: going back to
    -- tiling re-tiles only those. The workspace's rule marks it too, but a rule's mark goes
    -- with the rule when it's switched off, which is just when it's looked for)
    if not slateFloatsByItself(w) then
        hl.dispatch(hl.dsp.window.tag({ tag = "+slate-floated", window = target }))
    end
    slateFitFloating(win.address)
    local address = win.address
    hl.timer(function() slateFitFloating(address) end, { timeout = 350, type = "oneshot" })
end)
hl.on("window.move_to_workspace", function(win) soloSpill(win) end)
-- A workspace becoming Solo: every window on it fills a workspace of its own. Floating ones are
-- tiled (a lone tile fills its workspace), then the first stays and each of the others goes to a
-- new workspace. (Dialogs, and Slate's own Settings window, stay as they are.) The new workspaces are worked out
-- here, one after another, rather than asking newWorkspace each time: the moves only land once
-- this has run, so it would give the same one each time
local function soloSpread(which)
    local nextWs = nil                    -- (one count for the whole change: several workspaces may spread)
    local all = hl.get_windows({})
    for _, ws in ipairs(hl.get_workspaces()) do
        if ws.id and ws.id > 0 and which(ws.id) and modeOf(ws.id) == "solo" then
            local wins = {}
            for _, w in ipairs(hl.get_workspace_windows(ws.id) or {}) do
                if w.mapped and not w.pinned and w.class ~= "slate-settings" and not isDialog(w, all) then table.insert(wins, w) end
            end
            for i, w in ipairs(wins) do
                local target = "address:" .. w.address
                if w.floating then
                    hl.dispatch(hl.dsp.window.float({ action = "disable", window = target }))
                    hl.dispatch(hl.dsp.window.tag({ tag = "-slate-floated", window = target }))
                end
                if i > 1 then
                    nextWs = nextWs and nextWs + 1 or newWorkspace(nil)
                    -- (only this workspace was Solo, not the default: its new ones are too)
                    if WORKSPACE_MODES[ws.id] == "solo" and WINDOW_MODE ~= "solo" then
                        WORKSPACE_MODES[nextWs] = "solo"
                        if SLATE then hl.exec_cmd(SLATE .. " ipc call workspacemode set " .. nextWs .. " solo") end
                    end
                    hl.dispatch(hl.dsp.window.move({ workspace = nextWs, window = target, follow = false }))
                end
            end
        end
    end
end

-- The default changed (Settings → Windows): the workspaces without a mode of their own follow it
function setWindowMode(_, convert)
    applyWorkspaceModes()
    if convert then
        local follows = function(id) return WORKSPACE_MODES[id] == nil end
        convertWindows(follows)
        soloSpread(follows)
    end
end
-- One workspace's mode changed (the menu bar): its windows follow it
function setWorkspaceMode(id, mode)
    WORKSPACE_MODES[id] = (mode ~= "" and mode) or nil
    applyWorkspaceModes()
    local this = function(wid) return wid == id end
    convertWindows(this)
    soloSpread(this)
end

-- ---- The drop-down terminal (Super+`) ------------------------------------------------------
-- It floats on a special workspace of its own, across the top of the monitor you're on, under
-- the bar (the room Hyprland keeps for it: the monitor's `reserved`), as tall as DROPDOWN_HEIGHT,
-- flush with the bar and the screen's sides (a gap all round made it look like any window)
-- Placed each time it's shown, so a changed height or another monitor is followed
hl.window_rule({ name = "slate-dropdown", match = { class = DROPDOWN_CLASS_RE }, float = true,
                 workspace = "special:dropdown" })
local DROPDOWN_GAP = 0
function placeDropdown()
    local m = hl.get_active_monitor()
    if not m then return end
    for _, w in ipairs(hl.get_windows() or {}) do
        if w.class == DROPDOWN_CLASS then
            local r = m.reserved or {}
            local scale = (m.scale and m.scale > 0) and m.scale or 1
            local mw, mh = m.width / scale, m.height / scale
            local left, right, top, bottom = (r.left or 0) + DROPDOWN_GAP, (r.right or 0) + DROPDOWN_GAP, (r.top or 0) + DROPDOWN_GAP, (r.bottom or 0) + DROPDOWN_GAP
            local h = math.min(math.floor(mh * (DROPDOWN_HEIGHT or 0.45)), mh - top - bottom)
            local target = "address:" .. w.address
            hl.dispatch(hl.dsp.window.resize({ x = math.floor(mw - left - right), y = h, window = target }))
            hl.dispatch(hl.dsp.window.move({ x = m.x + left, y = m.y + top, window = target }))
        end
    end
end
-- (placed when it's the drop-down that opened: every window opening used to look through every
-- window, and placed the hidden drop-down again whenever it existed)
hl.on("window.open", function(win)
    if win and win.class == DROPDOWN_CLASS then placeDropdown() end
end)
