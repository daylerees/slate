-- Hyprland config for the Slate session (picked as "Slate" on the login screen and
-- started by slate-session). It is separate from ~/.config/hypr, so your normal
-- Hyprland session is left alone.
--
-- Your own settings go in ~/.config/slate/hypr/, which this never overwrites. Slate creates
-- each file with instructions in it (scripts/user-files.sh) and reloads this config when
-- you save one (UserFiles.qml). In the order they load:
--   env.lua         first: environment variables for apps
--   variables.lua   default apps, monitor names, cursor (Slate's config uses these)
--   … Slate's own config …
--   monitors.lua    monitor modes and positions (after Settings → Displays)
--   binds.lua       keyboard shortcuts
--   rules.lua       window and workspace rules
--   autostart.lua   commands to run at login
--   hyprland.lua    last: anything else; wins over everything above but what Settings
--                   owns (gaps, borders, rounded corners, dimming: set again after each reload)
-- A mistake in one is skipped (the rest still loads) and noted in
-- $XDG_RUNTIME_DIR/slate-hypr-errors.txt, which Slate shows in a notification.

hl.env("SLATE_SESSION", "1")
-- Your own Slate folder (settings, these tweaks, your QML), and where Slate's code is: the same
-- folder for an install of your own, apart from it when Slate is installed for everyone
-- (slate-session says which, in SLATE_DIR)
require("config.paths")                 -- slateEnv, SLATE_STATE_HOME, SLATE_DATA_HOME
local env = slateEnv
local yourSlate = (env("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")) .. "/slate"
-- (this file is session/hypr/hyprland.lua in Slate's code: its own path says where that is,
-- should SLATE_DIR not reach Hyprland, as under uwsm)
local function codeDir()
    -- (called directly, not through pcall: level 1 is then this function, in this file)
    local info = debug and debug.getinfo and debug.getinfo(1, "S")
    local src = info and info.source or ""
    return src:match("^@(.+)/session/hypr/hyprland%.lua$")
end
SLATE_DIR = env("SLATE_DIR") or codeDir() or yourSlate
-- Its `slate` command (used by autostart.lua and binds.lua)
SLATE = SLATE_DIR .. "/bin/slate"
-- Hyprland's own questions (an app not responding, a permission) asked in Slate's window:
-- Slate's stand-in for hyprland-dialog first on PATH, in a folder holding only it
-- (session/dialog; HyprDialogs.qml). Once, however often the config is loaded again
do
    local dialogs = SLATE_DIR .. "/session/dialog"
    local path = os.getenv("PATH") or "/usr/local/bin:/usr/bin:/bin"
    if not (":" .. path .. ":"):find(":" .. dialogs .. ":", 1, true) then hl.env("PATH", dialogs .. ":" .. path) end
end

local userDir = yourSlate .. "/hypr"         -- your own files (see the top of this file)
-- Mistakes in them, for Slate to show (started empty on each load of the config)
-- (in Slate's runtime folder, as Config.qml's runtimeDir works it out: never /tmp)
local runtimeDir = env("XDG_RUNTIME_DIR") or (SLATE_STATE_HOME .. "/slate/run")
local errorsPath = runtimeDir .. "/slate-hypr-errors.txt"
do local e = io.open(errorsPath, "w"); if e then e:close() end end
local function userFile(name)
    local path = userDir .. "/" .. name
    local f = io.open(path, "r")
    if not f then return end
    f:close()
    local ok, err = pcall(dofile, path)
    if not ok then
        print("[slate] error in " .. path .. ": " .. tostring(err))
        local e = io.open(errorsPath, "a")
        if e then e:write(name .. ": " .. tostring(err) .. "\n"); e:close() end
    end
end

userFile("env.lua")
userFile("variables.lua")

require("config.colors")
require("config.variables")
require("config.animations")
require("config.autostart")
require("config.decorations")
require("config.hyprbars")
require("config.inputs")
require("config.binds")
require("config.gestures")       -- touchpad gestures, made by slateApply (setGestures)
require("config.misc")
require("config.monitors")
require("config.windowrules")
require("config.workspaces")
require("config.slate")         -- settings made in Slate's Settings window (slateApply)

userFile("monitors.lua")
userFile("binds.lua")
userFile("rules.lua")
userFile("autostart.lua")
userFile("hyprland.lua")
