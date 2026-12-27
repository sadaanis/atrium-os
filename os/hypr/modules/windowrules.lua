-- ╭──────────────────────────────────────────────────────────────────────────╮
-- │                                                                          │
-- │   W I N D O W R U L E S                                                  │
-- │   per-window rules                                                       │
-- │                                                                          │
-- │   github.com/andreumassanet/impasto                                      │
-- │                                                                          │
-- ╰──────────────────────────────────────────────────────────────────────────╯

-- ── GENERAL ─────────────────────────────────────────────────────────────────

-- https://wiki.hypr.land/Configuring/Basics/Window-Rules/

-- · Suppress compositor window blur by default so apps with transparent CSD
--   margins, Qt WA_TranslucentBackground drop shadows, Electron/CEF/Wine/Godot
--   frames, and popups never render blurred rectangular halos around borders.
hl.window_rule({
    name    = "default-no-blur",
    match   = { class = ".*" },
    no_blur = true,
})

-- · Re-enable blur only for intentionally translucent terminals and Quickshell windows.
hl.window_rule({
    name    = "translucent-surfaces-blur",
    match   = { class = "^(kitty|foot|alacritty|wezterm|org\\.wezfurlong\\.wezterm|com\\.mitchellh\\.ghostty|ghostty|impasto-packages|impasto-update|org\\.quickshell)$" },
    no_blur = false,
})

-- · Never auto-group Kitty terminals into one tabbed window
hl.window_rule({
    name  = "kitty-no-autogroup",
    match = { class = "^(kitty)$" },
    group = "deny",
})

-- · Minimized windows guard: invisible and untouchable while in minimized state
hl.window_rule({
    name = "minimized-windows-invisible",
    match = {
        workspace = "special:minimized",
    },
    opacity = 0.0,
    no_focus = true,
    no_blur = true,
})

-- · workaround for XWayland dragging issues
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

-- · Start all apps as floating (toggled from Settings -> Windows)
local state = os.getenv("XDG_STATE_HOME") or (os.getenv("HOME") .. "/.local/state")
local all_floating_file = io.open(state .. "/quickshell/all_floating")
local all_floating = false
if all_floating_file then
    all_floating = (all_floating_file:read("*a"):match("true") ~= nil)
    all_floating_file:close()
end

if all_floating then
    hl.window_rule({
        name     = "all-apps-floating",
        match    = { class = ".*", modal = false },
        float    = true,
        center   = true,
        size     = {"(monitor_w*0.68)", "(monitor_h*0.72)"},
        max_size = {"(monitor_w*0.84)", "(monitor_h*0.80)"},
    })
end


-- ── SHELL ───────────────────────────────────────────────────────────────────

-- · the settings window is a regular toplevel; tiles in tiling mode.
-- · When floated (or in floating mode), centered at a proportional scale.
-- · The title is set by settings/SettingsWindow.qml.
hl.window_rule({
    name  = "quickshell-settings",
    match = {
        -- A regex, not a Lua pattern.
        class = "^(org\\.quickshell)$",
        title = "^(Settings)$",
    },

    center = true,
    size   = {"(monitor_w*0.72)", "(monitor_h*0.78)"},
})


-- · Standalone AnidOS productivity & system apps hosted by Quickshell.
hl.window_rule({
    name  = "quickshell-apps",
    match = {
        class = "^(org\\.quickshell)$",
        title = "^(Notes & Tasks|Calendar|Task Manager|Camera|Photos|Weather|Clock|Store|Shelly|App Manager)$",
    },

    center = true,
    size   = {"(monitor_w*0.72)", "(monitor_h*0.76)"},
})

hl.window_rule({
    name  = "quickshell-calculator",
    match = {
        class = "^(org\\.quickshell)$",
        title = "^(Calculator)$",
    },

    center = true,
    size   = {"(monitor_w*0.48)", "(monitor_h*0.62)"},
})

hl.window_rule({
    name  = "quickshell-app-managers",
    match = {
        class = "^(org\\.quickshell)$",
        title = "^((Windows|Mobile|Darwin|Linux) App Manager)$",
    },

    float  = true,
    center = true,
})


-- · imv, a look at one picture from the desk or from yazi, floats over the
-- · layout instead of reflowing it.
hl.window_rule({
    name  = "imv-float",
    match = { class = "^(imv)$" },

    float  = true,
    center = true,
    size   = {"(monitor_w*0.70)", "(monitor_h*0.72)"},
})


-- · satty, opened by the capture surface without --fullscreen
hl.window_rule({
    name  = "satty-float",
    match = { class = "^(com\\.gabm\\.satty)$" },

    float  = true,
    center = true,
    size   = {"(monitor_w*0.74)", "(monitor_h*0.76)"},
})


-- · the terminals the shell opens: pacman from the packages panel, and the
--   installer from Settings
hl.window_rule({
    name  = "shell-terminal",
    match = { class = "^(impasto-packages|impasto-update)$" },

    float  = true,
    center = true,
    size   = {"(monitor_w*0.62)", "(monitor_h*0.62)"},
})


-- ── APPS ────────────────────────────────────────────────────────────────────

hl.window_rule({
    name  = "move-hyprland-run",
    match = { class = "hyprland-run" },

    move  = {20, "monitor_h-120"},
    float = true,
})

hl.window_rule({
    name  = "xlispg-floater",
    match = { class = "^Xlispg$" },  -- exact class as reported by hyprctl

    float  = true,
    center = true,
})

-- · Chromium/Electron touchpad scrolling
--
-- Chromium's Wayland backend scales every axis delta by kWheelDelta /
-- kAxisValueScale = 53 / 10 (ui/ozone/platform/wayland/host/
-- wayland_pointer.cc), so it scrolls 5.3× faster than GTK/Qt. 0.19 ≈ 1/5.3.
-- Chrome web apps report `chrome-<id>-Default`.
hl.window_rule({
    name  = "chromium-touchpad-scroll",
    match = { class = "^(google-chrome|chrome-.*|discord|code)$" },

    scroll_touchpad = 0.19,
})

-- · ONLYOFFICE Qt/XWayland blur and shadow fix (prevents ghost blur box below window)
hl.window_rule({
    name      = "onlyoffice-blur-fix",
    match     = { class = "^(ONLYOFFICE)$" },
    no_blur   = true,
    no_shadow = true,
})

-- · Fix blur/shadow artifacts on XWayland & Electron popup menus (Spotify, Chrome, etc.)
hl.window_rule({
    name      = "xwayland-popups-fix",
    match     = {
        class    = "^$",
        title    = "^$",
        xwayland = true,
    },
    no_blur   = true,
    no_shadow = true,
})

hl.window_rule({
    name      = "chromium-popups-fix",
    match     = {
        class    = "^(spotify|google-chrome|chromium|discord|code)$",
        title    = "^$",
    },
    no_blur   = true,
    no_shadow = true,
})

-- · Wine / Proton / Windows executables, Waydroid & custom frameless Qt dialogs
hl.window_rule({
    name      = "wine-proton-frameless-clean",
    match     = { class = "^(gamescope|steam_app_.*|.*\\.exe|Waydroid|waydroid\\..*|zapzap|com\\.rtosta\\.zapzap|dev\\.rtosta\\.zapzap)$" },
    no_blur   = true,
    no_shadow = true,
})

hl.window_rule({
    name      = "waydroid-native-clean",
    match     = { class = "^(Waydroid|waydroid\\..*)$" },
    no_blur   = true,
    no_shadow = true,
    rounding  = 8,
    opacity   = "1.00 1.00",
    float     = true,
})


-- ── MATLAB ──────────────────────────────────────────────────────────────────

hl.window_rule({
    name  = "matlab-main-tiling",
    match = {
        class         = "^MATLAB R2025b Update.*$",
        initial_title = "^MATLAB$",
    },

    tile = true,
})

hl.window_rule({
    name  = "matlab-figures-float",
    match = {
        class = "^MATLAB R2025b Update.*$",
        title = "^Figures$",
    },

    float  = true,
    center = true,
})

hl.window_rule({
    name  = "matlab-opening-fix",
    match = {
        class         = "^MATLAB R2025b Update.*$",
        initial_title = "^Opening...$",
    },

    float  = true,
    center = true,
})

hl.window_rule({
    name  = "matlab-addons-float",
    match = {
        class = "^MATLAB R2025b Update.*$",
        title = "^Add-On Explorer$",
    },

    float  = true,
    center = true,
    size   = {"(monitor_w*0.66)", "(monitor_h*0.76)"},
})

hl.window_rule({
    name  = "aa-practices-float",
    match = {
        class = "^practice[0-9]+-Main$",
        title = "^Practice [0-9]+.*$",
    },

    float  = true,
    center = true,
})


-- ── LAYERS ──────────────────────────────────────────────────────────────────

-- · blur behind the desktop widgets, so translucent backgrounds stay legible
--
-- The layer covers the whole screen, so ignore_alpha is required or the
-- entire wallpaper gets blurred. 0.12 matches the bar and the dock, and is
-- below the widget opacity slider's 20% floor.
hl.layer_rule({
    name  = "impasto-desktop-blur",
    match = { namespace = "^(impasto-desktop)$" },

    blur         = true,
    ignore_alpha = 0.12,
})
