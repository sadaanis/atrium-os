// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   I N P U T   S E C T I O N                                              │
// │   keyboard and pointer settings                                          │
// │                                                                          │
// │   github.com/andreumassanet/impasto                                      │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Layouts

import "../theme"
import "../services"
import "../components"

// Keyboard and pointer. Stored in the shell's settings and pushed to Hyprland
// at login and after every reload; `hypr/modules/input.lua` holds the
// defaults.
SettingsSection {
    id: root

    // The visible part; set by `SettingsPanel`.
    property string tab: ""

    Component.onCompleted: {
        CompositorService.load()
        CompositorService.loadLayouts()
        CompositorService.loadShake()
    }

    // "palette" follows the accent; the rest are fixed (`Theme.fixedColours`).
    // compositor.py does the recolouring.
    readonly property var cursorColors: [
        { id: "palette", label: Tr.t("Palette"), swatch: Theme.accent, palette: true }
    ].concat(Theme.fixedColours.map(entry =>
        ({ id: entry.id, label: Tr.t(entry.label), swatch: entry.id })))

    readonly property string switchOption:
        CompositorService.value("input:kb_options", "")

    readonly property int layoutCount:
        CompositorService.value("input:kb_layout", "us")
            .split(",").filter(entry => entry.trim() !== "").length


    // ── KEYBOARD ────────────────────────────────────────────────────────────

    ColumnLayout {
        Layout.fillWidth: true
        visible: root.tab === "keyboard" || root.tab === ""
        spacing: root.spacing

        SettingGroup {
            title: Tr.t("Layouts")
            note: Tr.t("Loaded in this order; the first is active at login.")

            LayoutPicker {
                current: CompositorService.value("input:kb_layout", "us")
                onChanged: value => CompositorService.remember("input:kb_layout", value)
            }

            // Locked rather than hidden while only one layout is loaded.
            SettingRow {
                label: Tr.t("Switch between them")
                locked: root.layoutCount <= 1
                reason: Tr.t("Only one layout is loaded")

                SegmentedControl {
                    options: CompositorService.layoutSwitches.map(
                        entry => ({ id: entry.id, label: Tr.t(entry.label) }))
                    current: root.switchOption
                    onSelected: id => CompositorService.remember("input:kb_options", id)
                }
            }
        }

        SettingGroup {
            title: Tr.t("Typing")
            note: Tr.t("How fast a held key repeats, once it has started.")

            SettingSlider {
                label: Tr.t("Key repeat rate")
                value: CompositorService.value("input:repeat_rate", 25)
                from: 10
                to: 60
                unit: "/s"
                onMoved: value => CompositorService.remember("input:repeat_rate", Math.round(value))
            }
        }

        SettingGroup {
            title: Tr.t("On-screen keyboard")
            note: Tr.t("A keyboard along the bottom edge, for a touch screen or no keyboard at hand.")
            hint: Tr.t("Shown and hidden by its key in Settings → Keys. Its keys follow the first layout above.")

            SettingRow {
                label: Tr.t("On-screen keyboard")
                reading: SettingsService.osk ? Tr.t("Available") : Tr.t("Off")

                ToggleSwitch {
                    checked: SettingsService.osk
                    onToggled: checked => SettingsService.set("osk", checked)
                }
            }
        }
    }


    // ── POINTER ─────────────────────────────────────────────────────────────

    ColumnLayout {
        Layout.fillWidth: true
        visible: root.tab === "pointer" || root.tab === ""
        spacing: root.spacing

        SettingGroup {
            title: Tr.t("Pointer")
            note: Tr.t("Zero is the device's native speed; either side adjusts libinput's acceleration.")

            SettingSlider {
                label: Tr.t("Sensitivity")
                value: CompositorService.value("input:sensitivity", 0)
                from: -1
                to: 1
                stepSize: 0.05
                decimals: 2
                onMoved: value => CompositorService.remember("input:sensitivity", value.toFixed(2))
            }

            SettingRow {
                label: Tr.t("Acceleration profile")
                reading: CompositorService.value("input:accel_profile", "adaptive") === "flat"
                    ? Tr.t("Flat (raw 1:1 mouse movement)")
                    : Tr.t("Adaptive (smooth curve)")

                SegmentedControl {
                    options: [
                        { id: "adaptive", label: Tr.t("Adaptive") },
                        { id: "flat",     label: Tr.t("Flat") }
                    ]
                    current: CompositorService.value("input:accel_profile", "adaptive") === "flat" ? "flat" : "adaptive"
                    onSelected: id => CompositorService.remember("input:accel_profile", id)
                }
            }

            SettingRow {
                label: Tr.t("Natural touchpad scrolling")
                reading: Tr.t("Content tracks finger movement direction")

                ToggleSwitch {
                    checked: String(CompositorService.value("input:touchpad:natural_scroll", "true")) !== "false" && Number(CompositorService.value("input:touchpad:natural_scroll", 1)) !== 0
                    onToggled: checked => {
                        CompositorService.remember("input:touchpad:natural_scroll", checked ? "true" : "false")
                        PresetService.setNaturalScroll(checked)
                    }
                }
            }

            SettingSlider {
                label: Tr.t("Touchpad scroll speed")
                value: Number(CompositorService.value("input:touchpad:scroll_factor", 1.0))
                from: 0.2
                to: 2.0
                stepSize: 0.1
                decimals: 1
                unit: "×"
                onMoved: value => CompositorService.remember("input:touchpad:scroll_factor", value.toFixed(1))
            }

            SettingRow {
                label: Tr.t("Tap to click")
                reading: Tr.t("Single finger tap acts as left click")

                ToggleSwitch {
                    checked: String(CompositorService.value("input:touchpad:tap-to-click", "true")) !== "false"
                    onToggled: checked => CompositorService.remember("input:touchpad:tap-to-click", checked ? "true" : "false")
                }
            }

            SettingRow {
                label: Tr.t("Disable touchpad while typing")
                reading: Tr.t("Prevents accidental palm touches while typing")

                ToggleSwitch {
                    checked: String(CompositorService.value("input:touchpad:disable_while_typing", "true")) !== "false"
                    onToggled: checked => CompositorService.remember("input:touchpad:disable_while_typing", checked ? "true" : "false")
                }
            }
        }

        SettingGroup {
            title: Tr.t("The cursor")
            note: Tr.t("One vector shape, sharp at any size — Palette follows the wallpaper.")
            hint: Tr.t("Colour and size are applied with hyprctl setcursor, so every application updates at once and Palette follows wallpaper changes. Shake to find briefly enlarges the pointer when you shake the mouse; it needs the hypr-dynamic-cursors plugin (./setup plugins).")

            // Swatches, wrapping, rather than tiles; the chosen one is ringed.
            SettingTiles {
                label: Tr.t("Cursor colour")

                Flow {
                    Layout.fillWidth: true
                    spacing: 6

                    Repeater {
                        model: root.cursorColors

                        Rectangle {
                            id: colourChip

                            required property var modelData

                            readonly property bool taken:
                                SettingsService.cursorColor === colourChip.modelData.id

                            width: chipRow.implicitWidth + 24
                            height: 30
                            radius: height / 2
                            color: chipMouse.containsMouse
                                ? Theme.islandSurfaceHover : Theme.island
                            border.color: colourChip.taken ? Theme.accent : Theme.islandBorder
                            border.width: 1

                            Behavior on color { ColorAnimation { duration: Theme.durationFast } }
                            Behavior on border.color { ColorAnimation { duration: Theme.durationFast } }

                            Row {
                                id: chipRow

                                anchors.centerIn: parent
                                spacing: 7

                                // The Palette swatch gets a thicker ring to
                                // mark it as the live accent.
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 14
                                    height: 14
                                    radius: width / 2
                                    color: colourChip.modelData.swatch
                                    border.color: colourChip.modelData.palette
                                        ? Theme.accentText : Theme.hairline
                                    border.width: colourChip.modelData.palette ? 2 : 1
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: colourChip.modelData.label
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeLabel
                                    color: colourChip.taken ? Theme.accent : Theme.text
                                }
                            }

                            MouseArea {
                                id: chipMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: SettingsService.set(
                                    "cursorColor", colourChip.modelData.id)
                            }
                        }
                    }
                }
            }

            SettingRow {
                label: Tr.t("Custom cursor hex")
                reading: SettingsService.cursorColor === "palette" ? Tr.t("Following palette") : SettingsService.cursorColor

                RowLayout {
                    spacing: 8

                    Rectangle {
                        implicitWidth: 120
                        implicitHeight: 30
                        radius: Theme.radiusSmall
                        color: Theme.island
                        border.width: 1
                        border.color: cursorHexInput.activeFocus ? Theme.accent : Theme.islandBorder

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            spacing: 6

                            Rectangle {
                                width: 12; height: 12; radius: 6
                                color: /^#[0-9a-fA-F]{6}$/.test(cursorHexInput.text.trim()) ? cursorHexInput.text.trim() : Theme.accent
                                border.width: 1
                                border.color: Theme.hairline
                            }

                            TextInput {
                                id: cursorHexInput
                                Layout.fillWidth: true
                                text: SettingsService.cursorColor === "palette" ? "" : SettingsService.cursorColor
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                color: Theme.text
                                clip: true
                                maximumLength: 7
                                onEditingFinished: {
                                    const v = text.trim()
                                    if (/^#[0-9a-fA-F]{6}$/.test(v))
                                        SettingsService.set("cursorColor", v)
                                }
                                Text {
                                    anchors.fill: parent
                                    visible: !parent.text && !parent.activeFocus
                                    text: "#01d2fb"
                                    font: parent.font
                                    color: Theme.textMuted
                                }
                            }
                        }
                    }

                    PillButton {
                        text: Tr.t("Apply")
                        implicitHeight: 30
                        onClicked: {
                            const v = cursorHexInput.text.trim()
                            if (/^#[0-9a-fA-F]{6}$/.test(v))
                                SettingsService.set("cursorColor", v)
                        }
                    }
                }
            }

            SettingSlider {
                label: Tr.t("Cursor size")
                value: SettingsService.cursorSize
                from: 16
                to: 48
                unit: " px"
                reading: SettingsService.cursorSize === 24
                    ? Tr.t("24 px — the default")
                    : `${SettingsService.cursorSize} px`
                onMoved: value => SettingsService.set("cursorSize", Math.round(value))
            }

            // Locked, with the reason, when hypr-dynamic-cursors is not loaded.
            SettingRow {
                label: Tr.t("Shake to find")
                locked: !CompositorService.shakeAvailable
                reason: Tr.t("Needs the cursor plugin — run ./setup plugins")

                ToggleSwitch {
                    checked: SettingsService.shakeToFind
                    onToggled: checked => SettingsService.set("shakeToFind", checked)
                }
            }
        }
    }
}
