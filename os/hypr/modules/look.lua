-- ╭──────────────────────────────────────────────────────────────────────────╮
-- │                                                                          │
-- │   L O O K                                                                │
-- │   appearance · gaps, borders, blur, layouts                              │
-- │                                                                          │
-- │   github.com/andreumassanet/impasto                                      │
-- │                                                                          │
-- ╰──────────────────────────────────────────────────────────────────────────╯

-- ── GENERAL ─────────────────────────────────────────────────────────────────

hl.config({
    general = {
        -- gaps_out matches the bar's edge margin (Bar.edgeMargin). gaps_in
        -- applies to each side, so 7 gives 14 px between windows.
        gaps_in  = 7,
        gaps_out = 18,

        -- No borders, hence no col.*_border: the gaps and rounding separate
        -- windows.
        border_size = 0,

        -- Subtle magnetic snap without jarring drag jumps.
        snap = {
            enabled        = true,
            window_gap     = 6,
            monitor_gap    = 8,
            border_overlap = false,
        },

        resize_on_border = true,
        allow_tearing    = false,

        layout = "dwindle",
    },
})


-- ── DECORATION ──────────────────────────────────────────────────────────────

hl.config({
    decoration = {
        -- rounding_power 2 is a circular arc, like a QML Rectangle's corner.
        rounding       = 22,
        rounding_power = 2,

        active_opacity   = 1.0,
        inactive_opacity = 1.0,

        -- Toggled from Settings → Appearance: CompositorService.applyShadow
        -- pushes it at startup and on `configreloaded`, using the values in
        -- Theme.qml (shared with the bar's capsules). Off without the shell.
        shadow = {
            enabled      = false,
            range        = 14,
            render_power = 3,
        },

        blur = {
            enabled           = true,
            size              = 7,
            passes            = 2,
            vibrancy          = 0.18,
            ignore_opacity    = true,
            new_optimizations = true,
            xray              = false,
        },
    },
})


-- ── GLASS ───────────────────────────────────────────────────────────────────

-- hyprglass (built by `./setup plugins`): refracted blur behind windows. The
-- guard skips the block on the first parse, before the plugin is loaded.
--
-- Off without the shell; toggled from Settings → Appearance and pushed by
-- CompositorService like the shadow.
--
-- Tuned for kitty at 0.90 opacity, where the defaults flatten the background
-- into a wash: less blur, no dimming or tone mapping, a lighter tint and a
-- stronger edge. Only values that differ from the defaults are listed. Layers
-- stay off (the default).
if hl.plugin.hyprglass ~= nil then
    hl.plugin.hyprglass.config({
        enabled = false,

        blur_strength        = 0.85,
        refraction_strength  = 0.75,
        chromatic_aberration = 0.30,
        fresnel_strength     = 0.70,
        specular_strength    = 0.85,
        edge_thickness       = 0.08,
        lens_distortion      = 0.22,
        tint_color           = 0x66aacc14,

        dark = {
            brightness   = 1.03,
            contrast     = 1.03,
            saturation   = 1.06,
            adaptive_dim = 0.0,
        },
    })
end


-- ── LAYOUTS ─────────────────────────────────────────────────────────────────

hl.config({
    dwindle = {
        preserve_split = true,
    },

    master = {
        new_status = "master",
    },

    misc = {
        force_default_wallpaper  = 0,
        disable_hyprland_logo    = true,
        disable_splash_rendering = true,
        background_color         = 0x000000,
    },

    -- Prevent Hyprland from auto-merging spawned Kitty / apps into one tab group
    group = {
        auto_group           = false,
        drag_into_group      = 0,
        merge_groups_on_drag = false,
    },

    xwayland = {
        enabled            = true,
        force_zero_scaling = true,
    },

    render = {
        -- Keep direct_scanout disabled: prevents Intel Lunar Lake `xe` RCS engine
        -- resets when transitioning between fullscreen & layer-shell surfaces.
        direct_scanout = 0,
    },

    -- No update news or donation popups.
    ecosystem = {
        no_update_news  = true,
        no_donation_nag = true,
    },
})
