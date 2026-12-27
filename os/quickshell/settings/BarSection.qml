// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   B A R   S E C T I O N                                                  │
// │   bar · island, layout, workspaces and notifications                     │
// │                                                                          │
// │   github.com/andreumassanet/impasto                                      │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Layouts
import Quickshell

import "../theme"
import "../services"
import "../components"

// Three parts: how the bar is drawn, what it carries (`ModulesPart`), and the
// workspaces its strip shows. What the island shows is `IslandSection`.
SettingsSection {
    id: root

    // The visible part; set by `SettingsPanel` or internal sub-tab switcher.
    property string tab: ""
    property string subTab: "mode" // "mode" | "style" | "modules" | "workspaces"
    readonly property string effectiveTab: root.tab !== "" ? root.tab : root.subTab

    // Clean sub-tab pill strip when hosted inside ShellHubSection
    SegmentedControl {
        visible: root.tab === ""
        Layout.alignment: Qt.AlignLeft
        options: [
            { id: "mode",       label: Tr.t("Mode & Layout") },
            { id: "style",      label: Tr.t("Style & Opacity") },
            { id: "modules",    label: Tr.t("Modules") },
            { id: "workspaces", label: Tr.t("Workspaces") }
        ]
        current: root.subTab
        onSelected: id => root.subTab = id
    }

    // ── MODE & LAYOUT ───────────────────────────────────────────────────────

    ColumnLayout {
        Layout.fillWidth: true
        spacing: root.spacing
        visible: root.effectiveTab === "mode" || root.effectiveTab === "style"

        SettingGroup {
            visible: root.effectiveTab === "mode" || root.tab === "style"
            title: Tr.t("Bar Mode")
            note: Tr.t("Atomically switch between Atrium Island Bar, Windows Taskbar, Waybar, or Hidden.")
            hint: Tr.t("Switching modes automatically stops conflicting bars and reserves the exact screen edge.")

            SettingRow {
                label: Tr.t("Active bar")
                reading: SettingsService.waybarEnabled
                    ? Tr.t("External Waybar top bar (Atrium bar hidden)")
                    : SettingsService.barHidden
                        ? Tr.t("Hidden until summoned by notifications or shortcuts")
                        : SettingsService.barLayout === "taskbar"
                            ? Tr.t("Full-width Windows-style taskbar with centered apps & clock")
                            : Tr.t("Atrium Dynamic Island top bar")

                SegmentedControl {
                    options: [
                        { id: "island",  label: Tr.t("Atrium Bar") },
                        { id: "taskbar", label: Tr.t("Taskbar") },
                        { id: "waybar",  label: Tr.t("Waybar") },
                        { id: "hidden",  label: Tr.t("Hidden") }
                    ]
                    current: SettingsService.waybarEnabled
                        ? "waybar"
                        : (SettingsService.barHidden ? "hidden" : (SettingsService.barLayout === "taskbar" ? "taskbar" : "island"))
                    onSelected: id => {
                        if (id === "island") {
                            SettingsService.setMany({
                                waybarEnabled: false,
                                barHidden: false,
                                barLayout: "island",
                                barEdge: "top"
                            })
                        } else if (id === "taskbar") {
                            SettingsService.setMany({
                                waybarEnabled: false,
                                barHidden: false,
                                barLayout: "taskbar",
                                barEdge: "bottom",
                                dockEnabled: false,
                                islandGlanceDock: false
                            })
                        } else if (id === "waybar") {
                            SettingsService.setMany({
                                waybarEnabled: true,
                                barHidden: true
                            })
                        } else if (id === "hidden") {
                            SettingsService.setMany({
                                waybarEnabled: false,
                                barHidden: true
                            })
                        }
                    }
                }
            }

            // Waybar theme selector right here when Waybar mode is active (moved out of IslandSection)
            SettingRow {
                visible: SettingsService.waybarEnabled
                label: Tr.t("Waybar theme")
                reading: SettingsService.waybarStyle || "pill"

                SegmentedControl {
                    options: [
                        { id: "pill",    label: Tr.t("Island") },
                        { id: "classic", label: Tr.t("Edge") },
                        { id: "glass",   label: Tr.t("Glass") },
                        { id: "split",   label: Tr.t("Split") },
                        { id: "omarchy", label: Tr.t("Minimal") }
                    ]
                    current: SettingsService.waybarStyle || "pill"
                    onSelected: id => SettingsService.set("waybarStyle", id)
                }
            }

            SettingRow {
                visible: !SettingsService.waybarEnabled && !SettingsService.barHidden
                label: Tr.t("Edge")
                reading: SettingsService.barEdge === "bottom"
                    ? Tr.t("Anchored to the bottom of the screen")
                    : Tr.t("Anchored to the top of the screen")

                SegmentedControl {
                    options: [
                        { id: "top",    label: Tr.t("Top") },
                        { id: "bottom", label: Tr.t("Bottom") }
                    ]
                    current: SettingsService.barEdge
                    onSelected: id => SettingsService.set("barEdge", id)
                }
            }

            SettingTiles {
                visible: !SettingsService.waybarEnabled && !SettingsService.barHidden && SettingsService.barLayout !== "taskbar"
                label: Tr.t("Atrium Bar style")
                reading: Tr.t((SettingsService.barStyles.find(
                    entry => entry.id === SettingsService.barStyle) ?? { note: "" }).note)

                Repeater {
                    model: SettingsService.barStyles

                    PreviewTile {
                        id: styleTile

                        required property var modelData

                        caption: Tr.t(styleTile.modelData.label)
                        selected: SettingsService.barStyle === styleTile.modelData.id && !SettingsService.waybarEnabled && SettingsService.barLayout !== "taskbar"
                        onPicked: SettingsService.setMany({
                            waybarEnabled: false,
                            barHidden: false,
                            barLayout: "island",
                            barEdge: "top",
                            barStyle: styleTile.modelData.id
                        })

                        BarPreview {
                            anchors.centerIn: parent
                            attached: SettingsService.islandAttached
                            barStyle: styleTile.modelData.id
                        }
                    }
                }
            }

            SettingRow {
                label: Tr.t("Rounded corners")
                reading: SettingsService.screenCorners
                    ? Tr.t("Every screen's corners curve like the windows")
                    : Tr.t("Square, as the panel is")

                ToggleSwitch {
                    checked: SettingsService.screenCorners
                    onToggled: checked => SettingsService.set("screenCorners", checked)
                }
            }

            // Locked in one capsule, where the sides sit on its band.
            SettingRow {
                label: Tr.t("Sides")
                reading: SettingsService.barSides === "bare"
                    ? Tr.t("The icons on the wallpaper")
                    : Tr.t("Each group in a capsule")
                locked: SettingsService.barStyle === "island" || SettingsService.barStyle === "bezel"
                reason: Tr.t("In one island the sides sit on its band")

                SegmentedControl {
                    options: [
                        { id: "capsule", label: Tr.t("In capsules") },
                        { id: "bare", label: Tr.t("On the wallpaper") }
                    ]
                    current: SettingsService.barSides
                    onSelected: id => SettingsService.set("barSides", id)
                }
            }

            SettingRow {
                label: Tr.t("On every screen")
                reading: SettingsService.barEverywhere
                    ? Tr.t("One on each, and the one you are on is the live one")
                    : Tr.t("Only on the screen you are on")
                locked: Quickshell.screens.length < 2
                reason: Tr.t("Only one screen is on")

                ToggleSwitch {
                    checked: SettingsService.barEverywhere
                    onToggled: checked => SettingsService.set("barEverywhere", checked)
                }
            }

            SettingRow {
                label: Tr.t("Hide until pointed at")

                ToggleSwitch {
                    checked: SettingsService.barAutohide
                    onToggled: checked => SettingsService.set("barAutohide", checked)
                }
            }
        }

        SettingGroup {
            visible: root.effectiveTab === "style" || root.tab === "style"
            title: Tr.t("Scale & Opacity")
            note: Tr.t("The bar itself is the preview: it repaints live as you move the sliders.")
            hint: Tr.t("Everything on the bar scales with its height. Surface opacity tunes frosted glass readability across the bar, island, and cards.")

            SettingSlider {
                label: Tr.t("Surface opacity")
                value: SettingsService.surfaceOpacity || 88
                from: 55
                to: 100
                unit: "%"
                onMoved: value => SettingsService.set("surfaceOpacity", Math.round(value))
            }

            SettingSlider {
                label: Tr.t("Bar height")
                value: SettingsService.barHeight
                from: 28
                to: 56
                unit: " px"
                onMoved: value => SettingsService.set("barHeight", Math.round(value))
            }

            SettingSlider {
                label: Tr.t("Top margin")
                value: SettingsService.barMargin
                from: 0
                to: 32
                unit: " px"
                onMoved: value => SettingsService.set("barMargin", Math.round(value))
            }

            SettingSlider {
                label: Tr.t("Side margin")
                value: SettingsService.barSideMargin
                from: 0
                to: 48
                unit: " px"
                onMoved: value => SettingsService.set("barSideMargin", Math.round(value))
            }
        }

        SettingGroup {
            visible: root.effectiveTab === "style" || root.tab === "style"
            title: Tr.t("Material & Depth")
            note: Tr.t("What the bar and the island are made of.")
            hint: Tr.t("Solid is opaque, Glass adds tinted frosted blur, and Liquid uses clearer frosted glass.")

            GroundRow {
                key: "surfaceStyle"
            }

            SettingRow {
                label: Tr.t("Shadow")
                reading: SettingsService.barShadow
                    ? Tr.t("Lifted off the wallpaper") : Tr.t("Flat")

                ToggleSwitch {
                    checked: SettingsService.barShadow
                    onToggled: checked => SettingsService.set("barShadow", checked)
                }
            }
        }
    }

    // ── LAYOUT / MODULES ────────────────────────────────────────────────────

    ModulesPart {
        Layout.fillWidth: true
        spacing: root.spacing
        visible: root.effectiveTab === "modules" || root.effectiveTab === "layout"
    }

    // The tray items the applications have now, to leave out of the bar.
    SettingGroup {
        visible: root.tab === "layout" && TrayService.all.length > 0
        title: Tr.t("Tray")
        note: Tr.t("The applications that are showing a tray icon.")

        Repeater {
            model: ScriptModel {
                objectProp: "id"
                values: TrayService.all
            }

            SettingRow {
                id: trayRow

                required property var modelData
                readonly property bool shown: Array.from(SettingsService.trayHidden ?? [])
                    .indexOf(trayRow.modelData.id) < 0

                label: trayRow.modelData.tooltipTitle || trayRow.modelData.title || trayRow.modelData.id
                reading: trayRow.modelData.id

                ToggleSwitch {
                    checked: trayRow.shown
                    onToggled: checked => {
                        const rest = Array.from(SettingsService.trayHidden ?? [])
                            .filter(id => id !== trayRow.modelData.id)
                        SettingsService.set("trayHidden", checked ? rest : rest.concat([trayRow.modelData.id]))
                    }
                }
            }
        }
    }

    // ── WORKSPACES ──────────────────────────────────────────────────────────

    SettingGroup {
        visible: root.effectiveTab === "workspaces"
        title: Tr.t("Workspaces")
        note: Tr.t("The shown workspaces are always drawn; the rest, up to the available count, appear only while they have windows.")

        SettingBlock {
            WorkspaceStyles {
                Layout.fillWidth: true
            }
        }

        SettingRow {
            label: Tr.t("Applications")
            reading: SettingsService.workspaceApps
                ? Tr.t("The focused workspace's icons after its mark")
                : Tr.t("The marks alone")

            ToggleSwitch {
                checked: SettingsService.workspaceApps
                onToggled: checked => SettingsService.set("workspaceApps", checked)
            }
        }

        SettingRow {
            label: Tr.t("Numbers while Super is held")
            reading: SettingsService.workspaceNumbersOnSuper
                ? Tr.t("Holding Super shows each workspace's number")
                : Tr.t("The style stays as it is")

            ToggleSwitch {
                checked: SettingsService.workspaceNumbersOnSuper
                onToggled: checked => SettingsService.set("workspaceNumbersOnSuper", checked)
            }
        }

        SettingSlider {
            label: Tr.t("Workspaces shown")
            value: HyprlandService.slots
            from: 1
            to: HyprlandService.maximum
            onMoved: value => SettingsService.set("workspaceCount", Math.round(value))
        }

        SettingSlider {
            label: Tr.t("Workspaces available")
            // Per screen, each screen has ten.
            value: HyprlandService.maximum
            from: 4
            to: HyprlandService.perScreen ? 10 : 20
            onMoved: value => {
                const max = Math.round(value)
                SettingsService.set("workspaceMax", max)
                // The ceiling cannot end up below the floor.
                if (SettingsService.workspaceCount > max)
                    SettingsService.set("workspaceCount", max)
            }
        }

        SettingRow {
            label: Tr.t("Workspace numbers")
            reading: SettingsService.workspaceNumbers === "real"
                ? Tr.t("Every workspace shows its own number: 23 reads as 23")
                : Tr.t("A screen numbers its own ten from 1")
            locked: !HyprlandService.perScreen
            reason: Tr.t("Only with one set of workspaces for each screen")

            SegmentedControl {
                options: [
                    { id: "block", label: Tr.t("From 1") },
                    { id: "real", label: Tr.t("Real") }
                ]
                current: SettingsService.workspaceNumbers
                onSelected: id => SettingsService.set("workspaceNumbers", id)
            }
        }

        SettingRow {
            label: Tr.t("With more screens")
            reading: HyprlandService.perScreen
                ? Tr.t("Ten for each screen: the main one 1–10, the next 11–20")
                : Tr.t("Every screen shares the same ten")
            locked: Quickshell.screens.length < 2
            reason: Tr.t("Only one screen is on")

            SegmentedControl {
                options: [
                    { id: "shared", label: Tr.t("Shared") },
                    { id: "screen", label: Tr.t("Per screen") }
                ]
                current: SettingsService.workspaceMode
                onSelected: id => SettingsService.set("workspaceMode", id)
            }
        }
    }
}
