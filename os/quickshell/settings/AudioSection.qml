// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   A U D I O   S E C T I O N                                              │
// │   master volume, outputs, per-app levels & jamesdsp audio suite          │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell

import "../theme"
import "../services"
import "../components"

SettingsSection {
    id: root

    property string tab: "general"
    property string newPresetName: ""
    property string customIrsPath: ""

    function updateMacroBand(bandIndex, gainVal): void {
        const parts = JamesdspService.toneEq.split(";")
        if (parts.length < 30) return
        const freqs = parts.slice(0, 15)
        const gains = parts.slice(15).map(v => parseFloat(v) || 0)
        
        const bandMap = [
            [0, 1, 2],       // Sub-bass: 25, 40, 63Hz
            [3, 4, 5],       // Bass: 100, 160, 250Hz
            [6, 7, 8],       // Mid: 400, 630, 1000Hz
            [9, 10, 11],     // Presence: 1.6k, 2.5k, 4kHz
            [12, 13, 14]     // Treble: 6.3k, 10k, 16kHz
        ]
        if (bandIndex < 0 || bandIndex >= bandMap.length) return
        for (const idx of bandMap[bandIndex]) {
            gains[idx] = Math.round(gainVal)
        }
        const newEq = freqs.concat(gains.map(String)).join(";")
        JamesdspService.setParam("tone_eq", newEq)
    }

    function setBandGain(bandIndex, gainVal): void {
        const parts = JamesdspService.toneEq.split(";")
        if (parts.length < 30) return
        const freqs = parts.slice(0, 15)
        const gains = parts.slice(15).map(v => parseFloat(v) || 0)
        if (bandIndex < 0 || bandIndex >= 15) return
        gains[bandIndex] = Math.round(gainVal)
        const newEq = freqs.concat(gains.map(String)).join(";")
        JamesdspService.setParam("tone_eq", newEq)
    }

    function getMacroBandGain(bandIndex): int {
        const parts = JamesdspService.toneEq.split(";")
        if (parts.length < 30) return 0
        const gains = parts.slice(15).map(v => parseFloat(v) || 0)
        const bandMap = [
            [0, 1, 2],
            [3, 4, 5],
            [6, 7, 8],
            [9, 10, 11],
            [12, 13, 14]
        ]
        if (bandIndex < 0 || bandIndex >= bandMap.length) return 0
        const indices = bandMap[bandIndex]
        const sum = indices.reduce((acc, i) => acc + (gains[i] || 0), 0)
        return Math.round(sum / indices.length)
    }

    function resetFlatEq(): void {
        const parts = JamesdspService.toneEq.split(";")
        const freqs = parts.length >= 15 ? parts.slice(0, 15) : [
            "25.0","40.0","63.0","100.0","160.0","250.0","400.0","630.0","1000.0","1600.0","2500.0","4000.0","6300.0","10000.0","16000.0"
        ]
        const zeros = ["0","0","0","0","0","0","0","0","0","0","0","0","0","0","0"]
        JamesdspService.setParam("tone_eq", freqs.concat(zeros).join(";"))
    }

    // ── GENERAL AUDIO TAB ───────────────────────────────────────────────────

    ColumnLayout {
        visible: root.tab === "general"
        Layout.fillWidth: true
        spacing: 20

        SettingGroup {
            title: Tr.t("Output")
            note: Tr.t("Master output volume and primary playback device.")

            SettingSlider {
                label: Tr.t("Master Volume")
                value: AudioService.volume
                from: 0
                to: 100
                stepSize: 1
                unit: "%"
                onMoved: value => AudioService.setVolume(Math.round(value))
            }

            SettingRow {
                label: Tr.t("Mute Audio")
                reading: AudioService.muted ? Tr.t("Muted") : Tr.t("Unmuted")

                ToggleSwitch {
                    checked: AudioService.muted
                    onToggled: AudioService.toggleMute()
                }
            }

            SettingRow {
                label: Tr.t("Default Device")
                reading: AudioService.ready ? AudioService.outputName(AudioService.sink) : Tr.t("No sink")
            }

            SettingRow {
                label: Tr.t("Wireless Earbuds (BudsLink)")
                reading: BudslinkService.isConnected ? `${BudslinkService.deviceName} · ${BudslinkService.batteryLeft}%` : Tr.t("Available")

                PillButton {
                    text: Tr.t("Open BudsLink")
                    icon: "󰋋"
                    onClicked: root.tab = "budslink"
                }
            }
        }

        SettingGroup {
            title: Tr.t("Playback Devices")

            Repeater {
                model: AudioService.outputs

                Item {
                    id: outChoice
                    required property var modelData

                    Layout.fillWidth: true
                    implicitHeight: 46

                    SettingDivider {}

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        spacing: 12

                        Text {
                            text: AudioService.sink === outChoice.modelData ? "󰋋" : "󰓃"
                            font.family: Theme.fontMono
                            font.pixelSize: 16
                            color: AudioService.sink === outChoice.modelData ? Theme.accent : Theme.textMuted
                        }

                        Text {
                            Layout.fillWidth: true
                            text: AudioService.outputName(outChoice.modelData)
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeMedium
                            font.weight: AudioService.sink === outChoice.modelData ? Font.DemiBold : Font.Normal
                            color: Theme.text
                            elide: Text.ElideRight
                        }

                        Text {
                            visible: AudioService.sink === outChoice.modelData
                            text: Tr.t("Active")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.accent
                        }

                        PillButton {
                            visible: AudioService.sink !== outChoice.modelData
                            text: Tr.t("Select")
                            implicitWidth: 80
                            implicitHeight: 28
                            onClicked: AudioService.choose(outChoice.modelData)
                        }
                    }
                }
            }
        }

        SettingGroup {
            title: Tr.t("Input (Microphone)")

            SettingSlider {
                label: Tr.t("Microphone Volume")
                value: AudioService.sourceVolume
                from: 0
                to: 100
                stepSize: 1
                unit: "%"
                onMoved: value => AudioService.setSourceVolume(Math.round(value))
            }

            SettingRow {
                label: Tr.t("Mute Microphone")
                reading: AudioService.sourceMuted ? Tr.t("Muted") : Tr.t("Live")

                ToggleSwitch {
                    checked: AudioService.sourceMuted
                    onToggled: AudioService.toggleSourceMute()
                }
            }
        }

        SettingGroup {
            title: Tr.t("Application Volume Mixers")
            visible: AudioService.streams.length > 0

            Repeater {
                model: AudioService.streams

                Item {
                    id: streamRow
                    required property var modelData

                    Layout.fillWidth: true
                    implicitHeight: 52

                    SettingDivider {}

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        spacing: 12

                        Image {
                            source: AudioService.streamIcon(streamRow.modelData)
                            sourceSize: Qt.size(22, 22)
                            Layout.preferredWidth: 22
                            Layout.preferredHeight: 22
                        }

                        Text {
                            text: AudioService.streamName(streamRow.modelData)
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeMedium
                            color: Theme.text
                            Layout.preferredWidth: 140
                            elide: Text.ElideRight
                        }

                        Slider {
                            Layout.fillWidth: true
                            from: 0
                            to: 100
                            stepSize: 1
                            value: streamRow.modelData.audio ? Math.round(streamRow.modelData.audio.volume * 100) : 100
                            onMoved: AudioService.setStreamVolume(streamRow.modelData, Math.round(value))
                        }

                        Text {
                            text: `${streamRow.modelData.audio ? Math.round(streamRow.modelData.audio.volume * 100) : 100}%`
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.textMuted
                            Layout.preferredWidth: 40
                            horizontalAlignment: Text.AlignRight
                        }
                    }
                }
            }
        }
    }

    // ── JAMESDSP AUDIO SUITE TAB ─────────────────────────────────────────────

    ColumnLayout {
        visible: root.tab === "dsp"
        Layout.fillWidth: true
        spacing: 20

        // ── 0. ATRIUM AUDIO ENGINE MASTER SWITCH ─────────────────────────────
        SettingGroup {
            title: Tr.t("Atrium Audio Engine (Headless JamesDSP)")
            note: Tr.t("Genuine pure-C libjamesdsp PipeWire engine (~4 MB RSS, zero Qt GUI). Auto-stops when bypassed for zero Bluetooth latency.")

            SettingRow {
                label: Tr.t("Enable Audio Enhancements")
                reading: JamesdspService.masterEnable ? Tr.t("Active · Atrium Audio Engine") : Tr.t("Bypassed · Direct Output")

                ToggleSwitch {
                    checked: JamesdspService.masterEnable
                    onToggled: checked => JamesdspService.setParam("master_enable", checked ? "true" : "false")
                }
            }
        }

        // ── 1. PRESETS & PROFILES ───────────────────────────────────────────
        SettingGroup {
            title: Tr.t("Sound Profiles & Presets")
            note: Tr.t("One-click audio calibration tuned for different listening setups.")

            Item {
                Layout.fillWidth: true
                implicitHeight: presetFlow.implicitHeight + 24

                Flow {
                    id: presetFlow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 8

                    Repeater {
                        model: JamesdspService.presetList

                        PillButton {
                            id: pBtn
                            required property var modelData

                            text: pBtn.modelData
                            active: JamesdspService.currentPreset === pBtn.modelData
                            implicitHeight: 32
                            onClicked: JamesdspService.applyPreset(pBtn.modelData)
                        }
                    }
                }
            }

            // Save preset row
            Item {
                Layout.fillWidth: true
                implicitHeight: 48

                SettingDivider {}

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 10

                    Text {
                        text: "󰆓"
                        font.family: Theme.fontMono
                        font.pixelSize: 16
                        color: Theme.accent
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 32
                        radius: Theme.radiusSmall
                        color: Theme.cardElevatedIn(QsWindow.window)
                        border.color: presetInput.activeFocus ? Theme.accent : Theme.cardBorderIn(QsWindow.window)
                        border.width: 1

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10

                            TextInput {
                                id: presetInput
                                Layout.fillWidth: true
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.text
                                selectByMouse: true
                                selectionColor: Theme.accent
                                clip: true

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: presetInput.text === ""
                                    text: Tr.t("Name for new preset...")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.textMuted
                                }
                            }
                        }
                    }

                    PillButton {
                        text: Tr.t("Save Preset")
                        enabled: presetInput.text.trim() !== ""
                        implicitHeight: 30
                        onClicked: {
                            if (presetInput.text.trim() !== "") {
                                JamesdspService.savePreset(presetInput.text.trim())
                                presetInput.text = ""
                            }
                        }
                    }
                }
            }
        }

        // ── 2. LIVE EQUALIZER GRAPH & TONE CURVE ─────────────────────────────
        SettingGroup {
            title: Tr.t("Frequency Response & Parametric Curve")
            note: Tr.t("Real-time 15-band tone response visualizer across 25Hz to 16kHz.")

            SettingRow {
                label: Tr.t("Graphic Equalizer Master")
                reading: JamesdspService.toneEnable ? Tr.t("Active") : Tr.t("Bypassed")

                RowLayout {
                    spacing: 8

                    PillButton {
                        text: Tr.t("Flat Reset")
                        icon: "󰁨"
                        implicitHeight: 28
                        onClicked: root.resetFlatEq()
                    }

                    ToggleSwitch {
                        checked: JamesdspService.toneEnable
                        onToggled: checked => JamesdspService.setParam("tone_enable", checked ? "true" : "false")
                    }
                }
            }

            // Real-time Canvas Graph
            SettingBlock {
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 140
                    radius: Theme.radiusSmall
                    color: Theme.cardElevatedIn(QsWindow.window)
                    border.color: Theme.cardBorderIn(QsWindow.window)
                    border.width: 1
                    clip: true

                    Canvas {
                        id: eqCanvas
                        anchors.fill: parent
                        anchors.margins: 4

                        property int activeNode: -1
                        property int hoverNode: -1

                        onPaint: {
                            const ctx = getContext("2d")
                            ctx.clearRect(0, 0, width, height)

                            const w = width
                            const h = height
                            const padX = 36
                            const padY = 16

                            // Subtle gridlines
                            ctx.strokeStyle = Qt.rgba(1, 1, 1, 0.08)
                            ctx.lineWidth = 1

                            const dbLevels = [12, 6, 0, -6, -12]
                            ctx.font = "9px monospace"
                            ctx.fillStyle = Qt.rgba(1, 1, 1, 0.35)

                            for (const db of dbLevels) {
                                const y = padY + ((12 - db) / 24) * (h - 2 * padY)
                                ctx.beginPath()
                                ctx.moveTo(padX, y)
                                ctx.lineTo(w - 12, y)
                                ctx.stroke()
                                ctx.fillText((db > 0 ? `+${db}` : `${db}`) + "dB", 4, y + 3)
                            }

                            // Frequency guides
                            const guideLabels = ["30Hz", "100Hz", "1kHz", "5kHz", "16kHz"]
                            const guidePos = [0, 0.22, 0.55, 0.78, 1.0]
                            ctx.fillStyle = Qt.rgba(1, 1, 1, 0.25)
                            for (let g = 0; g < guideLabels.length; g++) {
                                const gx = padX + guidePos[g] * (w - padX - 16)
                                ctx.fillText(guideLabels[g], gx - 12, h - 3)
                            }

                            // Parse gains
                            const parts = JamesdspService.toneEq.split(";")
                            let gains = []
                            if (parts.length >= 30) {
                                gains = parts.slice(15).map(v => Math.max(-12, Math.min(12, parseFloat(v) || 0)))
                            } else {
                                gains = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
                            }

                            const count = gains.length
                            const pts = []
                            for (let i = 0; i < count; i++) {
                                const x = padX + (i / (count - 1)) * (w - padX - 16)
                                const y = padY + ((12 - gains[i]) / 24) * (h - 2 * padY)
                                pts.push({ x: x, y: y })
                            }

                            // Gradient area under curve
                            const grad = ctx.createLinearGradient(0, padY, 0, h - padY)
                            grad.addColorStop(0, Qt.alpha(Theme.accent, 0.32))
                            grad.addColorStop(0.5, Qt.alpha(Theme.accent, 0.14))
                            grad.addColorStop(1, Qt.alpha(Theme.accent, 0.02))

                            ctx.fillStyle = grad
                            ctx.beginPath()
                            ctx.moveTo(pts[0].x, h - padY)
                            ctx.lineTo(pts[0].x, pts[0].y)

                            for (let i = 0; i < pts.length - 1; i++) {
                                const xc = (pts[i].x + pts[i + 1].x) / 2
                                const yc = (pts[i].y + pts[i + 1].y) / 2
                                ctx.quadraticCurveTo(pts[i].x, pts[i].y, xc, yc)
                            }
                            ctx.lineTo(pts[pts.length - 1].x, pts[pts.length - 1].y)
                            ctx.lineTo(pts[pts.length - 1].x, h - padY)
                            ctx.closePath()
                            ctx.fill()

                            // Response line
                            ctx.strokeStyle = Theme.accent
                            ctx.lineWidth = 2.5
                            ctx.beginPath()
                            ctx.moveTo(pts[0].x, pts[0].y)
                            for (let i = 0; i < pts.length - 1; i++) {
                                const xc = (pts[i].x + pts[i + 1].x) / 2
                                const yc = (pts[i].y + pts[i + 1].y) / 2
                                ctx.quadraticCurveTo(pts[i].x, pts[i].y, xc, yc)
                            }
                            ctx.lineTo(pts[pts.length - 1].x, pts[pts.length - 1].y)
                            ctx.stroke()

                            // Points / nodes
                            for (let i = 0; i < pts.length; i++) {
                                const isCurrent = (i === eqCanvas.activeNode || i === eqCanvas.hoverNode)
                                if (isCurrent) {
                                    ctx.fillStyle = Qt.alpha(Theme.accent, 0.35)
                                    ctx.beginPath()
                                    ctx.arc(pts[i].x, pts[i].y, 8, 0, 2 * Math.PI)
                                    ctx.fill()

                                    // Display gain value badge
                                    ctx.font = "bold 10px sans-serif"
                                    ctx.fillStyle = Theme.accent
                                    const txt = (gains[i] > 0 ? `+${gains[i]}` : `${gains[i]}`) + "dB"
                                    ctx.fillText(txt, pts[i].x - 12, Math.max(padY - 2, pts[i].y - 12))
                                }

                                ctx.fillStyle = Theme.accent
                                ctx.beginPath()
                                ctx.arc(pts[i].x, pts[i].y, isCurrent ? 4.5 : 3.5, 0, 2 * Math.PI)
                                ctx.fill()

                                ctx.fillStyle = "#ffffff"
                                ctx.beginPath()
                                ctx.arc(pts[i].x, pts[i].y, isCurrent ? 2 : 1.5, 0, 2 * Math.PI)
                                ctx.fill()
                            }
                        }

                        MouseArea {
                            id: eqMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: (eqCanvas.hoverNode !== -1 || eqCanvas.activeNode !== -1) ? Qt.SizeVerCursor : Qt.ArrowCursor

                            function getNodeIndexAt(mx): int {
                                const padX = 36
                                const w = width
                                const count = 15
                                const step = (w - padX - 16) / (count - 1)
                                for (let i = 0; i < count; i++) {
                                    const nx = padX + i * step
                                    if (Math.abs(mx - nx) <= 14)
                                        return i
                                }
                                return -1
                            }

                            onPositionChanged: mouse => {
                                if (!JamesdspService.toneEnable) return
                                const padY = 16
                                const h = height
                                if (pressed && eqCanvas.activeNode >= 0) {
                                    const clampedY = Math.max(padY, Math.min(h - padY, mouse.y))
                                    const gainVal = Math.round(12 - ((clampedY - padY) / (h - 2 * padY)) * 24)
                                    root.setBandGain(eqCanvas.activeNode, Math.max(-12, Math.min(12, gainVal)))
                                } else {
                                    const old = eqCanvas.hoverNode
                                    eqCanvas.hoverNode = getNodeIndexAt(mouse.x)
                                    if (old !== eqCanvas.hoverNode) eqCanvas.requestPaint()
                                }
                            }

                            onPressed: mouse => {
                                if (!JamesdspService.toneEnable) return
                                const idx = getNodeIndexAt(mouse.x)
                                if (idx >= 0) {
                                    eqCanvas.activeNode = idx
                                    const padY = 16
                                    const h = height
                                    const clampedY = Math.max(padY, Math.min(h - padY, mouse.y))
                                    const gainVal = Math.round(12 - ((clampedY - padY) / (h - 2 * padY)) * 24)
                                    root.setBandGain(idx, Math.max(-12, Math.min(12, gainVal)))
                                }
                            }

                            onReleased: {
                                eqCanvas.activeNode = -1
                                eqCanvas.requestPaint()
                            }

                            onExited: {
                                eqCanvas.hoverNode = -1
                                if (!pressed) eqCanvas.activeNode = -1
                                eqCanvas.requestPaint()
                            }
                        }

                        Connections {
                            target: JamesdspService
                            function onToneEqChanged() { eqCanvas.requestPaint() }
                        }
                    }
                }
            }

            // Macro Band Sliders
            SettingSlider {
                label: Tr.t("Sub-Bass (25 - 63 Hz)")
                value: root.getMacroBandGain(0)
                from: -12
                to: 12
                stepSize: 1
                unit: " dB"
                locked: !JamesdspService.toneEnable
                onMoved: value => root.updateMacroBand(0, value)
            }

            SettingSlider {
                label: Tr.t("Bass (100 - 250 Hz)")
                value: root.getMacroBandGain(1)
                from: -12
                to: 12
                stepSize: 1
                unit: " dB"
                locked: !JamesdspService.toneEnable
                onMoved: value => root.updateMacroBand(1, value)
            }

            SettingSlider {
                label: Tr.t("Midrange (400 - 1000 Hz)")
                value: root.getMacroBandGain(2)
                from: -12
                to: 12
                stepSize: 1
                unit: " dB"
                locked: !JamesdspService.toneEnable
                onMoved: value => root.updateMacroBand(2, value)
            }

            SettingSlider {
                label: Tr.t("Presence (1.6k - 4 kHz)")
                value: root.getMacroBandGain(3)
                from: -12
                to: 12
                stepSize: 1
                unit: " dB"
                locked: !JamesdspService.toneEnable
                onMoved: value => root.updateMacroBand(3, value)
            }

            SettingSlider {
                label: Tr.t("Treble & Air (6.3k - 16 kHz)")
                value: root.getMacroBandGain(4)
                from: -12
                to: 12
                stepSize: 1
                unit: " dB"
                locked: !JamesdspService.toneEnable
                onMoved: value => root.updateMacroBand(4, value)
            }
        }

        // ── 3. CONVOLVER & IMPULSE RESPONSES (IR) ───────────────────────────
        SettingGroup {
            title: Tr.t("Convolver & Acoustic Impulse Response (IR)")
            note: Tr.t("Convolution engine with HRTF spatialization and physical room acoustics.")

            SettingRow {
                label: Tr.t("Convolution Engine")
                reading: JamesdspService.convolverEnable ? JamesdspService.convolverFilename : Tr.t("Bypassed")

                ToggleSwitch {
                    checked: JamesdspService.convolverEnable
                    onToggled: checked => JamesdspService.setParam("convolver_enable", checked ? "true" : "false")
                }
            }

            // Installed IR List
            Repeater {
                model: JamesdspService.irsList

                Item {
                    id: irRow
                    required property var modelData

                    Layout.fillWidth: true
                    implicitHeight: 46

                    SettingDivider {}

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        spacing: 12

                        Text {
                            text: JamesdspService.convolverFile === irRow.modelData.path ? "󰓃" : "󰈔"
                            font.family: Theme.fontMono
                            font.pixelSize: 16
                            color: JamesdspService.convolverFile === irRow.modelData.path ? Theme.accent : Theme.textMuted
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            Text {
                                Layout.fillWidth: true
                                text: irRow.modelData.name
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeMedium
                                font.weight: JamesdspService.convolverFile === irRow.modelData.path ? Font.DemiBold : Font.Normal
                                color: Theme.text
                                elide: Text.ElideRight
                            }

                            Text {
                                text: `${Math.round(irRow.modelData.size / 1024)} KB · WAV / IRS`
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.textMuted
                            }
                        }

                        PillButton {
                            text: JamesdspService.convolverFile === irRow.modelData.path ? Tr.t("Active") : Tr.t("Load")
                            active: JamesdspService.convolverFile === irRow.modelData.path
                            implicitWidth: 80
                            implicitHeight: 28
                            onClicked: JamesdspService.setIrsFile(irRow.modelData.path)
                        }
                    }
                }
            }

            // File Upload / Import Box
            Item {
                Layout.fillWidth: true
                implicitHeight: 52

                SettingDivider {}

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 10

                    Text {
                        text: "󰛔"
                        font.family: Theme.fontMono
                        font.pixelSize: 16
                        color: Theme.accent
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 32
                        radius: Theme.radiusSmall
                        color: Theme.cardElevatedIn(QsWindow.window)
                        border.color: irInput.activeFocus ? Theme.accent : Theme.cardBorderIn(QsWindow.window)
                        border.width: 1

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10

                            TextInput {
                                id: irInput
                                Layout.fillWidth: true
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.text
                                selectByMouse: true
                                selectionColor: Theme.accent
                                clip: true

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: irInput.text === ""
                                    text: Tr.t("Path to .irs or .wav impulse file to import...")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.textMuted
                                }
                            }
                        }
                    }

                    PillButton {
                        text: Tr.t("Import IR")
                        enabled: irInput.text.trim() !== ""
                        implicitHeight: 30
                        onClicked: {
                            if (irInput.text.trim() !== "") {
                                JamesdspService.importIrsFile(irInput.text.trim())
                                irInput.text = ""
                            }
                        }
                    }
                }
            }
        }

        // ── 4. MASTER STAGE & LIMITER ───────────────────────────────────────
        SettingGroup {
            title: Tr.t("Output Gain & Lookahead Limiter")
            note: Tr.t("Post-processing trim and transparent studio lookahead peak limiter (LSP Stereo Limiter).")

            SettingSlider {
                label: Tr.t("Output Post-Gain")
                value: JamesdspService.masterPostgain
                from: -15
                to: 15
                stepSize: 1
                unit: " dB"
                onMoved: value => JamesdspService.setParam("master_postgain", String(Math.round(value)))
            }

            SettingSlider {
                label: Tr.t("Brickwall Limiter Threshold")
                value: JamesdspService.masterLimthreshold
                from: -15
                to: 0
                stepSize: 1
                unit: " dB"
                onMoved: value => JamesdspService.setParam("master_limthreshold", String(Math.round(value)))
            }

            SettingSlider {
                label: Tr.t("Limiter Release Time")
                value: JamesdspService.masterLimrelease
                from: 10
                to: 300
                stepSize: 10
                unit: " ms"
                onMoved: value => JamesdspService.setParam("master_limrelease", String(Math.round(value)))
            }
        }

        // ── 5. BASS BOOST & TUBE WARMTH ─────────────────────────────────────
        SettingGroup {
            title: Tr.t("Bass Boost & Harmonic Warmth")
            note: Tr.t("Sub-bass enhancement and analog vacuum tube harmonics.")

            SettingRow {
                label: Tr.t("Dynamic Bass Enhancement")
                reading: JamesdspService.bassEnable ? Tr.t("Enabled") : Tr.t("Disabled")

                ToggleSwitch {
                    checked: JamesdspService.bassEnable
                    onToggled: checked => JamesdspService.setParam("bass_enable", checked ? "true" : "false")
                }
            }

            SettingSlider {
                label: Tr.t("Bass Boost Gain")
                value: JamesdspService.bassMaxgain
                from: 0
                to: 15
                stepSize: 1
                unit: " dB"
                locked: !JamesdspService.bassEnable
                onMoved: value => JamesdspService.setParam("bass_maxgain", String(Math.round(value)))
            }

            SettingRow {
                label: Tr.t("Vacuum Tube Pre-Amplifier Emulation")
                reading: JamesdspService.tubeEnable ? Tr.t("Warmth Active") : Tr.t("Bypassed")

                ToggleSwitch {
                    checked: JamesdspService.tubeEnable
                    onToggled: checked => JamesdspService.setParam("tube_enable", checked ? "true" : "false")
                }
            }

            SettingSlider {
                label: Tr.t("Tube Saturation & Drive")
                value: JamesdspService.tubePregain
                from: 0
                to: 500
                stepSize: 20
                locked: !JamesdspService.tubeEnable
                onMoved: value => JamesdspService.setParam("tube_pregain", String(Math.round(value)))
            }
        }

        // ── 6. SPATIAL & ACOUSTICS ──────────────────────────────────────────
        SettingGroup {
            title: Tr.t("Spatial 3D & Binaural Audio")

            SettingRow {
                label: Tr.t("Stereo Widening (3D Stage)")
                reading: JamesdspService.stereowideEnable ? Tr.t("Active") : Tr.t("Off")

                ToggleSwitch {
                    checked: JamesdspService.stereowideEnable
                    onToggled: checked => JamesdspService.setParam("stereowide_enable", checked ? "true" : "false")
                }
            }

            SettingSlider {
                label: Tr.t("Stereo Stage Width")
                value: JamesdspService.stereowideLevel
                from: 0
                to: 100
                stepSize: 5
                unit: "%"
                locked: !JamesdspService.stereowideEnable
                onMoved: value => JamesdspService.setParam("stereowide_level", String(Math.round(value)))
            }

            SettingRow {
                label: Tr.t("Bauer BS2B Binaural Crossfeed")
                reading: JamesdspService.crossfeedEnable ? Tr.t("Relieves headphone fatigue") : Tr.t("Disabled")

                ToggleSwitch {
                    checked: JamesdspService.crossfeedEnable
                    onToggled: checked => JamesdspService.setParam("crossfeed_enable", checked ? "true" : "false")
                }
            }

            SettingRow {
                label: Tr.t("Dynamic Compander")
                reading: JamesdspService.companderEnable ? Tr.t("Active") : Tr.t("Disabled")

                ToggleSwitch {
                    checked: JamesdspService.companderEnable
                    onToggled: checked => JamesdspService.setParam("compander_enable", checked ? "true" : "false")
                }
            }

            SettingRow {
                label: Tr.t("Acoustic Reverb Chamber")
                reading: JamesdspService.reverbEnable ? Tr.t("Active") : Tr.t("Dry")

                ToggleSwitch {
                    checked: JamesdspService.reverbEnable
                    onToggled: checked => JamesdspService.setParam("reverb_enable", checked ? "true" : "false")
                }
            }

            SettingSlider {
                visible: JamesdspService.reverbEnable
                label: Tr.t("Reverb Wet Level")
                value: JamesdspService.reverbWet
                from: -30
                to: 0
                stepSize: 1
                unit: " dB"
                onMoved: value => JamesdspService.setParam("reverb_wet", String(Math.round(value)))
            }

            SettingSlider {
                visible: JamesdspService.reverbEnable
                label: Tr.t("Reverb Decay Time")
                value: JamesdspService.reverbDecay
                from: 0.5
                to: 6.0
                stepSize: 0.1
                unit: " s"
                onMoved: value => JamesdspService.setParam("reverb_decay", String(value))
            }

            Item {
                Layout.fillWidth: true
                implicitHeight: 48

                RowLayout {
                    anchors.centerIn: parent
                    spacing: 6

                    Text {
                        text: "󰓃"
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fontSizeRegular
                        color: Theme.textMuted
                    }

                    Text {
                        text: Tr.t("Atrium Audio Engine · Native PipeWire DSP")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        font.weight: Font.DemiBold
                        color: Theme.textMuted
                    }
                }
            }
        }
    }

    // ── BUDSLINK WIRELESS EARBUDS TAB ────────────────────────────────────────

    ColumnLayout {
        visible: root.tab === "budslink"
        Layout.fillWidth: true
        spacing: 20

        // Empty State when no wireless earbuds/headphones are connected
        Rectangle {
            visible: !BudslinkService.isConnected
            Layout.fillWidth: true
            implicitHeight: emptyBudsCol.implicitHeight + 48
            radius: Theme.radiusMedium
            color: Theme.cardIn(QsWindow.window)
            border.width: 1
            border.color: Theme.cardBorderIn(QsWindow.window)

            ColumnLayout {
                id: emptyBudsCol
                anchors.centerIn: parent
                width: Math.min(parent.width - 48, 420)
                spacing: 12

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: "󰋐"
                    font.family: Theme.fontMono
                    font.pixelSize: 40
                    color: Theme.textMuted
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: Tr.t("No Wireless Earbuds Connected")
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeLarge
                    font.weight: Font.DemiBold
                    color: Theme.text
                }

                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: Tr.t("Connect your wireless earbuds or headphones in Bluetooth Settings to view live Left, Right, and Case battery levels and control Active Noise Cancellation.")
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.textMuted
                }

                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: 6
                    spacing: 10

                    PillButton {
                        text: Tr.t("Open Bluetooth Settings")
                        icon: "󰂯"
                        active: true
                        onClicked: SettingsService.activeSection = "bluetooth"
                    }

                    PillButton {
                        text: Tr.t("Check Again")
                        icon: "󰑐"
                        onClicked: BudslinkService.refresh()
                    }
                }
            }
        }

        // 1. Hero Device Header & Battery Grid (Only shown when connected)
        Rectangle {
            visible: BudslinkService.isConnected
            Layout.fillWidth: true
            implicitHeight: devHeaderLayout.implicitHeight + 28
            radius: Theme.radiusMedium
            color: Theme.cardIn(QsWindow.window)
            border.width: 1
            border.color: Theme.cardBorderIn(QsWindow.window)

            ColumnLayout {
                id: devHeaderLayout
                anchors.fill: parent
                anchors.margins: 14
                spacing: 16

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    Text {
                        text: "󰋋"
                        font.family: Theme.fontMono
                        font.pixelSize: 28
                        color: Theme.accent
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        Text {
                            text: BudslinkService.deviceName
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeLarge
                            font.weight: Font.DemiBold
                            color: Theme.text
                        }

                        Text {
                            text: `${Tr.t("Connected & Active")} · ${BudslinkService.deviceAddress}`
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.indicatorGood
                        }
                    }

                    PillButton {
                        text: Tr.t("Popup")
                        icon: "󰋋"
                        onClicked: BudslinkService.triggerPopup(BudslinkService.deviceName, BudslinkService.deviceAddress, true)
                    }

                    PillButton {
                        text: Tr.t("Refresh")
                        icon: "󰑐"
                        onClicked: BudslinkService.refresh()
                    }
                }

                // Battery Gauges (Left, Right, Case)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    // Left Earbud
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 64
                        radius: Theme.radiusMedium
                        color: Theme.cardElevatedIn(QsWindow.window)
                        border.width: 1
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 2

                            RowLayout {
                                Layout.alignment: Qt.AlignHCenter
                                spacing: 4
                                Text {
                                    text: BudslinkService.leftCharging ? "󰂄" : "󰋋"
                                    font.family: Theme.fontMono
                                    font.pixelSize: 14
                                    color: BudslinkService.leftCharging ? Theme.indicatorGood : Theme.textMuted
                                }
                                Text {
                                    text: Tr.t("Left")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.textMuted
                                }
                            }

                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: BudslinkService.batteryLeft >= 0 ? `${BudslinkService.batteryLeft}%` : "—"
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeMedium
                                font.weight: Font.DemiBold
                                color: BudslinkService.batteryLeft < 0 ? Theme.textMuted : (BudslinkService.batteryLeft > 20 ? Theme.text : Theme.red)
                            }
                        }
                    }

                    // Right Earbud
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 64
                        radius: Theme.radiusMedium
                        color: Theme.cardElevatedIn(QsWindow.window)
                        border.width: 1
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 2

                            RowLayout {
                                Layout.alignment: Qt.AlignHCenter
                                spacing: 4
                                Text {
                                    text: BudslinkService.rightCharging ? "󰂄" : "󰋋"
                                    font.family: Theme.fontMono
                                    font.pixelSize: 14
                                    color: BudslinkService.rightCharging ? Theme.indicatorGood : Theme.textMuted
                                }
                                Text {
                                    text: Tr.t("Right")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.textMuted
                                }
                            }

                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: BudslinkService.batteryRight >= 0 ? `${BudslinkService.batteryRight}%` : "—"
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeMedium
                                font.weight: Font.DemiBold
                                color: BudslinkService.batteryRight < 0 ? Theme.textMuted : (BudslinkService.batteryRight > 20 ? Theme.text : Theme.red)
                            }
                        }
                    }

                    // Charging Case
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 64
                        radius: Theme.radiusMedium
                        color: Theme.cardElevatedIn(QsWindow.window)
                        border.width: 1
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 2

                            RowLayout {
                                Layout.alignment: Qt.AlignHCenter
                                spacing: 4
                                Text {
                                    text: "󰂄"
                                    font.family: Theme.fontMono
                                    font.pixelSize: 14
                                    color: BudslinkService.caseCharging ? Theme.indicatorGood : Theme.textMuted
                                }
                                Text {
                                    text: BudslinkService.caseCharging ? Tr.t("Case (Charging)") : Tr.t("Case")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.textMuted
                                }
                            }

                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: BudslinkService.batteryCase >= 0 ? `${BudslinkService.batteryCase}%` : "—"
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeMedium
                                font.weight: Font.DemiBold
                                color: BudslinkService.batteryCase < 0 ? Theme.textMuted : (BudslinkService.batteryCase > 20 ? Theme.text : Theme.red)
                            }
                        }
                    }
                }
            }
        }

        // 2. Active Noise Control (ANC)
        SettingGroup {
            visible: BudslinkService.isConnected
            title: Tr.t("Noise Control")
            note: Tr.t("Configure Active Noise Cancellation, Transparency or Adaptive listening.")

            SettingRow {
                label: Tr.t("Noise Control Mode")
                reading: {
                    if (BudslinkService.ancMode === "anc") return BudslinkService.ancLevel === "adaptive" ? Tr.t("Adaptive Audio") : Tr.t("Noise Cancellation Active")
                    if (BudslinkService.ancMode === "transparency") return Tr.t("Transparency Mode")
                    return Tr.t("Off / Normal")
                }

                RowLayout {
                    spacing: 8

                    PillButton {
                        text: Tr.t("Noise Cancellation")
                        icon: "󰅂"
                        active: BudslinkService.ancMode === "anc"
                        onClicked: BudslinkService.setAnc("anc", BudslinkService.ancLevel)
                    }

                    PillButton {
                        text: Tr.t("Off")
                        icon: "󰌢"
                        active: BudslinkService.ancMode === "off"
                        onClicked: BudslinkService.setAnc("off", BudslinkService.ancLevel)
                    }

                    PillButton {
                        text: Tr.t("Transparency")
                        icon: "󰋋"
                        active: BudslinkService.ancMode === "transparency"
                        onClicked: BudslinkService.setAnc("transparency", BudslinkService.ancLevel)
                    }
                }
            }

            SettingRow {
                visible: BudslinkService.ancMode === "anc"
                label: Tr.t("ANC Mode / Intensity")
                reading: {
                    switch (BudslinkService.ancLevel) {
                    case "low": return Tr.t("Low")
                    case "mid": return Tr.t("Medium")
                    case "adaptive": return Tr.t("Adaptive")
                    default: return Tr.t("High")
                    }
                }

                RowLayout {
                    spacing: 6

                    PillButton {
                        visible: BudslinkService.deviceType !== "airpods"
                        text: Tr.t("Low")
                        active: BudslinkService.ancLevel === "low"
                        onClicked: BudslinkService.setAnc("anc", "low")
                    }

                    PillButton {
                        visible: BudslinkService.deviceType !== "airpods"
                        text: Tr.t("Mid")
                        active: BudslinkService.ancLevel === "mid"
                        onClicked: BudslinkService.setAnc("anc", "mid")
                    }

                    PillButton {
                        text: Tr.t("High")
                        active: BudslinkService.ancLevel === "high"
                        onClicked: BudslinkService.setAnc("anc", "high")
                    }

                    PillButton {
                        text: Tr.t("Adaptive")
                        active: BudslinkService.ancLevel === "adaptive"
                        onClicked: BudslinkService.setAnc("anc", "adaptive")
                    }
                }
            }
        }

        // 3. Smart Features & Hardware Sensors
        SettingGroup {
            visible: BudslinkService.isConnected
            title: Tr.t("Smart Earbud Features")
            note: Tr.t("Hardware sensors, wear detection and conversational awareness.")

            SettingRow {
                label: Tr.t("In-Ear Detection")
                reading: BudslinkService.inEarDetection ? Tr.t("Enabled") : Tr.t("Disabled")

                ToggleSwitch {
                    checked: BudslinkService.inEarDetection
                    onToggled: BudslinkService.setFeature("inEarDetection", !BudslinkService.inEarDetection)
                }
            }

            SettingRow {
                visible: BudslinkService.deviceType === "airpods"
                label: Tr.t("Conversational Awareness")
                reading: BudslinkService.conversationalAwareness ? Tr.t("Lowers media volume when speaking") : Tr.t("Disabled")

                ToggleSwitch {
                    checked: BudslinkService.conversationalAwareness
                    onToggled: BudslinkService.setFeature("conversationalAwareness", !BudslinkService.conversationalAwareness)
                }
            }

            SettingRow {
                visible: BudslinkService.deviceType !== "airpods"
                label: Tr.t("Low Latency Game Mode")
                reading: BudslinkService.gameMode ? Tr.t("Active (~40ms)") : Tr.t("Standard")

                ToggleSwitch {
                    checked: BudslinkService.gameMode
                    onToggled: BudslinkService.setFeature("gameMode", !BudslinkService.gameMode)
                }
            }
        }

        // 4. Equalizer Profile
        SettingGroup {
            visible: BudslinkService.isConnected && BudslinkService.deviceType !== "airpods"
            title: Tr.t("Sound Profile")
            note: Tr.t("Earbud hardware equalizer tuned specifically for wireless transducers.")

            SettingRow {
                label: Tr.t("Tuning Preset")
                reading: {
                    switch (BudslinkService.equalizer) {
                    case "bass": return Tr.t("Bass Boost")
                    case "vocal": return Tr.t("Vocal Enhance")
                    case "treble": return Tr.t("Clear Treble")
                    default: return Tr.t("Balanced")
                    }
                }

                RowLayout {
                    spacing: 6

                    PillButton {
                        text: Tr.t("Balanced")
                        active: BudslinkService.equalizer === "balanced"
                        onClicked: BudslinkService.setFeature("equalizer", "balanced")
                    }

                    PillButton {
                        text: Tr.t("Bass")
                        active: BudslinkService.equalizer === "bass"
                        onClicked: BudslinkService.setFeature("equalizer", "bass")
                    }

                    PillButton {
                        text: Tr.t("Vocal")
                        active: BudslinkService.equalizer === "vocal"
                        onClicked: BudslinkService.setFeature("equalizer", "vocal")
                    }

                    PillButton {
                        text: Tr.t("Treble")
                        active: BudslinkService.equalizer === "treble"
                        onClicked: BudslinkService.setFeature("equalizer", "treble")
                    }
                }
            }
        }

        // 5. BudsLink Engine Info
        Item {
            Layout.fillWidth: true
            implicitHeight: 48

            RowLayout {
                anchors.centerIn: parent
                spacing: 6

                Text {
                    text: "󰋋"
                    font.family: Theme.fontMono
                    font.pixelSize: Theme.fontSizeRegular
                    color: Theme.textMuted
                }

                Text {
                    text: Tr.t("BudsLink Integration · Git v0.2.2")
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Font.DemiBold
                    color: Theme.textMuted
                }
            }
        }
    }
}
