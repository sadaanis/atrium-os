// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   W I N D O W S   S E C T I O N                                          │
// │   windows · layout, shape, depth and animation                           │
// │                                                                          │
// │   github.com/andreumassanet/impasto                                      │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Layouts

import "../theme"
import "../services"
import "../components"

// Everything Hyprland does to a window: how windows are laid out and shaped,
// what shows through them, and how they move.
//
// These values are stored in the shell's settings and pushed to Hyprland at
// login and after every reload. `hypr/modules/look.lua` holds the defaults
// and is never written.
SettingsSection {
    id: root

    // Unused: this page has no parts, but `SettingsPanel` sets it on all pages.
    property string tab: ""

    Component.onCompleted: {
        CompositorService.load()
        CompositorService.loadGlass()
    }

    // The stored value first, the compositor's second: `remember` stores on
    // every drag step while the push to Hyprland is coalesced, so reading the
    // compositor back would lag the slider.
    function live(option: string, fallback: real): real {
        const kept = SettingsService.compositor
        if (kept && kept[option] !== undefined)
            return Number(kept[option])
        return Number(CompositorService.value(option, fallback))
    }

    readonly property bool blurOn: {
        const kept = SettingsService.compositor
        const raw = kept && kept["decoration:blur:enabled"] !== undefined
            ? kept["decoration:blur:enabled"]
            : CompositorService.value("decoration:blur:enabled", true)
        return String(raw) === "true" || raw === true || raw === 1
    }

    SettingGroup {
        title: Tr.t("Shape")
        note: Tr.t("How Hyprland draws every window, this one included.")
        hint: Tr.t("Dwindle splits the space each new window lands in, Master keeps one large window beside a stack, and Scrolling lays windows in a row wider than the screen. The preview below is live and at full size. The border stays at zero because gaps and rounding already separate windows; the inner gap applies to each side of a window, so two windows sit twice that apart.")

        SettingBlock {
            WindowsPreview {
                Layout.fillWidth: true
                rounding: root.live("decoration:rounding", 22)
                borderWidth: root.live("general:border_size", 0)
                gapsIn: root.live("general:gaps_in", 7)
                gapsOut: root.live("general:gaps_out", 18)
                inactiveOpacity: root.live("decoration:inactive_opacity", 1)
                blur: root.blurOn ? root.live("decoration:blur:size", 6) : 0
                groundStyle: Theme.windowStyle
                glassed: SettingsService.windowGlass && CompositorService.glassAvailable
                lifted: SettingsService.windowShadow
                wallpaper: WallpaperService.currentWallpaper
            }
        }

        SettingRow {
            label: Tr.t("Layout")

            SegmentedControl {
                options: CompositorService.windowLayouts.map(
                    entry => ({ id: entry.id, label: Tr.t(entry.label) }))
                current: CompositorService.windowLayout
                onSelected: id => CompositorService.remember("general:layout", id)
            }
        }

        SettingRow {
            label: Tr.t("Start all apps as floating")
            reading: SettingsService.allAppsFloating
                ? Tr.t("Every new window floats")
                : Tr.t("New windows tile according to layout")

            ToggleSwitch {
                checked: SettingsService.allAppsFloating
                onToggled: checked => SettingsService.set("allAppsFloating", checked)
            }
        }

        SettingSlider {
            label: Tr.t("Window rounding")
            value: CompositorService.value("decoration:rounding", 22)
            from: 0
            to: 30
            unit: " px"
            onMoved: value => CompositorService.remember("decoration:rounding", Math.round(value))
        }

        SettingSlider {
            label: Tr.t("Border width")
            value: CompositorService.value("general:border_size", 0)
            from: 0
            to: 6
            reading: CompositorService.value("general:border_size", 0) === 0
                ? Tr.t("None") : `${CompositorService.value("general:border_size", 0)} px`
            onMoved: value => CompositorService.remember("general:border_size", Math.round(value))
        }

        SettingRow {
            label: Tr.t("Active border colour")
            locked: Number(CompositorService.value("general:border_size", 0)) === 0
            reason: Tr.t("Set border width above 0 px first")

            RowLayout {
                spacing: 6
                Repeater {
                    model: [
                        { id: "0xff01d2fb", color: "#01d2fb" },
                        { id: "0xff0b80ea", color: "#0b80ea" },
                        { id: "0xff6228df", color: "#6228df" },
                        { id: "0xff32d74b", color: "#32d74b" },
                        { id: "0x66ffffff", color: "#cbd5e1" }
                    ]
                    Rectangle {
                        required property var modelData
                        width: 22; height: 22; radius: 11
                        color: modelData.color
                        border.width: String(CompositorService.value("general:col.active_border", "")).toLowerCase() === modelData.id ? 2 : 1
                        border.color: Theme.text
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: CompositorService.remember("general:col.active_border", modelData.id)
                        }
                    }
                }
            }
        }

        SettingSlider {
            label: Tr.t("Inner gap")
            value: CompositorService.value("general:gaps_in", 7)
            from: 0
            to: 20
            unit: " px"
            onMoved: value => CompositorService.remember("general:gaps_in", Math.round(value))
        }

        SettingSlider {
            label: Tr.t("Outer gap")
            value: CompositorService.value("general:gaps_out", 18)
            from: 0
            to: 40
            unit: " px"
            onMoved: value => CompositorService.remember("general:gaps_out", Math.round(value))
        }
    }

    SettingGroup {
        title: Tr.t("Depth")
        note: Tr.t("What windows are made of, what shows through them, and what lifts them off the wallpaper.")
        hint: Tr.t("Ground sets the window material across supported apps and the compositor: Solid keeps windows opaque, Glass applies accent-tinted frosted glass, and Liquid uses clearer frosted glass. Apply to everything extends that material to titlebars, desktop widgets, the dock and terminals while keeping the Island independent.")

        SettingRow {
            label: Tr.t("Ground")
            reading: SettingsService.windowGround === "liquid"
                ? Tr.t("Clear frosted liquid glass over blurred backdrop")
                : (SettingsService.windowGround === "glass"
                    ? Tr.t("Tinted frosted glass over blurred backdrop")
                    : Tr.t("Opaque theme background"))

            SegmentedControl {
                options: [
                    { id: "classic", label: Tr.t("Solid") },
                    { id: "glass",   label: Tr.t("Glass") },
                    { id: "liquid",  label: Tr.t("Liquid") }
                ]
                current: Theme.seeThrough(SettingsService.windowGround)
                    ? SettingsService.windowGround : "classic"
                onSelected: id => {
                    SettingsService.set("windowGround", id)
                    if (id !== "classic" && !root.blurOn)
                        CompositorService.remember("decoration:blur:enabled", "true")
                }
            }
        }

        SettingRow {
            label: Tr.t("Apply to everything")
            reading: SettingsService.windowGroundApplyAll
                ? Tr.t("Applies material to titlebars, widgets, dock and terminals (keeps Island separate)")
                : Tr.t("Applies material to application windows only")

            ToggleSwitch {
                checked: SettingsService.windowGroundApplyAll
                onToggled: checked => SettingsService.set("windowGroundApplyAll", checked)
            }
        }

        SettingField {
            label: Tr.t("Material exceptions")
            reading: Tr.t("Comma-separated classes or app titles to keep solid")
            placeholder: "mpv, vlc, floorp, Camera"
            value: SettingsService.windowGroundExcluded
            onEdited: value => SettingsService.set("windowGroundExcluded", value.trim())
        }

        SettingSlider {
            label: Tr.t("Window opacity")
            value: SettingsService.windowOpacity || 92
            from: 65
            to: 100
            unit: "%"
            onMoved: value => SettingsService.set("windowOpacity", Math.round(value))
        }

        SettingSlider {
            label: Tr.t("Inactive opacity")
            value: Math.round(CompositorService.value("decoration:inactive_opacity", 1) * 100)
            from: 60
            to: 100
            unit: "%"
            onMoved: value => CompositorService.remember(
                "decoration:inactive_opacity", (Math.round(value) / 100).toFixed(2))
        }

        SettingSlider {
            label: Tr.t("Blur")
            value: CompositorService.value("decoration:blur:enabled", 0)
                ? CompositorService.value("decoration:blur:size", 7) : 0
            from: 0
            to: 14
            reading: {
                const on = CompositorService.value("decoration:blur:enabled", 0)
                const size = CompositorService.value("decoration:blur:size", 7)
                return on ? `${Tr.t("size")} ${size}` : Tr.t("Off")
            }
            onMoved: value => {
                const size = Math.round(value)
                CompositorService.remember("decoration:blur:enabled", size === 0 ? "false" : "true")
                if (size > 0)
                    CompositorService.remember("decoration:blur:size", size)
            }
        }

        SettingSlider {
            label: Tr.t("Blur passes")
            value: SettingsService.blurPasses || 2
            from: 1
            to: 4
            stepSize: 1
            reading: `${SettingsService.blurPasses || 2}×`
            onMoved: value => SettingsService.set("blurPasses", Math.round(value))
        }

        SettingSlider {
            label: Tr.t("Blur vibrancy")
            value: Number(CompositorService.value("decoration:blur:vibrancy", 0.18))
            from: 0.0
            to: 1.0
            stepSize: 0.05
            decimals: 2
            onMoved: value => CompositorService.remember("decoration:blur:vibrancy", value.toFixed(2))
        }

        // Locked, with the reason, when the hyprglass plugin is not loaded.
        SettingRow {
            label: Tr.t("Refraction")
            locked: !CompositorService.glassAvailable
            reason: Tr.t("Needs the refraction plugin — run ./setup plugins")

            ToggleSwitch {
                checked: SettingsService.windowGlass
                onToggled: checked => SettingsService.set("windowGlass", checked)
            }
        }

        SettingRow {
            label: Tr.t("Shadow")
            reading: SettingsService.windowShadow
                ? Tr.t("Lifted off the wallpaper") : Tr.t("Flat")

            ToggleSwitch {
                checked: SettingsService.windowShadow
                onToggled: checked => SettingsService.set("windowShadow", checked)
            }
        }

        SettingSlider {
            label: Tr.t("Shadow intensity")
            locked: !SettingsService.windowShadow
            reason: Tr.t("Enable shadow first")
            value: Number(CompositorService.value("decoration:shadow:range", 14))
            from: 4
            to: 36
            unit: " px"
            onMoved: value => CompositorService.remember("decoration:shadow:range", Math.round(value))
        }
    }

    // The hint describes every preset, built from `Motion.presets`.
    SettingGroup {
        title: Tr.t("Animation")
        note: Tr.t("How Hyprland animates windows. Reapplied after every reload.")
        hint: Motion.presets.map(
            entry => `${Tr.t(entry.label)} — ${Tr.t(entry.note)}`).join(" ")

        SettingTiles {
            label: Tr.t("Preset")

            Repeater {
                model: Motion.presets

                PreviewTile {
                    id: tile

                    required property var modelData

                    stageHeight: 52
                    caption: Tr.t(tile.modelData.label)
                    selected: SettingsService.animationPreset === tile.modelData.id
                    onPicked: SettingsService.set("animationPreset", tile.modelData.id)

                    MotionPreview {
                        anchors.centerIn: parent
                        width: parent.width - 22
                        preset: tile.modelData
                    }
                }
            }
        }
    }

    SettingGroup {
        title: Tr.t("Window Titlebars (Hyprbars) · Experimental")
        note: Tr.t("Experimental feature: window titlebars, presets and appearance.")
        hint: Tr.t("Adds decorated titlebars with 3 working window controls (Close, Float, Minimize). When Match system palette is enabled, titlebars harmonize smoothly with the active desktop theme.")

        SettingRow {
            label: Tr.t("Show window titlebars (Experimental)")
            reading: SettingsService.hyprbarsEnabled ? Tr.t("Active") : Tr.t("Disabled")

            ToggleSwitch {
                checked: SettingsService.hyprbarsEnabled
                onToggled: checked => SettingsService.set("hyprbarsEnabled", checked)
            }
        }

        SettingRow {
            label: Tr.t("Match system palette")
            reading: SettingsService.hyprbarsMatchPalette
                ? Tr.t("Harmonizes titlebars with the active desktop palette")
                : Tr.t("Uses fixed preset neutral color")
            locked: !SettingsService.hyprbarsEnabled
            reason: Tr.t("Titlebars are disabled")

            ToggleSwitch {
                checked: SettingsService.hyprbarsMatchPalette
                onToggled: checked => SettingsService.set("hyprbarsMatchPalette", checked)
            }
        }

        SettingRow {
            label: Tr.t("Translucent titlebars")
            reading: SettingsService.windowGroundApplyAll
                ? (Theme.windowSeeThrough
                    ? Tr.t("Following Material ground (blurred translucent)")
                    : Tr.t("Following Material ground (solid opaque)"))
                : (SettingsService.hyprbarsTranslucent
                    ? Tr.t("Blurred semi-transparent titlebar ground")
                    : Tr.t("Solid opaque titlebar ground"))
            locked: !SettingsService.hyprbarsEnabled || SettingsService.windowGroundApplyAll
            reason: !SettingsService.hyprbarsEnabled
                ? Tr.t("Titlebars are disabled")
                : Tr.t("Controlled by Apply to everything")

            ToggleSwitch {
                checked: SettingsService.windowGroundApplyAll
                    ? Theme.windowSeeThrough : SettingsService.hyprbarsTranslucent
                onToggled: checked => SettingsService.set("hyprbarsTranslucent", checked)
            }
        }

        SettingField {
            label: Tr.t("Exclude apps")
            reading: Tr.t("Comma-separated classes to hide titlebars on")
            placeholder: "com.gabm.satty, ONLYOFFICE, zapzap"
            value: SettingsService.hyprbarsExcluded
            onEdited: value => SettingsService.set("hyprbarsExcluded", value.trim())
        }

        SettingTiles {
            label: Tr.t("Titlebar preset")
            locked: !SettingsService.hyprbarsEnabled
            reason: Tr.t("Titlebars are disabled")

            Repeater {
                model: HyprbarsService.presets

                PreviewTile {
                    id: tbTile

                    required property var modelData

                    stageHeight: 52
                    caption: tbTile.modelData.label
                    selected: SettingsService.hyprbarsPreset === tbTile.modelData.id
                    onPicked: SettingsService.set("hyprbarsPreset", tbTile.modelData.id)

                    // Window mockup with titlebar
                    Rectangle {
                        anchors.centerIn: parent
                        width: 96
                        height: 44
                        radius: Theme.radiusSmall
                        color: Theme.islandSurface
                        border.color: Theme.islandBorder
                        border.width: 1
                        clip: true

                        // Titlebar top strip
                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            height: tbTile.modelData.id === "compact" ? 10 : (tbTile.modelData.id === "cyber" ? 14 : 12)
                            color: tbTile.modelData.id === "windows" ? "#f4f5f7"
                                : (tbTile.modelData.id === "anidos" || tbTile.modelData.id === "macos" ? "#000000"
                                : (tbTile.selected ? Theme.cardElevatedIn(QsWindow.window) : Theme.islandSurfaceActive))
                            border.color: tbTile.modelData.id === "windows" ? "#d4d6de" : Theme.islandBorder
                            border.width: 1

                            // Preset 1: macOS Traffic Lights (left-aligned)
                            Row {
                                visible: tbTile.modelData.id === "macos"
                                anchors.left: parent.left
                                anchors.leftMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 3
                                Rectangle { width: 5; height: 5; radius: 3; color: "#ff5f56" }
                                Rectangle { width: 5; height: 5; radius: 3; color: "#ffbd2e" }
                                Rectangle { width: 5; height: 5; radius: 3; color: "#27c93f" }
                            }

                            // Windows 11 & AnidOS: Right-aligned ─ □ ✕ glyphs
                            Row {
                                visible: tbTile.modelData.id === "windows" || tbTile.modelData.id === "anidos"
                                anchors.right: parent.right
                                anchors.rightMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 4
                                Text {
                                    text: "─"
                                    font.pixelSize: 7
                                    color: tbTile.modelData.id === "windows" ? "#18181b" : "#f4f4f6"
                                }
                                Text {
                                    text: "□"
                                    font.pixelSize: 7
                                    color: tbTile.modelData.id === "windows" ? "#18181b" : "#f4f4f6"
                                }
                                Text {
                                    text: "✕"
                                    font.pixelSize: 7
                                    color: tbTile.modelData.id === "windows" ? "#18181b" : "#f4f4f6"
                                }
                            }

                            // Preset 2: Nordic Clean (right-aligned)
                            Row {
                                visible: tbTile.modelData.id === "nord"
                                anchors.right: parent.right
                                anchors.rightMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 3
                                Rectangle { width: 4; height: 4; radius: 2; color: "#81a1c1" }
                                Rectangle { width: 4; height: 4; radius: 2; color: "#88c0d0" }
                                Rectangle { width: 4; height: 4; radius: 2; color: "#bf616a" }
                            }

                            // Preset 3: Cyber Neon
                            Row {
                                visible: tbTile.modelData.id === "cyber"
                                anchors.right: parent.right
                                anchors.rightMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 3
                                Rectangle { width: 4; height: 4; radius: 1; color: "#ffea00" }
                                Rectangle { width: 4; height: 4; radius: 1; color: "#00e5ff" }
                                Rectangle { width: 4; height: 4; radius: 1; color: "#ff007f" }
                            }

                            // Preset 4: Compact Clean (float, maximize, close)
                            Row {
                                visible: tbTile.modelData.id === "compact"
                                anchors.right: parent.right
                                anchors.rightMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 3
                                Rectangle { width: 4; height: 4; radius: 2; color: "#888888" }
                                Rectangle { width: 4; height: 4; radius: 2; color: "#bbbbbb" }
                                Rectangle { width: 4; height: 4; radius: 2; color: "#ff5555" }
                            }

                            // Title placeholder
                            Rectangle {
                                anchors.centerIn: parent
                                width: tbTile.modelData.id === "compact" ? 22 : 18
                                height: 2
                                radius: 1
                                color: tbTile.modelData.id === "cyber" ? "#00e5ff" : Qt.alpha(Theme.islandText, 0.6)
                            }
                        }
                    }
                }
            }
        }

        SettingSlider {
            label: Tr.t("Bar height")
            value: SettingsService.hyprbarsHeight
            from: 20
            to: 36
            stepSize: 2
            unit: " px"
            locked: !SettingsService.hyprbarsEnabled
            reason: Tr.t("Titlebars are disabled")
            onMoved: value => SettingsService.set("hyprbarsHeight", Math.round(value))
        }
    }
}
