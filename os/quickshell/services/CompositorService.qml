// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   C O M P O S I T O R   S E R V I C E                                    │
// │   hyprland options, for this session                                     │
// │                                                                          │
// │   github.com/andreumassanet/impasto                                      │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

import "../theme"

// Hyprland options set from the settings window.
//
// Nothing here writes to `hypr/*.lua`: rewriting a user-edited file would
// fight their edits and drop their comments. Changed options are kept in the
// shell's settings and pushed with `hyprctl` at startup and after every
// `configreloaded`. Options never touched are absent from the store, so the
// Lua config still decides them.
Singleton {
    id: root

    readonly property string script: Quickshell.shellPath("scripts/compositor.py")

    property var options: ({})
    property bool loaded: false

    function value(option: string, fallback: var): var {
        const current = root.options[option]
        return (current === undefined || current === null) ? fallback : current
    }

    readonly property Process reader: Process {
        command: [root.script, "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!text || text.trim() === "")
                    return
                try {
                    root.options = JSON.parse(text)
                    root.loaded = true
                } catch (error) {
                    console.warn("Cannot parse the compositor options:", error)
                }
            }
        }
    }

    readonly property Process writer: Process {
        onExited: root.load()
    }

    function load(): void {
        root.reader.running = true
    }

    function set(option: string, value: var): void {
        root.writer.command = [root.script, "set", option, String(value)]
        root.writer.running = true
    }

    // ── STORE ───────────────────────────────────────────────────────────────
    //
    // `SettingsService.compositor`: option path → value, absent if untouched.
    // `compositor.py` owns the whitelist and rejects anything else, which
    // also keeps slider values from turning into arbitrary `hyprctl eval`.

    // A property, so the push fires when the store changes: on the first
    // load of the settings file and after every change.
    readonly property var store: SettingsService.compositor

    onStoreChanged: root.pushSoon.restart()

    // The keyboard's options are a machine setting, so a profile switch keeps
    // them; they are pushed after the profile's store and win over it.
    readonly property var keyboardOptions: [
        "input:kb_layout", "input:kb_variant", "input:kb_model",
        "input:kb_options", "input:kb_rules"
    ]
    readonly property var keyboard: SettingsService.keyboard

    onKeyboardChanged: root.pushSoon.restart()

    // Sliders report every step; debounce so a drag is one push.
    readonly property Timer pushSoon: Timer {
        interval: 120
        onTriggered: root.applyStore()
    }

    function applyStore(): void {
        const kept = Object.assign({}, root.store ?? ({}), root.keyboard ?? ({}))
        if (SettingsService.gameMode)
            kept["decoration:blur:enabled"] = "false"
        if (Object.keys(kept).length === 0) {
            root.load()
            return
        }
        root.applier.command = [root.script, "apply", JSON.stringify(kept)]
        root.applier.running = true
        root.applyWindowMaterial()
    }

    readonly property Process applier: Process {
        onExited: root.load()
    }

    // Controls only write the store; the push follows from the store change,
    // so live changes and reloads share one path.
    function remember(option: string, value: var): void {
        const key = root.keyboardOptions.indexOf(option) >= 0 ? "keyboard" : "compositor"
        const next = Object.assign({}, (key === "keyboard" ? root.keyboard : root.store) ?? ({}))
        next[option] = String(value)
        SettingsService.set(key, next)
    }

    // Emptying the store doesn't undo what Hyprland already holds, so the
    // config is reloaded to restore its own values.
    function restoreDefaults(): void {
        SettingsService.set("compositor", ({}))
        root.reloader.running = true
    }

    // After a profile switch Hyprland still holds the previous profile's
    // values, including options the new one never sets. A reload clears them,
    // and the reload handler pushes everything again (`reloads`).
    function reassert(): void {
        root.reloader.running = true
    }

    readonly property Process reloader: Process {
        command: ["hyprctl", "reload"]
        onExited: root.load()
    }

    // ── LAYOUT ──────────────────────────────────────────────────────────────
    //
    // How tiled windows are placed, for every workspace at once. It rides the
    // store like any other option; the key cycles it and says which it chose.
    readonly property var windowLayouts: [
        { id: "dwindle",   label: "Dwindle",   icon: "󰕴" },
        { id: "master",    label: "Master",    icon: "󰛾" },
        { id: "scrolling", label: "Scrolling", icon: "󰕬" }
    ]

    // The store first: Hyprland's answer lags a push, and a quick second
    // press would cycle from the old value.
    readonly property string windowLayout:
        root.store?.["general:layout"] ?? root.value("general:layout", "dwindle")

    function cycleLayout(): void {
        const ids = root.windowLayouts.map(entry => entry.id)
        const next = root.windowLayouts[(ids.indexOf(root.windowLayout) + 1) % ids.length]
        root.remember("general:layout", next.id)
        OsdService.requested(next.icon, `${Tr.t("Layout")} · ${Tr.t(next.label)}`, -1)
    }

    // ── GAME MODE ───────────────────────────────────────────────────────────
    //
    // No animations, blur, shadow or glass, each push reading it over its own
    // setting. Turning it off reloads instead: blur nobody has set lives in
    // look.lua, and only a reload reads it back.
    readonly property bool gameMode: SettingsService.gameMode

    onGameModeChanged: {
        Quickshell.execDetached([`${Quickshell.env("HOME")}/.local/bin/anidos-game-mode`, root.gameMode ? "on" : "off"])
        if (!root.gameMode) {
            root.reloader.running = true
            return
        }
        root.applyAnimations()
        root.applyShadow()
        root.applyGlass()
        root.applyGround()
        root.applyStore()
    }

    // ── ANIMATIONS ──────────────────────────────────────────────────────────
    //
    // `animations.lua` only enables animations; the preset is pushed from
    // here. One `hyprctl eval` for the whole preset rather than one per leaf,
    // so no window animates on a mix of old and new curves.
    property bool _pendingAnim: false
    property bool _pendingShadow: false
    property bool _pendingGlass: false
    property bool _pendingGround: false
    property bool _pendingFloating: false

    function applyAnimations(): void {
        if (root.animator.running) {
            root._pendingAnim = true
            return
        }
        root.animator.command = ["hyprctl", "eval",
            Motion.chunk(SettingsService.animationPreset)]
        root.animator.running = true
    }

    readonly property Process animator: Process {
        onExited: if (root._pendingAnim) {
            root._pendingAnim = false
            root.applyAnimations()
        }
    }

    onAnimationPresetChanged: root.applyAnimations()


    // ── SHADOW ──────────────────────────────────────────────────────────────
    //
    // Off in `look.lua`; enabled from here. Range and opacity come from
    // `Theme`, so windows and bar capsules cast the same shadow. `render_power`
    // shapes Hyprland's falloff and has no counterpart in the bar's Gaussian.
    //
    // hyprglass renders through the shadow decoration, and this chunk is
    // re-pushed after every reload, so disabling the shadow would also
    // disable the glass. While glass is on, the decoration stays enabled but
    // invisible (range 0, alpha 0).
    function shadowChunk(): string {
        const drawn = SettingsService.windowShadow && !SettingsService.gameMode
        const alpha = drawn ? Math.round(Theme.shadowOpacity * 255)
                                  .toString(16).padStart(2, "0") : "00"
        return `hl.config({ decoration = { shadow = { `
             + `enabled = ${drawn || root.glassOn()}, `
             + `range = ${drawn ? Theme.shadowRange : 0}, render_power = 3, `
             + `color = "rgba(000000${alpha})" } } })`
    }

    function applyShadow(): void {
        if (root.shadower.running) {
            root._pendingShadow = true
            return
        }
        root.shadower.command = ["hyprctl", "eval", root.shadowChunk()]
        root.shadower.running = true
    }

    readonly property Process shadower: Process {
        onExited: if (root._pendingShadow) {
            root._pendingShadow = false
            root.applyShadow()
        }
    }

    // Mirrored locally so a change triggers a push.
    readonly property bool windowShadow: SettingsService.windowShadow

    onWindowShadowChanged: root.applyShadow()


    readonly property string animationPreset: SettingsService.animationPreset

    readonly property Timer reloadDebounce: Timer {
        interval: 120
        onTriggered: {
            root.applyAnimations()
            root.applyShadow()
            root.applyBorders()
            root.applyStore()
            root.applyCursor()
            root.applyShake()
            root.applyGlass()
            root.applyGround()
            root.applyWindowMaterial()
        }
    }

    // A reload drops everything pushed at runtime; push it all again (coalesced).
    readonly property Connections reloads: Connections {
        target: Hyprland

        function onRawEvent(event): void {
            if (event.name === "configreloaded")
                root.reloadDebounce.restart()
        }
    }

    Component.onCompleted: {
        root.applyAnimations()
        root.applyShadow()
        root.applyBorders()
        // The settings file loads asynchronously, so the store is usually
        // still empty here and `onStoreChanged` does the real push; this
        // still reads the compositor's current values once.
        root.applyStore()
        // A shell-only restart fires no reload, so push plugin & cursor settings here.
        root.applyShake()
        root.applyGlass()
        root.applyGround()
        root.applyWindowMaterial()
        root.applyFloating()
        root.applyCursor()
    }

    // ── KEYBOARD LAYOUTS ────────────────────────────────────────────────────
    //
    // Every layout in the xkb rules list. Loaded on demand: only the input
    // page needs it, and the file is ~47 KB.
    property var layouts: []

    function loadLayouts(): void {
        if (root.layouts.length === 0)
            root.layoutReader.running = true
    }

    readonly property Process layoutReader: Process {
        command: [root.script, "layouts"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!text || text.trim() === "")
                    return
                try {
                    root.layouts = JSON.parse(text)
                } catch (error) {
                    console.warn("Cannot parse the keyboard layouts:", error)
                }
            }
        }
    }

    function labelForLayout(id: string): string {
        const found = root.layouts.find(entry => entry.id === id)
        return found ? found.label : id
    }

    // xkb group-switch options, passed through by Hyprland. Without one, a
    // second layout is loaded but unreachable.
    readonly property var layoutSwitches: [
        { id: "", label: "None" },
        { id: "grp:alt_shift_toggle", label: "Alt + Shift" },
        { id: "grp:win_space_toggle", label: "Super + Space" },
        { id: "grp:caps_toggle", label: "Caps Lock" }
    ]

    // ── CURSOR ──────────────────────────────────────────────────────────────
    //
    // One vector cursor, recoloured and compiled by compositor.py and set with
    // `hyprctl setcursor`, which reaches clients as well as the compositor.
    // "palette" tracks the accent; anything else is a fixed `#rrggbb`.
    readonly property string cursorHex:
        SettingsService.cursorColor === "palette"
            ? String(Theme.accent) : SettingsService.cursorColor

    function applyCursor(): void {
        if (!SettingsService.arrived)
            return
        root.cursorSetter.command = [root.script, "cursor",
            root.cursorHex, String(SettingsService.cursorSize)]
        root.cursorSetter.running = true
    }

    readonly property Process cursorSetter: Process {}

    // The accent animates over `paletteTransition`; wait for it to settle
    // instead of recompiling the cursor on every frame.
    readonly property Timer cursorDebounce: Timer {
        interval: 450
        onTriggered: root.applyCursor()
    }

    // Includes the accent, so a palette change re-fires it.
    readonly property string cursorChoice:
        `${root.cursorHex}:${SettingsService.cursorSize}`

    onCursorChoiceChanged: {
        if (SettingsService.arrived)
            root.cursorDebounce.restart()
    }

    // ── SHAKE TO FIND ─────────────────────────────────────────────────────────
    //
    // hypr-dynamic-cursors' `shake.enabled`. `input.lua` turns it on, so it
    // is pushed on change and after every reload. `shakeAvailable` dims the
    // settings toggle when the plugin isn't loaded.
    property bool shakeAvailable: false

    function loadShake(): void {
        root.shakeReader.running = true
    }

    readonly property Process shakeReader: Process {
        command: [root.script, "available", "plugin:dynamic_cursors:shake:enabled"]
        stdout: StdioCollector {
            onStreamFinished: root.shakeAvailable = text.trim() === "true"
        }
    }

    function applyShake(): void {
        root.shakeSetter.command = ["hyprctl", "eval",
            `hl.config({ plugin = { dynamic_cursors = { shake = { enabled = ${
                SettingsService.shakeToFind ? "true" : "false"} } } } })`]
        root.shakeSetter.running = true
    }

    readonly property Process shakeSetter: Process {}

    onShakeToFindChanged: root.applyShake()

    readonly property bool shakeToFind: SettingsService.shakeToFind


    // ── GLASS ───────────────────────────────────────────────────────────────
    //
    // hyprglass `enabled`: off in `look.lua`, pushed on change and after
    // every reload. The chunk carries its own `hl.plugin.hyprglass` guard,
    // since that table doesn't exist until the plugin loads; the eval is a
    // no-op without the plugin and on the parse before it loads.
    property bool glassAvailable: false
    property bool _glassLoadTried: false

    function loadGlass(): void {
        root.glassReader.running = true
    }

    readonly property Process glassLoader: Process {
        command: ["sh", "-c", "u=\"${USER:-$(id -un)}\"; p=\"/var/cache/hyprpm/$u/HyprGlass/hyprglass.so\"; [ -f \"$p\" ] && hyprctl plugin load \"$p\" >/dev/null 2>&1 && echo loaded || echo missing"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (text.trim() === "loaded")
                    root.glassReader.running = true
            }
        }
    }

    readonly property Process glassReader: Process {
        command: [root.script, "available", "plugin:hyprglass:enabled"]
        stdout: StdioCollector {
            onStreamFinished: {
                const ok = text.trim() === "true"
                root.glassAvailable = ok
                if (!ok && !root._glassLoadTried) {
                    root._glassLoadTried = true
                    root.glassLoader.running = true
                }
            }
        }
    }

    readonly property string effectiveTerminalGround: ThemeService.effectiveTerminalGround
    readonly property bool liquidActive: !SettingsService.gameMode
        && (Theme.windowStyle === "liquid" || root.effectiveTerminalGround === "liquid")

    function applyGlass(): void {
        if (root.glassSetter.running) {
            root._pendingGlass = true
            return
        }
        const on = root.glassOn()
        const liq = root.liquidActive
        const tint = Theme.isLight ? "0x66ddeeff" : "0x66aacc14"
        const tuning = liq
            ? `, blur_strength = 0.85, refraction_strength = 0.75, chromatic_aberration = 0.30, `
              + `fresnel_strength = 0.70, specular_strength = 0.85, edge_thickness = 0.08, `
              + `lens_distortion = 0.22, tint_color = ${tint}, `
              + `dark = { brightness = 1.03, contrast = 1.03, saturation = 1.06, adaptive_dim = 0.0 }`
            : `, blur_strength = 0.75, refraction_strength = 0.60, chromatic_aberration = 0.22, `
              + `fresnel_strength = 0.60, specular_strength = 0.70, edge_thickness = 0.07, `
              + `lens_distortion = 0.18, tint_color = 0x55889911, `
              + `dark = { brightness = 1.0, contrast = 1.0, saturation = 0.96, adaptive_dim = 0.0 }`
        root.glassSetter.command = ["hyprctl", "eval",
            `if hl.plugin.hyprglass ~= nil then hl.plugin.hyprglass.config({ enabled = ${
                on ? "true" : "false"}${on ? tuning : ""} }) end`]
        root.glassSetter.running = true
    }

    readonly property Process glassSetter: Process {
        onExited: if (root._pendingGlass) {
            root._pendingGlass = false
            root.applyGlass()
        }
    }

    readonly property bool windowGlass: SettingsService.windowGlass
    // A function, not a binding: the game mode's handler pushes before a
    // binding on the same change would have caught up.
    function glassOn(): bool {
        return (SettingsService.windowGlass
            || Theme.windowStyle === "liquid"
            || root.effectiveTerminalGround === "liquid")
            && !SettingsService.gameMode
    }

    // Glass depends on the shadow decoration (see `shadowChunk`).
    onWindowGlassChanged: {
        root.applyGlass()
        root.applyShadow()
    }

    onLiquidActiveChanged: {
        root.applyGlass()
        root.applyShadow()
    }

    onEffectiveTerminalGroundChanged: {
        root.applyGlass()
        root.applyShadow()
        root.applyWindowMaterial()
    }

    // ── THE BAR'S AND THE DOCK'S GROUNDS ────────────────────────────────────
    //
    // A blur behind the bar's layer while its ground lets the screen through
    // (`Theme.islandGround`), and none while it is solid, where it would only
    // reach the shadow round the island. The dock's the same, and also under
    // a classic capsule below full opacity. Named, so a push replaces the
    // last. The alpha floor sits under the thinnest ground and over the empty
    // surface; the shadow's densest band, just outside a shape, is blurred
    // with it, as the edge of a pane blurs what is under it.
    function applyGround(): void {
        if (root.groundSetter.running) {
            root._pendingGround = true
            return
        }
        root.groundSetter.command = ["hyprctl", "eval",
            `hl.layer_rule({ name = "impasto-bar-blur", match = { namespace = "^(impasto-bar)$" }, blur = true, ignore_alpha = 0.05, blur_popups = true, enabled = ${
                Theme.solid || SettingsService.gameMode ? "false" : "true"} }) `
            + `hl.layer_rule({ name = "impasto-dock-blur", match = { namespace = "^(impasto-dock)$" }, blur = true, ignore_alpha = 0.05, blur_popups = true, enabled = ${
                root.dockSeeThrough && !SettingsService.gameMode ? "true" : "false"} }) `
            + `hl.layer_rule({ name = "impasto-notifications-blur", match = { namespace = "^(impasto-notifications)$" }, blur = true, ignore_alpha = 0.05, enabled = ${
                Theme.solid || SettingsService.gameMode ? "false" : "true"} })`]
        root.groundSetter.running = true
    }

    readonly property Process groundSetter: Process {
        onExited: if (root._pendingGround) {
            root._pendingGround = false
            root.applyGround()
        }
    }

    readonly property bool solidGround: Theme.solid
    readonly property bool dockSeeThrough: Theme.dockGlass || SettingsService.dockOpacity < 100

    onSolidGroundChanged: root.applyGround()
    onDockSeeThroughChanged: root.applyGround()

    // ── WINDOW MATERIAL GROUND ──────────────────────────────────────────────
    //
    // Pushes Hyprland blur & window opacity rules for `Theme.windowStyle`
    // ("classic" Solid, "glass", "liquid") across all windows while keeping
    // frameless/CSD-margin apps and popup surfaces protected from blur halos.
    property bool _pendingMaterial: false
    readonly property string windowMaterialStyle: Theme.windowStyle
    readonly property string windowGroundExcluded: SettingsService.windowGroundExcluded

    function applyWindowMaterial(): void {
        if (root.materialSetter.running) {
            root._pendingMaterial = true
            return
        }
        const style = root.windowMaterialStyle
        const kept = root.store ?? ({})
        const rawInactive = kept["decoration:inactive_opacity"] !== undefined
            ? Number(kept["decoration:inactive_opacity"])
            : Number(root.value("decoration:inactive_opacity", 1.0))
        const userInactive = Math.min(1.0, Math.max(0.5, isNaN(rawInactive) ? 1.0 : rawInactive))

        const isSeeThrough = (style === "glass" || style === "liquid") && !SettingsService.gameMode
        const termSeeThrough = (root.effectiveTerminalGround === "glass" || root.effectiveTerminalGround === "liquid") && !SettingsService.gameMode
        const userWinOp = Math.max(0.65, Math.min(1.0, (SettingsService.windowOpacity || 92) / 100.0))
        const activeOp = style === "liquid" ? Math.max(0.84, userWinOp - 0.04) : (style === "glass" ? Math.max(0.90, userWinOp) : 1.0)
        const inactiveOp = isSeeThrough ? Math.min(activeOp - 0.03, userInactive) : userInactive

        // Include GTK4/libadwaita apps (which already render native CSS glass/liquid
        // backgrounds) in nativeMatch so Hyprland does not double-multiply opacity!
        const nativeMatch = "^(kitty|foot|alacritty|wezterm|org\\\\.wezfurlong\\\\.wezterm|com\\\\.mitchellh\\\\.ghostty|ghostty|impasto-packages|impasto-update|org\\\\.quickshell|org\\\\.gnome\\\\..*|nautilus|xdg-desktop-portal-gtk|mpv|vlc|gamescope|steam_app_.*|.*\\\\.exe|Waydroid|waydroid\\\\..*|com\\\\.gabm\\\\.satty|imv)$"
        const terminalBlurMatch = "^(kitty|foot|alacritty|wezterm|org\\\\.wezfurlong\\\\.wezterm|com\\\\.mitchellh\\\\.ghostty|ghostty|impasto-packages|impasto-update|org\\\\.quickshell|org\\\\.gnome\\\\..*|nautilus)$"

        const excludedItems = SettingsService.parseCsvList(root.windowGroundExcluded)
        const escRe = s => String(s).replace(/[.*+?^${}()|[\]\\]/g, "\\\\$&")
        const exclRegex = excludedItems.length > 0
            ? `^(${excludedItems.map(escRe).join("|")})$`
            : "^__atrium_never_match__$"

        let lua = `hl.window_rule({ name = "default-no-blur", match = { class = ".*" }, no_blur = ${isSeeThrough ? "false" : "true"} }) `
            + `hl.window_rule({ name = "translucent-surfaces-blur", match = { class = "${terminalBlurMatch}" }, no_blur = ${(isSeeThrough || termSeeThrough) ? "false" : "true"} }) `
        if (isSeeThrough) {
            lua += `hl.window_rule({ name = "onlyoffice-blur-fix", match = { class = "^(ONLYOFFICE)$" }, no_blur = true, no_shadow = true }) `
                + `hl.window_rule({ name = "xwayland-popups-fix", match = { class = "^$", title = "^$", xwayland = true }, no_blur = true, no_shadow = true }) `
                + `hl.window_rule({ name = "chromium-popups-fix", match = { class = "^(spotify|google-chrome|chromium|discord|code)$", title = "^$" }, no_blur = true, no_shadow = true }) `
                + `hl.window_rule({ name = "wine-proton-frameless-clean", match = { class = "^(gamescope|steam_app_.*|.*\\\\.exe|Waydroid|waydroid\\\\..*|zapzap|com\\\\.rtosta\\\\.zapzap|dev\\\\.rtosta\\\\.zapzap)$" }, no_blur = true, no_shadow = true }) `
                + `hl.window_rule({ name = "waydroid-native-clean", match = { class = "^(Waydroid|waydroid\\\\..*)$" }, no_blur = true, no_shadow = true, rounding = 0, opacity = "1.00 1.00" }) `
        }
        lua += `hl.window_rule({ name = "window-ground-material", match = { class = ".*" }, opacity = "${activeOp.toFixed(2)} ${inactiveOp.toFixed(2)}" }) `
            + `hl.window_rule({ name = "window-ground-native", match = { class = "${nativeMatch}" }, opacity = "1.00 ${userInactive.toFixed(2)}" }) `
            + `hl.window_rule({ name = "window-ground-exclude", match = { class = "${exclRegex}" }, no_blur = true, opacity = "1.00 ${userInactive.toFixed(2)}" }) `
            + `hl.window_rule({ name = "window-ground-exclude-title", match = { title = "${exclRegex}" }, no_blur = true, opacity = "1.00 ${userInactive.toFixed(2)}" })`

        root.materialSetter.command = ["hyprctl", "eval", lua]
        root.materialSetter.running = true
    }

    readonly property Process materialSetter: Process {
        onExited: if (root._pendingMaterial) {
            root._pendingMaterial = false
            root.applyWindowMaterial()
        }
    }

    onWindowMaterialStyleChanged: root.applyWindowMaterial()
    onWindowGroundExcludedChanged: root.applyWindowMaterial()
    readonly property Connections windowOpacityWatch: Connections {
        target: SettingsService
        function onWindowOpacityChanged(): void { root.applyWindowMaterial() }
        function onBlurPassesChanged(): void {
            const p = Math.max(1, Math.min(4, Number(SettingsService.blurPasses || 2)))
            root.set("decoration:blur:passes", p)
        }
    }

    property bool _pendingBorders: false
    readonly property color themeAccentColor: Theme.accent
    readonly property color themeBorderColor: Theme.border

    function hexToHyprRgba(c: var, alphaHex: string): string {
        const clean = String(c || "").trim().replace("#", "")
        if (clean.length === 6)
            return `rgba(${clean}${alphaHex})`
        if (clean.length === 8)
            return `rgba(${clean.slice(2)}${clean.slice(0, 2)})`
        return `rgba(7aa2f7${alphaHex})`
    }

    function visibleActiveBorderColor(): color {
        const acc = Theme.accent
        const bgLum = Theme.hexLuminance(Theme.background)
        const accLum = Theme.hexLuminance(acc)
        if (Math.abs(accLum - bgLum) < 0.14) {
            const borderLum = Theme.hexLuminance(Theme.border)
            if (Math.abs(borderLum - bgLum) >= 0.16)
                return bgLum < 0.45 ? Qt.lighter(Theme.border, 1.35) : Qt.darker(Theme.border, 1.25)
            return Theme.blue
        }
        return acc
    }

    function applyBorders(): void {
        if (root.borderSetter.running) {
            root._pendingBorders = true
            return
        }
        const active = root.hexToHyprRgba(root.visibleActiveBorderColor(), "ff")
        const inactive = root.hexToHyprRgba(Theme.border, "cc")
        root.borderSetter.command = [
            "hyprctl", "eval",
            `hl.config({ general = { ["col.active_border"] = "${active}", ["col.inactive_border"] = "${inactive}" } })`
        ]
        root.borderSetter.running = true
    }

    readonly property Process borderSetter: Process {
        onExited: if (root._pendingBorders) {
            root._pendingBorders = false
            root.applyBorders()
        }
    }

    readonly property Timer borderDebounce: Timer {
        interval: 120
        onTriggered: root.applyBorders()
    }

    onThemeAccentColorChanged: root.borderDebounce.restart()
    onThemeBorderColorChanged: root.borderDebounce.restart()

    // ── ALL APPS FLOATING ───────────────────────────────────────────────────
    readonly property bool allAppsFloating: SettingsService.allAppsFloating

    readonly property Process floatingApplier: Process {
        onExited: {
            if (root._pendingFloating) {
                root._pendingFloating = false
                root.applyFloating()
            } else {
                root.reloader.running = true
            }
        }
    }

    function applyFloating(): void {
        if (!SettingsService.arrived)
            return
        if (root.floatingApplier.running) {
            root._pendingFloating = true
            return
        }
        const flag = root.allAppsFloating ? "true" : "false"
        const path = `${SettingsService.stateDirectory}/all_floating`
        root.floatingApplier.command = ["sh", "-c",
            "mkdir -p \"$(dirname \"$1\")\" && printf '%s\\n' \"$2\" > \"$1\"",
            "sh", path, flag]
        root.floatingApplier.running = true
    }

    onAllAppsFloatingChanged: root.applyFloating()
}
