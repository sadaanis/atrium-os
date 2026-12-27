-- Atrium OS live installer session: one fullscreen window, nothing else.

hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1 })

hl.env("XCURSOR_THEME", "Bibata-Modern-Classic")
hl.env("XCURSOR_SIZE", "24")
hl.env("QT_QUICK_CONTROLS_STYLE", "Basic")

hl.config({
    general = { gaps_in = 0, gaps_out = 0, border_size = 0 },
    decoration = { rounding = 0 },
    misc = { disable_hyprland_logo = true, disable_splash_rendering = true, force_default_wallpaper = 0 },
    input = { kb_layout = "us", follow_mouse = 1 },
})

hl.window_rule({ name = "installer-fullscreen", match = { class = ".*" }, fullscreen = true })

hl.on("hyprland.start", function()
    hl.exec_cmd("/usr/bin/anidos-installer")
end)

hl.bind("SUPER + Return", hl.dsp.exec_cmd("kitty"))
