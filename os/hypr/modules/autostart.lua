-- ╭──────────────────────────────────────────────────────────────────────────╮
-- │                                                                          │
-- │   A U T O S T A R T                                                      │
-- │   processes launched with the session                                    │
-- │                                                                          │
-- │   github.com/andreumassanet/impasto                                      │
-- │                                                                          │
-- ╰──────────────────────────────────────────────────────────────────────────╯

-- https://wiki.hypr.land/Configuring/Basics/Autostart/

-- Quickshell owns org.freedesktop.Notifications, so no separate notification
-- daemon runs: only one process can hold that bus name.
hl.on("hyprland.start", function()
    hl.exec_cmd(os.getenv("HOME") .. "/.config/hypr/scripts/anidos-session-init.sh")
end)

-- · plugins (see input.lua, look.lua), built by `./setup plugins`
--
-- Only reload once something is built: otherwise hyprpm shows a headers
-- notification on every login. Its store is per user under /var/cache.
--
-- A terminal on `./setup plugins`, which asks for the password hyprpm needs,
-- when an install run outside the session left them to this one, or when
-- they no longer load because Hyprland was updated under them. `hyprpm
-- reload` reports success either way; the plugin list is what says.
local apps = require("modules.programs")
hl.on("hyprland.start", function()
    hl.exec_cmd('u="${USER:-$(id -un)}"; cache="/var/cache/hyprpm/$u"; '
        .. 's="${XDG_STATE_HOME:-$HOME/.local/state}/impasto"; '
        .. 'if test -f "$s/plugins-pending"; then r=$(cat "$s/plugins-pending"); '
        .. 'test -x "$r/setup" && ' .. apps.terminal .. ' --hold "$r/setup" plugins; exit 0; fi; '
        .. 'loaded=0; '
        .. 'hb_on=$(grep -q \'"hyprbarsEnabled": true\' "${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/settings.json" 2>/dev/null && echo 1 || echo 0); '
        .. 'if test "$hb_on" = 1 && test -f "$cache/hyprland-plugins/hyprbars.so"; then hyprctl plugin load "$cache/hyprland-plugins/hyprbars.so" >/dev/null 2>&1 && loaded=1; fi; '
        .. 'if test -f "$cache/HyprGlass/hyprglass.so"; then hyprctl plugin load "$cache/HyprGlass/hyprglass.so" >/dev/null 2>&1 && loaded=1; fi; '
        .. 'if test -f "$cache/dynamic-cursors/dynamic-cursors.so"; then hyprctl plugin load "$cache/dynamic-cursors/dynamic-cursors.so" >/dev/null 2>&1 && loaded=1; fi; ')
end)

-- · polkit agent
--
-- The shell is the session's agent and asks on the island; it starts the
-- KDE agent itself if it cannot register, so none is started here.
