// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   A P P E A R A N C E   S E C T I O N                                    │
// │   appearance · palette, windows, fonts and motion                        │
// │                                                                          │
// │   github.com/andreumassanet/impasto                                      │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

import "../theme"
import "../services"
import "../components"
import "../components/ui"

// The wallpaper and its palette, the terminal, type and the shell's motion.
// What Hyprland does to windows is `WindowsSection`.
SettingsSection {
    id: root

    // The visible part; set by `SettingsPanel`.
    property string tab: ""

    signal panelRequested(string panel)

    property var iconPacks: []
    property string currentIconPack: "Papirus"
    property string iconPackStatus: ""

    function refreshIconPacks(): void {
        iconPackListProc.running = false
        iconPackListProc.running = true
    }

    Component.onCompleted: {
        FontService.load()
        root.refreshIconPacks()
    }

    Process {
        id: iconPackListProc
        command: [`${Quickshell.env("HOME")}/.local/bin/atrium-iconpacks`, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse((text || "").trim())
                    if (d && d.ok) {
                        root.iconPacks = d.packs || []
                        root.currentIconPack = d.current || "Papirus"
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: iconPackApplyProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse((text || "").trim())
                    if (d && d.ok) {
                        root.currentIconPack = d.current
                        root.iconPackStatus = `Applied icon pack: ${d.current}`
                        root.refreshIconPacks()
                    } else if (d && d.error) {
                        root.iconPackStatus = d.error
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: iconPackImportProc
        command: [`${Quickshell.env("HOME")}/.local/bin/atrium-iconpacks`, "import"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse((text || "").trim())
                    if (d && d.ok && d.installed && d.installed.length > 0) {
                        root.iconPackStatus = `Installed & applied: ${d.installed.join(", ")}`
                        root.refreshIconPacks()
                    } else if (d && !d.cancelled && d.error) {
                        root.iconPackStatus = d.error
                    }
                } catch (e) {}
            }
        }
    }

    // ── DESKTOP PRESETS ───────────────────────────────────────────────────

    ColumnLayout {
        Layout.fillWidth: true
        spacing: root.spacing
        visible: root.tab === "presets" || root.tab === ""

        SettingGroup {
            title: Tr.t("Desktop Presets")
            note: Tr.t("Switch between Atrium Signature, macOS, Windows 11, and Hyprland Classic in one click.")
            hint: Tr.t("Controls dock positioning, window titlebar controls, Hyprland animation physics, and trackpad scrolling.")
            bare: true

            GridLayout {
                Layout.fillWidth: true
                columns: root.width >= 560 ? 2 : 1
                rowSpacing: 10
                columnSpacing: 10

                Repeater {
                    model: PresetService.presets

                    delegate: AnidOptionCard {
                        id: presetCard
                        required property var modelData
                        selected: PresetService.currentPreset === presetCard.modelData.id
                        icon: presetCard.modelData.icon
                        title: presetCard.modelData.name
                        subtitle: presetCard.modelData.tagline
                        description: presetCard.modelData.description
                        badgeText: selected ? Tr.t("Active") : Tr.t("Apply")
                        onPicked: PresetService.applyPreset(presetCard.modelData.id)
                    }
                }
            }
        }

        SettingGroup {
            title: Tr.t("Theme & Palette")
            note: Tr.t("System light/dark mode and adaptive wallpaper palette controls.")
            hint: Tr.t("Dark and Light override surfaces everywhere; Adaptive applies your wallpaper palette directly.")

            GlobalThemeRow {}

            GlobalThemeIslandRow {}

            SettingRow {
                label: Tr.t("Accent color")
                reading: SettingsService.customAccent !== "" ? SettingsService.customAccent : Tr.t("Follow palette")

                RowLayout {
                    spacing: 6

                    Repeater {
                        model: [
                            { id: "",        color: Theme.accent, label: "Auto" },
                            { id: "#01d2fb", color: "#01d2fb",    label: "Atrium Cyan" },
                            { id: "#0b80ea", color: "#0b80ea",    label: "Atrium Blue" },
                            { id: "#6228df", color: "#6228df",    label: "Atrium Violet" },
                            { id: "#32d74b", color: "#32d74b",    label: "Emerald" },
                            { id: "#ff9f0a", color: "#ff9f0a",    label: "Amber" },
                            { id: "#ff375f", color: "#ff375f",    label: "Crimson" }
                        ]

                        Rectangle {
                            id: accDot
                            required property var modelData
                            width: 24; height: 24; radius: 12
                            color: accDot.modelData.color
                            border.width: SettingsService.customAccent === accDot.modelData.id ? 2 : 1
                            border.color: SettingsService.customAccent === accDot.modelData.id ? Theme.text : Qt.alpha(Theme.text, 0.25)

                            Text {
                                visible: accDot.modelData.id === ""
                                anchors.centerIn: parent
                                text: "A"
                                font.pixelSize: 10; font.weight: Font.Bold
                                color: Theme.accentText
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: SettingsService.set("customAccent", accDot.modelData.id)
                            }
                        }
                    }
                }
            }

            SettingRow {
                label: Tr.t("Custom accent hex")
                reading: SettingsService.customAccent !== "" ? SettingsService.customAccent : Tr.t("Enter #RRGGBB or leave empty for Auto")

                RowLayout {
                    spacing: 8

                    Rectangle {
                        implicitWidth: 126
                        implicitHeight: 30
                        radius: Theme.radiusSmall
                        color: Theme.cardElevatedIn(QsWindow.window)
                        border.width: 1
                        border.color: accentHexInput.activeFocus ? Theme.accent : Theme.cardBorderIn(QsWindow.window)

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            spacing: 6

                            Rectangle {
                                width: 14; height: 14; radius: 7
                                color: /^#[0-9a-fA-F]{6}$/.test(accentHexInput.text.trim()) ? accentHexInput.text.trim() : Theme.accent
                                border.width: 1
                                border.color: Qt.alpha(Theme.text, 0.25)
                            }

                            TextInput {
                                id: accentHexInput
                                Layout.fillWidth: true
                                text: SettingsService.customAccent
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                color: Theme.text
                                clip: true
                                maximumLength: 7
                                onEditingFinished: {
                                    const v = text.trim()
                                    if (v === "" || /^#[0-9a-fA-F]{6}$/.test(v))
                                        SettingsService.set("customAccent", v)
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
                            const v = accentHexInput.text.trim()
                            if (v === "" || /^#[0-9a-fA-F]{6}$/.test(v))
                                SettingsService.set("customAccent", v)
                        }
                    }
                }
            }

            SettingRow {
                label: Tr.t("Wallpaper & Appearance panel")
                reading: Theme.activeName

                PillButton {
                    text: Tr.t("Open")
                    icon: "󰏘"
                    active: true
                    implicitWidth: 92
                    implicitHeight: 30
                    onClicked: root.panelRequested("appearance")
                }
            }
        }

        // Icon Pack Browser & Installer
        SettingGroup {
            title: Tr.t("Icon Packs")
            note: Tr.t("Switch system icon packs live or import any .tar.gz / .tar.xz / .zip icon archive. Atrium built-in icons automatically switch between dark and light glyphs.")

            SettingRow {
                label: Tr.t("Active icon pack")
                reading: root.iconPackStatus !== "" ? root.iconPackStatus : root.currentIconPack

                RowLayout {
                    spacing: 8
                    PillButton {
                        text: Tr.t("Refresh")
                        icon: "󰑐"
                        implicitHeight: 30
                        onClicked: root.refreshIconPacks()
                    }
                    PillButton {
                        text: Tr.t("Install Pack…")
                        icon: "󰇚"
                        active: true
                        implicitHeight: 30
                        onClicked: {
                            root.iconPackStatus = Tr.t("Select an icon archive…")
                            iconPackImportProc.running = false
                            iconPackImportProc.running = true
                        }
                    }
                }
            }

            Flow {
                Layout.fillWidth: true
                spacing: 8

                Repeater {
                    model: root.iconPacks

                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool activePack: modelData.id === root.currentIconPack
                        implicitWidth: packLabel.implicitWidth + 24
                        height: 32
                        radius: 16
                        color: activePack ? Qt.alpha(Theme.accent, 0.2) : (packMouse.containsMouse ? Theme.surfaceHoverIn(QsWindow.window) : Theme.cardIn(QsWindow.window))
                        border.width: 1
                        border.color: activePack ? Theme.accent : Theme.cardBorderIn(QsWindow.window)

                        Text {
                            id: packLabel
                            anchors.centerIn: parent
                            text: modelData.name + (modelData.user ? " · User" : "")
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            font.weight: activePack ? Font.DemiBold : Font.Normal
                            color: activePack ? Theme.accent : Theme.text
                        }

                        MouseArea {
                            id: packMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.iconPackStatus = `Applying ${modelData.id}…`
                                iconPackApplyProc.command = [`${Quickshell.env("HOME")}/.local/bin/atrium-iconpacks`, "apply", modelData.id]
                                iconPackApplyProc.running = false
                                iconPackApplyProc.running = true
                            }
                        }
                    }
                }
            }
        }
    }

    // ── FILES & APPS ────────────────────────────────────────────────────────

    ColumnLayout {
        Layout.fillWidth: true
        spacing: root.spacing
        visible: root.tab === "apps" || root.tab === "files"

        // 1. Files Styling Mode
        SettingGroup {
            title: Tr.t("File Manager Background")
            note: Tr.t("Customize Nautilus (Files) background surfaces and styling.")
            hint: Tr.t("System follows your active wallpaper and accent palette. Color sets a custom shade, and Image renders an image with dimming.")

            SettingRow {
                label: Tr.t("Styling Mode")
                reading: FilesAppearanceService.mode === "system" ? Tr.t("System Dynamic")
                       : FilesAppearanceService.mode === "color"  ? Tr.t("Custom Color")
                       : Tr.t("Custom Image")

                RowLayout {
                    spacing: 8

                    PillButton {
                        text: Tr.t("System")
                        active: FilesAppearanceService.mode === "system"
                        implicitHeight: 30
                        onClicked: {
                            FilesAppearanceService.mode = "system"
                            FilesAppearanceService.apply()
                        }
                    }

                    PillButton {
                        text: Tr.t("Color")
                        active: FilesAppearanceService.mode === "color"
                        implicitHeight: 30
                        onClicked: {
                            FilesAppearanceService.mode = "color"
                            FilesAppearanceService.apply()
                        }
                    }

                    PillButton {
                        text: Tr.t("Image")
                        active: FilesAppearanceService.mode === "image"
                        implicitHeight: 30
                        onClicked: {
                            FilesAppearanceService.mode = "image"
                            FilesAppearanceService.apply()
                        }
                    }
                }
            }

            SettingRow {
                visible: FilesAppearanceService.mode !== "system"
                label: Tr.t("Reset to System Palette")
                reading: Tr.t("Discard custom styling and follow dynamic system theme")

                PillButton {
                    text: Tr.t("Reset")
                    icon: "󰜉"
                    implicitWidth: 92
                    implicitHeight: 30
                    onClicked: FilesAppearanceService.reset()
                }
            }
        }

        // 2. Color Presets & Custom Hex
        SettingGroup {
            visible: FilesAppearanceService.mode === "color"
            title: Tr.t("Color Presets")
            note: Tr.t("Quick hand-tuned solid color palettes for Files.")

            SettingTiles {
                label: Tr.t("Presets")

                Repeater {
                    model: FilesAppearanceService.presets

                    PreviewTile {
                        id: presetTile
                        required property var modelData

                        stageHeight: 46
                        caption: presetTile.modelData.label
                        selected: FilesAppearanceService.mode === "color" && FilesAppearanceService.color === presetTile.modelData.color
                        onPicked: {
                            FilesAppearanceService.mode = "color"
                            FilesAppearanceService.color = presetTile.modelData.color
                            FilesAppearanceService.sidebarColor = presetTile.modelData.sidebar
                            FilesAppearanceService.apply()
                        }

                        Rectangle {
                            anchors.fill: parent
                            color: presetTile.modelData.color
                            radius: Theme.radiusSmall
                            border.width: 1
                            border.color: Qt.alpha("#ffffff", 0.15)
                        }
                    }
                }
            }

            SettingRow {
                label: Tr.t("Custom Color Hex")
                reading: FilesAppearanceService.color

                Rectangle {
                    implicitWidth: 140
                    implicitHeight: 32
                    radius: Theme.radiusSmall
                    color: Theme.cardElevatedIn(QsWindow.window)
                    border.width: 1
                    border.color: hexInput.activeFocus ? Theme.accent : Theme.cardBorderIn(QsWindow.window)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: 6

                        Rectangle {
                            width: 16
                            height: 16
                            radius: 8
                            color: FilesAppearanceService.color
                            border.color: Qt.alpha("#ffffff", 0.3)
                            border.width: 1
                        }

                        TextInput {
                            id: hexInput
                            Layout.fillWidth: true
                            text: FilesAppearanceService.color
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.text
                            selectByMouse: true
                            onEditingFinished: {
                                if (text.trim() !== "") {
                                    FilesAppearanceService.color = text.trim()
                                    FilesAppearanceService.apply()
                                }
                            }
                        }
                    }
                }
            }
        }

        // 3. Custom Image Background Options
        SettingGroup {
            visible: FilesAppearanceService.mode === "image"
            title: Tr.t("Image Background Settings")
            note: Tr.t("Display a custom photo or wallpaper inside Nautilus.")

            SettingRow {
                label: Tr.t("Background Image")
                reading: FilesAppearanceService.imagePath ? FilesAppearanceService.imagePath.replace(/^\/home\/[^/]+/, "~") : Tr.t("None selected")

                PillButton {
                    text: Tr.t("Choose Image…")
                    icon: "󰄀"
                    active: true
                    implicitHeight: 30
                    onClicked: FilesAppearanceService.pickImage()
                }
            }

            SettingRow {
                label: Tr.t("Image Scaling")
                reading: FilesAppearanceService.imageScale

                RowLayout {
                    spacing: 8

                    PillButton {
                        text: Tr.t("Cover")
                        active: FilesAppearanceService.imageScale === "cover"
                        implicitHeight: 28
                        onClicked: {
                            FilesAppearanceService.imageScale = "cover"
                            FilesAppearanceService.apply()
                        }
                    }

                    PillButton {
                        text: Tr.t("Contain")
                        active: FilesAppearanceService.imageScale === "contain"
                        implicitHeight: 28
                        onClicked: {
                            FilesAppearanceService.imageScale = "contain"
                            FilesAppearanceService.apply()
                        }
                    }

                    PillButton {
                        text: Tr.t("Center")
                        active: FilesAppearanceService.imageScale === "center"
                        implicitHeight: 28
                        onClicked: {
                            FilesAppearanceService.imageScale = "center"
                            FilesAppearanceService.apply()
                        }
                    }
                }
            }

            SettingSlider {
                label: Tr.t("Image Dimming Overlay")
                value: FilesAppearanceService.imageDim
                from: 0
                to: 90
                stepSize: 5
                unit: "%"
                onMoved: value => {
                    FilesAppearanceService.imageDim = Math.round(value)
                    FilesAppearanceService.apply()
                }
            }

            SettingRow {
                label: Tr.t("Text Shadow for Readability")
                reading: Tr.t("Adds drop shadows under file and folder labels")

                ToggleSwitch {
                    checked: FilesAppearanceService.textShadow
                    onToggled: checked => {
                        FilesAppearanceService.textShadow = checked
                        FilesAppearanceService.apply()
                    }
                }
            }
        }
    }

    // ── TERMINAL ────────────────────────────────────────────────────────────

    ColumnLayout {
        Layout.fillWidth: true
        spacing: root.spacing
        visible: root.tab === "apps" || root.tab === "terminal"

        SettingGroup {
            title: Tr.t("Terminal Ground")
            note: Tr.t("What kitty's window is made of.")
            hint: Tr.t("Solid is opaque, Glass adds an accent-tinted ground over a blur of the wallpaper, and Liquid is a clear frosted pane.")

            GroundRow {
                key: "terminalGround"
            }
        }

        // The tiles play the generated greeting scenes in the current palette.
        SettingGroup {
            title: Tr.t("Greeting")
            note: Tr.t("The animation shown beside fastfetch when you run fa.")
            hint: Tr.t("Four pixel-art scenes, redrawn in the current palette whenever it changes. Random picks a new one on every run, and fa with a scene name (fa koi) plays that one.")

            SettingTiles {
                label: Tr.t("Scene")

                Repeater {
                    model: ThemeService.greetings

                    PreviewTile {
                        id: greetingTile

                        required property var modelData

                        stageHeight: 124
                        caption: Tr.t(greetingTile.modelData.label)
                        selected: SettingsService.greeting === greetingTile.modelData.id
                        onPicked: SettingsService.set("greeting", greetingTile.modelData.id)

                        GreetingPreview {
                            anchors.centerIn: parent
                            scene: greetingTile.modelData.id
                            version: ThemeService.greetingStamp
                        }
                    }
                }
            }
        }
    }

    // ── TYPE ────────────────────────────────────────────────────────────────
    //
    // Families come from fontconfig: Qt silently substitutes a family that is
    // not installed, so a typed name could look applied when it is not.

    ColumnLayout {
        Layout.fillWidth: true
        spacing: root.spacing
        visible: root.tab === "typography" || root.tab === "type"

        SettingGroup {
            title: Tr.t("Interface")
            note: Tr.t("Everything Quickshell draws.")

            SettingBlock {
                padding: 6

                FontPicker {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 132
                    families: FontService.sans
                    current: SettingsService.fontFamily
                    sample: "The quick brown fox 0123"
                    onPicked: family => SettingsService.set("fontFamily", family)
                }
            }
        }

        SettingGroup {
            title: Tr.t("Monospace")
            note: Tr.t("The bar's glyphs and readings, and the terminal.")
            hint: Tr.t("kitty is given the same family, so the terminal and the shell always match. It must be a Nerd Font, or the bar's icons show as empty boxes.")

            SettingBlock {
                padding: 6

                FontPicker {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 132
                    families: FontService.mono
                    current: SettingsService.fontMono
                    sample: "il1 O0 {} => 0123"
                    warning: Tr.t("Icons need a Nerd Font patched family.")
                    onPicked: family => SettingsService.set("fontMono", family)
                }
            }
        }
    }

    // ── MOTION ──────────────────────────────────────────────────────────────
    //
    // The shell's own pace; the windows' animation is Hyprland's, on the
    // Windows page, and neither can use the other's curves.

    ColumnLayout {
        Layout.fillWidth: true
        spacing: root.spacing
        visible: root.tab === "typography" || root.tab === "motion"

        SettingGroup {
            title: Tr.t("Game mode")
            note: Tr.t("Everything still, for a game or a slow machine.")
            hint: Tr.t("Stops the shell's animations, the spectrum and the pet, makes the island, the dock and the widgets solid without shadows, and turns off Hyprland's animations, blur, shadow and glass. The settings below are kept and come back when it is turned off.")

            SettingRow {
                label: Tr.t("Game mode")
                reading: ShortcutService.current("Shell · Turn game mode on or off")

                ToggleSwitch {
                    checked: SettingsService.gameMode
                    onToggled: checked => SettingsService.set("gameMode", checked)
                }
            }
        }

        SettingGroup {
            title: Tr.t("The shell")
            note: Tr.t("The island, its panels, the chips — everything Qt draws.")

            // Named only when no preset matches, since the chosen tile
            // already says which it is.
            SettingTiles {
                label: Tr.t("Pace")
                reading: Theme.motionPresets.some(
                    row => row.scale === SettingsService.motionScale
                        && row.curve === SettingsService.motionCurve) ? "" : Tr.t("Custom")

                Repeater {
                    model: Theme.motionPresets

                    PreviewTile {
                        id: shellTile

                        required property var modelData

                        stageHeight: 52
                        caption: Tr.t(shellTile.modelData.label)
                        selected: SettingsService.motionScale === shellTile.modelData.scale
                            && SettingsService.motionCurve === shellTile.modelData.curve
                        onPicked: {
                            SettingsService.set("motionScale", shellTile.modelData.scale)
                            SettingsService.set("motionCurve", shellTile.modelData.curve)
                        }

                        IslandMotionPreview {
                            anchors.centerIn: parent
                            preset: shellTile.modelData
                        }
                    }
                }
            }
        }
    }

    // ── PROFILES ────────────────────────────────────────────────────────────

    ColumnLayout {
        Layout.fillWidth: true
        spacing: root.spacing
        visible: root.tab === "profiles"

        ProfilesPart {}

        SettingGroup {
            title: Tr.t("Reset")
            note: Tr.t("Only the profile in use. The others are left as they were.")
            hint: Tr.t("Reset returns every setting in this profile to its default, clears the compositor overrides and reloads Hyprland. Machine settings such as screens, name, picture and language are kept, and there is no undo.")

            SettingRow {
                label: Tr.t("Where the settings live")

                Text {
                    text: "~/.local/state/quickshell"
                    font.family: Theme.fontMono
                    font.pixelSize: Theme.fontSizeLabel
                    color: Theme.textMuted
                }
            }

            SettingRow {
                label: Tr.t("Reset this profile")
                reading: Tr.t("Back to the defaults")

                PillButton {
                    text: Tr.t("Reset")
                    icon: "󰜉"
                    implicitWidth: 92
                    implicitHeight: 30
                    onClicked: {
                        SettingsService.reset()
                        CompositorService.restoreDefaults()
                    }
                }
            }
        }
    }
}
