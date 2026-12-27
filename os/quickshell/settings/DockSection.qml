// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   D O C K   S E C T I O N                                                │
// │   dock · position, pinned apps and behaviour                             │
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
import "../components/ui"

// Edge, look, behaviour and kept applications. Icon order is changed by
// dragging on the dock itself.
SettingsSection {
    id: root

    // Unused: this page has no parts, but `SettingsPanel` sets it on all pages.
    property string tab: ""

    readonly property var dockPresets: [
        { id: "island", label: Tr.t("Atrium Island") },
        { id: "macos", label: Tr.t("macOS") },
        { id: "windows", label: Tr.t("Windows") }
    ]

    readonly property var edges: [
        { id: "bottom", label: Tr.t("Bottom") },
        { id: "top",    label: Tr.t("Top") },
        { id: "left",   label: Tr.t("Left") },
        { id: "right",  label: Tr.t("Right") }
    ]

    readonly property var alignments: [
        { id: "start", label: Tr.t("Start") },
        { id: "center", label: Tr.t("Middle") },
        { id: "end", label: Tr.t("End") }
    ]

    // Windows Taskbar counts as an active dock; controls stay unlocked whenever
    // either the floating dock or the Windows Taskbar is active & visible.
    readonly property bool taskbarActive: DockService.taskbarActive
    readonly property bool insideIsland: SettingsService.islandGlanceDock && !root.taskbarActive
    readonly property bool off: root.insideIsland || (root.taskbarActive ? SettingsService.barHidden : !SettingsService.dockEnabled)

    // The rows about more than one screen are not drawn on a desk with one.
    readonly property int screens: Quickshell.screens.length
    readonly property string offReason: root.insideIsland
        ? Tr.t("Atrium Signature has no bottom dock — pinned & open apps live in the Dynamic Island")
        : Tr.t("The dock is off")

    SettingGroup {
        title: Tr.t("Dock Preset")
        note: Tr.t("Choose between Dynamic Island Glance (no bottom dock), macOS Dock, or Windows Taskbar.")
        bare: true

        GridLayout {
            Layout.fillWidth: true
            columns: root.width >= 560 ? 3 : 1
            rowSpacing: 8
            columnSpacing: 8

            Repeater {
                model: [
                    { id: "island", icon: "󱂬", title: Tr.t("Atrium Island"), subtitle: Tr.t("No bottom dock · apps in Island") },
                    { id: "macos", icon: "󰀵", title: Tr.t("macOS Dock"), subtitle: Tr.t("Translucent floating glass") },
                    { id: "windows", icon: "󰖳", title: Tr.t("Windows Taskbar"), subtitle: Tr.t("Bottom taskbar with Start & apps") }
                ]

                delegate: AnidOptionCard {
                    id: dPresetCard
                    required property var modelData
                    selected: dPresetCard.modelData.id === "windows"
                        ? root.taskbarActive
                        : dPresetCard.modelData.id === "island"
                            ? (root.insideIsland && !SettingsService.waybarEnabled)
                            : (SettingsService.dockPreset === "macos" && SettingsService.dockEnabled && !root.taskbarActive && !root.insideIsland)
                    icon: dPresetCard.modelData.icon
                    title: dPresetCard.modelData.title
                    subtitle: dPresetCard.modelData.subtitle
                    onPicked: {
                        if (dPresetCard.modelData.id === "windows") {
                            SettingsService.setMany({
                                waybarEnabled: false,
                                barHidden: false,
                                barLayout: "taskbar",
                                barEdge: "bottom",
                                dockEnabled: false,
                                islandGlanceDock: false,
                                dockPreset: "windows"
                            })
                        } else if (dPresetCard.modelData.id === "island") {
                            DockService.applyPreset("island")
                        } else {
                            SettingsService.setMany({
                                barLayout: "island",
                                barEdge: "top",
                                barStyle: "spread",
                                waybarEnabled: false,
                                barHidden: false
                            })
                            DockService.applyPreset("macos")
                        }
                    }
                }
            }
        }
    }

    SettingGroup {
        title: root.taskbarActive ? Tr.t("Windows Taskbar (Dock)") : Tr.t("The dock")
        note: root.taskbarActive
            ? Tr.t("The Windows taskbar is active as your dock. Changes below apply directly to it.")
            : Tr.t("Your kept and open applications, on one edge of the screen.")
        hint: Tr.t("An empty dock is not drawn. Icons are reordered by dragging them directly.")

        SettingRow {
            label: Tr.t("Show the dock")
            locked: false
            reason: root.offReason

            ToggleSwitch {
                checked: !root.insideIsland && (root.taskbarActive ? !SettingsService.barHidden : SettingsService.dockEnabled)
                onToggled: checked => {
                    if (root.taskbarActive) {
                        SettingsService.set("barHidden", !checked)
                    } else if (checked) {
                        SettingsService.setMany({ islandGlanceDock: false, dockEnabled: true, dockPreset: "macos" })
                    } else {
                        SettingsService.set("dockEnabled", false)
                    }
                }
            }
        }

        // Each tile also draws the current alignment.
        SettingTiles {
            label: Tr.t("Edge")
            locked: root.off
            reason: root.offReason

            Repeater {
                model: root.edges

                PreviewTile {
                    id: tile

                    required property var modelData

                    caption: tile.modelData.label
                    selected: root.taskbarActive
                        ? (SettingsService.barEdge === tile.modelData.id)
                        : (SettingsService.dockEdge === tile.modelData.id)
                    onPicked: {
                        if (root.taskbarActive) {
                            if (tile.modelData.id === "bottom" || tile.modelData.id === "top") {
                                SettingsService.setMany({ barEdge: tile.modelData.id, dockEdge: tile.modelData.id })
                            } else {
                                // Side edge switches seamlessly from horizontal taskbar to vertical edge dock
                                SettingsService.setMany({
                                    barLayout: "island",
                                    barEdge: "top",
                                    barHidden: false,
                                    dockEnabled: true,
                                    islandGlanceDock: false,
                                    dockPreset: "macos",
                                    dockEdge: tile.modelData.id
                                })
                            }
                        } else if (tile.modelData.id === "top") {
                            SettingsService.setMany({
                                barLayout: "taskbar",
                                barEdge: "top",
                                barHidden: false,
                                dockEnabled: false,
                                islandGlanceDock: false,
                                dockPreset: "windows"
                            })
                        } else {
                            SettingsService.set("dockEdge", tile.modelData.id)
                        }
                    }

                    // Schematic screen: the bar along the top, the dock on the
                    // offered edge. Not to scale.
                    Rectangle {
                        anchors.centerIn: parent
                        width: 96
                        height: 54
                        radius: Theme.radiusSmall
                        color: Theme.island
                        border.color: Theme.islandBorder
                        border.width: 1

                        Rectangle {
                            visible: tile.modelData.id !== "top"
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.top: parent.top
                            anchors.topMargin: 4
                            width: 26
                            height: 4
                            radius: Theme.radiusPill
                            color: Theme.islandSurfaceHover
                        }

                        Rectangle {
                            readonly property bool upright: tile.modelData.id === "left" || tile.modelData.id === "right"
                            readonly property string alignment: SettingsService.dockAlignment

                            width: upright ? 6 : 40
                            height: upright ? 32 : 6
                            radius: Theme.radiusPill
                            color: Theme.accent

                            x: tile.modelData.id === "left" ? 4
                                : (tile.modelData.id === "right" ? parent.width - width - 4
                                    : (alignment === "start" ? 4
                                        : (alignment === "end" ? parent.width - width - 4
                                            : (parent.width - width) / 2)))

                            y: tile.modelData.id === "top" ? 4
                                : (!upright ? parent.height - height - 4
                                    : (alignment === "start" ? 8
                                        : (alignment === "end" ? parent.height - height - 4
                                            : (parent.height - height) / 2)))
                        }
                    }
                }
            }
        }

        SettingRow {
            label: Tr.t("Alignment")
            locked: root.off || SettingsService.dockFitScreen
            reason: root.off ? root.offReason : Tr.t("Dock is stretched across the screen")

            SegmentedControl {
                options: root.alignments
                current: SettingsService.dockAlignment
                onSelected: id => SettingsService.set("dockAlignment", id)
            }
        }

        SettingRow {
            label: Tr.t("Fit to whole screen")
            reading: SettingsService.dockFitScreen
                ? Tr.t("Stretched toward both sides while staying compact in height")
                : Tr.t("Shrink to fit icons")
            locked: root.off
            reason: root.offReason

            ToggleSwitch {
                checked: SettingsService.dockFitScreen
                onToggled: checked => SettingsService.set("dockFitScreen", checked)
            }
        }

        SettingRow {
            label: Tr.t("On every screen")
            reading: SettingsService.dockEverywhere
                ? Tr.t("One on each, all showing the same")
                : Tr.t("Only on the screen you are on")
            locked: root.off || root.screens < 2
            reason: root.off ? root.offReason : Tr.t("Only one screen is on")

            ToggleSwitch {
                checked: SettingsService.dockEverywhere
                onToggled: checked => SettingsService.set("dockEverywhere", checked)
            }
        }
    }

    SettingGroup {
        title: Tr.t("Look")
        note: Tr.t("The icon size everything on the dock scales with, and what the capsule is made of.")
        hint: Tr.t("Classic is solid black, Glass the terminal's tinted ground over a blur of the wallpaper, and Liquid a clear frosted pane. Background sets how opaque the capsule is; lower it to let the blurred wallpaper through.")

        SettingSlider {
            label: Tr.t("Icon size")
            value: SettingsService.dockIconSize
            from: 28
            to: 72
            stepSize: 2
            unit: " px"
            locked: root.off
            reason: root.offReason
            onMoved: value => SettingsService.set("dockIconSize", Math.round(value))
        }

        SettingRow {
            label: Tr.t("Magnify on hover")
            locked: root.off
            reason: root.offReason

            ToggleSwitch {
                checked: SettingsService.dockMagnify
                onToggled: checked => SettingsService.set("dockMagnify", checked)
            }
        }

        GlobalThemeRow {}

        GlobalThemeIslandRow {}

        GroundRow {
            key: "dockGround"
            locked: root.off
            reason: root.offReason
        }

        SettingSlider {
            label: Tr.t("Background")
            value: SettingsService.dockOpacity
            from: 20
            to: 100
            stepSize: 5
            unit: "%"
            locked: root.off
            reason: root.offReason
            onMoved: value => SettingsService.set("dockOpacity", Math.round(value))
        }

        SettingRow {
            label: Tr.t("Shadow")
            reading: SettingsService.dockShadow
                ? Tr.t("Lifted off the wallpaper") : Tr.t("Flat")
            locked: root.off
            reason: root.offReason

            ToggleSwitch {
                checked: SettingsService.dockShadow
                onToggled: checked => SettingsService.set("dockShadow", checked)
            }
        }
    }

    SettingGroup {
        title: Tr.t("Behaviour")
        note: Tr.t("What else the dock shows, and when it hides.")
        hint: Tr.t("The launcher button opens the island's launcher, and open applications appear after a divider while they run. When Dodge apps and auto-hide are off, windows open above the dock cleanly like macOS.")

        SettingRow {
            label: Tr.t("Launcher button")
            locked: root.off
            reason: root.offReason

            ToggleSwitch {
                checked: SettingsService.dockLauncher
                onToggled: checked => SettingsService.set("dockLauncher", checked)
            }
        }

        SettingRow {
            label: Tr.t("Open applications")
            locked: root.off
            reason: root.offReason

            ToggleSwitch {
                checked: SettingsService.dockRunning
                onToggled: checked => SettingsService.set("dockRunning", checked)
            }
        }

        SettingRow {
            label: Tr.t("Window previews on hover")
            reading: Tr.t("Show live thumbnails when hovering running apps on dock or taskbar")

            ToggleSwitch {
                checked: SettingsService.dockWindowPreview
                onToggled: checked => SettingsService.set("dockWindowPreview", checked)
            }
        }

        SettingRow {
            label: Tr.t("Hide until pointed at")
            locked: root.off
            reason: root.offReason

            ToggleSwitch {
                checked: SettingsService.dockAutohide
                onToggled: checked => {
                    SettingsService.set("dockAutohide", checked)
                    if (checked && SettingsService.dockDodge)
                        SettingsService.set("dockDodge", false)
                }
            }
        }

        SettingRow {
            label: Tr.t("Dodge apps")
            reading: SettingsService.dockDodge
                ? Tr.t("Only hides when a window is over it")
                : Tr.t("Stay visible under windows")
            locked: root.off
            reason: root.offReason

            ToggleSwitch {
                checked: SettingsService.dockDodge
                onToggled: checked => {
                    SettingsService.set("dockDodge", checked)
                    if (checked && SettingsService.dockAutohide)
                        SettingsService.set("dockAutohide", false)
                }
            }
        }
    }

    // Not locked while the dock is off: the launcher uses this list too.
    SettingGroup {
        title: Tr.t("Kept on it")
        note: Tr.t("These stay whether they are running or not, and they lead the launcher's list too.")
        hint: Tr.t("Their order is set by dragging them on the dock, and right-clicking a dock icon also keeps or removes it. The launcher puts them first, so the list stays editable with the dock off.")

        KeptApplications {}
    }
}
