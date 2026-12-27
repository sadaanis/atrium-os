// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   W I D G E T S   &   D E S K T O P   S E C T I O N                      │
// │   desktop · wallpaper, custom image picker, widgets and behaviour        │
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
import "../desktop"

// The desktop: wallpaper selection and custom image picker, widget arrangement,
// the look every widget follows, and what leaves when a window opens.
SettingsSection {
    id: root

    property string tab: "wallpaper"

    // `SettingsPanel` closes the window on this.
    signal arranging()
    signal panelRequested(string panel)

    // ── 1. WALLPAPER TAB ────────────────────────────────────────────────────

    ColumnLayout {
        visible: root.tab === "wallpaper" || root.tab === ""
        Layout.fillWidth: true
        spacing: 20

        // 1. Current Wallpaper Hero Card & Quick Actions
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: heroLayout.implicitHeight + 28
            radius: Theme.radiusMedium
            color: Theme.cardIn(QsWindow.window)
            border.width: 1
            border.color: Theme.cardBorderIn(QsWindow.window)

            ColumnLayout {
                id: heroLayout
                anchors.fill: parent
                anchors.margins: 14
                spacing: 16

                Flow {
                    Layout.fillWidth: true
                    spacing: 14

                    // Live Wallpaper Miniature Frame
                    Rectangle {
                        width: 168
                        height: 96
                        radius: Theme.radiusSmall
                        color: Theme.cardElevatedIn(QsWindow.window)
                        clip: true
                        border.width: 1
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        Image {
                            anchors.fill: parent
                            source: WallpaperService.currentWallpaper ? `file://${WallpaperService.currentWallpaper}` : ""
                            sourceSize.width: 480
                            sourceSize.height: 270
                            cache: false
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            smooth: true
                        }

                        // Badge if animated
                        Rectangle {
                            visible: WallpaperService.currentMotion !== ""
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.margins: 6
                            width: 24
                            height: 24
                            radius: 12
                            color: Qt.alpha("#000000", 0.7)

                            Text {
                                anchors.centerIn: parent
                                text: "󰕧"
                                font.family: Theme.fontMono
                                font.pixelSize: 12
                                color: "#ffffff"
                            }
                        }
                    }

                    // Metadata & Information
                    ColumnLayout {
                        width: Math.max(220, heroLayout.width >= 460 ? heroLayout.width - 184 : heroLayout.width)
                        spacing: 4

                        Text {
                            text: Tr.t("Current Wallpaper")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.textMuted
                        }

                        Text {
                            Layout.fillWidth: true
                            text: {
                                const p = WallpaperService.chosen || WallpaperService.currentWallpaper
                                if (!p) return Tr.t("None Selected")
                                const parts = p.split("/")
                                const fn = parts[parts.length - 1]
                                return fn.replace(/[-_]/g, " ").replace(/\.[^/.]+$/, "").replace(/\b\w/g, l => l.toUpperCase())
                            }
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeLarge
                            font.weight: Font.DemiBold
                            color: Theme.text
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            text: {
                                const raw = WallpaperService.chosen || WallpaperService.currentWallpaper || ""
                                return raw.replace(/^\/home\/[^/]+/, "~")
                            }
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                            color: Theme.textMuted
                            elide: Text.ElideMiddle
                        }

                        RowLayout {
                            Layout.topMargin: 4
                            spacing: 8

                            PillButton {
                                text: WallpaperService.picking ? Tr.t("Selecting…") : Tr.t("Add Wallpaper…")
                                icon: "󰄀"
                                active: true
                                implicitHeight: 32
                                onClicked: WallpaperService.pickAndAdd()
                            }

                            PillButton {
                                text: Tr.t("Random")
                                icon: "󰒝"
                                implicitHeight: 32
                                onClicked: {
                                    const pool = WallpaperService.allWallpapers
                                    if (pool.length > 0) {
                                        const choice = pool[Math.floor(Math.random() * pool.length)]
                                        if (choice && choice.path) {
                                            WallpaperService.apply(choice.path)
                                        }
                                    }
                                }
                            }

                            PillButton {
                                text: Tr.t("Island Appearance")
                                icon: "󰏘"
                                implicitHeight: 32
                                onClicked: root.panelRequested("appearance")
                            }
                        }
                    }
                }
            }
        }

        // 1b. Login Screen (SDDM Greeter) Wallpaper & Cursor
        SettingGroup {
            title: Tr.t("Login Screen (Greeter)")
            note: Tr.t("Choose the wallpaper shown on the sign-in screen and keep your cursor theme synced.")

            SettingRow {
                label: Tr.t("Greeter wallpaper")
                reading: Tr.t("SDDM login screen")

                RowLayout {
                    spacing: 8

                    PillButton {
                        text: Tr.t("Use Current")
                        icon: "󰋩"
                        implicitHeight: 30
                        onClicked: {
                            const wp = WallpaperService.chosen || WallpaperService.currentWallpaper
                            if (wp)
                                Quickshell.execDetached(["pkexec", "/usr/lib/anid/anidos-helperd", "set-greeter-wallpaper", wp])
                        }
                    }

                    PillButton {
                        text: Tr.t("Choose Image…")
                        icon: "󰄀"
                        implicitHeight: 30
                        onClicked: greeterPickerProc.running = true
                    }
                }
            }

            SettingRow {
                label: Tr.t("Greeter cursor")
                reading: Tr.t("Synced with desktop cursor")

                PillButton {
                    text: Tr.t("Sync Cursor")
                    icon: "󰇀"
                    implicitHeight: 30
                    onClicked: Quickshell.execDetached(["python3", `${Quickshell.env("HOME")}/.config/quickshell/scripts/compositor.py`, "sync-greeter-cursor"])
                }
            }

            Process {
                id: greeterPickerProc
                command: ["sh", "-c", "zenity --file-selection --title='Choose Login Screen Wallpaper' --file-filter='Images | *.jpg *.jpeg *.png *.webp' 2>/dev/null || kdialog --getopenfilename . '*.jpg *.jpeg *.png *.webp' 2>/dev/null"]
                stdout: StdioCollector {
                    onStreamFinished: {
                        const chosen = (text || "").trim()
                        if (chosen)
                            Quickshell.execDetached(["pkexec", "/usr/lib/anid/anidos-helperd", "set-greeter-wallpaper", chosen])
                    }
                }
            }
        }

        // 2. Wallpaper Gallery Grid
        SettingGroup {
            title: Tr.t("Wallpaper Gallery")
            note: Tr.t("Pick from your collection or click 'Add Wallpaper…' to import an image, video, HTML file, or Wallpaper Engine .zip archive.")
            hint: Tr.t("Images are automatically copied to your ~/wallpapers directory and an adaptive color palette is generated.")

            Item {
                id: galleryContainer
                Layout.fillWidth: true
                implicitHeight: galleryFlow.implicitHeight + 28

                Flow {
                    id: galleryFlow
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.margins: 14
                    spacing: 12

                    readonly property int columns: Math.max(3, Math.min(5, Math.floor(galleryFlow.width / 135)))
                    readonly property real tileWidth: Math.floor((galleryFlow.width - Math.max(0, columns - 1) * galleryFlow.spacing) / Math.max(1, columns))
                    readonly property int stageHeight: Math.round(tileWidth * 0.62)
                    readonly property real tileHeight: stageHeight + 34

                    // Dedicated Add Image Tile
                    PreviewTile {
                        width: galleryFlow.tileWidth
                        height: galleryFlow.tileHeight
                        stageHeight: galleryFlow.stageHeight
                        caption: Tr.t("Add Image…")
                        selected: false
                        onPicked: WallpaperService.pickAndAdd()

                        Rectangle {
                            anchors.fill: parent
                            color: "transparent"
                            radius: Theme.radiusSmall
                            border.width: 1.5
                            border.color: Theme.accent

                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: 4

                                Text {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: "󰄀"
                                    font.family: Theme.fontMono
                                    font.pixelSize: 24
                                    color: Theme.accent
                                }

                                Text {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: Tr.t("Import")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeSmall
                                    font.weight: Font.DemiBold
                                    color: Theme.accent
                                }
                            }
                        }
                    }

                    // Wallpapers in collection
                    Repeater {
                        model: WallpaperService.allWallpapers

                        PreviewTile {
                            id: wpTile
                            required property var modelData

                            width: galleryFlow.tileWidth
                            height: galleryFlow.tileHeight
                            stageHeight: galleryFlow.stageHeight
                            caption: wpTile.modelData.name || ""
                            selected: (WallpaperService.chosen === wpTile.modelData.path) || (WallpaperService.currentWallpaper === wpTile.modelData.path)
                            onPicked: WallpaperService.apply(wpTile.modelData.path)

                            Item {
                                anchors.fill: parent
                                clip: true

                                Image {
                                    anchors.fill: parent
                                    visible: !(wpTile.modelData.isWeb && (!wpTile.modelData.poster || wpTile.modelData.poster === ""))
                                    source: (wpTile.modelData.poster && wpTile.modelData.poster !== "")
                                        ? `file://${wpTile.modelData.poster}`
                                        : `file://${wpTile.modelData.path}`
                                    sourceSize.width: 320
                                    sourceSize.height: 200
                                    cache: false
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    smooth: true
                                }

                                // Sleek gradient preview card for HTML / Wallpaper Engine web wallpapers without a poster
                                Rectangle {
                                    anchors.fill: parent
                                    visible: Boolean(wpTile.modelData.isWeb && (!wpTile.modelData.poster || wpTile.modelData.poster === ""))
                                    gradient: Gradient {
                                        GradientStop { position: 0.0; color: "#0b1a36" }
                                        GradientStop { position: 1.0; color: "#132c45" }
                                    }
                                    ColumnLayout {
                                        anchors.centerIn: parent
                                        spacing: 2
                                        Text { Layout.alignment: Qt.AlignHCenter; text: "󰖟"; font.family: Theme.fontMono; font.pixelSize: 22; color: "#38bdf8" }
                                        Text { Layout.alignment: Qt.AlignHCenter; text: "WEB / HTML"; font.family: Theme.fontMono; font.pixelSize: 9; font.weight: Font.Bold; color: "#bae6fd" }
                                    }
                                }

                                // Motion / Web indicator icon
                                Rectangle {
                                    visible: Boolean(wpTile.modelData.isWeb) || (wpTile.modelData.poster !== undefined && wpTile.modelData.poster !== "")
                                    anchors.top: parent.top
                                    anchors.left: parent.left
                                    anchors.margins: 4
                                    width: 20
                                    height: 20
                                    radius: 10
                                    color: Qt.alpha("#000000", 0.65)

                                    Text {
                                        anchors.centerIn: parent
                                        text: wpTile.modelData.isWeb ? "󰖟" : "󰕧"
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        color: "#ffffff"
                                    }
                                }

                                // Active Checkmark Badge
                                Rectangle {
                                    visible: wpTile.selected
                                    anchors.bottom: parent.bottom
                                    anchors.right: parent.right
                                    anchors.margins: 4
                                    width: 20
                                    height: 20
                                    radius: 10
                                    color: Theme.accent

                                    Text {
                                        anchors.centerIn: parent
                                        text: "󰄬"
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        color: "#ffffff"
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // 3. Wallpaper Transition Effect
        SettingGroup {
            title: Tr.t("Transition Effect")
            note: Tr.t("Visual animation when changing wallpapers.")

            SettingTiles {
                label: Tr.t("Effect")

                Repeater {
                    model: WallpaperService.transitions

                    PreviewTile {
                        id: transitionTile
                        required property var modelData

                        stageHeight: 52
                        caption: Tr.t(transitionTile.modelData.label)
                        selected: SettingsService.wallpaperTransition === transitionTile.modelData.id
                        onPicked: SettingsService.set("wallpaperTransition", transitionTile.modelData.id)

                        WallpaperTransitionPreview {
                            anchors.centerIn: parent
                            effect: transitionTile.modelData.id
                        }
                    }
                }
            }
        }
    }

    // ── 2. DESKTOP WIDGETS TAB ──────────────────────────────────────────────

    ColumnLayout {
        visible: root.tab === "widgets"
        Layout.fillWidth: true
        spacing: 20

        SettingGroup {
            title: Tr.t("The desktop")
            note: Tr.t("Widgets are arranged directly on the wallpaper.")
            hint: Tr.t("Arranging brings the widgets in front of the windows, with a card of every module, moved by the space between them. Drag one onto the grid, pull a widget's corner to change its shape, click it for a look of its own, and drop it back on the card to take it off. Escape or the right button ends it, and the right button on any widget opens the same mode from the picture. This window closes meanwhile.")

            SettingRow {
                label: Tr.t("Arrange the desktop")
                reading: DesktopService.widgets.length > 0
                    ? `${DesktopService.widgets.length} ${Tr.t("on the wallpaper")}`
                    : Tr.t("Nothing on the wallpaper yet")

                PillButton {
                    text: Tr.t("Edit")
                    implicitHeight: 30
                    onClicked: {
                        DesktopService.edit(true, root.QsWindow.window?.screen?.name
                            || MonitorService.effectivePrimaryName)
                        root.arranging()
                    }
                }
            }

            SettingRow {
                label: Tr.t("Show items on desktop")
                reading: SettingsService.desktopHidden
                    ? Tr.t("Hidden from the wallpaper")
                    : Tr.t("Visible on the wallpaper")

                ToggleSwitch {
                    checked: !SettingsService.desktopHidden
                    onToggled: checked => SettingsService.set("desktopHidden", !checked)
                }
            }
        }

        SettingGroup {
            title: Tr.t("Look")
            note: Tr.t("Every widget follows these unless it was given a look of its own.")
            hint: Tr.t("While arranging, click a widget to override these for it alone. Modern shows a figure with a caption, Analogue draws an object such as a dial or a gauge, and Sticker cuts it out as coloured stickers on the wallpaper; the ground and the background set what the first two are made of and how opaque.")

            SettingTiles {
                label: Tr.t("Face")

                Repeater {
                    model: DesktopService.themes

                    PreviewTile {
                        id: themeTile
                        required property var modelData

                        stageHeight: 64
                        caption: Tr.t(themeTile.modelData.label)
                        selected: SettingsService.desktopTheme === themeTile.modelData.id
                        onPicked: SettingsService.set("desktopTheme", themeTile.modelData.id)

                        ThemeSwatch {
                            anchors.centerIn: parent
                            theme: themeTile.modelData.id
                            factor: 0.3
                        }
                    }
                }
            }

            GroundRow {
                key: "desktopGround"
            }

            SettingSlider {
                label: Tr.t("Background")
                value: SettingsService.desktopOpacity
                from: 0
                to: 100
                stepSize: 5
                unit: "%"
                onMoved: value => SettingsService.set("desktopOpacity", Math.round(value))
            }

            SettingRow {
                label: Tr.t("Shadow")
                reading: SettingsService.widgetShadow
                    ? Tr.t("Lifted off the wallpaper") : Tr.t("Flat")

                ToggleSwitch {
                    checked: SettingsService.widgetShadow
                    onToggled: checked => SettingsService.set("widgetShadow", checked)
                }
            }
        }

        SettingGroup {
            title: Tr.t("Behaviour")
            note: Tr.t("What makes way when a window opens on the workspace.")
            hint: Tr.t("The notes stuck on the screen's edges and the spectrum's bars leave when a window opens and come back when the last one closes; the spectrum stops listening meanwhile. Off, the notes stay over the windows and the bars under them.")

            SettingRow {
                label: Tr.t("Notes on the edges")
                reading: SettingsService.deckOnEmpty
                    ? Tr.t("Gone while a window is open") : Tr.t("Over the windows")

                ToggleSwitch {
                    checked: SettingsService.deckOnEmpty
                    onToggled: checked => SettingsService.set("deckOnEmpty", checked)
                }
            }

            SettingRow {
                label: Tr.t("Desktop icons")
                reading: SettingsService.desktopIconsEnabled ? Tr.t("Shown on desktop") : Tr.t("Hidden")

                ToggleSwitch {
                    checked: SettingsService.desktopIconsEnabled
                    onToggled: checked => SettingsService.set("desktopIconsEnabled", checked)
                }
            }

            SettingRow {
                label: Tr.t("Desktop icon size")
                locked: !SettingsService.desktopIconsEnabled

                SegmentedControl {
                    options: [
                        { id: "small",  label: Tr.t("Small") },
                        { id: "medium", label: Tr.t("Medium") },
                        { id: "large",  label: Tr.t("Large") }
                    ]
                    current: SettingsService.desktopIconSize || "medium"
                    onSelected: id => SettingsService.set("desktopIconSize", id)
                }
            }

            SettingRow {
                label: Tr.t("Sort desktop icons by")
                locked: !SettingsService.desktopIconsEnabled

                SegmentedControl {
                    options: [
                        { id: "kind", label: Tr.t("Kind") },
                        { id: "name", label: Tr.t("Name") },
                        { id: "date", label: Tr.t("Date") },
                        { id: "size", label: Tr.t("Size") }
                    ]
                    current: SettingsService.desktopIconSort || "kind"
                    onSelected: id => SettingsService.set("desktopIconSort", id)
                }
            }

            SettingRow {
                label: Tr.t("Desktop grid spacing")
                locked: !SettingsService.desktopIconsEnabled

                SegmentedControl {
                    options: [
                        { id: "compact",  label: Tr.t("Compact") },
                        { id: "balanced", label: Tr.t("Balanced") },
                        { id: "spacious", label: Tr.t("Spacious") }
                    ]
                    current: SettingsService.desktopIconSpacing || "balanced"
                    onSelected: id => SettingsService.set("desktopIconSpacing", id)
                }
            }

            SettingRow {
                label: Tr.t("Spectrum")
                reading: SettingsService.spectrumOnEmpty
                    ? Tr.t("Gone while a window is open") : Tr.t("Under the windows")

                ToggleSwitch {
                    checked: SettingsService.spectrumOnEmpty
                    onToggled: checked => SettingsService.set("spectrumOnEmpty", checked)
                }
            }
        }
    }
}
