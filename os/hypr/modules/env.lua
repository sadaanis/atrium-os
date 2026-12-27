-- ╭──────────────────────────────────────────────────────────────────────────╮
-- │                                                                          │
-- │   E N V                                                                  │
-- │   environment variables                                                  │
-- │                                                                          │
-- │   github.com/andreumassanet/impasto                                      │
-- │                                                                          │
-- ╰──────────────────────────────────────────────────────────────────────────╯

local home   = os.getenv("HOME")
local config = os.getenv("XDG_CONFIG_HOME") or home .. "/.config"
local state  = os.getenv("XDG_STATE_HOME")  or home .. "/.local/state"

-- · cursor theme & size: read the user's persisted cursor-state.json at Frame 0
-- · so reboots NEVER flash or reset to a stale default cursor colour!
local cursor_theme = "atrium-cursor"
local cursor_size  = "24"
local cf = io.open(state .. "/quickshell/cursor-state.json")
if cf then
    local raw = cf:read("*a") or ""
    cf:close()
    local saved_name = raw:match('"name"%s*:%s*"([^"]+)"')
    local saved_size = raw:match('"size"%s*:%s*"?(%d+)"?')
    if saved_name and saved_name ~= "" then cursor_theme = saved_name end
    if saved_size and saved_size ~= "" then cursor_size  = saved_size end
end

hl.env("XCURSOR_SIZE",     cursor_size)
hl.env("HYPRCURSOR_SIZE",  cursor_size)
hl.env("HYPRCURSOR_THEME", cursor_theme)
hl.env("XCURSOR_THEME",    "atrium-cursor")

-- · Qt platform theme (prefer Wayland with XCB fallback so apps never crash)
hl.env("QT_QPA_PLATFORMTHEME", "qt6ct")
hl.env("QT_QPA_PLATFORM", "wayland;xcb")
hl.env("QT_PLUGIN_PATH", home .. "/.local/lib/qt6/plugins:/usr/lib/qt6/plugins")

local function user_dirs()
    local dirs = {}
    local file = io.open(config .. "/user-dirs.dirs")
    if not file then return dirs end
    for line in file:lines() do
        local name, value = line:match('^XDG_(%u+)_DIR="(.*)"$')
        if name then
            local rest = value:match("^%$HOME(.*)$")
            dirs[name] = (rest and home .. rest or value):gsub("\\(.)", "%1")
        end
    end
    file:close()
    return dirs
end

-- · capture folders, shared by the shell and hyprshot. XDG_SCREENSHOTS_DIR,
-- · XDG_SCREENCASTS_DIR and XDG_CAMERA_DIR in user-dirs.dirs override the
-- · defaults; the camera's is where GNOME's camera puts its photos.
local dirs       = user_dirs()
local captures   = dirs.SCREENSHOTS or (dirs.PICTURES or home) .. "/Screenshots"
local recordings = dirs.SCREENCASTS or (dirs.VIDEOS or home) .. "/Screencasts"
local camera     = dirs.CAMERA or (dirs.PICTURES or home) .. "/Camera"
hl.env("ATRIUM_CAPTURES",    captures)
hl.env("IMPASTO_CAPTURES",   captures)
hl.env("HYPRSHOT_DIR",       captures)
hl.env("ATRIUM_RECORDINGS",  recordings)
hl.env("IMPASTO_RECORDINGS", recordings)
hl.env("ATRIUM_CAMERA",      camera)
hl.env("IMPASTO_CAMERA",     camera)
