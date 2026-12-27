import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

import "../theme"
import "../services"
import "../components"

// Atrium OS Welcome — Interactive 6-Step First-Boot Setup Wizard.
// Reopen anytime via `qs ipc call hello open` or Settings → System → Replay Atrium Welcome.
AppWindowFrame {
    id: win

    title: "Atrium Welcome"
    implicitWidth: 940
    implicitHeight: 650
    minimumSize: Qt.size(740, 540)

    property int step: 0
    readonly property int totalSteps: 5
    readonly property var stepTitles: ["Connect", "Style", "Atrium AI", "Engines", "Ready"]

    // User selections
    property string chosenPreset: SettingsService.desktopPreset || "anidos"
    property bool chosenDark: !Theme.isLight
    property string chosenGround: SettingsService.surfaceStyle || "glass"
    property string chosenLlm: "bonsai" // "bonsai" | "nanbeige" | "cloud"
    property string cloudApiKey: ""
    property string chosenTts: "kokoro" // "kokoro" | "zonos3"
    property bool installMoonshine: true

    // Live statuses & inline Process feedback
    property string taskStatus: ""
    property bool taskBusy: false
    property bool taskError: false
    property var tiny11Status: ({ ok: false, diskReady: false, isoReady: false, virtioReady: false, venusSupported: false })
    property bool vmBusy: false
    property string vmMessage: ""
    property bool waydroidBusy: false
    property string waydroidMessage: ""

    readonly property var presetList: [
        { id: "anidos", name: "Atrium Signature", desc: "Dynamic Island · No bottom dock", icon: "󱂬", topBar: "island", botBar: "none" },
        { id: "macos", name: "macOS", desc: "Top menu bar · Floating glass dock", icon: "󰀵", topBar: "full", botBar: "float" },
        { id: "windows", name: "Windows", desc: "Bottom taskbar · Start & apps", icon: "󰖳", topBar: "none", botBar: "full" },
        { id: "hyprland", name: "Classic Hyprland", desc: "Minimal Waybar · Tiling focus", icon: "󰕮", topBar: "thin", botBar: "none" }
    ]

    readonly property var popularApps: [
        { id: "firefox", name: "Firefox", desc: "Fast private browser", icon: "󰈹" },
        { id: "vscodium-bin", name: "VSCodium", desc: "Open-source code editor", icon: "󰨞" },
        { id: "steam", name: "Steam", desc: "PC gaming library", icon: "󰓓" },
        { id: "vesktop", name: "Vesktop", desc: "Lightweight Discord", icon: "󰙯" },
        { id: "obs-studio", name: "OBS Studio", desc: "Streaming & recording", icon: "󰑋" },
        { id: "libreoffice-fresh", name: "LibreOffice", desc: "Docs, sheets & slides", icon: "󰈙" }
    ]

    readonly property var coreApps: [
        { id: "atrium-notes", name: "Notes & Tasks" },
        { id: "atrium-calendar", name: "Calendar" },
        { id: "atrium-photos", name: "Photos & Video" },
        { id: "atrium-camera", name: "Camera" },
        { id: "atrium-calculator", name: "Calculator" },
        { id: "atrium-clock", name: "Clock & Alarms" },
        { id: "atrium-weather", name: "Weather" },
        { id: "atrium-taskmanager", name: "Task Manager" }
    ]

    function refreshEngines(): void {
        if (!vmStatusProc.running)
            vmStatusProc.running = true
    }

    function applyAiChoice(): void {
        const home = Quickshell.env("HOME")
        win.taskBusy = true
        win.taskError = false
        win.taskStatus = "Configuring Atrium AI models…"
        if (win.chosenLlm === "cloud") {
            HermesService.saveProviderConfig({
                llm: { id: win.cloudApiKey.trim() ? "openrouter" : "kilo" },
                api_key: win.cloudApiKey.trim(),
                tts_provider: win.chosenTts
            })
            win.taskBusy = false
            win.taskStatus = "Cloud AI & voice preferences saved."
            return
        }
        const repo = win.chosenLlm === "nanbeige"
            ? "Nanbeige/Nanbeige4.3-3B-GGUF"
            : "prism-ml/Ternary-Bonsai-2-4B-gguf"
        const file = win.chosenLlm === "nanbeige"
            ? "Nanbeige4.3-3B-Q4_K_M.gguf"
            : "Ternary-Bonsai-2-4B-PQ2_0-MTP-Q8_0.gguf"
        const localHit = win.chosenLlm === "nanbeige"
            ? `${home}/.hermes/.models/llm/Nanbeige4.3-3B-Q4_K_M/Nanbeige4.3-3B-Q4_K_M.gguf`
            : `${home}/.hermes/.models/llm/Ternary-Bonsai-2-4B-PQ2_0-MTP-Q8_0/Ternary-Bonsai-2-4B-PQ2_0-MTP-Q8_0.gguf`
        const flags = win.chosenLlm === "nanbeige" ? "--no-mmproj" : "--mmproj"
        aiInstallProc.command = [
            "sh", "-c",
            `if [ -f "${localHit}" ]; then ` +
              `mkdir -p "${home}/.hermes" && ` +
              `printf 'HERMES_BONSAI_MODEL="%s"\\nHERMES_BONSAI_MMPROJ="%s"\\n' "${localHit}" "${win.chosenLlm === "nanbeige" ? "" : `${home}/.hermes/.models/llm/Ternary-Bonsai-2-4B-PQ2_0-MTP-Q8_0/Ternary-Bonsai-2-4B-mmproj-Q8_0.gguf`}" > "${home}/.hermes/local_llm.env" && ` +
              `echo '{"ok": true, "cached": true}'; ` +
            `else ` +
              `python3 "${home}/.config/quickshell/scripts/hf_models.py" install-llm "${repo}" "${file}" ${flags} --activate` +
              (win.installMoonshine ? ` && python3 "${home}/.config/quickshell/scripts/hf_models.py" install-stt moonshine-ai/moonshine-streaming-medium` : "") +
              ` && python3 "${home}/.config/quickshell/scripts/hf_models.py" install-tts "${win.chosenTts}"; ` +
            `fi`
        ]
        aiInstallProc.running = true
        HermesService.saveProviderConfig({
            llm: { id: "local" },
            tts_provider: win.chosenTts
        })
    }

    function finishOnboarding(): void {
        SettingsService.setMany({ firstBootCompleted: true })
        win.close()
    }

    onVisibleChanged: {
        if (visible) win.refreshEngines()
    }

    Process {
        id: vmStatusProc
        command: [`${Quickshell.env("HOME")}/.local/bin/atrium-tiny11-vm`, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text.trim())
                    if (d) win.tiny11Status = d
                } catch (e) {}
            }
        }
    }

    Process {
        id: vmSetupProc
        command: [`${Quickshell.env("HOME")}/.local/bin/atrium-tiny11-vm`, "auto-provision"]
        stdout: SplitParser {
            onRead: line => {
                const raw = (line || "").trim()
                if (!raw.startsWith("{")) return
                try {
                    const ev = JSON.parse(raw)
                    if (ev.message) win.vmMessage = ev.message
                } catch (e) {}
            }
        }
        onExited: code => {
            win.vmBusy = false
            win.refreshEngines()
            if (code !== 0 && !win.vmMessage)
                win.vmMessage = `Provision exited with code ${code}`
        }
    }

    Process {
        id: waydroidProc
        command: [`${Quickshell.env("HOME")}/.local/bin/anid-mam`, "--status"]
        stdout: StdioCollector {
            onStreamFinished: {
                const t = (text || "").trim()
                if (t) win.waydroidMessage = t.slice(0, 120)
            }
        }
        onExited: code => {
            win.waydroidBusy = false
            if (code === 0 && !win.waydroidMessage)
                win.waydroidMessage = "Waydroid GAPPS ready."
            else if (code !== 0 && !win.waydroidMessage)
                win.waydroidMessage = `Waydroid check exited (${code})`
        }
    }

    Process {
        id: aiInstallProc
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = (text || "").trim()
                if (raw.indexOf('"ok": false') >= 0) {
                    win.taskError = true
                    try {
                        const j = JSON.parse(raw.split("\n").pop())
                        win.taskStatus = j.error || "Model setup reported an issue — check Atrium AI → Models."
                    } catch (e) {
                        win.taskStatus = "Model setup reported an issue — check Atrium AI → Models."
                    }
                } else if (raw.indexOf('"cached": true') >= 0) {
                    win.taskError = false
                    win.taskStatus = "Model already downloaded locally — activated!"
                } else {
                    win.taskError = false
                    win.taskStatus = "Atrium AI models ready!"
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                const err = (text || "").trim()
                if (err !== "" && win.taskError)
                    win.taskStatus = err.split("\n").pop().slice(0, 140)
            }
        }
        onExited: code => {
            win.taskBusy = false
            if (code !== 0) {
                win.taskError = true
                if (!win.taskStatus || win.taskStatus.indexOf("Configuring") === 0)
                    win.taskStatus = `Download stopped (exit ${code}). Check your connection and retry.`
            }
        }
    }

    contentComponent: Component {
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 24
        spacing: 16

        // Top step indicator rail
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Repeater {
                model: win.stepTitles
                delegate: Rectangle {
                    required property string modelData
                    required property int index
                    Layout.fillWidth: true
                    height: 34
                    radius: 10
                    color: index === win.step
                        ? Theme.accent
                        : (index < win.step ? Qt.alpha(Theme.accent, 0.22) : Theme.surfaceHoverIn(QsWindow.window))
                    border.width: 1
                    border.color: index === win.step ? Theme.accent : Theme.hairline

                    RowLayout {
                        anchors.centerIn: parent
                        spacing: 6
                        Text {
                            text: index < win.step ? "✓" : String(index + 1)
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            color: index === win.step ? Theme.accentText : Theme.textIn(QsWindow.window)
                        }
                        Text {
                            text: modelData
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            font.weight: index === win.step ? Font.DemiBold : Font.Normal
                            color: index === win.step ? Theme.accentText : Theme.textIn(QsWindow.window)
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: win.step = index
                    }
                }
            }
        }

        // Main step body
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            // ── STEP 1: CONNECT & DISPLAY ───────────────────────────────────
            ColumnLayout {
                anchors.fill: parent
                visible: win.step === 0
                spacing: 16

                ColumnLayout {
                    spacing: 4
                    Text {
                        text: "Welcome to Atrium OS"
                        font.family: Theme.fontFamily
                        font.pixelSize: 24
                        font.weight: Font.Bold
                        color: Theme.textIn(QsWindow.window)
                    }
                    Text {
                        text: "Quick setup for network, desktop style, local AI, apps, and virtualization engines."
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        color: Theme.textMutedIn(QsWindow.window)
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: netRow.implicitHeight + 28
                    radius: 14
                    color: Theme.cardIn(QsWindow.window)
                    border.width: 1
                    border.color: Theme.hairline

                    RowLayout {
                        id: netRow
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 12

                        Text {
                            text: NetworkService.connected ? "󰤨" : "󰤭"
                            font.family: Theme.fontMono
                            font.pixelSize: 24
                            color: NetworkService.connected ? Theme.indicatorGood : Theme.textMutedIn(QsWindow.window)
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                text: NetworkService.connected
                                    ? `Connected${NetworkService.activeName ? " · " + NetworkService.activeName : ""}`
                                    : "Offline — connect Wi-Fi to download AI & VM assets"
                                font.family: Theme.fontFamily
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                color: Theme.textIn(QsWindow.window)
                            }
                            Text {
                                text: "You can also finish setup offline and download later."
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                color: Theme.textMutedIn(QsWindow.window)
                            }
                        }
                        PillButton {
                            text: "Wi-Fi Settings"
                            icon: "󰤨"
                            onClicked: Quickshell.execDetached(["qs", "ipc", "call", "panel", "open", "wifi"])
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: dispCol.implicitHeight + 28
                    radius: 14
                    color: Theme.cardIn(QsWindow.window)
                    border.width: 1
                    border.color: Theme.hairline

                    ColumnLayout {
                        id: dispCol
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 12

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: "Appearance"
                                font.family: Theme.fontFamily
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                color: Theme.textIn(QsWindow.window)
                                Layout.fillWidth: true
                            }
                            SegmentedControl {
                                options: [
                                    { id: "dark", label: "Dark" },
                                    { id: "light", label: "Light" }
                                ]
                                current: win.chosenDark ? "dark" : "light"
                                onSelected: v => {
                                    win.chosenDark = (v === "dark")
                                    SettingsService.set("globalTheme", v)
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: "Surface Material"
                                font.family: Theme.fontFamily
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                color: Theme.textIn(QsWindow.window)
                                Layout.fillWidth: true
                            }
                            SegmentedControl {
                                options: [
                                    { id: "classic", label: "Solid" },
                                    { id: "glass", label: "Glass" },
                                    { id: "liquid", label: "Liquid" }
                                ]
                                current: win.chosenGround
                                onSelected: v => {
                                    win.chosenGround = v
                                    SettingsService.setMany({
                                        surfaceStyle: v,
                                        dockGround: v,
                                        desktopGround: v,
                                        terminalGround: v
                                    })
                                }
                            }
                        }
                    }
                }

                Item { Layout.fillHeight: true }
            }

            // ── STEP 2: DESKTOP STYLE (LIVE WIREFRAMES) ─────────────────────
            ColumnLayout {
                anchors.fill: parent
                visible: win.step === 1
                spacing: 14

                Text {
                    text: "Choose Your Desktop Style"
                    font.family: Theme.fontFamily
                    font.pixelSize: 22
                    font.weight: Font.Bold
                    color: Theme.textIn(QsWindow.window)
                }

                GridLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    columns: 2
                    rowSpacing: 12
                    columnSpacing: 12

                    Repeater {
                        model: win.presetList
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool selected: win.chosenPreset === modelData.id
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: 16
                            color: selected ? Qt.alpha(Theme.accent, 0.14) : Theme.cardIn(QsWindow.window)
                            border.width: selected ? 2 : 1
                            border.color: selected ? Theme.accent : Theme.hairline

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 16
                                spacing: 10

                                // Wireframe preview card
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: 10
                                    color: Qt.rgba(0, 0, 0, 0.25)
                                    border.width: 1
                                    border.color: Theme.hairline

                                    // Top bar wireframe
                                    Rectangle {
                                        visible: modelData.topBar === "island"
                                        anchors.top: parent.top
                                        anchors.topMargin: 8
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        width: parent.width * 0.42
                                        height: 12
                                        radius: 6
                                        color: Theme.accent
                                    }
                                    Rectangle {
                                        visible: modelData.topBar === "full" || modelData.topBar === "thin"
                                        anchors.top: parent.top
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        height: modelData.topBar === "thin" ? 8 : 12
                                        color: Qt.alpha(Theme.textIn(QsWindow.window), 0.28)
                                    }
                                    // Bottom dock/taskbar wireframe
                                    Rectangle {
                                        visible: modelData.botBar === "float"
                                        anchors.bottom: parent.bottom
                                        anchors.bottomMargin: 6
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        width: parent.width * 0.48
                                        height: 14
                                        radius: 7
                                        color: Qt.alpha(Theme.accent, 0.72)
                                    }
                                    Rectangle {
                                        visible: modelData.botBar === "full"
                                        anchors.bottom: parent.bottom
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        height: 14
                                        color: Qt.alpha(Theme.accent, 0.72)
                                    }
                                    // Window panes wireframe
                                    RowLayout {
                                        anchors.centerIn: parent
                                        spacing: 8
                                        Rectangle { width: 64; height: 42; radius: 6; color: Qt.alpha(Theme.textIn(QsWindow.window), 0.14); border.width: 1; border.color: Qt.alpha(Theme.textIn(QsWindow.window), 0.18) }
                                        Rectangle { width: 48; height: 42; radius: 6; color: Qt.alpha(Theme.textIn(QsWindow.window), 0.10); border.width: 1; border.color: Qt.alpha(Theme.textIn(QsWindow.window), 0.14) }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text {
                                        text: modelData.icon
                                        font.family: Theme.fontMono
                                        font.pixelSize: 18
                                        color: selected ? Theme.accent : Theme.textIn(QsWindow.window)
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 1
                                        Text {
                                            text: modelData.name
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 14
                                            font.weight: Font.DemiBold
                                            color: Theme.textIn(QsWindow.window)
                                        }
                                        Text {
                                            text: modelData.desc
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            color: Theme.textMutedIn(QsWindow.window)
                                        }
                                    }
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    win.chosenPreset = modelData.id
                                    PresetService.applyPreset(modelData.id)
                                }
                            }
                        }
                    }
                }
            }

            // ── STEP 3: ATRIUM AI ───────────────────────────────────────────
            ColumnLayout {
                anchors.fill: parent
                visible: win.step === 2
                spacing: 14

                Text {
                    text: "Set Up Atrium AI"
                    font.family: Theme.fontFamily
                    font.pixelSize: 22
                    font.weight: Font.Bold
                    color: Theme.textIn(QsWindow.window)
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Repeater {
                        model: [
                            { id: "bonsai", title: "Ternary Bonsai 2 4B", sub: "Fast local + Vision + MTP" },
                            { id: "nanbeige", title: "Nanbeige4.3-3B", sub: "Compact local text model" },
                            { id: "cloud", title: "Cloud AI", sub: "Zero RAM · API or free tier" }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            readonly property bool sel: win.chosenLlm === modelData.id
                            Layout.fillWidth: true
                            implicitHeight: 74
                            radius: 12
                            color: sel ? Qt.alpha(Theme.accent, 0.16) : Theme.cardIn(QsWindow.window)
                            border.width: sel ? 2 : 1
                            border.color: sel ? Theme.accent : Theme.hairline
                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: 2
                                Text { Layout.alignment: Qt.AlignHCenter; text: modelData.title; font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.textIn(QsWindow.window) }
                                Text { Layout.alignment: Qt.AlignHCenter; text: modelData.sub; font.family: Theme.fontFamily; font.pixelSize: 11; color: Theme.textMutedIn(QsWindow.window) }
                            }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.chosenLlm = modelData.id }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: voiceCol.implicitHeight + 24
                    radius: 12
                    color: Theme.cardIn(QsWindow.window)
                    border.width: 1
                    border.color: Theme.hairline

                    ColumnLayout {
                        id: voiceCol
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 10
                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "Voice Speech-to-Text (Moonshine Streaming Medium)"; font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.textIn(QsWindow.window); Layout.fillWidth: true }
                            ToggleSwitch { checked: win.installMoonshine; onToggled: c => win.installMoonshine = c }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "Voice Output (TTS)"; font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.textIn(QsWindow.window); Layout.fillWidth: true }
                            SegmentedControl {
                                options: [{ id: "kokoro", label: "Kokoro (Fast)" }, { id: "zonos3", label: "ZONOS3-Mini" }]
                                current: win.chosenTts
                                onSelected: v => win.chosenTts = v
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    PillButton {
                        text: win.taskBusy ? "Downloading…" : "Apply & Download Now"
                        icon: "󰇚"
                        active: true
                        enabled: !win.taskBusy
                        onClicked: win.applyAiChoice()
                    }
                    Text {
                        Layout.fillWidth: true
                        text: win.taskStatus
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        color: win.taskError ? Theme.indicatorBad : Theme.textMutedIn(QsWindow.window)
                        elide: Text.ElideRight
                    }
                }

                Item { Layout.fillHeight: true }
            }

            // ── STEP 4: WINDOWS & ANDROID ENGINES ───────────────────────────
            ColumnLayout {
                anchors.fill: parent
                visible: win.step === 3
                spacing: 14

                Text {
                    text: "Windows & Android Engines"
                    font.family: Theme.fontFamily
                    font.pixelSize: 22
                    font.weight: Font.Bold
                    color: Theme.textIn(QsWindow.window)
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: vmCol.implicitHeight + 28
                    radius: 14
                    color: Theme.cardIn(QsWindow.window)
                    border.width: 1
                    border.color: Theme.hairline
                    ColumnLayout {
                        id: vmCol
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 8
                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "󰍹"; font.family: Theme.fontMono; font.pixelSize: 22; color: Theme.accent }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text { text: "Tiny11 Windows VM (VirtIO-GPU Venus)"; font.family: Theme.fontFamily; font.pixelSize: 14; font.weight: Font.DemiBold; color: Theme.textIn(QsWindow.window) }
                                Text {
                                    text: win.vmMessage !== "" ? win.vmMessage : (win.tiny11Status.venusSupported ? "Host supports hardware-accelerated VirtIO-GPU Venus" : "Checking host Venus support…")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    color: Theme.textMutedIn(QsWindow.window)
                                }
                            }
                            PillButton {
                                text: win.vmBusy ? "Provisioning…" : (win.tiny11Status.diskReady ? "Verify Assets" : "Auto-Provision")
                                active: !win.tiny11Status.diskReady
                                enabled: !win.vmBusy
                                onClicked: {
                                    win.vmBusy = true
                                    win.vmMessage = "Starting Tiny11 Venus VM provisioning…"
                                    vmSetupProc.running = true
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: wdCol.implicitHeight + 28
                    radius: 14
                    color: Theme.cardIn(QsWindow.window)
                    border.width: 1
                    border.color: Theme.hairline
                    ColumnLayout {
                        id: wdCol
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 8
                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: "󰀲"; font.family: Theme.fontMono; font.pixelSize: 22; color: Theme.indicatorGood }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text { text: "Android Apps & Google Play Store (Waydroid GAPPS)"; font.family: Theme.fontFamily; font.pixelSize: 14; font.weight: Font.DemiBold; color: Theme.textIn(QsWindow.window) }
                                Text {
                                    text: win.waydroidMessage !== "" ? win.waydroidMessage : "Run Android apps & Play Store with Intel ARM translation"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    color: Theme.textMutedIn(QsWindow.window)
                                }
                            }
                            PillButton {
                                text: win.waydroidBusy ? "Checking…" : "Check Status"
                                enabled: !win.waydroidBusy
                                onClicked: {
                                    win.waydroidBusy = true
                                    waydroidProc.running = true
                                }
                            }
                        }
                    }
                }

                Item { Layout.fillHeight: true }
            }

            // ── STEP 6: SUMMARY & READY ─────────────────────────────────────
            ColumnLayout {
                anchors.fill: parent
                visible: win.step === 4
                spacing: 16

                Item { Layout.fillHeight: true }
                Text { Layout.alignment: Qt.AlignHCenter; text: "󰄬"; font.family: Theme.fontMono; font.pixelSize: 48; color: Theme.indicatorGood }
                Text { Layout.alignment: Qt.AlignHCenter; text: "Atrium OS Is Ready"; font.family: Theme.fontFamily; font.pixelSize: 24; font.weight: Font.Bold; color: Theme.textIn(QsWindow.window) }
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: `Preset: ${win.chosenPreset}  ·  Theme: ${win.chosenDark ? "Dark" : "Light"}  ·  Material: ${win.chosenGround}`
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    color: Theme.textMutedIn(QsWindow.window)
                }
                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 10
                    PillButton { text: "Open Settings"; icon: "󰒓"; onClicked: { win.finishOnboarding(); Quickshell.execDetached(["anidos-settings"]) } }
                    PillButton { text: "Open Atrium AI"; icon: "󱚣"; onClicked: { win.finishOnboarding(); Quickshell.execDetached(["qs", "ipc", "call", "assistant", "toggle"]) } }
                    PillButton { text: "Open Store"; icon: "󰏖"; onClicked: { win.finishOnboarding(); Quickshell.execDetached(["qs", "ipc", "call", "store", "toggle"]) } }
                }
                Item { Layout.fillHeight: true }
            }
        }

        // Bottom navigation bar
        RowLayout {
            Layout.fillWidth: true
            PillButton {
                text: "Skip"
                onClicked: win.finishOnboarding()
            }
            Item { Layout.fillWidth: true }
            PillButton {
                visible: win.step > 0
                text: "Back"
                onClicked: win.step = Math.max(0, win.step - 1)
            }
            PillButton {
                active: true
                text: win.step < win.totalSteps - 1 ? "Continue" : "Start Using Atrium OS"
                onClicked: {
                    if (win.step < win.totalSteps - 1)
                        win.step += 1
                    else
                        win.finishOnboarding()
                }
            }
        }
    }
    }
}
