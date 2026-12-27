// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   H Y P R B A R S   S E R V I C E                                        │
// │   window titlebars management, presets and palette color integration     │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

import "../theme"

Singleton {
    id: root

    readonly property string script: Quickshell.shellPath("scripts/hyprbars_manager.py")

    readonly property bool enabled: SettingsService.hyprbarsEnabled
    readonly property string preset: SettingsService.hyprbarsPreset
    readonly property bool matchPalette: SettingsService.hyprbarsMatchPalette
    readonly property bool translucent: SettingsService.hyprbarsTranslucent
    readonly property bool applyAll: SettingsService.windowGroundApplyAll
    readonly property string windowStyle: Theme.windowStyle
    readonly property bool effectiveTranslucent: root.applyAll ? Theme.windowSeeThrough : root.translucent
    readonly property int height: SettingsService.hyprbarsHeight
    readonly property string excluded: SettingsService.hyprbarsExcluded

    readonly property var presets: [
        { id: "anidos",  label: "Atrium Signature", note: "Black titlebar with right-aligned minimize, maximize & close" },
        { id: "macos",   label: "macOS Style",   note: "Black titlebar with left traffic lights & centered title" },
        { id: "windows", label: "Windows 11",    note: "White titlebar with right-aligned minimize, maximize & close" },
        { id: "nord",    label: "Nordic Clean",  note: "Minimal right-aligned buttons, sleek title" },
        { id: "cyber",   label: "Cyber Neon",    note: "Vibrant glowing accent badges" },
        { id: "compact", label: "Compact Clean", note: "Low-profile bar for efficient tiling" }
    ]

    property real ignoreReloadUntil: 0
    property bool pendingApply: false
    property bool pendingColor: false

    readonly property Process runner: Process {
        id: proc
        onExited: {
            root.ignoreReloadUntil = Math.max(root.ignoreReloadUntil, Date.now() + 1200)
            if (root.pendingApply) {
                root.pendingApply = false
                root.applyDebounce.restart()
            }
        }
    }

    readonly property Process colorRunner: Process {
        id: colorProc
        onExited: {
            if (root.pendingColor) {
                root.pendingColor = false
                root.themeDebounce.restart()
            }
        }
    }

    function resolvedSurfaceColor(): string {
        if (root.applyAll && root.windowStyle === "liquid")
            return Theme.isLight ? "#f2f5fc" : "#0f1218"
        const mode = SettingsService.globalThemeIslandOnly ? "adaptive" : SettingsService.globalTheme
        if (root.matchPalette || (root.applyAll && root.windowStyle === "glass"))
            return mode === "dark"
                ? "#0c0c0f"
                : (Theme.isLight && mode === "light"
                    ? "#ffffff"
                    : (String(Theme.surface) || (Theme.isLight ? "#ffffff" : "#181825")))
        if (root.preset === "windows")
            return Theme.isLight ? "#f4f5f7" : "#0c0c0f"
        if (root.preset === "macos" || root.preset === "anidos")
            return "#000000"
        return String(Theme.surface) || "#181825"
    }

    function resolvedAlphaHex(): string {
        if (!root.applyAll)
            return ""
        if (root.windowStyle === "liquid")
            return Theme.isLight ? "d6" : "a8"
        if (root.windowStyle === "glass")
            return "b8"
        return "ff"
    }

    function resolvedTextColor(): string {
        const mode = SettingsService.globalThemeIslandOnly ? "adaptive" : SettingsService.globalTheme
        if (root.matchPalette || root.applyAll)
            return Theme.isLight ? "#121318" : (mode === "dark" ? "#ffffff" : (String(Theme.text) || "#ffffff"))
        if (root.preset === "windows")
            return Theme.isLight ? "#141418" : "#ffffff"
        if (root.preset === "macos" || root.preset === "anidos")
            return "#ffffff"
        return String(Theme.text) || "#ffffff"
    }

    function apply(): void {
        root.applyDebounce.restart()
    }

    function applyNow(): void {
        if (proc.running) {
            root.pendingApply = true
            return
        }
        if (!root.enabled) {
            proc.command = [root.script, "disable"]
            proc.running = true
            return
        }
        const fixedTone = root.preset === "windows" || root.preset === "macos" || root.preset === "anidos"
        const surfaceColor = root.resolvedSurfaceColor()
        const textColor = root.resolvedTextColor()
        root.ignoreReloadUntil = Date.now() + 2500
        proc.command = [
            root.script,
            "apply",
            root.preset,
            String(root.height),
            (fixedTone || root.matchPalette || root.applyAll) ? "true" : "false",
            surfaceColor,
            textColor,
            root.excluded || "com.gabm.satty,ONLYOFFICE,zapzap",
            root.effectiveTranslucent ? "true" : "false",
            root.resolvedAlphaHex()
        ]
        proc.running = true
    }

    function updateThemeColors(): void {
        if (!root.enabled)
            return
        if (!root.matchPalette && !root.applyAll && root.preset !== "windows")
            return
        if (colorProc.running) {
            root.pendingColor = true
            return
        }
        root.ignoreReloadUntil = Date.now() + 2000
        colorProc.command = [
            root.script,
            "set-color",
            root.resolvedSurfaceColor(),
            root.resolvedTextColor(),
            root.effectiveTranslucent ? "true" : "false",
            root.preset,
            String(root.height),
            root.resolvedAlphaHex()
        ]
        colorProc.running = true
    }

    onEnabledChanged: root.apply()
    onPresetChanged: root.apply()
    onHeightChanged: root.apply()
    onMatchPaletteChanged: root.apply()
    onTranslucentChanged: root.apply()
    onApplyAllChanged: root.apply()
    onWindowStyleChanged: if (root.applyAll) root.apply()
    onExcludedChanged: root.apply()

    // Listen to theme changes and compositor reloads
    Connections {
        target: Theme

        function onSurfaceChanged(): void {
            themeDebounce.restart()
        }

        function onTextChanged(): void {
            themeDebounce.restart()
        }

        function onIsLightChanged(): void {
            themeDebounce.restart()
        }
    }

    Connections {
        target: SettingsService

        function onGlobalThemeChanged(): void {
            themeDebounce.restart()
        }

        function onGlobalThemeIslandOnlyChanged(): void {
            themeDebounce.restart()
        }
    }

    Connections {
        target: Hyprland

        function onRawEvent(event): void {
            if (event.name === "configreloaded" && root.enabled) {
                if (proc.running || Date.now() < root.ignoreReloadUntil)
                    return
                reloadDebounce.restart()
            }
        }
    }

    readonly property Timer applyDebounce: Timer {
        interval: 120
        onTriggered: root.applyNow()
    }

    readonly property Timer reloadDebounce: Timer {
        interval: 150
        onTriggered: root.applyNow()
    }

    readonly property Timer themeDebounce: Timer {
        id: themeDebounce
        interval: 100
        onTriggered: root.updateThemeColors()
    }

    Component.onCompleted: {
        if (root.enabled)
            root.apply()
    }
}
