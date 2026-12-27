// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   P R E S E T   S E R V I C E                                            │
// │   switches desktop ergonomics · anidos, macos, and windows presets       │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

import "../services"

Singleton {
    id: root

    readonly property string currentPreset: SettingsService.desktopPreset || "anidos"

    readonly property var presets: [
        {
            id: "anidos",
            name: "Atrium Signature",
            tagline: "Dark Frosted One-Island, Adaptive Apps & Tiling",
            description: "Signature Atrium OS dark glass unified island bar with hover app dock, adaptive app accents, and smooth tiling by default.",
            icon: "󰣇",
            accent: "#01d2fb"
        },
        {
            id: "macos",
            name: "macOS Style",
            tagline: "Notch, Spread Bar & Floating Windows",
            description: "Top notch island with spread bar widgets, bottom center magnifying dock, proportionally scaled floating windows, and left traffic-light titlebars.",
            icon: "󰀵",
            accent: "#a6e3a1"
        },
        {
            id: "windows",
            name: "Windows 11",
            tagline: "Bottom Taskbar, Start Grid & Floating Windows",
            description: "Clean bottom taskbar with centered apps, bottom-opening Dynamic Island beside the time, floating windows with working maximize/minimize/close titlebars, and grid launcher.",
            icon: "󰨡",
            accent: "#0b80ea"
        },
        {
            id: "hyprland",
            name: "Hyprland Classic",
            tagline: "Crisp Top Bar, Centered Keyboard Launcher & Sharp Tiling",
            description: "Classic minimal Hyprland workflow with crisp theme-synced top Waybar, keyboard-first centered app launcher & command menu, sharp 4px borders, and 100% native Atrium OS apps & controls.",
            icon: "󰖲",
            accent: "#6228df"
        }
    ]

    function _compositorWith(overrides: var): var {
        const next = Object.assign({}, SettingsService.compositor ?? ({}))
        for (const k of Object.keys(overrides))
            next[k] = String(overrides[k])
        return next
    }

    readonly property Process scrollSetter: Process {}

    function setNaturalScroll(enabled: bool): void {
        root.scrollSetter.command = [
            "hyprctl", "eval",
            `hl.config({ input = { touchpad = { natural_scroll = ${enabled ? "true" : "false"} } } })`
        ]
        root.scrollSetter.running = true
    }

    property string _pendingPreset: ""

    readonly property Timer _presetDebounce: Timer {
        interval: 140
        onTriggered: {
            if (root._pendingPreset !== "") {
                const id = root._pendingPreset
                root._pendingPreset = ""
                root._applyPresetNow(id)
            }
        }
    }

    function apply(presetId: string): void {
        root.applyPreset(presetId)
    }

    function applyPreset(presetId: string): void {
        if (!presetId) return
        root._pendingPreset = presetId
        root._presetDebounce.restart()
    }

    function _applyPresetNow(presetId: string): void {
        switch (presetId) {
        case "macos":
            SettingsService.setMany({
                desktopPreset: "macos",
                waybarEnabled: false,
                barHidden: false,
                globalTheme: "dark",
                globalThemeIslandOnly: false,
                surfaceStyle: "classic",
                dockGround: "glass",
                desktopGround: "glass",
                terminalGround: "glass",
                barLayout: "island",
                barEdge: "top",
                barHeight: 42,
                launcherLayout: "list",
                launcherBackend: "quickshell",
                islandSummary: true,
                islandGlanceDock: false,
                animationPreset: "macos",
                hyprbarsEnabled: true,
                hyprbarsPreset: "macos",
                allAppsFloating: true,
                islandAttached: true,
                barStyle: "spread",
                dockEnabled: true,
                dockPreset: "macos",
                dockFitScreen: false,
                dockEdge: "bottom",
                dockAlignment: "center",
                dockMagnify: true,
                dockIconSize: 50,
                dockGround: "liquid",
                dockOpacity: 68,
                dockShadow: true,
                notificationPosition: "island",
                compositor: root._compositorWith({
                    "decoration:rounding": 22,
                    "general:border_size": 0,
                    "decoration:blur:size": 6
                })
            })
            root.setNaturalScroll(true)
            break

        case "windows":
            SettingsService.setMany({
                desktopPreset: "windows",
                waybarEnabled: false,
                barHidden: false,
                globalTheme: SettingsService.globalTheme || "dark",
                globalThemeIslandOnly: false,
                surfaceStyle: "glass",
                dockGround: "glass",
                desktopGround: "glass",
                terminalGround: "glass",
                barLayout: "taskbar",
                barEdge: "bottom",
                barHeight: 42,
                dockPreset: "windows",
                dockFitScreen: true,
                dockIconSize: 40,
                dockOpacity: 88,
                dockMagnify: false,
                notificationPosition: "island",
                launcherLayout: "grid",
                launcherBackend: "quickshell",
                islandSummary: false,
                islandGlanceDock: false,
                animationPreset: "snappy",
                hyprbarsEnabled: true,
                hyprbarsPreset: "windows",
                allAppsFloating: true,
                islandAttached: false,
                barStyle: "grouped",
                dockEnabled: false,
                compositor: root._compositorWith({
                    "decoration:rounding": 22,
                    "general:border_size": 0,
                    "decoration:blur:size": 6
                })
            })
            root.setNaturalScroll(false)
            break

        case "omarchy":
        case "hyprland":
        case "hyprland-classic":
            SettingsService.setMany({
                desktopPreset: "hyprland",
                waybarEnabled: true,
                waybarStyle: "omarchy",
                barHidden: true,
                globalTheme: "dark",
                globalThemeIslandOnly: false,
                surfaceStyle: "glass",
                dockGround: "glass",
                desktopGround: "glass",
                terminalGround: "glass",
                barLayout: "island",
                barEdge: "top",
                barStyle: "spread",
                barHeight: 42,
                islandAttached: false,
                launcherLayout: "list",
                launcherBackend: "quickshell",
                islandSummary: false,
                islandGlanceDock: false,
                animationPreset: "snappy",
                hyprbarsEnabled: false,
                hyprbarsPreset: "anidos",
                allAppsFloating: false,
                dockEnabled: false,
                notificationPosition: "top-right",
                compositor: root._compositorWith({
                    "decoration:rounding": 4,
                    "general:border_size": 2,
                    "general:gaps_in": 5,
                    "general:gaps_out": 10,
                    "decoration:blur:enabled": "true",
                    "decoration:blur:size": 6
                })
            })
            if (String(WallpaperService.currentWallpaper || "").indexOf("atrium-main-") !== -1)
                WallpaperService.setWallpaper(`${Quickshell.env("HOME")}/.local/share/wallpapers/atrium-classic-dark.jpg`)
            Quickshell.execDetached(["sh", "-c", "mkdir -p ~/.local/state/quickshell && echo 1 > ~/.local/state/quickshell/hyprland-classic-active"])
            root.setNaturalScroll(true)
            break

        case "anidos":
        default:
            SettingsService.setMany({
                desktopPreset: "anidos",
                waybarEnabled: false,
                barHidden: false,
                globalTheme: "dark",
                globalThemeIslandOnly: false,
                surfaceStyle: "glass",
                dockGround: "glass",
                desktopGround: "glass",
                terminalGround: "glass",
                barLayout: "island",
                barEdge: "top",
                barHeight: 42,
                launcherLayout: "list",
                launcherBackend: "quickshell",
                islandSummary: true,
                islandGlanceDock: true,
                animationPreset: "macos",
                hyprbarsEnabled: false,
                hyprbarsPreset: "anidos",
                allAppsFloating: false,
                islandAttached: false,
                barStyle: "island",
                dockEnabled: false,
                dockPreset: "island",
                dockEdge: "bottom",
                dockAlignment: "center",
                dockMagnify: true,
                dockOpacity: 68,
                notificationPosition: "island",
                compositor: root._compositorWith({
                    "decoration:rounding": 22,
                    "general:border_size": 0,
                    "general:gaps_in": 7,
                    "general:gaps_out": 18,
                    "decoration:blur:size": 7
                })
            })
            if (String(WallpaperService.currentWallpaper || "").indexOf("atrium-classic-") !== -1)
                WallpaperService.setWallpaper(`${Quickshell.env("HOME")}/.local/share/wallpapers/atrium-main-dark.jpg`)
            root.setNaturalScroll(true)
            break
        }

        // Reapply hyprbars (coalesced via HyprbarsService.applyDebounce)
        if (presetId !== "hyprland" && presetId !== "hyprland-classic" && presetId !== "omarchy")
            Quickshell.execDetached(["sh", "-c", "rm -f ~/.local/state/quickshell/hyprland-classic-active"])
        HyprbarsService.apply()
    }
}
