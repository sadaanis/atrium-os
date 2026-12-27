// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   S E S S I O N   S E C T I O N                                          │
// │   session · account, lock screen and idle                                │
// │                                                                          │
// │   github.com/andreumassanet/impasto                                      │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtMultimedia
import QtQuick
import QtQuick.Dialogs
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets

import "../theme"
import "../services"
import "../components"
import "../lock"

// The lock screen, face unlock and the idle policy, a part each. The shell locks through
// ext-session-lock and shows the blurred desktop behind the lock. The blur
// slider previews over the wallpaper, since the lock's own capture of the
// screen only exists once locked.
SettingsSection {
    id: root

    // The visible part; set by `SettingsPanel`.
    property string tab: ""
    property bool facePreviewOpen: false

    // One line on face unlock: what is missing, what is happening, or how
    // many faces there are.
    readonly property string faceReading: {
        if (!FaceService.known)
            return Tr.t("Checking…")
        if (!FaceService.camera)
            return ""
        if (!FaceService.installed)
            return Tr.t("Not set up")
        if (!FaceService.wired)
            return Tr.t("Half set up")
        if (FaceService.busy === "adding") {
            if (FaceService.detailedScanning)
                return `Angle ${FaceService.scanStep + 1} of ${FaceService.scanTotal}`
            return Tr.t("Adding a face…")
        }
        if (FaceService.busy === "removing")
            return Tr.t("Removing…")
        if (FaceService.busy === "pam")
            return Tr.t("Updating system auth…")
        switch (FaceService.outcome) {
        case "added": return Tr.t("Face added")
        case "cancelled": return Tr.t("Scan cancelled")
        case "no face": return Tr.t("No face seen — try with more light")
        case "several faces": return Tr.t("More than one face in view")
        case "too dark": return Tr.t("Too dark for the camera")
        case "failed": return Tr.t("The face was not added")
        }
        const count = FaceService.faces.length
        if (!FaceService.listed)
            return ""
        return count === 0 ? Tr.t("No face yet")
            : Tr.t(count === 1 ? "%1 face" : "%1 faces").arg(count)
    }

    FileDialog {
        id: picker

        title: Tr.t("Choose a picture")
        nameFilters: [`${Tr.t("Images")} (*.png *.jpg *.jpeg *.webp *.bmp)`]
        onAccepted: {
            const url = String(picker.selectedFile)
            AccountService.setPicture(url.startsWith("file://") ? url.slice(7) : url)
        }
    }


    // ── LOCK SCREEN ─────────────────────────────────────────────────────────

    ColumnLayout {
        Layout.fillWidth: true
        visible: root.tab === "lock"
        spacing: root.spacing

        // Each tile is the lock's own clock, drawn small over the wallpaper.
        SettingGroup {
            title: Tr.t("Clock")
            note: Tr.t("The login screen always draws it stacked.")
            hint: Tr.t("The login screen runs before anyone has signed in, so it cannot read your settings.")

            SettingTiles {
                label: Tr.t("Style")

                Repeater {
                    model: [
                        { id: "stacked", label: "Stacked" },
                        { id: "inline", label: "Inline" },
                        { id: "flip", label: "Flip" }
                    ]

                    PreviewTile {
                        id: clockTile

                        required property var modelData

                        stageHeight: 120
                        caption: Tr.t(clockTile.modelData.label)
                        selected: SettingsService.lockClock === clockTile.modelData.id
                        onPicked: SettingsService.set("lockClock", clockTile.modelData.id)

                        Image {
                            id: clockGround

                            anchors.fill: parent
                            source: WallpaperService.currentWallpaper
                                ? `file://${WallpaperService.currentWallpaper}` : ""
                            fillMode: Image.PreserveAspectCrop
                            visible: false
                            asynchronous: true
                            sourceSize.width: 320
                        }

                        MultiEffect {
                            anchors.fill: parent
                            source: clockGround
                            visible: clockGround.status === Image.Ready
                            blurEnabled: true
                            blur: 1
                            blurMax: 16
                        }

                        LockClock {
                            anchors.centerIn: parent
                            style: clockTile.modelData.id
                            at: new Date(2026, 0, 1, 9, 41)
                            scale: clockTile.modelData.id === "stacked" ? 0.17
                                : clockTile.modelData.id === "flip" ? 0.16 : 0.2
                        }
                    }
                }
            }
        }

        // What is playing, on the lock. Each tile is the lock drawn small:
        // the clock, and under it nothing, the cover, or the cover and lines.
        SettingGroup {
            title: Tr.t("Music")
            note: Tr.t("Only while something is playing.")
            hint: Tr.t("The lyrics follow the Lyrics switch on the Modules page, and are looked up on lrclib.net.")

            SettingTiles {
                label: Tr.t("Show")

                Repeater {
                    model: [
                        { id: "off", label: "Nothing" },
                        { id: "player", label: "The player" },
                        { id: "lyrics", label: "With lyrics" }
                    ]

                    PreviewTile {
                        id: musicTile

                        required property var modelData

                        stageHeight: 120
                        caption: Tr.t(musicTile.modelData.label)
                        selected: SettingsService.lockMusic === musicTile.modelData.id
                        onPicked: SettingsService.set("lockMusic", musicTile.modelData.id)

                        Image {
                            id: musicGround

                            anchors.fill: parent
                            source: WallpaperService.currentWallpaper
                                ? `file://${WallpaperService.currentWallpaper}` : ""
                            fillMode: Image.PreserveAspectCrop
                            visible: false
                            asynchronous: true
                            sourceSize.width: 320
                        }

                        MultiEffect {
                            anchors.fill: parent
                            source: musicGround
                            visible: musicGround.status === Image.Ready
                            blurEnabled: true
                            blur: 1
                            blurMax: 16
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: musicTile.modelData.id === "off" ? 38 : 10
                            text: "9:41"
                            font.family: Theme.fontDisplay
                            font.pixelSize: musicTile.modelData.id === "off" ? 30 : 16
                            font.weight: Font.Bold
                            color: Theme.text
                        }

                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 44
                            visible: musicTile.modelData.id !== "off"
                            spacing: 10

                            Rectangle {
                                width: 44
                                height: 44
                                radius: 8
                                color: Theme.accent
                            }

                            Column {
                                visible: musicTile.modelData.id === "lyrics"
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 5

                                Repeater {
                                    model: [0.35, 1, 0.35]

                                    Rectangle {
                                        required property real modelData
                                        required property int index

                                        width: index === 1 ? 52 : 40
                                        height: 4
                                        radius: 2
                                        color: Theme.text
                                        opacity: modelData
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        SettingGroup {
            title: Tr.t("Background")
            note: Tr.t("Just enough to make the text underneath unreadable.")
            hint: Tr.t("The preview uses the wallpaper, since the lock screen's own capture is taken when it locks. It applies the same blur with the capsule on top, so you can judge how it reads.")

            // The lock drawn small three ways: the cover playing now as a wash
            // (a stand-in wash when nothing plays), the desktop with its
            // windows, and the bare wallpaper.
            SettingTiles {
                label: Tr.t("Behind it")
                reading: SettingsService.lockMusicGround === "wallpaper"
                    ? Tr.t("Nothing that was open shows")
                    : SettingsService.lockMusicGround === "cover"
                    ? Tr.t("The cover while music plays, otherwise the desktop")
                    : Tr.t("The screen as it was, blurred")

                Repeater {
                    model: [
                        { id: "cover", label: "The cover" },
                        { id: "desktop", label: "The desktop" },
                        { id: "wallpaper", label: "The wallpaper" }
                    ]

                    PreviewTile {
                        id: groundTile

                        required property var modelData

                        readonly property bool onCover: groundTile.modelData.id === "cover"
                        readonly property bool withWindows: groundTile.modelData.id === "desktop"

                        stageHeight: 120
                        caption: Tr.t(groundTile.modelData.label)
                        selected: SettingsService.lockMusicGround === groundTile.modelData.id
                        onPicked: SettingsService.set("lockMusicGround", groundTile.modelData.id)

                        // What the lock blurs: the wallpaper, with two windows
                        // on it for the desktop; the cover for the cover.
                        Item {
                            id: scene

                            anchors.fill: parent
                            visible: false
                            layer.enabled: true

                            Image {
                                id: behind

                                anchors.fill: parent
                                visible: !groundTile.onCover
                                source: WallpaperService.currentWallpaper
                                    ? `file://${WallpaperService.currentWallpaper}` : ""
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                sourceSize.width: 320
                            }

                            Repeater {
                                model: groundTile.withWindows
                                    ? [Qt.rect(0.08, 0.14, 0.5, 0.62), Qt.rect(0.46, 0.3, 0.46, 0.56)] : []

                                Rectangle {
                                    required property rect modelData

                                    x: modelData.x * scene.width
                                    y: modelData.y * scene.height
                                    width: modelData.width * scene.width
                                    height: modelData.height * scene.height
                                    radius: Theme.radiusSmall
                                    color: Theme.surface
                                    border.color: Theme.border
                                    border.width: 1
                                }
                            }

                            // With nothing playing, the accent stands in for
                            // the cover's colours.
                            Rectangle {
                                anchors.fill: parent
                                visible: groundTile.onCover
                                gradient: Gradient {
                                    orientation: Gradient.Horizontal
                                    GradientStop { position: 0; color: Theme.red }
                                    GradientStop { position: 0.5; color: Theme.accent }
                                    GradientStop { position: 1; color: Theme.yellow }
                                }
                            }

                            Image {
                                anchors.fill: parent
                                visible: groundTile.onCover && status === Image.Ready
                                source: groundTile.onCover ? MediaService.artUrl : ""
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                sourceSize.width: 48
                            }
                        }

                        MultiEffect {
                            anchors.fill: parent
                            source: scene
                            blurEnabled: true
                            blur: 1
                            blurMax: groundTile.onCover ? 32 : 16
                            brightness: groundTile.onCover ? -0.28 : -0.05
                            saturation: groundTile.onCover ? 0.25 : 0
                        }

                        Rectangle {
                            anchors.centerIn: parent
                            width: 44
                            height: 44
                            radius: 8
                            color: groundTile.onCover ? Theme.accent : Theme.island

                            Text {
                                anchors.centerIn: parent
                                text: groundTile.onCover ? "󰎈" : "󰌾"
                                font.family: Theme.fontMono
                                font.pixelSize: 18
                                color: groundTile.onCover ? Theme.accentText : Theme.text
                            }
                        }
                    }
                }
            }

            SettingSlider {
                label: Tr.t("Blur")
                value: SettingsService.lockBlur
                from: 8
                to: 64
                unit: " px"
                onMoved: value => SettingsService.set("lockBlur", Math.round(value))
            }

            SettingBlock {
                ClippingRectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 150
                    radius: Theme.radiusSmall
                    color: Theme.island
                    border.color: Theme.islandBorder
                    border.width: 1
                    contentUnderBorder: true

                    Image {
                        id: sample

                        anchors.fill: parent
                        source: WallpaperService.currentWallpaper
                            ? `file://${WallpaperService.currentWallpaper}` : ""
                        sourceSize.width: 480
                        sourceSize.height: 270
                        cache: false
                        fillMode: Image.PreserveAspectCrop
                        visible: false
                        asynchronous: true
                    }

                    MultiEffect {
                        anchors.fill: parent
                        source: sample
                        visible: sample.status === Image.Ready
                        blurEnabled: true
                        blur: 1
                        blurMax: SettingsService.lockBlur
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: sample.status !== Image.Ready
                        text: Tr.t("No wallpaper to show")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.textMuted
                    }

                    // A capsule on top, to judge legibility at this blur.
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.verticalCenter: parent.verticalCenter
                        width: 196
                        height: 38
                        radius: height / 2
                        color: Theme.island

                        Text {
                            anchors.centerIn: parent
                            text: Tr.t("Type to unlock")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.textMuted
                        }
                    }
                }
            }
        }

    }

    // ── FACE UNLOCK ─────────────────────────────────────────────────────────

    ColumnLayout {
        id: faceCol
        Layout.fillWidth: true
        spacing: root.spacing
        visible: root.tab === "face"

        onVisibleChanged: {
            if (visible) {
                FaceService.refresh()
                root.facePreviewOpen = true
            } else {
                root.facePreviewOpen = false
            }
        }

        readonly property bool camWanted: visible
            && (QsWindow.window?.visible ?? false)
            && FaceService.camera
            && (root.facePreviewOpen || FaceService.busy === "adding" || FaceService.trial === "looking")

        SettingGroup {
            title: Tr.t("Face unlock")
            note: Tr.t("Infrared recognition for lock screen, sudo, and permission prompts.")
            hint: Tr.t("Howdy stores encrypted face models under root, so enrolling or removing asks for your password once. A detailed 5-angle scan registers Center, Left, Right, Up, and Down poses for faster and more reliable unlock across lighting and angles.")

            SettingRow {
                label: Tr.t("Face unlock")
                reading: root.faceReading
                alarm: FaceService.outcome !== "" && FaceService.outcome !== "added" && FaceService.outcome !== "cancelled"
                locked: FaceService.known && !FaceService.camera
                reason: Tr.t("Needs an infrared camera")

                PillButton {
                    visible: FaceService.known && FaceService.camera && (!FaceService.installed || !FaceService.wired)
                    text: !FaceService.installed ? Tr.t("Set up") : Tr.t("Finish setting up")
                    icon: "󰄀"
                    active: true
                    enabled: FaceService.busy === "" && !FaceService.installer.running
                    implicitWidth: 148
                    implicitHeight: 30
                    onClicked: {
                        if (!FaceService.installed)
                            FaceService.install("face")
                        else
                            FaceService.install("system")
                    }
                }

                PillButton {
                    visible: FaceService.ready
                    text: root.facePreviewOpen ? Tr.t("Hide camera") : Tr.t("Preview camera")
                    icon: "󰄀"
                    active: root.facePreviewOpen
                    implicitWidth: 138
                    implicitHeight: 30
                    onClicked: root.facePreviewOpen = !root.facePreviewOpen
                }
            }

            // Live camera viewfinder + guided multi-angle Face ID studio.
            SettingBlock {
                visible: FaceService.ready

                Item {
                    Layout.fillWidth: true
                    implicitHeight: 266

                    // Circular live viewfinder centered inside the scan ring.
                    ClippingRectangle {
                        id: viewfinderFrame

                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: parent.top
                        anchors.topMargin: 12
                        width: 178
                        height: 178
                        radius: 89
                        color: Theme.isLight ? "#e5e8f0" : "#0b0b0e"
                        border.width: 2
                        border.color: FaceService.busy === "adding" || FaceService.trial === "looking"
                            ? Theme.accent
                            : (FaceService.trial === "matched"
                                ? Theme.green
                                : Theme.borderIn(QsWindow.window))

                        Loader {
                            id: faceCamLoader
                            anchors.fill: parent
                            active: faceCol.camWanted

                            sourceComponent: Item {
                                id: camContainer
                                anchors.fill: parent

                                MediaDevices {
                                    id: faceMediaDevices
                                }

                                readonly property var previewDevice: {
                                    const inputs = faceMediaDevices.videoInputs
                                    if (!inputs || inputs.length === 0)
                                        return faceMediaDevices.defaultVideoInput
                                    for (let i = 0; i < inputs.length; i++) {
                                        const desc = (inputs[i].description || "").toLowerCase()
                                        if (!desc.includes("atrium") && !desc.includes("impasto") && !desc.includes("ir") && !desc.includes("infrared"))
                                            return inputs[i]
                                    }
                                    return inputs[0]
                                }

                                Camera {
                                    id: faceCam
                                    cameraDevice: camContainer.previewDevice
                                    active: true
                                    Component.onCompleted: start()
                                }

                                CaptureSession {
                                    id: faceCapture
                                    camera: faceCam
                                    videoOutput: faceVideo
                                }

                                VideoOutput {
                                    id: faceVideo
                                    anchors.fill: parent
                                    fillMode: VideoOutput.PreserveAspectCrop
                                    transform: Scale {
                                        xScale: -1
                                        origin.x: faceVideo.width / 2
                                    }
                                }
                            }
                        }

                        // Subtle Face ID framing oval guide when camera is live.
                        Rectangle {
                            anchors.centerIn: parent
                            width: 108
                            height: 136
                            radius: 54
                            visible: faceCamLoader.active
                            color: "transparent"
                            border.width: 1.5
                            border.color: Qt.alpha(
                                FaceService.busy === "adding" ? Theme.accent : "#ffffff",
                                FaceService.busy === "adding" ? 0.72 : 0.35)
                        }

                        // Resting placeholder when camera preview is idle.
                        Column {
                            anchors.centerIn: parent
                            spacing: 6
                            visible: !faceCamLoader.active

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: "󰄀"
                                font.family: Theme.fontMono
                                font.pixelSize: 32
                                color: Theme.textMuted
                            }

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: Tr.t("Camera ready")
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.textMuted
                            }
                        }
                    }

                    FaceRing {
                        id: scanRing

                        anchors.centerIn: viewfinderFrame
                        diameter: 194
                        scanning: FaceService.busy === "adding" || FaceService.trial === "looking"
                        shown: (FaceService.busy === "adding" || FaceService.trial === "looking") ? 1 : 0
                    }

                    // Active guidance & multi-angle step strip.
                    Column {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        width: Math.min(parent.width, 400)
                        spacing: 8

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: {
                                if (FaceService.busy === "adding" && FaceService.detailedScanning) {
                                    const prompt = FaceService.scanPrompts[FaceService.scanStep] ?? ""
                                    return FaceService.scanWaitingPose
                                        ? Tr.t("Next pose (%1/%2): %3").arg(FaceService.scanStep + 1).arg(FaceService.scanTotal).arg(Tr.t(prompt))
                                        : Tr.t("Scanning (%1/%2): %3").arg(FaceService.scanStep + 1).arg(FaceService.scanTotal).arg(Tr.t(prompt))
                                }
                                if (FaceService.busy === "adding")
                                    return Tr.t("Confirm password if asked, then look at the camera")
                                if (FaceService.trial === "looking")
                                    return Tr.t("Looking straight ahead for match…")
                                if (FaceService.trial === "matched")
                                    return Tr.t("Face recognised successfully")
                                if (FaceService.trial === "missed")
                                    return Tr.t("Face not recognised — try more light or add another angle")
                                return Tr.t("Center your face in the frame to enroll")
                            }
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            width: parent.width
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            font.weight: FaceService.busy === "adding" ? Font.Medium : Font.Normal
                            color: FaceService.busy === "adding" ? Theme.accent : Theme.text
                        }

                        // 5-angle detailed progress segments.
                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: 6
                            visible: FaceService.detailedScanning || FaceService.faces.length > 0

                            Repeater {
                                model: FaceService.scanTags

                                Rectangle {
                                    required property string modelData
                                    required property int index

                                    width: 58
                                    height: 20
                                    radius: 10
                                    readonly property bool done: FaceService.detailedScanning && index < FaceService.scanStep
                                    readonly property bool current: FaceService.detailedScanning && index === FaceService.scanStep
                                    color: done
                                        ? Qt.alpha(Theme.green, 0.22)
                                        : (current ? Qt.alpha(Theme.accent, 0.24) : Theme.surfaceIn(QsWindow.window))
                                    border.width: 1
                                    border.color: done ? Theme.green
                                        : (current ? Theme.accent : Theme.borderIn(QsWindow.window))

                                    Text {
                                        anchors.centerIn: parent
                                        text: Tr.t(parent.modelData)
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        font.weight: parent.current || parent.done ? Font.DemiBold : Font.Normal
                                        color: parent.done ? Theme.green
                                            : (parent.current ? Theme.accent : Theme.textMuted)
                                    }
                                }
                            }
                        }
                    }
                }

                // Profile label + Detailed Scan / Quick Add controls.
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 32
                        radius: 16
                        color: Theme.surfaceIn(QsWindow.window)
                        border.width: 1
                        border.color: faceLabelInput.activeFocus ? Theme.accent : Theme.borderIn(QsWindow.window)

                        TextInput {
                            id: faceLabelInput

                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            verticalAlignment: TextInput.AlignVCenter
                            text: "Primary"
                            selectByMouse: true
                            clip: true
                            enabled: FaceService.busy === ""
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.text

                            Text {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                visible: faceLabelInput.text === ""
                                text: Tr.t("Profile label (e.g. Glasses, Main)")
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.textMuted
                            }
                        }
                    }

                    PillButton {
                        visible: !FaceService.detailedScanning
                        text: Tr.t("Detailed Scan (5 angles)")
                        icon: "󰄀"
                        active: true
                        enabled: FaceService.busy === "" && !FaceService.installer.running
                        implicitHeight: 32
                        onClicked: {
                            root.facePreviewOpen = true
                            FaceService.addDetailed(faceLabelInput.text)
                        }
                    }

                    PillButton {
                        visible: !FaceService.detailedScanning
                        text: Tr.t("Quick Add")
                        enabled: FaceService.busy === "" && !FaceService.installer.running
                        implicitHeight: 32
                        onClicked: {
                            root.facePreviewOpen = true
                            FaceService.add(faceLabelInput.text)
                        }
                    }

                    PillButton {
                        visible: FaceService.detailedScanning
                        text: Tr.t("Stop Scan")
                        enabled: FaceService.detailedScanning
                        implicitHeight: 32
                        onClicked: FaceService.cancelDetailed()
                    }
                }
            }

            // Use Howdy Face ID for terminal sudo & graphical Polkit dialogs.
            SettingRow {
                visible: FaceService.installed && FaceService.wired
                label: Tr.t("sudo & permission prompts")
                reading: FaceService.systemAuthEnabled
                    ? Tr.t("Enabled (falls back to password if not matched)")
                    : Tr.t("Password only — enable to authenticate sudo and pkexec with Face ID")

                PillButton {
                    text: FaceService.systemAuthEnabled ? Tr.t("Disable") : Tr.t("Enable")
                    icon: FaceService.systemAuthEnabled ? "󰄬" : "󰯅"
                    active: FaceService.systemAuthEnabled
                    enabled: FaceService.busy === ""
                    implicitWidth: 112
                    implicitHeight: 30
                    onClicked: FaceService.setSystemAuth(!FaceService.systemAuthEnabled)
                }
            }

            SettingBlock {
                visible: FaceService.ready && FaceService.faces.length > 0
                    && FaceService.busy !== "adding"

                Text {
                    text: Tr.t("ENROLLED MODELS")
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeLabel
                    font.weight: Font.DemiBold
                    font.letterSpacing: 0.6
                    color: Theme.textMuted
                }

                Repeater {
                    model: ScriptModel {
                        values: FaceService.faces
                        objectProp: "id"
                    }

                    RowLayout {
                        id: kept

                        required property var modelData
                        required property int index

                        Layout.fillWidth: true
                        spacing: 10

                        Text {
                            text: "󰄀"
                            font.family: Theme.fontMono
                            font.pixelSize: 14
                            color: Theme.accent
                        }

                        // howdy names an unlabelled model "Model #n"; the
                        // page counts them instead.
                        Text {
                            Layout.fillWidth: true
                            text: /^Model #\d+$/.test(kept.modelData.label)
                                ? Tr.t("Face %1").arg(kept.index + 1) : kept.modelData.label
                            elide: Text.ElideRight
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.text
                        }

                        Text {
                            text: Tr.date(new Date(kept.modelData.added.replace(" ", "T")), "d MMM yyyy")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.textMuted
                        }

                        PillButton {
                            text: Tr.t("Remove")
                            enabled: FaceService.busy === ""
                            implicitHeight: 26
                            onClicked: FaceService.remove(kept.modelData.id)
                        }
                    }
                }
            }

            // The lock's own conversation, so a match here is a match there.
            SettingRow {
                visible: FaceService.ready && FaceService.faces.length > 0
                    && FaceService.busy !== "adding"
                label: Tr.t("Test recognition")
                reading: FaceService.trial === "looking" ? Tr.t("Looking…")
                    : FaceService.trial === "matched" ? Tr.t("Recognised")
                    : FaceService.trial === "missed" ? Tr.t("Not recognised") : ""
                alarm: FaceService.trial === "missed"

                PillButton {
                    text: Tr.t("Try")
                    icon: "󰄄"
                    enabled: FaceService.trial !== "looking" && FaceService.busy === ""
                    implicitWidth: 112
                    implicitHeight: 30
                    onClicked: FaceService.tryFace()
                }
            }
        }
    }

    // ── WHEN YOU LEAVE ──────────────────────────────────────────────────────

    SettingGroup {
        visible: root.tab === "idle"
        title: Tr.t("When you leave it alone")
        note: Tr.t("All three are off by default.")
        hint: Tr.t("The shell uses the compositor's idle notifications, and media that inhibits idle (mpv, browsers) holds all three off. Set screen off after the lock, since the lock captures the screen as it starts; suspend always locks first and is skipped if the lock does not come up.")

        SettingSlider {
            label: Tr.t("Lock after")
            value: SettingsService.idleLock
            from: 0
            to: 60
            unit: " min"
            reading: SettingsService.idleLock === 0
                ? Tr.t("Never") : `${SettingsService.idleLock} min`
            onMoved: value => SettingsService.set("idleLock", Math.round(value))
        }

        // Warns when the screen would turn off before the lock: the lock
        // captures the desktop as it goes up and cannot capture a screen that
        // is already off.
        SettingSlider {
            label: Tr.t("Screen off after")
            value: SettingsService.idleScreen
            from: 0
            to: 60
            unit: " min"
            reading: {
                if (SettingsService.idleScreen === 0)
                    return Tr.t("Never")
                if (SettingsService.idleLock === 0
                        || SettingsService.idleScreen >= SettingsService.idleLock)
                    return `${SettingsService.idleScreen} min`
                return `${SettingsService.idleScreen} min · ${Tr.t("before the lock")}`
            }
            onMoved: value => SettingsService.set("idleScreen", Math.round(value))
        }

        SettingSlider {
            label: Tr.t("Suspend after")
            value: SettingsService.idleSuspend
            from: 0
            to: 60
            unit: " min"
            reading: SettingsService.idleSuspend === 0
                ? Tr.t("Never") : `${SettingsService.idleSuspend} min`
            onMoved: value => SettingsService.set("idleSuspend", Math.round(value))
        }
    }
}
