import QtMultimedia
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets

import "../components"
import "../components/ui"
import "../services"
import "../theme"

AppWindowFrame {
    id: root

    title: "Camera"
    implicitWidth: 880
    implicitHeight: 600

    signal openPhotosAppRequested(string photoPath)
    signal openIslandCameraRequested()

    contentComponent: Component {
        Item {
            id: page
            anchors.fill: parent
            focus: true

            property string captureMode: "photo" // "photo" | "video"
            property int timerSeconds: 0         // 0 | 3 | 10
            property int countdownLeft: 0
            property bool mirrored: true
            property bool showGrid: false
            property bool showEffectsDrawer: false
            property bool useStudioLoopback: false
            property int gpuFxMode: 0
            property real fxTime: 0
            readonly property var funnyEffectsModel: [
                { id: 0,  label: "Normal" },
                { id: 1,  label: "Big Head" },
                { id: 2,  label: "Tiny Face" },
                { id: 3,  label: "Vortex" },
                { id: 4,  label: "Mirror" },
                { id: 5,  label: "Kaleido" },
                { id: 6,  label: "Thermal" },
                { id: 7,  label: "Pixel" },
                { id: 8,  label: "VHS" },
                { id: 9,  label: "Comic" },
                { id: 10, label: "Neon" },
                { id: 11, label: "Matrix" }
            ]
            Timer {
                interval: 33
                repeat: true
                running: page.gpuFxMode === 3 || page.gpuFxMode === 8 || page.gpuFxMode === 11
                onTriggered: page.fxTime += 0.033
            }
            property bool cameraHandoffPaused: false
            property var savedReactions: ["thumbsup", "heart", "peace", "thumbsdown", "horns", "ok"]
            readonly property bool reactionsEnabled: (SettingsService.cameraReactions || []).length > 0
            readonly property var studioEffectsModel: [
                { id: "natural", label: "Natural",      icon: "󰄀" },
                { id: "blur",    label: "Portrait Blur", icon: "󰂵" },
                { id: "palette", label: "Palette",      icon: "󰏘" },
                { id: "warm",    label: "Warm",         icon: "󰖨" },
                { id: "mono",    label: "Mono",         icon: "󰌁" },
                { id: "stage",   label: "Center Stage", icon: "󰆞" },
                { id: "shades",  label: "Sunglasses",   icon: "👓" },
                { id: "crown",   label: "Crown",        icon: "👑" },
                { id: "sparkle", label: "Sparkle",      icon: "✨" }
            ]

            function setStudioLoopbackEnabled(on: bool): void {
                if (on) {
                    if (!SettingsService.cameraEnabled)
                        SettingsService.set("cameraEnabled", true)
                    if (!CameraService.ready)
                        CameraService.check()
                }
                page.useStudioLoopback = on
            }

            function selectEffect(effectId: string): void {
                SettingsService.set("cameraEffect", effectId)
                page.setStudioLoopbackEnabled(effectId !== "natural" || page.reactionsEnabled)
            }

            function toggleReactions(): void {
                if (page.reactionsEnabled) {
                    page.savedReactions = SettingsService.cameraReactions.slice()
                    SettingsService.set("cameraReactions", [])
                } else {
                    const restore = (page.savedReactions && page.savedReactions.length > 0)
                        ? page.savedReactions
                        : ["thumbsup", "heart", "peace", "thumbsdown", "horns", "ok"]
                    SettingsService.set("cameraReactions", restore)
                    page.setStudioLoopbackEnabled(true)
                }
            }

            onUseStudioLoopbackChanged: {
                // Release the active camera node cleanly before opening /dev/video10 or /dev/video0.
                page.cameraHandoffPaused = true
                liveCamera.stop()
                handoffTimer.restart()
            }

            Timer {
                id: handoffTimer
                interval: 180
                onTriggered: {
                    page.cameraHandoffPaused = false
                    if (root.visible)
                        liveCamera.start()
                }
            }
            property string colorFilter: "normal" // "normal" | "warm" | "cool" | "mono" | "vivid"
            property bool flashActive: false
            property bool recording: false
            property int recordingSeconds: 0
            property string currentVideoPath: ""
            property string statusBanner: ""

            function showStatus(msg: string): void {
                page.statusBanner = msg
                bannerTimer.restart()
            }

            Timer {
                id: bannerTimer
                interval: 2600
                onTriggered: page.statusBanner = ""
            }

            Timer {
                id: countdownTimer
                interval: 1000
                repeat: true
                onTriggered: {
                    if (page.countdownLeft > 1) {
                        page.countdownLeft -= 1
                    } else {
                        page.countdownLeft = 0
                        stop()
                        page.executeCapture()
                    }
                }
            }

            Timer {
                id: recordTick
                interval: 1000
                repeat: true
                running: page.recording
                onTriggered: page.recordingSeconds += 1
            }

            function triggerShutter(): void {
                if (page.captureMode === "video") {
                    if (page.recording)
                        page.stopVideoRecording()
                    else if (page.timerSeconds > 0 && page.countdownLeft === 0) {
                        page.countdownLeft = page.timerSeconds
                        countdownTimer.restart()
                    } else {
                        page.startVideoRecording()
                    }
                    return
                }
                if (page.countdownLeft > 0) {
                    page.countdownLeft = 0
                    countdownTimer.stop()
                    return
                }
                if (page.timerSeconds > 0) {
                    page.countdownLeft = page.timerSeconds
                    countdownTimer.restart()
                } else {
                    page.executeCapture()
                }
            }

            function executeCapture(): void {
                if (page.captureMode === "video") {
                    page.startVideoRecording()
                    return
                }
                page.flashActive = true
                flashOffTimer.restart()

                if (page.useStudioLoopback && CameraService.state === "live") {
                    CameraService.snap()
                    page.showStatus("Photo saved to Camera & Photos")
                    Qt.callLater(() => PhotosService.refresh())
                    return
                }

                // Direct high-res grab from viewfinder
                const now = new Date()
                const pad = n => String(n).padStart(2, "0")
                const stamp = `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())}-${pad(now.getHours())}${pad(now.getMinutes())}${pad(now.getSeconds())}`
                const baseDir = PhotosService.cameraDir !== "" ? PhotosService.cameraDir : `${Quickshell.env("HOME")}/Pictures/Camera`
                Quickshell.execDetached(["mkdir", "-p", baseDir])
                const targetPath = `${baseDir}/${stamp}_camera.png`

                viewfinderViewport.grabToImage(result => {
                    if (result && result.saveToFile(targetPath)) {
                        page.showStatus(`Saved ${stamp}_camera.png`)
                        PhotosService.copyPhoto(targetPath)
                        PhotosService.refresh()
                    } else {
                        CameraService.snap()
                        PhotosService.refresh()
                    }
                })
            }

            function startVideoRecording(): void {
                if (page.recording)
                    return
                const now = new Date()
                const pad = n => String(n).padStart(2, "0")
                const stamp = `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())}-${pad(now.getHours())}${pad(now.getMinutes())}${pad(now.getSeconds())}`
                const baseDir = PhotosService.cameraDir !== "" ? PhotosService.cameraDir : `${Quickshell.env("HOME")}/Pictures/Camera`
                Quickshell.execDetached(["mkdir", "-p", baseDir])
                page.currentVideoPath = `${baseDir}/${stamp}_video.mp4`
                page.recordingSeconds = 0
                page.recording = true
                videoRecorder.outputLocation = `file://${page.currentVideoPath}`
                videoRecorder.record()
                page.showStatus("Recording video…")
            }

            function stopVideoRecording(): void {
                if (!page.recording)
                    return
                page.recording = false
                if (videoRecorder.recorderState === MediaRecorder.RecordingState)
                    videoRecorder.stop()
                page.showStatus(`Saved video (${page.formatRecTime(page.recordingSeconds)})`)
                Qt.callLater(() => PhotosService.refresh())
            }

            function formatRecTime(sec: int): string {
                const m = Math.floor(sec / 60)
                const s = sec % 60
                return `${String(m).padStart(2, "0")}:${String(s).padStart(2, "0")}`
            }

            Timer {
                id: flashOffTimer
                interval: 160
                onTriggered: page.flashActive = false
            }

            Keys.onSpacePressed: event => {
                page.triggerShutter()
                event.accepted = true
            }

            MediaDevices {
                id: camMediaDevices
            }

            readonly property var targetCameraDevice: {
                const inputs = camMediaDevices.videoInputs
                if (!inputs || inputs.length === 0)
                    return camMediaDevices.defaultVideoInput
                if (page.useStudioLoopback) {
                    for (let i = 0; i < inputs.length; i++) {
                        const d = (inputs[i].description || "").toLowerCase(); if (d.includes("atrium") || d.includes("impasto"))
                            return inputs[i]
                    }
                }
                // Prefer direct RGB camera (non-loopback, non-IR)
                for (let i = 0; i < inputs.length; i++) {
                    const desc = (inputs[i].description || "").toLowerCase()
                    if (!desc.includes("atrium") && !desc.includes("impasto") && !desc.includes("ir") && !desc.includes("infrared"))
                        return inputs[i]
                }
                return inputs[0]
            }

            Camera {
                id: liveCamera
                cameraDevice: page.targetCameraDevice
                active: root.visible && !page.cameraHandoffPaused
                onActiveChanged: if (active) start()
            }

            AudioInput {
                id: liveMic
            }

            MediaRecorder {
                id: videoRecorder
                mediaFormat.fileFormat: MediaFormat.MPEG4
            }

            CaptureSession {
                id: liveCaptureSession
                camera: liveCamera
                audioInput: liveMic
                recorder: videoRecorder
                videoOutput: liveVideoOutput
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 10
                spacing: 10

                // ── MAIN VIEWPORT + OPTIONAL STUDIO DRAWER ──────────────────
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    readonly property bool dockEffects: page.width >= 820

                    RowLayout {
                        anchors.fill: parent
                        spacing: 10

                        // Left/Center Camera Viewfinder Card
                        ClippingRectangle {
                            id: viewfinderCard
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: Theme.radiusLarge
                            color: "#090a0f"
                            border.width: page.recording ? 2 : 0
                            border.color: Theme.red

                            Item {
                                id: viewfinderViewport
                                anchors.fill: parent

                                VideoOutput {
                                    id: liveVideoOutput
                                    anchors.fill: parent
                                    fillMode: VideoOutput.PreserveAspectCrop
                                    transform: Scale {
                                        xScale: page.mirrored ? -1 : 1
                                        origin.x: liveVideoOutput.width / 2
                                    }
                                }

                                // Real-time 60fps GPU Funny Effects ShaderEffect
                                ShaderEffect {
                                    id: cameraFxShader
                                    anchors.fill: parent
                                    visible: page.gpuFxMode !== 0
                                    property variant source: ShaderEffectSource {
                                        sourceItem: liveVideoOutput
                                        hideSource: cameraFxShader.visible
                                        live: true
                                    }
                                    property real fxMode: page.gpuFxMode
                                    property real uTime: page.fxTime
                                    // liveVideoOutput already applies the mirror Scale transform.
                                    property real uMirror: 0.0
                                    fragmentShader: Qt.resolvedUrl("../shaders/camera_fx.frag.qsb")
                                }

                                // GPU Funny Effects moved inside the unified Effects section

                            // Color filter tint overlay
                            Rectangle {
                                anchors.fill: parent
                                visible: page.colorFilter !== "normal"
                                color: {
                                    if (page.colorFilter === "warm") return "#22ff9944"
                                    if (page.colorFilter === "cool") return "#224499ff"
                                    if (page.colorFilter === "mono") return "#44888899"
                                    if (page.colorFilter === "vivid") return "#18ff33aa"
                                    return "transparent"
                                }
                            }

                            // Rule-of-thirds composition grid overlay
                            Item {
                                anchors.fill: parent
                                visible: page.showGrid

                                Repeater {
                                    model: [1 / 3, 2 / 3]
                                    Rectangle {
                                        required property real modelData
                                        x: parent.width * modelData
                                        y: 0
                                        width: 1
                                        height: parent.height
                                        color: Qt.alpha("#ffffff", 0.32)
                                    }
                                }

                                Repeater {
                                    model: [1 / 3, 2 / 3]
                                    Rectangle {
                                        required property real modelData
                                        x: 0
                                        y: parent.height * modelData
                                        width: parent.width
                                        height: 1
                                        color: Qt.alpha("#ffffff", 0.32)
                                    }
                                }
                            }
                        }

                        // Compact floating top viewfinder utility pill (Timer / Mirror / Grid / Studio)
                        Rectangle {
                            anchors.top: parent.top
                            anchors.right: parent.right
                            anchors.margins: 14
                            height: 36
                            radius: 18
                            color: Qt.alpha("#0b0d12", 0.72)
                            border.width: 1
                            border.color: Qt.alpha("#ffffff", 0.14)
                            implicitWidth: vfToolsRow.implicitWidth + 16
                            z: 5

                            RowLayout {
                                id: vfToolsRow
                                anchors.centerIn: parent
                                spacing: 6

                                Text {
                                    text: "󰔛"
                                    font.family: Theme.fontMono
                                    font.pixelSize: 13
                                    color: page.timerSeconds > 0 ? Theme.accent : "#cbd5e1"
                                }

                                Repeater {
                                    model: [
                                        { label: "0s", sec: 0 },
                                        { label: "3s", sec: 3 },
                                        { label: "10s", sec: 10 }
                                    ]

                                    Rectangle {
                                        required property var modelData
                                        height: 24
                                        width: 28
                                        radius: 12
                                        color: page.timerSeconds === modelData.sec ? Theme.accent : "transparent"

                                        Text {
                                            anchors.centerIn: parent
                                            text: parent.modelData.label
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            font.weight: Font.Bold
                                            color: page.timerSeconds === parent.modelData.sec ? Theme.accentText : "#e2e8f0"
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: page.timerSeconds = parent.modelData.sec
                                        }
                                    }
                                }

                                Rectangle { width: 1; height: 16; color: Qt.alpha("#ffffff", 0.16) }

                                Rectangle {
                                    height: 24
                                    width: 28
                                    radius: 12
                                    color: page.mirrored ? Qt.alpha("#ffffff", 0.22) : "transparent"
                                    Text { anchors.centerIn: parent; text: "󰿠"; font.family: Theme.fontMono; font.pixelSize: 13; color: "#ffffff" }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: page.mirrored = !page.mirrored }
                                }

                                Rectangle {
                                    height: 24
                                    width: 28
                                    radius: 12
                                    color: page.showGrid ? Qt.alpha("#ffffff", 0.22) : "transparent"
                                    Text { anchors.centerIn: parent; text: "󰕰"; font.family: Theme.fontMono; font.pixelSize: 13; color: "#ffffff" }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: page.showGrid = !page.showGrid }
                                }

                                Rectangle {
                                    height: 24
                                    radius: 12
                                    implicitWidth: studioPillTxt.implicitWidth + 14
                                    color: page.showEffectsDrawer ? Theme.accent : Qt.alpha("#ffffff", 0.12)
                                    Text {
                                        id: studioPillTxt
                                        anchors.centerIn: parent
                                        text: "󰄄 Effects"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                        color: page.showEffectsDrawer ? Theme.accentText : "#ffffff"
                                    }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: page.showEffectsDrawer = !page.showEffectsDrawer }
                                }
                            }
                        }

                        // Recording badge
                        Rectangle {
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.margins: 16
                            visible: page.recording
                            height: 30
                            radius: 15
                            color: Qt.alpha("#000000", 0.65)
                            border.width: 1
                            border.color: Theme.red
                            implicitWidth: recRow.implicitWidth + 20

                            RowLayout {
                                id: recRow
                                anchors.centerIn: parent
                                spacing: 8

                                Rectangle {
                                    width: 10
                                    height: 10
                                    radius: 5
                                    color: Theme.red
                                }

                                Text {
                                    text: `REC · ${page.formatRecTime(page.recordingSeconds)}`
                                    font.family: Theme.fontMono
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                    color: "#ffffff"
                                }
                            }
                        }

                        // Countdown big overlay number
                        Rectangle {
                            anchors.centerIn: parent
                            width: 130
                            height: 130
                            radius: 65
                            visible: page.countdownLeft > 0
                            color: Qt.alpha("#000000", 0.58)
                            border.width: 2
                            border.color: Theme.accent

                            Text {
                                anchors.centerIn: parent
                                text: String(page.countdownLeft)
                                font.family: Theme.fontMono
                                font.pixelSize: 64
                                font.weight: Font.Bold
                                color: "#ffffff"
                            }
                        }

                        // Status toast pill inside viewfinder
                        Rectangle {
                            anchors.top: parent.top
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.topMargin: 16
                            visible: page.statusBanner !== ""
                            height: 32
                            radius: 16
                            color: Qt.alpha("#000000", 0.72)
                            implicitWidth: statusText.implicitWidth + 28

                            Text {
                                id: statusText
                                anchors.centerIn: parent
                                text: page.statusBanner
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                color: "#ffffff"
                            }
                        }

                        // Shutter flash overlay
                        Rectangle {
                            anchors.fill: parent
                            color: "#ffffff"
                            opacity: page.flashActive ? 0.85 : 0.0
                            Behavior on opacity { NumberAnimation { duration: 140 } }
                        }

                        // Bottom floating camera controls dock inside viewfinder
                        Rectangle {
                            anchors.bottom: parent.bottom
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottomMargin: 18
                            height: 76
                            width: Math.min(parent.width - 36, 540)
                            radius: 38
                            color: Qt.alpha("#0d0f14", 0.78)

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 20
                                anchors.rightMargin: 20
                                spacing: 16

                                // Latest photo thumbnail -> click to open in Photos app!
                                Rectangle {
                                    width: 48
                                    height: 48
                                    radius: 12
                                    color: Qt.alpha("#ffffff", 0.1)
                                    border.width: 1.5
                                    border.color: Qt.alpha("#ffffff", 0.35)
                                    clip: true

                                    ClippingRectangle {
                                        anchors.fill: parent
                                        anchors.margins: 1
                                        radius: 11
                                        color: "transparent"

                                        Image {
                                            anchors.fill: parent
                                            source: PhotosService.galleryItems.length > 0
                                                ? PhotosService.galleryItems[0].url
                                                : ""
                                            sourceSize.width: 96
                                            sourceSize.height: 96
                                            cache: false
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                            visible: status === Image.Ready
                                        }

                                        Text {
                                            anchors.centerIn: parent
                                            visible: PhotosService.galleryItems.length === 0
                                            text: "󰉏"
                                            font.family: Theme.fontMono
                                            font.pixelSize: 18
                                            color: "#ffffff"
                                        }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            const latest = PhotosService.galleryItems.length > 0
                                                ? PhotosService.galleryItems[0]
                                                : null
                                            if (latest) {
                                                PhotosService.selectPhoto(latest)
                                                root.openPhotosAppRequested(latest.path)
                                            } else {
                                                root.openPhotosAppRequested("")
                                            }
                                        }
                                    }
                                }

                                // Mode Selector (Photo / Video)
                                Rectangle {
                                    height: 36
                                    radius: 18
                                    color: Qt.alpha("#ffffff", 0.1)
                                    implicitWidth: modeRow.implicitWidth + 10

                                    RowLayout {
                                        id: modeRow
                                        anchors.centerIn: parent
                                        spacing: 4

                                        Repeater {
                                            model: [
                                                { id: "photo", label: "Photo", icon: "󰄀" },
                                                { id: "video", label: "Video", icon: "󰕧" }
                                            ]

                                            Rectangle {
                                                required property var modelData
                                                height: 28
                                                radius: 14
                                                implicitWidth: mLbl.implicitWidth + 22
                                                color: page.captureMode === modelData.id ? "#ffffff" : "transparent"

                                                Text {
                                                    id: mLbl
                                                    anchors.centerIn: parent
                                                    text: `${parent.modelData.icon} ${parent.modelData.label}`
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 12
                                                    font.weight: Font.DemiBold
                                                    color: page.captureMode === parent.modelData.id ? "#0b0d12" : "#ffffff"
                                                }

                                                MouseArea {
                                                    anchors.fill: parent
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: page.captureMode = parent.modelData.id
                                                }
                                            }
                                        }
                                    }
                                }

                                Item { Layout.fillWidth: true }

                                // Main Shutter Button
                                Rectangle {
                                    width: 58
                                    height: 58
                                    radius: 29
                                    color: "transparent"
                                    border.width: 3
                                    border.color: "#ffffff"

                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: page.recording ? 24 : (shutterArea.pressed ? 42 : 46)
                                        height: page.recording ? 24 : (shutterArea.pressed ? 42 : 46)
                                        radius: page.recording ? 6 : width / 2
                                        color: page.captureMode === "video" ? Theme.red : "#ffffff"

                                        Behavior on width { NumberAnimation { duration: 120 } }
                                        Behavior on height { NumberAnimation { duration: 120 } }
                                        Behavior on radius { NumberAnimation { duration: 120 } }
                                    }

                                    MouseArea {
                                        id: shutterArea
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: page.triggerShutter()
                                    }
                                }

                                Item { Layout.fillWidth: true }

                                // Quick Effects Drawer toggle (all effects consolidated inside Effects)
                                Rectangle {
                                    height: 36
                                    radius: 18
                                    readonly property bool anyEffect: page.gpuFxMode !== 0 || page.colorFilter !== "normal" || (page.useStudioLoopback && SettingsService.cameraEffect !== "none")
                                    color: (page.showEffectsDrawer || anyEffect) ? Qt.alpha(Theme.accent, 0.28) : Qt.alpha("#ffffff", 0.12)
                                    border.width: anyEffect ? 1 : 0
                                    border.color: Theme.accent
                                    implicitWidth: filterBtnTxt.implicitWidth + 24

                                    Text {
                                        id: filterBtnTxt
                                        anchors.centerIn: parent
                                        text: anyEffect ? "󰏘 Effects •" : "󰏘 Effects"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                        color: "#ffffff"
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: page.showEffectsDrawer = !page.showEffectsDrawer
                                    }
                                }
                            }
                        }
                    }

                    // Studio Effects Drawer (closed by default; docked wide / overlay narrow; zero redundant Photos buttons)
                    Rectangle {
                        id: effectsPanel
                        Layout.preferredWidth: 256
                        Layout.fillHeight: true
                        visible: page.showEffectsDrawer && parent.parent.dockEffects
                        radius: Theme.radiusLarge
                        color: Theme.cardIn(QsWindow.window)
                        border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        Flickable {
                            anchors.fill: parent
                            anchors.margins: 14
                            contentWidth: width
                            contentHeight: wideFxCol.implicitHeight
                            clip: true

                        ColumnLayout {
                            id: wideFxCol
                            width: parent.width
                            spacing: 12

                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: "EFFECTS & FILTERS"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    color: Theme.textMutedIn(QsWindow.window)
                                }
                                Item { Layout.fillWidth: true }
                                Text {
                                    text: "Reset"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    color: Theme.accent
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            page.gpuFxMode = 0
                                            page.colorFilter = "normal"
                                            page.selectEffect("none")
                                        }
                                    }
                                }
                                Text {
                                    text: "✕"
                                    font.pixelSize: 12
                                    color: Theme.textMutedIn(QsWindow.window)
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: page.showEffectsDrawer = false
                                    }
                                }
                            }

                            Text {
                                text: "FUN / GPU EFFECTS"
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: Theme.textMutedIn(QsWindow.window)
                            }
                            GridLayout {
                                Layout.fillWidth: true
                                columns: 2
                                rowSpacing: 6
                                columnSpacing: 6
                                Repeater {
                                    model: page.funnyEffectsModel
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property bool selected: page.gpuFxMode === modelData.id
                                        Layout.fillWidth: true
                                        height: 30
                                        radius: 9
                                        color: selected ? Theme.accent : Theme.cardElevatedIn(QsWindow.window)
                                        Text {
                                            anchors.centerIn: parent
                                            text: parent.modelData.label
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            font.weight: parent.selected ? Font.Bold : Font.Medium
                                            color: parent.selected ? Theme.accentText : Theme.textIn(QsWindow.window)
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: page.gpuFxMode = parent.modelData.id
                                        }
                                    }
                                }
                            }

                            Text {
                                text: "COLOR FILTERS"
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: Theme.textMutedIn(QsWindow.window)
                            }
                            Flow {
                                Layout.fillWidth: true
                                spacing: 6
                                Repeater {
                                    model: [
                                        { id: "normal", label: "Normal" },
                                        { id: "warm", label: "Warm" },
                                        { id: "cool", label: "Cool" },
                                        { id: "mono", label: "Mono" },
                                        { id: "vivid", label: "Vivid" }
                                    ]
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property bool selected: page.colorFilter === modelData.id
                                        height: 28
                                        implicitWidth: cfLbl.implicitWidth + 18
                                        radius: 14
                                        color: selected ? Theme.accent : Theme.cardElevatedIn(QsWindow.window)
                                        Text {
                                            id: cfLbl
                                            anchors.centerIn: parent
                                            text: parent.modelData.label
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            font.weight: parent.selected ? Font.Bold : Font.Medium
                                            color: parent.selected ? Theme.accentText : Theme.textIn(QsWindow.window)
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: page.colorFilter = parent.modelData.id
                                        }
                                    }
                                }
                            }

                            // Toggle Virtual Studio Effects Loopback vs Direct RGB
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 46
                                radius: 12
                                color: page.useStudioLoopback ? Qt.alpha(Theme.accent, 0.16) : Theme.cardElevatedIn(QsWindow.window)

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    spacing: 8

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 1
                                        Text {
                                            text: "AI Studio Effects"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            color: Theme.text
                                        }
                                        Text {
                                            text: page.useStudioLoopback ? "Atrium virtual camera" : "Direct RGB sensor"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 10
                                            color: Theme.textMuted
                                        }
                                    }

                                    ToggleSwitch {
                                        checked: page.useStudioLoopback
                                        onToggled: page.setStudioLoopbackEnabled(!page.useStudioLoopback)
                                    }
                                }
                            }

                            // Studio effect grid
                            GridLayout {
                                Layout.fillWidth: true
                                columns: 2
                                rowSpacing: 6
                                columnSpacing: 6

                                Repeater {
                                    model: page.studioEffectsModel

                                    Rectangle {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        height: 36
                                        radius: 10
                                        readonly property bool selected: page.useStudioLoopback && SettingsService.cameraEffect === modelData.id
                                        color: selected ? Theme.accent : Theme.cardElevatedIn(QsWindow.window)

                                        RowLayout {
                                            anchors.centerIn: parent
                                            spacing: 6

                                            Text {
                                                text: parent.parent.modelData.icon
                                                font.family: Theme.fontMono
                                                font.pixelSize: 13
                                                color: parent.parent.selected ? Theme.accentText : Theme.text
                                            }
                                            Text {
                                                text: parent.parent.modelData.label
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 11
                                                font.weight: parent.parent.selected ? Font.Bold : Font.Medium
                                                color: parent.parent.selected ? Theme.accentText : Theme.text
                                            }
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: page.selectEffect(parent.modelData.id)
                                        }
                                    }
                                }
                            }

                            // Hand Gesture Reactions toggle
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 40
                                radius: 10
                                color: Theme.cardElevatedIn(QsWindow.window)

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12

                                    Text {
                                        Layout.fillWidth: true
                                        text: "👋 Hand Reactions"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                        color: Theme.text
                                    }

                                    ToggleSwitch {
                                        checked: page.reactionsEnabled
                                        onToggled: page.toggleReactions()
                                    }
                                }
                            }

                            Item { Layout.fillHeight: true }
                        }
                        }
                    }
                } // RowLayout inside workspace Item

                // Narrow-mode floating Effects & Filters overlay card (full parity with wide drawer)
                Rectangle {
                    anchors.top: parent.top
                    anchors.topMargin: 56
                    anchors.right: parent.right
                    anchors.rightMargin: 12
                    width: Math.min(268, parent.width - 24)
                    height: Math.min(parent.height - 150, narrowFxCol.implicitHeight + 24)
                    visible: page.showEffectsDrawer && !parent.dockEffects
                    z: 10
                    radius: Theme.radiusLarge
                    color: Qt.alpha("#12151e", 0.92)
                    border.width: 1
                    border.color: Qt.alpha("#ffffff", 0.16)
                    clip: true

                    Flickable {
                        anchors.fill: parent
                        anchors.margins: 12
                        contentWidth: width
                        contentHeight: narrowFxCol.implicitHeight
                        clip: true

                    ColumnLayout {
                        id: narrowFxCol
                        width: parent.width
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: "EFFECTS & FILTERS"
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                color: "#94a3b8"
                            }
                            Item { Layout.fillWidth: true }
                            Text {
                                text: "Reset"
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                                color: Theme.accent
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        page.gpuFxMode = 0
                                        page.colorFilter = "normal"
                                        page.selectEffect("none")
                                    }
                                }
                            }
                            Text {
                                text: "✕"
                                font.pixelSize: 12
                                color: "#cbd5e1"
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: page.showEffectsDrawer = false
                                }
                            }
                        }

                        Text { text: "FUN / GPU EFFECTS"; font.family: Theme.fontFamily; font.pixelSize: 10; font.weight: Font.Bold; color: "#94a3b8" }
                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            rowSpacing: 5
                            columnSpacing: 5
                            Repeater {
                                model: page.funnyEffectsModel
                                Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    height: 28
                                    radius: 8
                                    readonly property bool selected: page.gpuFxMode === modelData.id
                                    color: selected ? Theme.accent : Qt.alpha("#ffffff", 0.10)
                                    Text {
                                        anchors.centerIn: parent
                                        text: parent.modelData.label
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        font.weight: parent.selected ? Font.Bold : Font.Medium
                                        color: parent.selected ? Theme.accentText : "#f1f5f9"
                                    }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: page.gpuFxMode = parent.modelData.id }
                                }
                            }
                        }

                        Text { text: "COLOR FILTERS"; font.family: Theme.fontFamily; font.pixelSize: 10; font.weight: Font.Bold; color: "#94a3b8" }
                        Flow {
                            Layout.fillWidth: true
                            spacing: 5
                            Repeater {
                                model: [
                                    { id: "normal", label: "Normal" },
                                    { id: "warm", label: "Warm" },
                                    { id: "cool", label: "Cool" },
                                    { id: "mono", label: "Mono" },
                                    { id: "vivid", label: "Vivid" }
                                ]
                                Rectangle {
                                    required property var modelData
                                    height: 26
                                    implicitWidth: ncfTxt.implicitWidth + 14
                                    radius: 13
                                    readonly property bool selected: page.colorFilter === modelData.id
                                    color: selected ? Theme.accent : Qt.alpha("#ffffff", 0.10)
                                    Text {
                                        id: ncfTxt
                                        anchors.centerIn: parent
                                        text: parent.modelData.label
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        font.weight: parent.selected ? Font.Bold : Font.Medium
                                        color: parent.selected ? Theme.accentText : "#f1f5f9"
                                    }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: page.colorFilter = parent.modelData.id }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                Layout.fillWidth: true
                                text: "AI Studio Loopback"
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.Medium
                                color: "#e2e8f0"
                            }
                            ToggleSwitch {
                                checked: page.useStudioLoopback
                                onToggled: page.setStudioLoopbackEnabled(!page.useStudioLoopback)
                            }
                        }

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            rowSpacing: 6
                            columnSpacing: 6

                            Repeater {
                                model: page.studioEffectsModel

                                Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    height: 34
                                    radius: 9
                                    readonly property bool selected: page.useStudioLoopback && SettingsService.cameraEffect === modelData.id
                                    color: selected ? Theme.accent : Qt.alpha("#ffffff", 0.10)

                                    Text {
                                        anchors.centerIn: parent
                                        text: `${parent.modelData.icon} ${parent.modelData.label}`
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        font.weight: parent.selected ? Font.Bold : Font.Medium
                                        color: parent.selected ? Theme.accentText : "#f1f5f9"
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: page.selectEffect(parent.modelData.id)
                                    }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                Layout.fillWidth: true
                                text: "👋 Hand Reactions"
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.Medium
                                color: "#e2e8f0"
                            }
                            ToggleSwitch {
                                checked: page.reactionsEnabled
                                onToggled: page.toggleReactions()
                            }
                        }
                    }
                    }
                }
            } // workspace Item
            }
        }
    }
}
