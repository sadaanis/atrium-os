// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   T H E M E   S E R V I C E                                              │
// │   active palette · persistence and adaptive colours                      │
// │                                                                          │
// │   github.com/andreumassanet/impasto                                      │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

import "../theme"

// Owns which palette is active and keeps that choice across restarts.
QtObject {
    id: root

    readonly property string script: Quickshell.shellPath("scripts/theme_manager.py")

    property string activeId: "adaptive"
    property var dynamicColors: null
    property var currentPaletteColors: null
    property string currentPaletteName: "Adaptive"
    property var pendingTerminalColors: null

    readonly property var fallbackColors: ({
        background: "#000000",
        surface: "#0c0c0f",
        surfaceHover: "#18181d",
        border: "#26262c",
        text: "#ffffff",
        textMuted: "#a0a2ad",
        accent: "#0a84ff",
        accentHover: "#409cff",
        accentText: "#ffffff",
        red: "#ff453a",
        green: "#32d74b",
        yellow: "#ffd60a",
        blue: "#0a84ff"
    })

    // The adaptive entry has no static colours: they come from the wallpaper.
    readonly property var adaptiveTheme: ({
        id: "adaptive",
        name: "Adaptive (Wallpaper)",
        badge: "From Wallpaper",
        adaptive: true,
        colors: null
    })

    // Built from Palettes so a palette is described exactly once.
    readonly property var availableThemes: [root.adaptiveTheme].concat(Palettes.list)

    // The wallpaper colours once extracted, the current theme until then.
    readonly property var adaptiveSwatches: root.dynamicColors
        ? [root.dynamicColors.background, root.dynamicColors.surface,
           root.dynamicColors.accent, root.dynamicColors.text]
        : [Theme.background, Theme.surface, Theme.accent, Theme.text]

    // Restores the persisted choice on startup.
    readonly property Process stateProcess: Process {
        command: [root.script, "get-state"]
        running: true
        stdout: StdioCollector {
            // streamFinished, not textChanged: the collector fires per chunk
            // and JSON.parse on half a document throws.
            onStreamFinished: {
                const state = root.parseJson(text, "shell state")
                if (state && state.activeTheme)
                    root.setTheme(state.activeTheme, false)
            }
        }
    }

    readonly property Process extractProcess: Process {
        command: [root.script, "extract-colors"]
        stdout: StdioCollector {
            onStreamFinished: {
                const colors = root.parseJson(text, "wallpaper colours")
                if (!colors)
                    return
                root.dynamicColors = colors
                if (root.activeId === "adaptive") {
                    root.currentPaletteColors = colors
                    root.currentPaletteName = root.adaptiveTheme.name
                    root.applyEffectiveTheme()
                }
            }
        }
    }

    readonly property Process persistProcess: Process {}

    readonly property Process terminalProcess: Process {
        onExited: {
            if (root.pendingTerminalColors) {
                const next = root.pendingTerminalColors
                root.pendingTerminalColors = null
                root.pushTerminal(next)
            }
        }
    }

    // ── FONT ────────────────────────────────────────────────────────────────
    //
    // The monospace family is pushed to kitty so the terminal follows the
    // setting.
    readonly property string terminalFont: SettingsService.fontMono

    onTerminalFontChanged: root.pushTerminalFont()

    function pushTerminalFont(): void {
        if (!SettingsService.arrived)
            return
        root.fontProcess.command = [root.script, "push-terminal-font",
                                    SettingsService.fontMono]
        if (root.fontProcess.running)
            root.fontAgain = true
        else
            root.fontProcess.running = true
    }

    // A push asked for while one runs goes again when it exits; a running
    // Process ignores being started.
    property bool fontAgain: false
    readonly property Process fontProcess: Process {
        onExited: if (root.fontAgain) {
            root.fontAgain = false
            root.pushTerminalFont()
        }
    }

    // ── GROUND ──────────────────────────────────────────────────────────────
    //
    // The terminal's ground, chosen beside the shell's (overridden by
    // `Theme.windowStyle` when `SettingsService.windowGroundApplyAll` is on).
    readonly property string terminalGround: SettingsService.terminalGround
    readonly property string effectiveTerminalGround: SettingsService.windowGroundApplyAll
        ? Theme.windowStyle : SettingsService.terminalGround

    onEffectiveTerminalGroundChanged: root.pushTerminalGround()

    function pushTerminalGround(): void {
        if (!SettingsService.arrived)
            return
        root.groundProcess.command = [root.script, "push-terminal-ground",
                                      root.effectiveTerminalGround]
        if (root.groundProcess.running)
            root.groundAgain = true
        else
            root.groundProcess.running = true
    }

    property bool groundAgain: false
    readonly property Process groundProcess: Process {
        onExited: if (root.groundAgain) {
            root.groundAgain = false
            root.pushTerminalGround()
        }
    }

    // Application windows material ground (`classic`, `glass`, `liquid`).
    readonly property string windowMaterialStyle: Theme.windowStyle
    onWindowMaterialStyleChanged: root.pushWindowGround()

    function pushWindowGround(): void {
        if (!SettingsService.arrived)
            return
        const effective = root.resolveEffectiveColors(root.currentPaletteColors)
        root.windowGroundProcess.command = [
            root.script, "push-window-ground",
            Theme.windowStyle, JSON.stringify(effective)
        ]
        if (root.windowGroundProcess.running)
            root.windowGroundAgain = true
        else
            root.windowGroundProcess.running = true
    }

    property bool windowGroundAgain: false
    readonly property Process windowGroundProcess: Process {
        onExited: if (root.windowGroundAgain) {
            root.windowGroundAgain = false
            root.pushWindowGround()
        }
    }

    // Also pushed at startup, once the settings are read: before that they
    // hold the defaults, and a setting that never changes would leave the
    // fragment kitty.conf includes unwritten.
    function pushTerminalSettings(): void {
        root.pushTerminalFont()
        root.pushTerminalGround()
        root.pushWindowGround()
        root.pushGreeting()
        root.applyEffectiveTheme()
    }

    readonly property string globalTheme: SettingsService.globalTheme
    readonly property bool globalThemeIslandOnly: SettingsService.globalThemeIslandOnly
    onGlobalThemeChanged: {
        root.applyEffectiveTheme()
        root.syncPairedWallpaper(root.globalTheme)
    }
    onGlobalThemeIslandOnlyChanged: root.applyEffectiveTheme()

    function syncPairedWallpaper(mode: string): void {
        if (!SettingsService.arrived || (mode !== "dark" && mode !== "light"))
            return
        const cur = String(WallpaperService.currentWallpaper || "")
        if (!cur)
            return
        let swapped = ""
        if (mode === "light" && cur.endsWith("-dark.jpg") && cur.indexOf("atrium-") !== -1)
            swapped = cur.slice(0, -9) + "-light.jpg"
        else if (mode === "dark" && cur.endsWith("-light.jpg") && cur.indexOf("atrium-") !== -1)
            swapped = cur.slice(0, -10) + "-dark.jpg"
        if (swapped !== "" && swapped !== cur)
            WallpaperService.setWallpaper(swapped)
    }

    function colorLuminance(hex: string): real {
        if (!hex || typeof hex !== "string" || hex.length < 7 || hex[0] !== "#")
            return 0
        const r = parseInt(hex.slice(1, 3), 16) / 255
        const g = parseInt(hex.slice(3, 5), 16) / 255
        const b = parseInt(hex.slice(5, 7), 16) / 255
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    function resolveEffectiveColors(base: var): var {
        const src = base ?? root.fallbackColors
        const out = Object.assign({}, src)
        const mode = SettingsService.globalThemeIslandOnly ? "adaptive" : SettingsService.globalTheme

        if (mode === "dark") {
            out.background = "#000000"
            out.surface = "#0c0c0f"
            out.surfaceHover = "#18181d"
            out.border = "#26262c"
            out.text = "#ffffff"
            out.textMuted = "#a0a2ad"
        } else if (mode === "light") {
            out.background = "#f2f4f8"
            out.surface = "#ffffff"
            out.surfaceHover = "#e4e8f0"
            out.border = "#cfd4df"
            out.text = "#121318"
            out.textMuted = "#474b57"
            if (!out.accent || root.colorLuminance(out.accent) > 0.52)
                out.accent = "#0a66e6"
            if (!out.accentHover || root.colorLuminance(out.accentHover) > 0.62)
                out.accentHover = "#0052cc"
            out.accentText = "#ffffff"
        }
        const ca = String(SettingsService.customAccent || "").trim()
        if (/^#[0-9a-fA-F]{6}$/.test(ca)) {
            out.accent = ca
            out.accentHover = ca
            out.accentText = root.colorLuminance(ca) > 0.54 ? "#0b0d12" : "#ffffff"
        }
        return out
    }

    function applyEffectiveTheme(): void {
        const effective = root.resolveEffectiveColors(root.currentPaletteColors)
        const modeLabel = SettingsService.globalThemeIslandOnly
            ? root.currentPaletteName
            : (SettingsService.globalTheme === "light"
                ? `${root.currentPaletteName} · Light`
                : (SettingsService.globalTheme === "dark"
                    ? `${root.currentPaletteName} · Dark`
                    : root.currentPaletteName))
        Theme.apply(effective, modeLabel)
        root.terminalDebounce.restart()
    }

    readonly property Timer terminalDebounce: Timer {
        interval: 30
        onTriggered: {
            const effective = root.resolveEffectiveColors(root.currentPaletteColors)
            root.pushTerminal(effective)
        }
    }

    Component.onCompleted: root.pushTerminalSettings()

    readonly property Connections settingsArrival: Connections {
        target: SettingsService
        function onArrivedChanged(): void {
            root.pushedTargets = root.themeTargets
            root.pushTerminalSettings()
        }
        function onCustomAccentChanged(): void {
            root.applyEffectiveTheme()
        }
    }

    // ── GREETING ────────────────────────────────────────────────────────────
    //
    // Which scene `fa` shows. The palette push redraws all of them
    // (`greeting.py`); this only records the choice. `random` is resolved
    // by `fa`.
    readonly property var greetings: [
        { id: "lava", label: "Lava lamp" },
        { id: "critters", label: "Critters" },
        { id: "koi", label: "Koi" },
        { id: "invaders", label: "Invaders" },
        { id: "random", label: "Random" }
    ]

    readonly property string greetingScript: Quickshell.shellPath("scripts/greeting.py")
    readonly property string greeting: SettingsService.greeting

    onGreetingChanged: root.pushGreeting()

    // A running Process ignores being started again, so queue the latest
    // pick.
    property bool greetingPending: false

    function pushGreeting(): void {
        if (root.greetingProcess.running) {
            root.greetingPending = true
            return
        }
        root.greetingProcess.command = [root.greetingScript, "choose", SettingsService.greeting]
        root.greetingProcess.running = true
    }

    readonly property Process greetingProcess: Process {
        onExited: {
            if (root.greetingPending) {
                root.greetingPending = false
                root.pushGreeting()
            }
        }
    }

    // Written by `greeting.py` once every scene is redrawn. The settings
    // tiles reload on this rather than on the palette change, when the new
    // scenes are still being drawn.
    property string greetingStamp: ""

    readonly property FileView greetingStampView: FileView {
        path: `${SettingsService.stateDirectory}/greeting.stamp`
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.greetingStamp = text().trim()
    }

    // The backend writes the colour fragment kitty.conf includes and repaints
    // open kitty windows.
    function pushTerminal(colors: var): void {
        if (!colors)
            return
        if (root.terminalProcess.running) {
            root.pendingTerminalColors = colors
            return
        }
        root.terminalProcess.command = [root.script, "push-terminal-palette",
                                        JSON.stringify(colors)]
        root.terminalProcess.running = true
    }

    // A push asked for while one runs, sent when it ends.
    property var pendingColors: null

    // The colours on screen, for a push that is not a change of palette.
    function currentColors(): var {
        if (root.activeId === "adaptive")
            return root.dynamicColors
        return Palettes.byId(root.activeId)?.colors ?? null
    }

    // A program switched back on in Settings is painted at once rather than
    // on the next change of palette. Compared as text, since a reload of the
    // settings file announces the list again unchanged.
    property string pushedTargets: ""
    readonly property string themeTargets: JSON.stringify(SettingsService.themeTargets ?? null)
    onThemeTargetsChanged: {
        const before = root.pushedTargets
        root.pushedTargets = root.themeTargets
        if (SettingsService.arrived && before !== root.themeTargets)
            root.pushTerminal(root.currentColors())
    }

    function parseJson(text: string, what: string): var {
        if (!text || text.trim() === "")
            return null
        try {
            return JSON.parse(text)
        } catch (error) {
            console.warn(`Cannot parse ${what}:`, error)
            return null
        }
    }

    function reloadAdaptiveColors(): void {
        root.extractProcess.running = true
    }

    function setTheme(themeId: string, persist = true): void {
        root.activeId = themeId
        Theme.activeId = themeId

        if (themeId === "adaptive") {
            if (root.dynamicColors) {
                root.currentPaletteColors = root.dynamicColors
                root.currentPaletteName = root.adaptiveTheme.name
                root.applyEffectiveTheme()
            } else {
                root.reloadAdaptiveColors()
                root.applyEffectiveTheme()
            }
        } else {
            const palette = Palettes.byId(themeId)
            if (palette) {
                root.currentPaletteColors = palette.colors
                root.currentPaletteName = palette.name
                root.applyEffectiveTheme()
            } else {
                console.warn("Unknown palette:", themeId)
            }
        }

        if (persist) {
            root.persistProcess.command = [root.script, "set-theme", themeId]
            root.persistProcess.running = true
        }
    }
}
