pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import Quickshell

import "../components"
import "../components/ui"
import "../services"
import "../theme"

AppWindowFrame {
    id: root

    component PanelCard: Rectangle {
        id: pcard
        default property alias body: innerBox.data
        Layout.fillWidth: true
        implicitHeight: innerBox.children.length > 0 ? (innerBox.children[0].implicitHeight + 30) : 64
        radius: Theme.radiusLarge
        color: Theme.cardIn(QsWindow.window)
        border.width: 1
        border.color: Theme.cardBorderIn(QsWindow.window)
        clip: true
        Item {
            id: innerBox
            anchors.fill: parent
            anchors.margins: 15
        }
    }

    title: "Atrium AI"
    implicitWidth: 960
    implicitHeight: 660

    function openOnTab(tab: string): void {
        const valid = ["chat", "models", "voices", "wakeword", "memory", "bridges", "settings"]
        if (valid.indexOf(tab) !== -1)
            HermesService.activeTab = tab
        _refreshTabData(HermesService.activeTab)
        root.open()
    }

    function _refreshTabData(tab: string): void {
        if (tab === "models") {
            HermesService.refreshModels()
            HermesService.refreshHardware()
            HermesService.refreshProviders()
            HermesService.searchHf("llm", "")
            HermesService.refreshServerLog()
        } else if (tab === "voices") {
            HermesService.refreshVoices()
            HermesService.refreshProviders()
            HermesService.refreshBuiltinSpeakers()
            HermesService.searchHf("tts", "")
        } else if (tab === "wakeword") {
            HermesService.previewWakewordTokens(HermesService.wakewordPhrase)
        } else if (tab === "memory") {
            HermesService.refreshMemory()
        } else if (tab === "bridges") {
            HermesService.refreshBridges()
        }
    }

    onShownChanged: {
        HermesService.windowOpen = shown
        if (shown) {
            HermesService.ensureDaemon()
            HermesService.refreshAll()
            _refreshTabData(HermesService.activeTab)
        }
        // Always-on daemon & tray stay alive in background when window closes!
    }

    contentComponent: Component {
        Item {
            id: page
            anchors.fill: parent
            focus: true

            property string selectedModelPath: HermesService.activeModelPath
            property string selectedMmprojPath: HermesService.activeMmprojPath
            property string selectedLoraPath: HermesService.activeLoraPath
            property real selectedLoraScale: HermesService.activeLoraScale
            property bool loraDisableThinking: true
            readonly property bool selectedLoraAbliterated: {
                const lp = (page.selectedLoraPath || "").toLowerCase()
                if (!lp) return false
                const hit = (HermesService.loraModels || []).find(m => m.path === page.selectedLoraPath)
                if (hit && hit.is_abliterated) return true
                return lp.indexOf("uncensored") !== -1 || lp.indexOf("abliterat") !== -1 || lp.indexOf("heretic") !== -1
            }
            property string selectedEngine: HermesService.llmEngine
            property string selectedBackend: HermesService.llmBackend
            property bool selectedUseMtp: HermesService.llmUseMtp
            property string selectedKvCache: HermesService.kvCacheType
            property int selectedCtx: HermesService.ctxSize
            property string benchBackend: (HermesService.llmBackend && HermesService.llmBackend !== "auto") ? HermesService.llmBackend : "vulkan"
            property bool showOrchestratorConfig: false
            property string orchSubagentModeDraft: (HermesService.orchestratorConfig && HermesService.orchestratorConfig.subagent_mode) ? HermesService.orchestratorConfig.subagent_mode : "api"
            property string orchApiProviderDraft: (HermesService.orchestratorConfig && HermesService.orchestratorConfig.subagent_api_provider) ? HermesService.orchestratorConfig.subagent_api_provider : ""
            property string orchApiModelDraft: (HermesService.orchestratorConfig && HermesService.orchestratorConfig.subagent_api_model) ? HermesService.orchestratorConfig.subagent_api_model : ""
            property string orchLocalModelDraft: (HermesService.orchestratorConfig && HermesService.orchestratorConfig.subagent_local_model_path) ? HermesService.orchestratorConfig.subagent_local_model_path : ""
            property int orchMaxSubDraft: HermesService.maxSubagents || 3
            property bool llmApiMode: !HermesService.llmIsLocal
            property bool sttApiMode: (HermesService.sttProvider || "").indexOf("sherpa_") !== 0
            property bool ttsApiMode: ["supertonic", "kokoro", "piper_sherpa", "omnivoice", "zonos3", "pocket", "piper", "neutts"].indexOf(HermesService.ttsProvider || "supertonic") === -1
            property string fbProviderDraft: "groq"
            property string fbModelDraft: "llama-3.3-70b-versatile"
            property string fbBaseUrlDraft: "https://api.groq.com/openai/v1"
            property string fbApiKeyDraft: ""
            property bool fbShowKey: false
            property bool showFallbackPanel: false
            property string llmProviderDraft: ((HermesService.providersData.active_llm || {}).id && (HermesService.providersData.active_llm || {}).id !== "local") ? HermesService.providersData.active_llm.id : "openai-api"
            property string llmModelDraft: (HermesService.providersData.active_llm || {}).model || ""
            property string llmBaseUrlDraft: (HermesService.providersData.active_llm || {}).base_url || ""
            property string llmApiKeyDraft: ""
            property bool llmShowKey: false
            property string sttCloudDraft: "groq"
            property string sttApiKeyDraft: ""
            property bool sttShowKey: false
            property string ttsCloudDraft: "openai"
            property string ttsVoiceDraft: "nova"
            property string ttsApiKeyDraft: ""
            property bool ttsShowKey: false
            property string wakePhraseDraft: HermesService.wakewordPhrase
            property real wakeSensDraft: HermesService.wakewordSensitivity

            Component.onCompleted: {
                if (page.selectedModelPath)
                    HermesService.estimateVram(page.selectedModelPath, page.selectedCtx, page.selectedMmprojPath, page.selectedKvCache, page.selectedUseMtp, page.selectedLoraPath)
            }

            property string hfKindDraft: "llm"
            property string hfQueryDraft: ""
            property bool hfWithMmproj: true
            property bool hfWithMtp: false
            property bool showHfLlmHub: false
            property bool showBenchmarkPanel: false
            property bool showSttHf: false
            property bool showTtsHf: false
            property string sttHfQuery: ""
            property string ttsHfQuery: ""

            property string newMemEntry: ""
            property string newUserEntry: ""
            property string soulDraft: ""

            property string tgTokenDraft: ""
            property string tgUsersDraft: ""
            property bool tgEnabledDraft: false
            property bool tgAllowAllDraft: false
            property string dcTokenDraft: ""
            property string dcUsersDraft: ""
            property bool dcEnabledDraft: false
            property bool dcAllowAllDraft: false
            property string slackTokenDraft: ""
            property bool slackEnabledDraft: false

            Timer {
                id: vramDebounce
                interval: 180
                repeat: false
                onTriggered: HermesService.estimateVram(page.selectedModelPath, page.selectedCtx, page.selectedMmprojPath, page.selectedKvCache, page.selectedUseMtp, page.selectedLoraPath)
            }

            Connections {
                target: HermesService
                function onActiveModelPathChanged(): void {
                    page.selectedModelPath = HermesService.activeModelPath
                    vramDebounce.restart()
                }
                function onActiveMmprojPathChanged(): void {
                    page.selectedMmprojPath = HermesService.activeMmprojPath
                    vramDebounce.restart()
                }
                function onActiveLoraPathChanged(): void {
                    page.selectedLoraPath = HermesService.activeLoraPath
                    vramDebounce.restart()
                }
                function onActiveLoraScaleChanged(): void {
                    page.selectedLoraScale = HermesService.activeLoraScale
                }
                function onLoraImported(loraPath: string): void {
                    page.selectedLoraPath = loraPath
                    vramDebounce.restart()
                }
                function onLlmBackendChanged(): void {
                    page.selectedBackend = HermesService.llmBackend
                    if (HermesService.llmBackend && HermesService.llmBackend !== "auto")
                        page.benchBackend = HermesService.llmBackend
                }
                function onLlmEngineChanged(): void {
                    page.selectedEngine = HermesService.llmEngine
                    if (page.selectedEngine === "vllm-cpp" && ["auto", "sycl", "cuda", "rocm"].indexOf(page.selectedBackend) !== -1)
                        page.selectedBackend = "vulkan"
                    if (page.selectedEngine === "vllm-cpp" && ["auto", "bfloat16", "fp8", "fp8_e4m3"].indexOf(page.selectedKvCache) === -1)
                        page.selectedKvCache = "auto"
                }
                function onOrchestratorConfigChanged(): void {
                    const oc = HermesService.orchestratorConfig || {}
                    page.orchSubagentModeDraft = oc.subagent_mode || "api"
                    page.orchApiProviderDraft = oc.subagent_api_provider || ""
                    page.orchApiModelDraft = oc.subagent_api_model || ""
                    page.orchLocalModelDraft = oc.subagent_local_model_path || ""
                    page.orchMaxSubDraft = oc.max_subagents || HermesService.maxSubagents || 3
                }
                function onLlmUseMtpChanged(): void {
                    page.selectedUseMtp = HermesService.llmUseMtp
                    vramDebounce.restart()
                }
                function onKvCacheTypeChanged(): void {
                    page.selectedKvCache = HermesService.kvCacheType
                    vramDebounce.restart()
                }
                function onCtxSizeChanged(): void {
                    page.selectedCtx = HermesService.ctxSize
                    vramDebounce.restart()
                }
                function onWakewordPhraseChanged(): void { page.wakePhraseDraft = HermesService.wakewordPhrase }
                function onWakewordSensitivityChanged(): void { page.wakeSensDraft = HermesService.wakewordSensitivity }
                function onLastTranscriptChanged(): void {
                    if (HermesService.lastTranscript) {
                        const cur = chatInput.text.trim()
                        chatInput.text = cur ? (cur + " " + HermesService.lastTranscript) : HermesService.lastTranscript
                    }
                }
                function onMemoryDataChanged(): void {
                    page.soulDraft = HermesService.memoryData.soul_text || ""
                }
                function onBridgesDataChanged(): void {
                    const b = HermesService.bridgesData || {}
                    if (b.telegram) {
                        page.tgEnabledDraft = !!b.telegram.enabled
                        page.tgUsersDraft = b.telegram.allowed_users || ""
                        page.tgAllowAllDraft = !!b.telegram.allow_all
                    }
                    if (b.discord) {
                        page.dcEnabledDraft = !!b.discord.enabled
                        page.dcUsersDraft = b.discord.allowed_users || ""
                        page.dcAllowAllDraft = !!b.discord.allow_all
                    }
                    if (b.slack) {
                        page.slackEnabledDraft = !!b.slack.enabled
                    }
                }
                function onProvidersDataChanged(): void {
                    const p = HermesService.providersData || {}
                    if (p.active_llm) {
                        page.llmApiMode = !p.active_llm.is_local
                        if (p.active_llm.id && p.active_llm.id !== "local") {
                            page.llmProviderDraft = p.active_llm.id
                            page.llmModelDraft = p.active_llm.model || ""
                            page.llmBaseUrlDraft = p.active_llm.base_url || ""
                        }
                    }
                    const sttCat = p.stt_catalog || []
                    if (p.active_stt) {
                        const isCloudStt = sttCat.some(x => x.id === p.active_stt)
                        page.sttApiMode = isCloudStt
                        if (isCloudStt)
                            page.sttCloudDraft = p.active_stt
                    }
                    const ttsCat = p.tts_catalog || []
                    if (p.active_tts) {
                        const isCloudTts = ttsCat.some(x => x.id === p.active_tts)
                        page.ttsApiMode = isCloudTts
                        if (isCloudTts) {
                            page.ttsCloudDraft = p.active_tts
                            if (p.tts_voices && p.tts_voices[p.active_tts])
                                page.ttsVoiceDraft = p.tts_voices[p.active_tts]
                        }
                    }
                }
            }

            FileDialog {
                id: imageAttachDialog
                title: "Attach Image for Multimodal Vision"
                nameFilters: ["Images (*.png *.jpg *.jpeg *.webp *.bmp)", "All Files (*)"]
                onAccepted: {
                    const url = String(imageAttachDialog.selectedFile)
                    HermesService.attachedImagePath = url.startsWith("file://") ? url.slice(7) : url
                }
            }

            FileDialog {
                id: voiceImportDialog
                title: "Import Reference Voice for Zero-Shot Cloning"
                nameFilters: ["Audio Files (*.wav *.mp3 *.ogg *.flac *.m4a)", "All Files (*)"]
                onAccepted: {
                    const url = String(voiceImportDialog.selectedFile)
                    const path = url.startsWith("file://") ? url.slice(7) : url
                    HermesService.importVoiceFile(path, cloneNameField.text.trim(), cloneScriptField.text.trim())
                    cloneNameField.text = ""
                }
            }

            RowLayout {
                id: mainSplit
                anchors.fill: parent
                spacing: 0
                readonly property bool narrow: mainSplit.width < 760
                property bool drawerOpen: false
                onNarrowChanged: { if (!narrow) drawerOpen = false }

                // ── LEFT SIDEBAR ────────────────────────────────────────────
                Rectangle {
                    visible: !mainSplit.narrow || mainSplit.drawerOpen
                    Layout.preferredWidth: mainSplit.narrow ? mainSplit.width : Math.min(220, Math.max(180, root.width * 0.21))
                    Layout.fillHeight: true
                    color: Theme.sidebarIn(QsWindow.window)

                    Rectangle {
                        visible: !mainSplit.narrow
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.right: parent.right
                        width: 1
                        color: Theme.cardBorderIn(QsWindow.window)
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 9

                        RowLayout {
                            Layout.fillWidth: true
                            visible: mainSplit.narrow
                            PillButton {
                                text: "Back to Content"
                                icon: "󰁍"
                                implicitHeight: 28
                                onClicked: mainSplit.drawerOpen = false
                            }
                            Item { Layout.fillWidth: true }
                        }

                        // Brand Header
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            Rectangle {
                                width: 38
                                height: 38
                                radius: 11
                                gradient: Gradient {
                                    orientation: Gradient.Vertical
                                    GradientStop { position: 0.0; color: "#a855f7" }
                                    GradientStop { position: 0.5; color: "#6366f1" }
                                    GradientStop { position: 1.0; color: "#38bdf8" }
                                }
                                Text {
                                    anchors.centerIn: parent
                                    text: "✦"
                                    font.pixelSize: 19
                                    font.weight: Font.Bold
                                    color: "#ffffff"
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Text {
                                    text: "Atrium AI"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 16
                                    font.weight: Font.Bold
                                    color: Theme.text
                                }
                                Text {
                                    text: "Atrium OS"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    color: Theme.textMuted
                                }
                            }
                        }

                        // Live LLM Power / Offload Card (borderless tonal surface)
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: llmStatusCol.implicitHeight + 16
                            radius: Theme.radiusMedium
                            color: Qt.alpha(HermesService.llmRunning ? Theme.indicatorGood : Theme.textMuted, 0.11)

                            ColumnLayout {
                                id: llmStatusCol
                                anchors.fill: parent
                                anchors.margins: 9
                                spacing: 5

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Rectangle {
                                        width: 8; height: 8; radius: 4
                                        color: HermesService.llmBusy ? Theme.indicatorWarn
                                            : (HermesService.llmRunning ? Theme.indicatorGood : Theme.indicatorDim)
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: HermesService.llmBusy ? "Switching..."
                                            : (!HermesService.llmIsLocal ? ("Cloud API · " + HermesService.llmProvider.toUpperCase())
                                            : (HermesService.llmRunning
                                                ? ("Model Loaded" + (HermesService.llmRssMb > 0 ? (" · " + HermesService.llmRssMb + " MB") : ""))
                                                : "Model Offloaded"))
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                        color: Theme.text
                                        elide: Text.ElideRight
                                    }
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: HermesService.llmAlias + (!HermesService.llmIsLocal ? " · API" : (" · " + (HermesService.activeEngine === "vllm-cpp" ? "vllm.cpp" : HermesService.llmBackend.toUpperCase())))
                                    font.family: Theme.fontMono
                                    font.pixelSize: 10
                                    color: Theme.textMuted
                                    elide: Text.ElideMiddle
                                }
                                PillButton {
                                    Layout.fillWidth: true
                                    implicitHeight: 28
                                    icon: !HermesService.llmIsLocal ? "󰣇" : (HermesService.llmRunning ? "󰐥" : "󰐊")
                                    text: !HermesService.llmIsLocal ? "Switch to Local LLM" : (HermesService.llmRunning ? "Offload LLM" : "Load Local LLM")
                                    active: !HermesService.llmRunning || !HermesService.llmIsLocal
                                    enabled: !HermesService.llmBusy
                                    onClicked: !HermesService.llmIsLocal
                                        ? HermesService.saveProviderConfig({ llm: { id: "local" } }, "Switched back to Local Offline LLM")
                                        : (HermesService.llmRunning ? HermesService.offloadLlm() : HermesService.startLlm())
                                }
                            }
                        }

                        // New Chat CTA (Gemini-style)
                        PillButton {
                            Layout.fillWidth: true
                            implicitHeight: 34
                            icon: "󰐕"
                            text: "New Chat"
                            active: true
                            onClicked: {
                                HermesService.newChat()
                                HermesService.activeTab = "chat"
                                mainSplit.drawerOpen = false
                            }
                        }

                        // Scrollable Recent Chats History List
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 4
                            visible: (HermesService.recentSessions || []).length > 0

                            Text {
                                text: "Recent"
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                                color: Theme.textMuted
                                leftPadding: 6
                                topPadding: 4
                            }

                            ListView {
                                id: historyList
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                spacing: 2
                                model: HermesService.recentSessions || []

                                delegate: Rectangle {
                                    id: hRow
                                    required property var modelData
                                    readonly property bool isActive: HermesService.activeSessionId === (modelData.id || "")
                                    width: historyList.width
                                    height: 30
                                    radius: Theme.radiusSmall
                                    color: isActive ? Qt.alpha(Theme.accent, 0.16)
                                        : (hHover.hovered ? Theme.cardElevatedIn(QsWindow.window) : "transparent")

                                    HoverHandler { id: hHover }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 8
                                        anchors.rightMargin: 6
                                        spacing: 4

                                        Text {
                                            Layout.fillWidth: true
                                            text: hRow.modelData.title || "Untitled chat"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            color: hRow.isActive ? Theme.accent : Theme.text
                                            elide: Text.ElideRight

                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    HermesService.loadSession(hRow.modelData.id)
                                                    mainSplit.drawerOpen = false
                                                }
                                            }
                                        }

                                        Text {
                                            visible: hHover.hovered
                                            text: "×"
                                            font.pixelSize: 14
                                            color: Theme.textMuted
                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: HermesService.deleteSession(hRow.modelData.id)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Sidebar Nav (Consolidated cleanly into 4 workspaces)
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4

                            Repeater {
                                model: [
                                    { id: "chat",     label: "Chat & Tutor",      icon: "󰭹", badge: "" },
                                    { id: "models",   label: "Models & Portals",  icon: "󰘚", badge: HermesService.hfBusy ? "DL" : (HermesService.llmRunning ? "ON" : "OFF") },
                                    { id: "voices",   label: "Voice Studio",      icon: "󰔊", badge: HermesService.wakewordEnabled ? "WAKE" : (HermesService.activeVoiceRef ? "CLONE" : HermesService.ttsProvider.toUpperCase().slice(0, 5)) },
                                    { id: "settings", label: "Memory & Settings", icon: "󰒓", badge: HermesService.gatewayState === "active" ? "LIVE" : "" }
                                ]

                                Rectangle {
                                    id: navRow
                                    required property var modelData
                                    readonly property bool selected: HermesService.activeTab === modelData.id
                                        || (modelData.id === "voices" && HermesService.activeTab === "wakeword")
                                        || (modelData.id === "settings" && (HermesService.activeTab === "memory" || HermesService.activeTab === "bridges"))

                                    Layout.fillWidth: true
                                    height: 38
                                    radius: Theme.radiusMedium
                                    color: selected ? Qt.alpha(Theme.accent, 0.16)
                                        : (navHover.hovered ? Theme.cardElevatedIn(QsWindow.window) : "transparent")

                                    Behavior on color { ColorAnimation { duration: Theme.durationFast } }

                                    Rectangle {
                                        visible: navRow.selected
                                        anchors.left: parent.left
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 3
                                        height: 18
                                        radius: 2
                                        color: Theme.accent
                                    }

                                    HoverHandler { id: navHover }
                                    TapHandler {
                                        onTapped: {
                                            HermesService.activeTab = navRow.modelData.id
                                            root._refreshTabData(navRow.modelData.id)
                                            mainSplit.drawerOpen = false
                                        }
                                    }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 10
                                        spacing: 8
                                        Text {
                                            text: navRow.modelData.icon
                                            font.family: Theme.fontMono
                                            font.pixelSize: 15
                                            color: navRow.selected ? Theme.accent : Theme.textMuted
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            text: navRow.modelData.label
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 13
                                            font.weight: navRow.selected ? Font.DemiBold : Font.Normal
                                            color: navRow.selected ? Theme.text : Theme.textMuted
                                        }
                                        Rectangle {
                                            visible: navRow.modelData.badge !== ""
                                            radius: 6
                                            color: Qt.alpha(Theme.accent, 0.18)
                                            implicitWidth: bTxt.implicitWidth + 10
                                            implicitHeight: 18
                                            Text {
                                                id: bTxt
                                                anchors.centerIn: parent
                                                text: navRow.modelData.badge
                                                font.family: Theme.fontMono
                                                font.pixelSize: 9
                                                font.weight: Font.Bold
                                                color: Theme.accent
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Item { Layout.fillHeight: true }

                        // Daemon + Always-On Tray Pill
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: trayRow.implicitHeight + 12
                            radius: Theme.radiusMedium
                            color: Theme.cardIn(QsWindow.window)
                            border.width: 1
                            border.color: Theme.cardBorderIn(QsWindow.window)
                            RowLayout {
                                id: trayRow
                                anchors.fill: parent
                                anchors.margins: 8
                                spacing: 6
                                Rectangle {
                                    width: 7; height: 7; radius: 3.5
                                    color: HermesService.daemonRunning ? Theme.green : Theme.yellow
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: HermesService.daemonRunning
                                        ? ("Tray Live • " + HermesService.daemonPhase)
                                        : "Starting background service..."
                                    font.family: Theme.fontMono
                                    font.pixelSize: 10
                                    color: Theme.textMuted
                                    elide: Text.ElideRight
                                }
                                Text {
                                    visible: HermesService.daemonPhase === "speaking"
                                    text: "Stop"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    color: Theme.red
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: HermesService.stopSpeaking()
                                    }
                                }
                            }
                        }

                        // Hide to Tray Footer (keeps wakeword active)
                        PillButton {
                            Layout.fillWidth: true
                            implicitHeight: 30
                            icon: "󰅖"
                            text: SettingsService.assistantCloseToTray ? "Minimize to Tray" : "Close Window"
                            onClicked: root.close()
                        }
                    }
                }

                // ── MAIN CONTENT AREA ───────────────────────────────────────
                ColumnLayout {
                    visible: !(mainSplit.narrow && mainSplit.drawerOpen)
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 0

                    AnidCompactBar {
                        visible: mainSplit.narrow
                        leading: PillButton {
                            icon: "󰍜"
                            text: "Atrium AI"
                            implicitHeight: 28
                            onClicked: mainSplit.drawerOpen = true
                        }
                        Text {
                            text: HermesService.llmRunning ? "Model Ready" : (HermesService.llmIsLocal ? "Offloaded" : HermesService.llmProvider.toUpperCase())
                            font.family: Theme.fontMono
                            font.pixelSize: 10
                            color: HermesService.llmRunning ? Theme.indicatorGood : Theme.textMuted
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                    // Status notice toast
                    Rectangle {
                        visible: HermesService.statusNotice !== ""
                        z: 40
                        anchors.top: parent.top
                        anchors.right: parent.right
                        anchors.margins: 14
                        radius: Theme.radiusLarge
                        color: Theme.cardElevatedIn(QsWindow.window)
                        border.width: 1
                        border.color: Theme.cardBorderIn(QsWindow.window)
                        implicitWidth: Math.min(460, noticeTxt.implicitWidth + 28)
                        implicitHeight: 34
                        Text {
                            id: noticeTxt
                            anchors.centerIn: parent
                            width: parent.width - 20
                            text: HermesService.statusNotice
                            elide: Text.ElideRight
                            color: Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                        }
                        Timer {
                            running: HermesService.statusNotice !== ""
                            interval: 4200
                            onTriggered: HermesService.statusNotice = ""
                        }
                    }

                    // ══ TAB 1: CHAT ═════════════════════════════════════════
                    ColumnLayout {
                        visible: HermesService.activeTab === "chat"
                        anchors.fill: parent
                        anchors.margins: 16
                        spacing: 10

                        // Chat Toolbar (wraps cleanly at any window width)
                        Flow {
                            Layout.fillWidth: true
                            spacing: 6

                            Repeater {
                                model: [
                                    { id: "fast", label: "Fast", icon: "󰓅" },
                                    { id: "agent", label: "Agent", icon: "󰖌" },
                                    { id: "orchestrator", label: "Orchestrator (" + HermesService.maxSubagents + ")", icon: "󰙅" }
                                ]
                                delegate: PillButton {
                                    required property var modelData
                                    implicitHeight: 30
                                    icon: modelData.icon
                                    text: modelData.label
                                    active: HermesService.chatMode === modelData.id
                                    onClicked: {
                                        HermesService.chatMode = modelData.id
                                        if (modelData.id === "orchestrator" && !page.showOrchestratorConfig)
                                            page.showOrchestratorConfig = true
                                    }
                                }
                            }
                            PillButton {
                                visible: HermesService.chatMode === "orchestrator"
                                implicitHeight: 30
                                icon: "󰒓"
                                text: page.showOrchestratorConfig ? "Hide Swarm" : "Swarm Setup"
                                active: page.showOrchestratorConfig
                                onClicked: page.showOrchestratorConfig = !page.showOrchestratorConfig
                            }
                            PillButton {
                                implicitHeight: 30
                                icon: "󰕾"
                                text: HermesService.autoSpeakReplies ? "Auto TTS: ON" : "Auto TTS: OFF"
                                active: HermesService.autoSpeakReplies
                                onClicked: {
                                    HermesService.autoSpeakReplies = !HermesService.autoSpeakReplies
                                    SettingsService.set("assistantAutoSpeak", HermesService.autoSpeakReplies)
                                }
                            }
                            PillButton {
                                implicitHeight: 30
                                icon: "󰋔"
                                text: SettingsService.islandAiWidget ? "Island: ON" : "Island: OFF"
                                active: SettingsService.islandAiWidget
                                onClicked: SettingsService.set("islandAiWidget", !SettingsService.islandAiWidget)
                            }
                            PillButton {
                                implicitHeight: 30
                                icon: "󰧑"
                                readonly property bool thinkActive: HermesService.showThinking || HermesService.reasoningEffort !== "low"
                                text: thinkActive ? "Think: ON" : "Think: OFF"
                                active: thinkActive
                                onClicked: {
                                    const nextThink = !thinkActive
                                    HermesService.updateConfig({
                                        show_thinking: nextThink,
                                        reasoning_effort: nextThink ? "medium" : "low"
                                    })
                                }
                            }
                            PillButton {
                                implicitHeight: 30
                                icon: "󰓅"
                                text: HermesService.verbose ? "Verbose" : "Concise"
                                active: HermesService.verbose
                                onClicked: HermesService.updateConfig({ verbose: !HermesService.verbose })
                            }
                            PillButton {
                                implicitHeight: 30
                                icon: "󰄀"
                                text: "Screen"
                                onClicked: HermesService.captureScreenAttachment()
                            }
                            PillButton {
                                implicitHeight: 30
                                icon: "󰋩"
                                text: "Image"
                                onClicked: imageAttachDialog.open()
                            }
                            PillButton {
                                implicitHeight: 30
                                icon: "󰐕"
                                text: "New"
                                onClicked: HermesService.newChat()
                            }
                        }

                        // Collapsible Orchestrator Mode Subagent Setup Bar
                        PanelCard {
                            visible: HermesService.chatMode === "orchestrator" && page.showOrchestratorConfig
                            Layout.fillWidth: true
                            ColumnLayout {
                                width: parent.width; spacing: 8
                                RowLayout {
                                    Layout.fillWidth: true; spacing: 8
                                    Text {
                                        text: "Orchestrator Swarm Setup"
                                        font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.Bold; color: Theme.text
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: "Subagents inherit all tools · .json ledger tracks progress · last finisher reports back"
                                        font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.textMuted; elide: Text.ElideRight
                                    }
                                }
                                Flow {
                                    Layout.fillWidth: true; spacing: 6
                                    Text { text: "Workers:"; font.pixelSize: 11; color: Theme.textMuted; height: 26; verticalAlignment: Text.AlignVCenter }
                                    PillButton {
                                        implicitHeight: 26; text: "Cloud API"
                                        active: page.orchSubagentModeDraft === "api"
                                        onClicked: {
                                            page.orchSubagentModeDraft = "api"
                                            HermesService.saveOrchestratorConfig({ subagent_mode: "api" }, "Orchestrator subagents set to Cloud API")
                                        }
                                    }
                                    PillButton {
                                        implicitHeight: 26; text: "Local (vllm.cpp)"
                                        active: page.orchSubagentModeDraft === "local_vllm"
                                        onClicked: {
                                            page.orchSubagentModeDraft = "local_vllm"
                                            HermesService.saveOrchestratorConfig({ subagent_mode: "local_vllm" }, "Orchestrator subagents set to Local vllm.cpp")
                                        }
                                    }
                                    Text { text: "Max Subagents:"; font.pixelSize: 11; color: Theme.textMuted; height: 26; verticalAlignment: Text.AlignVCenter }
                                    Repeater {
                                        model: [1, 2, 3, 4, 6]
                                        delegate: PillButton {
                                            required property int modelData
                                            implicitHeight: 26; text: String(modelData)
                                            active: (HermesService.maxSubagents || 3) === modelData
                                            onClicked: HermesService.updateConfig({ max_subagents: modelData })
                                        }
                                    }
                                }
                                // Cloud API subagent options
                                ColumnLayout {
                                    visible: page.orchSubagentModeDraft === "api"
                                    Layout.fillWidth: true; spacing: 6
                                    Flow {
                                        Layout.fillWidth: true; spacing: 6
                                        PillButton {
                                            implicitHeight: 24; text: "Same as Orchestrator"
                                            active: page.orchApiProviderDraft === ""
                                            onClicked: {
                                                page.orchApiProviderDraft = ""
                                                page.orchApiModelDraft = ""
                                                HermesService.saveOrchestratorConfig({ subagent_api_provider: "", subagent_api_model: "" }, "Subagents inherit Orchestrator API model")
                                            }
                                        }
                                        Repeater {
                                            model: ["groq", "openrouter", "openai-api", "anthropic", "gemini"]
                                            delegate: PillButton {
                                                required property string modelData
                                                implicitHeight: 24; text: modelData.toUpperCase()
                                                active: page.orchApiProviderDraft === modelData
                                                onClicked: {
                                                    page.orchApiProviderDraft = modelData
                                                    HermesService.saveOrchestratorConfig({ subagent_api_provider: modelData }, "Subagent API provider: " + modelData.toUpperCase())
                                                }
                                            }
                                        }
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 6
                                        TextField {
                                            Layout.fillWidth: true; implicitHeight: 26
                                            placeholderText: "Optional worker model ID (leave blank to inherit)"
                                            text: page.orchApiModelDraft
                                            onTextChanged: page.orchApiModelDraft = text
                                            color: Theme.text; font.family: Theme.fontMono; font.pixelSize: 11
                                            background: Rectangle { radius: 6; color: Theme.cardElevatedIn(QsWindow.window); border.color: Theme.cardBorderIn(QsWindow.window); border.width: 1 }
                                        }
                                        PillButton {
                                            implicitHeight: 26; text: "Apply"
                                            active: true
                                            onClicked: HermesService.saveOrchestratorConfig({
                                                subagent_mode: "api",
                                                subagent_api_provider: page.orchApiProviderDraft,
                                                subagent_api_model: page.orchApiModelDraft.trim()
                                            })
                                        }
                                    }
                                }
                                // Local vllm.cpp subagent options (non-ternary GGUF only)
                                ColumnLayout {
                                    id: orchLocalCol
                                    visible: page.orchSubagentModeDraft === "local_vllm"
                                    Layout.fillWidth: true; spacing: 6
                                    readonly property var nonTernaryLlms: (HermesService.llmModels || []).filter(m => !m.is_ternary)
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Text {
                                            text: HermesService.vllmInfo.ready
                                                ? ("vllm.cpp ready (" + (HermesService.vllmInfo.version || "installed") + ") · Requires non-ternary GGUF:")
                                                : "vllm.cpp binary missing — click Install to build/enable local vllm.cpp:"
                                            font.family: Theme.fontMono; font.pixelSize: 10
                                            color: HermesService.vllmInfo.ready ? Theme.green : Theme.yellow
                                        }
                                        PillButton {
                                            visible: !HermesService.vllmInfo.ready
                                            implicitHeight: 24
                                            text: HermesService.vllmInstallBusy ? "Installing..." : "Install vllm.cpp"
                                            enabled: !HermesService.vllmInstallBusy
                                            onClicked: HermesService.installVllmRuntime("vulkan")
                                        }
                                    }
                                    Flow {
                                        Layout.fillWidth: true; spacing: 6
                                        Repeater {
                                            model: orchLocalCol.nonTernaryLlms
                                            delegate: PillButton {
                                                required property var modelData
                                                implicitHeight: 24
                                                text: modelData.name + " [" + (modelData.quant || "GGUF") + "]"
                                                active: page.orchLocalModelDraft === modelData.path
                                                onClicked: {
                                                    page.orchLocalModelDraft = modelData.path
                                                    HermesService.saveOrchestratorConfig({
                                                        subagent_mode: "local_vllm",
                                                        subagent_local_model_path: modelData.path,
                                                        subagent_local_mmproj_path: modelData.suggested_mmproj || ""
                                                    }, "vllm.cpp worker model: " + modelData.name)
                                                }
                                            }
                                        }
                                        PillButton {
                                            visible: orchLocalCol.nonTernaryLlms.length === 0
                                            implicitHeight: 24
                                            text: HermesService.hfBusy ? "Downloading..." : "Download Qwen3.5-9B UD-IQ2_M (vllm.cpp)"
                                            enabled: !HermesService.hfBusy
                                            onClicked: HermesService.installHfLlm("unsloth/Qwen3.5-9B-GGUF", "Qwen3.5-9B-UD-IQ2_M.gguf", false, false)
                                        }
                                    }
                                }
                            }
                        }

                        // Attached preview + live verbose telemetry strip
                        RowLayout {
                            Layout.fillWidth: true
                            visible: HermesService.attachedImagePath !== "" || (HermesService.verbose && (HermesService.chatBusy || HermesService.liveTokPerSec > 0))
                            spacing: 10
                            Rectangle {
                                visible: HermesService.attachedImagePath !== ""
                                radius: 8; color: Qt.alpha(Theme.accent, 0.14); border.color: Theme.accent; border.width: 1
                                implicitHeight: 28; implicitWidth: attLbl.implicitWidth + 32
                                Text {
                                    id: attLbl
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: parent.left; anchors.leftMargin: 10
                                    text: "Image: " + HermesService.attachedImagePath.split("/").pop()
                                    color: Theme.text; font.pixelSize: 11
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter; anchors.right: parent.right; anchors.rightMargin: 8
                                    text: "✕"; color: Theme.red; font.pixelSize: 12
                                    MouseArea { anchors.fill: parent; onClicked: HermesService.attachedImagePath = "" }
                                }
                            }
                            Text {
                                visible: HermesService.verbose && (HermesService.chatBusy || HermesService.liveTokPerSec > 0)
                                text: (HermesService.chatStatusText ? HermesService.chatStatusText + " · " : "")
                                    + HermesService.liveTokPerSec.toFixed(1) + " tok/s · "
                                    + HermesService.liveGenTokens + " tok · " + HermesService.liveElapsedSec.toFixed(1) + "s"
                                color: Theme.accent
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                            }
                            Item { Layout.fillWidth: true }
                        }

                        // Messages Area
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: Theme.radiusLarge
                            color: Theme.cardIn(QsWindow.window)
                            border.width: 1
                            border.color: Theme.cardBorderIn(QsWindow.window)
                            clip: true

                            Column {
                                anchors.centerIn: parent
                                width: 460
                                spacing: 8
                                visible: HermesService.chatMessages.length === 0

                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: "✦"
                                    font.pixelSize: 40
                                    color: Theme.accent
                                }
                                Text {
                                    width: parent.width; horizontalAlignment: Text.AlignHCenter
                                    text: "Hello, how can I help?"
                                    font.family: Theme.fontFamily; font.pixelSize: 17; font.weight: Font.Bold; color: Theme.text
                                }
                                Text {
                                    width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
                                    text: "Local vision, fast OS control, live voice, and persistent chat history."
                                    font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.textMuted
                                }
                                Flow {
                                    width: parent.width
                                    spacing: 8
                                    Repeater {
                                        model: [
                                            "Summarize what's on my screen",
                                            "Optimize my battery life right now",
                                            "Add a reminder for tomorrow at 9am",
                                            "Play chill music on Spotify"
                                        ]
                                        delegate: Rectangle {
                                            required property string modelData
                                            radius: Theme.radiusLarge
                                            color: chipHover.hovered ? Qt.alpha(Theme.accent, 0.16) : Theme.cardElevatedIn(QsWindow.window)
                                            border.width: 1
                                            border.color: chipHover.hovered ? Theme.accent : Theme.cardBorderIn(QsWindow.window)
                                            implicitWidth: chipLbl.implicitWidth + 24
                                            implicitHeight: 32
                                            HoverHandler { id: chipHover }
                                            Text {
                                                id: chipLbl
                                                anchors.centerIn: parent
                                                text: modelData
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 11
                                                color: Theme.text
                                            }
                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: HermesService.sendMessage(modelData)
                                            }
                                        }
                                    }
                                }
                            }

                            ListView {
                                id: chatList
                                anchors.fill: parent
                                anchors.margins: 14
                                spacing: 12
                                model: HermesService.chatMessages
                                clip: true
                                onCountChanged: Qt.callLater(() => chatList.positionViewAtEnd())

                                delegate: Item {
                                    id: msgItem
                                    required property var modelData
                                    required property int index
                                    readonly property bool isUser: modelData.role === "user"
                                    readonly property bool hasReasoning: (modelData.reasoning || "") !== ""
                                    readonly property bool hasContent: (modelData.content || "") !== ""
                                    property int manualThink: 0
                                    readonly property bool thinkingOpen: manualThink !== 0 ? (manualThink > 0) : (HermesService.showThinking || !hasContent)

                                    width: chatList.width
                                    implicitHeight: bubbleRect.implicitHeight

                                    Rectangle {
                                        id: bubbleRect
                                        width: Math.min(msgItem.width * 0.88, msgItem.isUser
                                            ? Math.max(220, (msgItem.modelData.content || "").length * 8 + 100)
                                            : msgItem.width * 0.88)
                                        anchors.right: msgItem.isUser ? parent.right : undefined
                                        anchors.left: msgItem.isUser ? undefined : parent.left
                                        implicitHeight: bubbleCol.implicitHeight + 20
                                        radius: Theme.radiusMedium
                                        color: msgItem.isUser ? Qt.alpha(Theme.accent, 0.22) : Theme.cardElevatedIn(QsWindow.window)
                                        border.width: 1
                                        border.color: msgItem.isUser ? Qt.alpha(Theme.accent, 0.45) : Theme.cardBorderIn(QsWindow.window)

                                        ColumnLayout {
                                            id: bubbleCol
                                            anchors.fill: parent
                                            anchors.margins: 10
                                            spacing: 6

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 8
                                                Text {
                                                    text: msgItem.isUser ? "You" : "Atrium AI"
                                                    font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.Bold
                                                    color: msgItem.isUser ? Theme.accent : Theme.green
                                                }
                                                Text {
                                                    visible: HermesService.verbose && !!msgItem.modelData.stats
                                                    text: msgItem.modelData.stats
                                                        ? ((msgItem.modelData.stats.tok_s || 0) + " tok/s · " + (msgItem.modelData.stats.gen_tokens || 0) + " tok · " + (msgItem.modelData.stats.elapsed_s || 0) + "s")
                                                        : ""
                                                    font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.textMuted
                                                }
                                                Item { Layout.fillWidth: true }
                                                Text {
                                                    visible: !msgItem.isUser && msgItem.hasContent
                                                    text: "Speak"
                                                    font.pixelSize: 10; color: Theme.accent
                                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: HermesService.speakText(msgItem.modelData.content) }
                                                }
                                                Text {
                                                    visible: msgItem.hasContent
                                                    text: "Copy"
                                                    font.pixelSize: 10; color: Theme.textMuted
                                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Quickshell.execDetached(["wl-copy", msgItem.modelData.content]) }
                                                }
                                            }

                                            // Collapsible thinking trace
                                            Rectangle {
                                                visible: msgItem.hasReasoning
                                                Layout.fillWidth: true
                                                radius: 8
                                                color: Theme.cardIn(QsWindow.window)
                                                border.color: Theme.cardBorderIn(QsWindow.window); border.width: 1
                                                implicitHeight: thinkCol.implicitHeight + 12

                                                ColumnLayout {
                                                    id: thinkCol
                                                    anchors.fill: parent; anchors.margins: 6; spacing: 4
                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Text {
                                                            text: (msgItem.thinkingOpen ? "▾ " : "▸ ") + "Thinking Trace"
                                                            font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.Bold; color: Theme.accent
                                                        }
                                                        Item { Layout.fillWidth: true }
                                                        MouseArea {
                                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                            onClicked: msgItem.manualThink = msgItem.thinkingOpen ? -1 : 1
                                                        }
                                                    }
                                                    Text {
                                                        visible: msgItem.thinkingOpen
                                                        Layout.fillWidth: true
                                                        wrapMode: Text.Wrap
                                                        text: msgItem.modelData.reasoning || ""
                                                        color: Theme.textMuted
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 11
                                                    }
                                                }
                                            }

                                            // Tool call badges
                                            Flow {
                                                visible: (msgItem.modelData.tools || []).length > 0
                                                Layout.fillWidth: true
                                                spacing: 6
                                                Repeater {
                                                    model: msgItem.modelData.tools || []
                                                    delegate: Rectangle {
                                                        required property var modelData
                                                        radius: 8
                                                        color: Qt.alpha(modelData.done ? Theme.green : Theme.accent, 0.16)
                                                        border.color: Qt.alpha(modelData.done ? Theme.green : Theme.accent, 0.5)
                                                        border.width: 1
                                                        implicitWidth: tLbl.implicitWidth + 14
                                                        implicitHeight: 22
                                                        Text {
                                                            id: tLbl
                                                            anchors.centerIn: parent
                                                            text: (modelData.done ? "✓ " : "⏳ ") + modelData.name
                                                            font.family: Theme.fontMono; font.pixelSize: 10
                                                            color: modelData.done ? Theme.green : Theme.accent
                                                        }
                                                    }
                                                }
                                            }

                                            // Orchestrator Subagent Progress & Shared .json Ledger Card
                                            Rectangle {
                                                visible: (msgItem.modelData.subagents || []).length > 0 || (msgItem.modelData.ledgerPath || "") !== ""
                                                Layout.fillWidth: true
                                                implicitHeight: orchLedgerCol.implicitHeight + 16
                                                radius: 10
                                                color: Qt.alpha(Theme.accent, 0.08)
                                                border.color: Qt.alpha(Theme.accent, 0.35); border.width: 1
                                                ColumnLayout {
                                                    id: orchLedgerCol
                                                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                                    anchors.margins: 8; spacing: 5
                                                    RowLayout {
                                                        Layout.fillWidth: true; spacing: 6
                                                        Text {
                                                            text: {
                                                                const subs = msgItem.modelData.subagents || []
                                                                const done = subs.filter(s => s.status === "completed" || s.status === "failed").length
                                                                return "Subagent Ledger (" + done + "/" + subs.length + " finished · limit " + HermesService.maxSubagents + ")"
                                                            }
                                                            font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.Bold; color: Theme.accent
                                                        }
                                                        Item { Layout.fillWidth: true }
                                                        Text {
                                                            visible: (msgItem.modelData.ledgerPath || "") !== ""
                                                            text: (msgItem.modelData.ledgerPath || "").split("/").pop()
                                                            font.family: Theme.fontMono; font.pixelSize: 9; color: Theme.textMuted
                                                        }
                                                    }
                                                    Repeater {
                                                        model: msgItem.modelData.subagents || []
                                                        delegate: Rectangle {
                                                            required property var modelData
                                                            Layout.fillWidth: true
                                                            implicitHeight: sRow.implicitHeight + 8
                                                            radius: 7
                                                            color: Theme.cardIn(QsWindow.window)
                                                            border.color: modelData.isFinalReporter ? Theme.green : Theme.cardBorderIn(QsWindow.window); border.width: 1
                                                            RowLayout {
                                                                id: sRow
                                                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                                                anchors.margins: 6; spacing: 6
                                                                Text {
                                                                    text: "#" + ((modelData.task_index || 0) + 1)
                                                                    font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.Bold; color: Theme.accent
                                                                }
                                                                Text {
                                                                    Layout.fillWidth: true
                                                                    text: (modelData.goal || modelData.subagent_id || "Task")
                                                                        + (modelData.currentTool ? (" · " + modelData.currentTool) : "")
                                                                    font.family: Theme.fontFamily; font.pixelSize: 11; color: Theme.text; elide: Text.ElideRight
                                                                }
                                                                Text {
                                                                    visible: (modelData.model || "") !== ""
                                                                    text: (modelData.model || "").split("/").pop()
                                                                    font.family: Theme.fontMono; font.pixelSize: 9; color: Theme.textMuted
                                                                }
                                                                Rectangle {
                                                                    radius: 5
                                                                    color: Qt.alpha(modelData.status === "failed" ? Theme.red : (modelData.status === "completed" ? Theme.green : Theme.accent), 0.18)
                                                                    implicitWidth: stLbl.implicitWidth + 8; implicitHeight: 16
                                                                    Text {
                                                                        id: stLbl
                                                                        anchors.centerIn: parent
                                                                        text: modelData.isFinalReporter
                                                                            ? "★ FINAL REPORTER"
                                                                            : (modelData.status === "completed"
                                                                                ? ("DONE" + (modelData.duration ? (" " + Number(modelData.duration).toFixed(1) + "s") : ""))
                                                                                : (modelData.status === "failed" ? "FAILED" : "RUNNING"))
                                                                        font.family: Theme.fontMono; font.pixelSize: 9; font.weight: Font.Bold
                                                                        color: modelData.status === "failed" ? Theme.red : (modelData.status === "completed" ? Theme.green : Theme.accent)
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            // Rendered Markdown + Tables!
                                            MarkdownView {
                                                Layout.fillWidth: true
                                                visible: msgItem.hasContent || (!msgItem.hasReasoning && HermesService.chatBusy && msgItem.index === HermesService.chatMessages.length - 1)
                                                markdown: msgItem.hasContent ? msgItem.modelData.content : "Thinking..."
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Input Bar
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            PillButton {
                                implicitHeight: 42
                                implicitWidth: 46
                                icon: "󰍬"
                                text: HermesService.recordingChatMic ? "..." : ""
                                active: HermesService.recordingChatMic
                                onClicked: HermesService.toggleChatMic()
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: Math.min(120, Math.max(42, chatInput.implicitHeight + 14))
                                radius: Theme.radiusLarge
                                color: chatInput.activeFocus ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                                border.width: 1
                                border.color: chatInput.activeFocus ? Theme.accent : Theme.cardBorderIn(QsWindow.window)

                                TextArea {
                                    id: chatInput
                                    anchors.fill: parent
                                    anchors.margins: 6
                                    placeholderText: "Ask Atrium AI anything (Shift+Enter for newline)…"
                                    placeholderTextColor: Theme.textMuted
                                    color: Theme.text
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeSmall
                                    wrapMode: TextEdit.Wrap
                                    background: null
                                    Keys.onReturnPressed: event => {
                                        if (!(event.modifiers & Qt.ShiftModifier)) {
                                            event.accepted = true
                                            const txt = chatInput.text
                                            chatInput.text = ""
                                            HermesService.sendMessage(txt)
                                        }
                                    }
                                }
                            }

                            PillButton {
                                implicitHeight: 42
                                icon: HermesService.chatBusy ? "󰓛" : "󰒊"
                                text: HermesService.chatBusy ? "Stop" : "Send"
                                active: !HermesService.chatBusy
                                onClicked: {
                                    if (HermesService.chatBusy) {
                                        HermesService.stopChat()
                                    } else {
                                        const txt = chatInput.text
                                        chatInput.text = ""
                                        HermesService.sendMessage(txt)
                                    }
                                }
                            }
                        }
                    }

                    // ══ TAB 2: MODELS, HARDWARE BACKENDS, VRAM & HF HUB ═════
                    ScrollView {
                        visible: HermesService.activeTab === "models"
                        anchors.fill: parent
                        anchors.margins: 18
                        contentWidth: availableWidth
                        clip: true

                        ColumnLayout {
                            width: parent.width
                            spacing: 14

                            // 0a. Free Cloud Portals (Nous Portal & Kilo AI)
                            PanelCard {
                                id: freePortalsCard
                                readonly property var nous: HermesService.nousPortal || ({})
                                readonly property var kilo: HermesService.kiloPortal || ({})
                                readonly property string activeModel: ((HermesService.providersData || {}).active_llm || {}).model || ""
                                readonly property var nousLogin: nous.login || ({ phase: "idle" })
                                readonly property var kiloLogin: kilo.login || ({ phase: "idle" })
                                readonly property bool nousInFlight: nousLogin.phase === "starting" || nousLogin.phase === "code" || nousLogin.phase === "waiting"
                                readonly property bool kiloInFlight: kiloLogin.phase === "starting" || kiloLogin.phase === "code" || kiloLogin.phase === "waiting"
                                property string kiloFilter: ""
                                readonly property var filteredKiloModels: {
                                    const q = freePortalsCard.kiloFilter.trim().toLowerCase()
                                    const src = HermesService.kiloModels || []
                                    if (!q) return src
                                    return src.filter(m =>
                                        (m.id || "").toLowerCase().indexOf(q) !== -1
                                        || (m.name || "").toLowerCase().indexOf(q) !== -1)
                                }

                                ColumnLayout {
                                    width: parent.width
                                    spacing: 12
                                    TextEdit {
                                        id: clipCopyHelper
                                        visible: false
                                        function copyStr(s: string): void {
                                            text = s || ""
                                            selectAll()
                                            copy()
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 10
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Text {
                                                text: "Free Cloud Portals · Nous Research & Kilo AI"
                                                font.family: Theme.fontFamily; font.pixelSize: 15; font.weight: Font.Bold
                                                color: Theme.text
                                            }
                                            Text {
                                                Layout.fillWidth: true; elide: Text.ElideRight
                                                text: "Sign in with Nous Portal or Kilo AI to run free frontier models with zero local VRAM overhead"
                                                font.pixelSize: 11; color: Theme.textMuted
                                            }
                                        }
                                        Rectangle {
                                            visible: !!freePortalsCard.nous.active || !!freePortalsCard.kilo.active
                                            radius: Theme.radiusPill
                                            color: Qt.alpha(Theme.accent, 0.16)
                                            border.color: Theme.accent; border.width: 1
                                            implicitWidth: portalActiveBadge.implicitWidth + 16
                                            implicitHeight: 24
                                            Text {
                                                id: portalActiveBadge
                                                anchors.centerIn: parent
                                                font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.Bold
                                                color: Theme.text
                                                text: freePortalsCard.nous.active
                                                    ? ("ACTIVE · NOUS (" + (freePortalsCard.activeModel || "portal") + ")")
                                                    : ("ACTIVE · KILO (" + (freePortalsCard.activeModel || "free") + ")")
                                            }
                                        }
                                    }

                                    // Portal error strip
                                    Rectangle {
                                        visible: HermesService.portalError !== ""
                                        Layout.fillWidth: true
                                        implicitHeight: errRow.implicitHeight + 12
                                        radius: 8
                                        color: Qt.alpha(Theme.red, 0.12)
                                        border.color: Theme.red; border.width: 1
                                        RowLayout {
                                            id: errRow
                                            anchors.fill: parent; anchors.margins: 8; spacing: 8
                                            Text {
                                                Layout.fillWidth: true; wrapMode: Text.WordWrap
                                                text: HermesService.portalError
                                                font.pixelSize: 11; color: Theme.red
                                            }
                                            Text {
                                                text: "✕"; font.pixelSize: 12; color: Theme.red
                                                MouseArea {
                                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                    onClicked: HermesService.portalError = ""
                                                }
                                            }
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 12

                                        // ── Left Column: Nous Portal ──────────────────────────────
                                        Rectangle {
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            Layout.preferredWidth: 1
                                            implicitHeight: Math.max(nousCol.implicitHeight, kiloCol.implicitHeight) + 24
                                            radius: Theme.radiusMedium
                                            color: Theme.cardElevatedIn(QsWindow.window)
                                            border.color: freePortalsCard.nous.active ? Theme.accent : Theme.border
                                            border.width: 1

                                            ColumnLayout {
                                                id: nousCol
                                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                                anchors.margins: 12
                                                spacing: 8

                                                RowLayout {
                                                    Layout.fillWidth: true; spacing: 8
                                                    Text {
                                                        text: "Nous Research Portal"
                                                        font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.Bold
                                                        color: Theme.text
                                                    }
                                                    Item { Layout.fillWidth: true }
                                                    Rectangle {
                                                        radius: Theme.radiusPill
                                                        color: Qt.alpha(freePortalsCard.nous.signed_in ? Theme.green : Theme.textMuted, 0.14)
                                                        border.color: freePortalsCard.nous.signed_in ? Theme.green : Theme.border
                                                        border.width: 1
                                                        implicitWidth: nousBadgeTxt.implicitWidth + 14; implicitHeight: 22
                                                        Text {
                                                            id: nousBadgeTxt
                                                            anchors.centerIn: parent
                                                            font.family: Theme.fontMono; font.pixelSize: 10
                                                            color: freePortalsCard.nous.signed_in ? Theme.green : Theme.textMuted
                                                            text: freePortalsCard.nous.tier === "account"
                                                                ? (freePortalsCard.nous.email || "Signed in")
                                                                : (freePortalsCard.nous.tier === "free" ? "Free Tier" : "Not signed in")
                                                        }
                                                    }
                                                }

                                                Text {
                                                    Layout.fillWidth: true; wrapMode: Text.WordWrap
                                                    font.pixelSize: 11; color: Theme.textMuted
                                                    text: freePortalsCard.nous.tier === "account"
                                                        ? "Connected to your Nous Portal account. Pick a model below to route requests through Nous."
                                                        : "Claim the instant zero-login free tier (nous/welcome) or sign in via browser for full Nous Portal models."
                                                }

                                                Flow {
                                                    Layout.fillWidth: true; spacing: 6
                                                    PillButton {
                                                        implicitHeight: 28
                                                        enabled: !HermesService.portalBusy && !freePortalsCard.nousInFlight
                                                        active: freePortalsCard.nous.tier !== "account"
                                                        text: freePortalsCard.nous.tier === "account" ? "Switch Nous Account" : "Sign in with Nous Portal"
                                                        onClicked: HermesService.startNousLogin()
                                                    }
                                                    PillButton {
                                                        visible: freePortalsCard.nous.tier !== "account"
                                                        implicitHeight: 28
                                                        enabled: !HermesService.portalBusy && !freePortalsCard.nousInFlight
                                                        active: freePortalsCard.nous.tier === "free" && !!freePortalsCard.nous.active
                                                        text: freePortalsCard.nous.tier === "free" ? "Use Free Tier" : "Activate Free Tier"
                                                        onClicked: HermesService.activateNousFree()
                                                    }
                                                    PillButton {
                                                        visible: !!freePortalsCard.nous.signed_in
                                                        implicitHeight: 28
                                                        enabled: !HermesService.portalBusy
                                                        text: "Sign Out"
                                                        onClicked: HermesService.logoutNous()
                                                    }
                                                }

                                                // Device-code prompt while waiting for Nous browser sign-in
                                                Rectangle {
                                                    visible: freePortalsCard.nousInFlight
                                                    Layout.fillWidth: true
                                                    implicitHeight: nousCodeCol.implicitHeight + 16
                                                    radius: 8
                                                    color: Qt.alpha(Theme.accent, 0.1)
                                                    border.color: Theme.accent; border.width: 1
                                                    ColumnLayout {
                                                        id: nousCodeCol
                                                        anchors.fill: parent; anchors.margins: 8; spacing: 6
                                                        Text {
                                                            Layout.fillWidth: true; wrapMode: Text.WordWrap
                                                            font.pixelSize: 11; color: Theme.text
                                                            text: freePortalsCard.nousLogin.code
                                                                ? "Enter this code in the Nous Portal browser tab:"
                                                                : "Opening Nous Portal sign-in..."
                                                        }
                                                        RowLayout {
                                                            Layout.fillWidth: true; spacing: 6
                                                            Text {
                                                                visible: !!(freePortalsCard.nousLogin.code)
                                                                text: freePortalsCard.nousLogin.code || ""
                                                                font.family: Theme.fontMono; font.pixelSize: 15; font.weight: Font.Bold
                                                                color: Theme.accent
                                                            }
                                                            Item { Layout.fillWidth: true }
                                                            PillButton {
                                                                visible: !!(freePortalsCard.nousLogin.code)
                                                                implicitHeight: 24; text: "Copy Code"
                                                                onClicked: {
                                                                    clipCopyHelper.copyStr(freePortalsCard.nousLogin.code || "")
                                                                    HermesService.statusNotice = "Copied Nous code"
                                                                }
                                                            }
                                                            PillButton {
                                                                visible: !!(freePortalsCard.nousLogin.link)
                                                                implicitHeight: 24; text: "Open Browser"
                                                                onClicked: Qt.openUrlExternally(freePortalsCard.nousLogin.link)
                                                            }
                                                            PillButton {
                                                                implicitHeight: 24; text: "Cancel"
                                                                onClicked: HermesService.cancelNousLogin()
                                                            }
                                                        }
                                                    }
                                                }

                                                // Available Nous models when signed in / free tier active
                                                ColumnLayout {
                                                    id: nousModelsSection
                                                    visible: !!freePortalsCard.nous.signed_in
                                                    Layout.fillWidth: true; spacing: 6
                                                    readonly property var allNousModels: HermesService.nousModels || []
                                                    readonly property var freeNousModels: allNousModels.filter(function(m) {
                                                        if (!m) return false
                                                        if (m.free === true) return true
                                                        const id = String(m.id || "").toLowerCase()
                                                        const nm = String(m.name || "").toLowerCase()
                                                        return id.endsWith(":free") || nm.indexOf("(free)") !== -1 || id === "nous/welcome"
                                                    })
                                                    readonly property var visibleNousModels: HermesService.nousFreeOnly ? freeNousModels : allNousModels

                                                    RowLayout {
                                                        Layout.fillWidth: true; spacing: 4
                                                        Text {
                                                            Layout.fillWidth: true
                                                            elide: Text.ElideRight
                                                            text: HermesService.nousFreeOnly
                                                                ? ("Free (" + nousModelsSection.visibleNousModels.length + "/" + nousModelsSection.allNousModels.length + ")")
                                                                : ("Models (" + nousModelsSection.allNousModels.length + (nousModelsSection.freeNousModels.length > 0 ? (" · " + nousModelsSection.freeNousModels.length + " free") : "") + ")")
                                                            font.pixelSize: 11; font.weight: Font.DemiBold; color: Theme.textMuted
                                                        }
                                                        PillButton {
                                                            implicitHeight: 24
                                                            active: HermesService.nousFreeOnly
                                                            text: "Free Only"
                                                            onClicked: HermesService.nousFreeOnly = !HermesService.nousFreeOnly
                                                        }
                                                        PillButton {
                                                            implicitHeight: 24; text: "Refresh"
                                                            onClicked: HermesService.refreshNousModels()
                                                        }
                                                    }
                                                    Text {
                                                        visible: HermesService.nousFreeOnly && nousModelsSection.visibleNousModels.length === 0 && nousModelsSection.allNousModels.length > 0
                                                        Layout.fillWidth: true; wrapMode: Text.WordWrap
                                                        font.pixelSize: 11; color: Theme.textMuted
                                                        text: "No free Nous Portal models found in the current catalog. Turn off 'Free Only' or use Kilo AI Free Models."
                                                    }
                                                    Flickable {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: Math.min(130, Math.max(36, nousModelsFlow.implicitHeight))
                                                        contentWidth: width
                                                        contentHeight: nousModelsFlow.implicitHeight
                                                        clip: true
                                                        Flow {
                                                            id: nousModelsFlow
                                                            width: parent.width; spacing: 6
                                                            Repeater {
                                                                model: nousModelsSection.visibleNousModels
                                                                delegate: PillButton {
                                                                    required property var modelData
                                                                    implicitHeight: 26
                                                                    active: !!freePortalsCard.nous.active && freePortalsCard.activeModel === modelData.id
                                                                    text: (modelData.name || modelData.id) + (!HermesService.nousFreeOnly && modelData.free && String(modelData.name || "").toLowerCase().indexOf("free") === -1 ? " · free" : "")
                                                                    onClicked: HermesService.useNousModel(modelData.id)
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        // ── Right Column: Kilo AI Gateway ─────────────────────────
                                        Rectangle {
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            Layout.preferredWidth: 1
                                            implicitHeight: Math.max(nousCol.implicitHeight, kiloCol.implicitHeight) + 24
                                            radius: Theme.radiusMedium
                                            color: Theme.cardElevatedIn(QsWindow.window)
                                            border.color: freePortalsCard.kilo.active ? Theme.accent : Theme.border
                                            border.width: 1

                                            ColumnLayout {
                                                id: kiloCol
                                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                                anchors.margins: 12
                                                spacing: 8

                                                RowLayout {
                                                    Layout.fillWidth: true; spacing: 8
                                                    Text {
                                                        text: "Kilo AI Free Models"
                                                        font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.Bold
                                                        color: Theme.text
                                                    }
                                                    Item { Layout.fillWidth: true }
                                                    Rectangle {
                                                        radius: Theme.radiusPill
                                                        color: Qt.alpha(freePortalsCard.kilo.signed_in ? Theme.green : Theme.textMuted, 0.14)
                                                        border.color: freePortalsCard.kilo.signed_in ? Theme.green : Theme.border
                                                        border.width: 1
                                                        implicitWidth: kiloBadgeTxt.implicitWidth + 14; implicitHeight: 22
                                                        Text {
                                                            id: kiloBadgeTxt
                                                            anchors.centerIn: parent
                                                            font.family: Theme.fontMono; font.pixelSize: 10
                                                            color: freePortalsCard.kilo.signed_in ? Theme.green : Theme.textMuted
                                                            text: freePortalsCard.kilo.signed_in ? "Connected" : "Not signed in"
                                                        }
                                                    }
                                                }

                                                Flow {
                                                    Layout.fillWidth: true; spacing: 6
                                                    PillButton {
                                                        implicitHeight: 28
                                                        enabled: !HermesService.portalBusy && !freePortalsCard.kiloInFlight
                                                        active: !freePortalsCard.kilo.signed_in
                                                        text: freePortalsCard.kilo.signed_in ? "Reconnect Kilo AI" : "Sign in with Kilo AI"
                                                        onClicked: HermesService.startKiloLogin()
                                                    }
                                                    PillButton {
                                                        implicitHeight: 28
                                                        enabled: !HermesService.kiloModelsBusy
                                                        text: HermesService.kiloModelsBusy ? "Refreshing..." : ("Refresh (" + (HermesService.kiloModels || []).length + " free)")
                                                        onClicked: HermesService.refreshKiloModels(true)
                                                    }
                                                    PillButton {
                                                        visible: !!freePortalsCard.kilo.signed_in
                                                        implicitHeight: 28
                                                        enabled: !HermesService.portalBusy
                                                        text: "Sign Out"
                                                        onClicked: HermesService.logoutKilo()
                                                    }
                                                }

                                                // Device-code prompt while waiting for Kilo browser sign-in
                                                Rectangle {
                                                    visible: freePortalsCard.kiloInFlight
                                                    Layout.fillWidth: true
                                                    implicitHeight: kiloCodeCol.implicitHeight + 16
                                                    radius: 8
                                                    color: Qt.alpha(Theme.accent, 0.1)
                                                    border.color: Theme.accent; border.width: 1
                                                    ColumnLayout {
                                                        id: kiloCodeCol
                                                        anchors.fill: parent; anchors.margins: 8; spacing: 6
                                                        Text {
                                                            Layout.fillWidth: true; wrapMode: Text.WordWrap
                                                            font.pixelSize: 11; color: Theme.text
                                                            text: freePortalsCard.kiloLogin.code
                                                                ? "Approve this code in your Kilo AI browser tab:"
                                                                : "Starting Kilo AI sign-in..."
                                                        }
                                                        RowLayout {
                                                            Layout.fillWidth: true; spacing: 6
                                                            Text {
                                                                visible: !!(freePortalsCard.kiloLogin.code)
                                                                text: freePortalsCard.kiloLogin.code || ""
                                                                font.family: Theme.fontMono; font.pixelSize: 15; font.weight: Font.Bold
                                                                color: Theme.accent
                                                            }
                                                            Item { Layout.fillWidth: true }
                                                            PillButton {
                                                                visible: !!(freePortalsCard.kiloLogin.code)
                                                                implicitHeight: 24; text: "Copy Code"
                                                                onClicked: {
                                                                    clipCopyHelper.copyStr(freePortalsCard.kiloLogin.code || "")
                                                                    HermesService.statusNotice = "Copied Kilo code"
                                                                }
                                                            }
                                                            PillButton {
                                                                visible: !!(freePortalsCard.kiloLogin.link)
                                                                implicitHeight: 24; text: "Open Browser"
                                                                onClicked: Qt.openUrlExternally(freePortalsCard.kiloLogin.link)
                                                            }
                                                            PillButton {
                                                                implicitHeight: 24; text: "Cancel"
                                                                onClicked: HermesService.cancelKiloLogin()
                                                            }
                                                        }
                                                    }
                                                }

                                                TextField {
                                                    Layout.fillWidth: true; implicitHeight: 30
                                                    leftPadding: 10; rightPadding: 10
                                                    placeholderText: "Filter free models (e.g. nemotron, auto, particle, vl)..."
                                                    placeholderTextColor: Theme.textMuted
                                                    text: freePortalsCard.kiloFilter
                                                    onTextChanged: freePortalsCard.kiloFilter = text
                                                    color: Theme.text; font.family: Theme.fontMono; font.pixelSize: 11
                                                    background: Rectangle { radius: 6; color: Theme.cardElevatedIn(QsWindow.window); border.color: Theme.cardBorderIn(QsWindow.window); border.width: 1 }
                                                }

                                                Flickable {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: 164
                                                    contentWidth: width
                                                    contentHeight: kiloListCol.implicitHeight
                                                    clip: true
                                                    ColumnLayout {
                                                        id: kiloListCol
                                                        width: parent.width
                                                        spacing: 5
                                                        Repeater {
                                                            model: freePortalsCard.filteredKiloModels
                                                            delegate: Rectangle {
                                                                required property var modelData
                                                                readonly property bool isSel: !!freePortalsCard.kilo.active && freePortalsCard.activeModel === modelData.id
                                                                Layout.fillWidth: true
                                                                implicitHeight: 32
                                                                radius: 7
                                                                color: isSel
                                                                    ? Qt.alpha(Theme.accent, 0.2)
                                                                    : (kiloRowMouse.containsMouse ? Qt.alpha(Theme.accent, 0.08) : Theme.cardIn(QsWindow.window))
                                                                border.color: isSel ? Theme.accent : Theme.cardBorderIn(QsWindow.window)
                                                                border.width: 1

                                                                RowLayout {
                                                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 6
                                                                    Text {
                                                                        Layout.fillWidth: true; elide: Text.ElideRight
                                                                        text: modelData.name || modelData.id
                                                                        font.pixelSize: 11
                                                                        font.weight: isSel ? Font.Bold : Font.Medium
                                                                        color: Theme.text
                                                                    }
                                                                    Rectangle {
                                                                        visible: (modelData.context || 0) > 0
                                                                        radius: 4; color: Qt.alpha(Theme.textMuted, 0.14)
                                                                        implicitWidth: ctxTag.implicitWidth + 8; implicitHeight: 18
                                                                        Text {
                                                                            id: ctxTag; anchors.centerIn: parent
                                                                            font.family: Theme.fontMono; font.pixelSize: 9; color: Theme.textMuted
                                                                            text: modelData.context >= 1000000
                                                                                ? (Math.round(modelData.context / 100000) / 10 + "M")
                                                                                : (Math.round((modelData.context || 0) / 1000) + "K")
                                                                        }
                                                                    }
                                                                    Rectangle {
                                                                        visible: !!modelData.vision
                                                                        radius: 4; color: Qt.alpha(Theme.green, 0.16)
                                                                        implicitWidth: visTag.implicitWidth + 8; implicitHeight: 18
                                                                        Text {
                                                                            id: visTag; anchors.centerIn: parent
                                                                            font.family: Theme.fontMono; font.pixelSize: 9; color: Theme.green; text: "VL"
                                                                        }
                                                                    }
                                                                    Text {
                                                                        font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.Bold
                                                                        color: isSel ? Theme.accent : Theme.textMuted
                                                                        text: isSel ? "ACTIVE" : "USE"
                                                                    }
                                                                }
                                                                MouseArea {
                                                                    id: kiloRowMouse
                                                                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                                    onClicked: HermesService.useKiloModel(modelData.id)
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // 0. Clean Local Offline vs Cloud API Mode Toggle + Cloud Configuration
                            PanelCard {
                                id: llmProvCard
                                Layout.fillWidth: true
                                readonly property var activeCat: ((HermesService.providersData.llm_catalog || []).find(c => c.id === page.llmProviderDraft)) || null
                                readonly property string keyEnvName: activeCat ? (activeCat.env_key || "") : ""
                                readonly property var keyInfo: ((HermesService.providersData.keys || {})[keyEnvName]) || null

                                ColumnLayout {
                                    width: parent.width; spacing: 10
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Text {
                                            text: "LLM Source"
                                            font.family: Theme.fontFamily; font.pixelSize: 15; font.weight: Font.Bold; color: Theme.text
                                        }
                                        Item { Layout.fillWidth: true }
                                        Text {
                                            text: HermesService.llmIsLocal
                                                ? ("Active: Local · " + HermesService.llmAlias)
                                                : ("Active: " + HermesService.llmProvider.toUpperCase())
                                            font.family: Theme.fontMono; font.pixelSize: 11
                                            color: HermesService.llmIsLocal ? Theme.green : Theme.accent
                                        }
                                    }

                                    // Two-state segmented toggle: only shows Local OR Cloud API controls
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        PillButton {
                                            implicitHeight: 32
                                            icon: "󰍛"
                                            text: "Local Offline (GGUF)"
                                            active: !page.llmApiMode
                                            onClicked: {
                                                page.llmApiMode = false
                                                if (!HermesService.llmIsLocal)
                                                    HermesService.saveProviderConfig({ llm: { id: "local" } }, "Activated Local Offline LLM")
                                            }
                                        }
                                        PillButton {
                                            implicitHeight: 32
                                            icon: "󰅟"
                                            text: "Cloud API (Key)"
                                            active: page.llmApiMode
                                            onClicked: page.llmApiMode = true
                                        }
                                        Item { Layout.fillWidth: true }
                                    }

                                    // Cloud API Controls (shown ONLY when Cloud API toggle is selected)
                                    ColumnLayout {
                                        visible: page.llmApiMode
                                        Layout.fillWidth: true; spacing: 8

                                        Flow {
                                            Layout.fillWidth: true; spacing: 6
                                            Repeater {
                                                model: (HermesService.providersData.llm_catalog || []).filter(c => c.id !== "local")
                                                delegate: PillButton {
                                                    required property var modelData
                                                    readonly property bool hasKey: modelData.env_key
                                                        ? !!(((HermesService.providersData.keys || {})[modelData.env_key] || {}).has_key)
                                                        : false
                                                    implicitHeight: 28
                                                    text: modelData.label + (hasKey ? " ✓" : "")
                                                    active: page.llmProviderDraft === modelData.id
                                                    onClicked: {
                                                        page.llmProviderDraft = modelData.id
                                                        if (modelData.default_model)
                                                            page.llmModelDraft = modelData.default_model
                                                        page.llmBaseUrlDraft = modelData.base_url || ""
                                                    }
                                                }
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true; spacing: 8
                                            TextField {
                                                Layout.fillWidth: true
                                                text: page.llmApiKeyDraft
                                                echoMode: page.llmShowKey ? TextInput.Normal : TextInput.Password
                                                placeholderText: llmProvCard.keyEnvName
                                                    ? (llmProvCard.keyEnvName
                                                        + ((llmProvCard.keyInfo && llmProvCard.keyInfo.has_key)
                                                            ? (" (Saved: " + llmProvCard.keyInfo.mask + " — leave blank to keep)")
                                                            : " (Paste API key...)"))
                                                    : "API Key..."
                                                onTextChanged: page.llmApiKeyDraft = text
                                            }
                                            PillButton {
                                                implicitHeight: 32
                                                text: page.llmShowKey ? "Hide" : "Show"
                                                onClicked: page.llmShowKey = !page.llmShowKey
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true; spacing: 8
                                            TextField {
                                                Layout.fillWidth: true
                                                text: page.llmModelDraft
                                                placeholderText: "Model ID (e.g. gpt-4o, claude-sonnet-4-20250514, gemini-2.5-flash)..."
                                                onTextChanged: page.llmModelDraft = text
                                            }
                                            TextField {
                                                visible: page.llmProviderDraft === "custom"
                                                Layout.fillWidth: true
                                                text: page.llmBaseUrlDraft
                                                placeholderText: "Base URL (e.g. https://api.example.com/v1)"
                                                onTextChanged: page.llmBaseUrlDraft = text
                                            }
                                            PillButton {
                                                implicitHeight: 32
                                                text: "Save & Use API"
                                                active: true
                                                onClicked: {
                                                    const keysObj = {}
                                                    const envN = llmProvCard.keyEnvName
                                                    if (envN && page.llmApiKeyDraft.trim() !== "")
                                                        keysObj[envN] = page.llmApiKeyDraft.trim()
                                                    HermesService.saveProviderConfig({
                                                        api_keys: keysObj,
                                                        llm: {
                                                            id: page.llmProviderDraft,
                                                            model: page.llmModelDraft.trim(),
                                                            base_url: page.llmBaseUrlDraft.trim()
                                                        }
                                                    }, "Activated " + page.llmProviderDraft.toUpperCase() + " (" + page.llmModelDraft.trim() + ")")
                                                    page.llmApiKeyDraft = ""
                                                }
                                            }
                                        }

                                        Flow {
                                            visible: !!((llmProvCard.activeCat && (llmProvCard.activeCat.models || []).length > 0))
                                            Layout.fillWidth: true; spacing: 6
                                            Repeater {
                                                model: (llmProvCard.activeCat && llmProvCard.activeCat.models) ? llmProvCard.activeCat.models : []
                                                delegate: PillButton {
                                                    required property string modelData
                                                    implicitHeight: 24
                                                    text: modelData
                                                    active: page.llmModelDraft === modelData
                                                    onClicked: page.llmModelDraft = modelData
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // 0.5 Ordered Fallback Provider Chain (Multi-Key Same Provider + Local Offline Supported)
                            PanelCard {
                                id: fallbackCard
                                Layout.fillWidth: true
                                readonly property var activeFbCat: ((HermesService.providersData.llm_catalog || []).find(c => c.id === page.fbProviderDraft)) || null
                                ColumnLayout {
                                    width: parent.width; spacing: 8
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Text {
                                            text: "Fallback Providers (" + (HermesService.fallbackProviders || []).length + ")"
                                            font.family: Theme.fontFamily; font.pixelSize: 15; font.weight: Font.Bold; color: Theme.text
                                        }
                                        Text {
                                            Layout.fillWidth: true; elide: Text.ElideRight
                                            text: "Multi-provider & multi-API-key failover + Local Offline (:8089)"
                                            font.pixelSize: 11; color: Theme.textMuted
                                        }
                                        PillButton {
                                            implicitHeight: 28
                                            text: page.showFallbackPanel ? "Hide" : "Configure"
                                            active: page.showFallbackPanel
                                            onClicked: page.showFallbackPanel = !page.showFallbackPanel
                                        }
                                    }

                                    // Compact preview badges when collapsed and chain non-empty
                                    Flow {
                                        visible: !page.showFallbackPanel && (HermesService.fallbackProviders || []).length > 0
                                        Layout.fillWidth: true; spacing: 6
                                        Repeater {
                                            model: HermesService.fallbackProviders || []
                                            delegate: Rectangle {
                                                required property var modelData
                                                required property int index
                                                radius: 6
                                                color: Qt.alpha(modelData.is_local ? Theme.green : Theme.accent, 0.14)
                                                border.color: Theme.border; border.width: 1
                                                implicitWidth: fbChipTxt.implicitWidth + 14; implicitHeight: 24
                                                Text {
                                                    id: fbChipTxt
                                                    anchors.centerIn: parent
                                                    text: "#" + (index + 1) + " " + (modelData.is_local ? "LOCAL" : (modelData.id || modelData.provider || "").toUpperCase())
                                                        + " · " + (modelData.model || "")
                                                        + (modelData.api_key_mask && !modelData.is_local ? (" [" + modelData.api_key_mask + "]") : "")
                                                    font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.text
                                                }
                                            }
                                        }
                                    }

                                    ColumnLayout {
                                        visible: page.showFallbackPanel
                                        Layout.fillWidth: true; spacing: 8

                                        // Existing ordered fallback entries
                                        Repeater {
                                            model: HermesService.fallbackProviders || []
                                            delegate: Rectangle {
                                                id: fbRow
                                                required property var modelData
                                                required property int index
                                                Layout.fillWidth: true; height: 42; radius: Theme.radiusSmall
                                                color: Theme.cardElevatedIn(QsWindow.window); border.color: Theme.cardBorderIn(QsWindow.window); border.width: 1
                                                RowLayout {
                                                    anchors.fill: parent; anchors.margins: 8; spacing: 6
                                                    Text {
                                                        text: "#" + (fbRow.index + 1)
                                                        font.family: Theme.fontMono; font.pixelSize: 11; font.weight: Font.Bold; color: Theme.accent
                                                    }
                                                    Text {
                                                        text: fbRow.modelData.is_local ? "LOCAL OFFLINE" : (fbRow.modelData.id || fbRow.modelData.provider || "").toUpperCase()
                                                        font.family: Theme.fontMono; font.pixelSize: 11; font.weight: Font.DemiBold
                                                        color: fbRow.modelData.is_local ? Theme.green : Theme.text
                                                    }
                                                    Text {
                                                        Layout.fillWidth: true; elide: Text.ElideRight
                                                        text: (fbRow.modelData.model || "")
                                                            + (fbRow.modelData.api_key_mask ? (" · key: " + fbRow.modelData.api_key_mask) : " · No Key")
                                                        font.family: Theme.fontMono; font.pixelSize: 11; color: Theme.textMuted
                                                    }
                                                    PillButton {
                                                        visible: fbRow.index > 0
                                                        implicitHeight: 24; text: "↑"
                                                        onClicked: {
                                                            const arr = JSON.parse(JSON.stringify(HermesService.fallbackProviders || []))
                                                            const tmp = arr[fbRow.index - 1]
                                                            arr[fbRow.index - 1] = arr[fbRow.index]
                                                            arr[fbRow.index] = tmp
                                                            HermesService.saveFallbackProviders(arr, "Moved fallback #" + (fbRow.index + 1) + " up")
                                                        }
                                                    }
                                                    PillButton {
                                                        visible: fbRow.index < (HermesService.fallbackProviders || []).length - 1
                                                        implicitHeight: 24; text: "↓"
                                                        onClicked: {
                                                            const arr = JSON.parse(JSON.stringify(HermesService.fallbackProviders || []))
                                                            const tmp = arr[fbRow.index + 1]
                                                            arr[fbRow.index + 1] = arr[fbRow.index]
                                                            arr[fbRow.index] = tmp
                                                            HermesService.saveFallbackProviders(arr, "Moved fallback #" + (fbRow.index + 1) + " down")
                                                        }
                                                    }
                                                    PillButton {
                                                        implicitHeight: 24; text: "×"
                                                        onClicked: {
                                                            const arr = JSON.parse(JSON.stringify(HermesService.fallbackProviders || []))
                                                            arr.splice(fbRow.index, 1)
                                                            HermesService.saveFallbackProviders(arr, "Removed fallback provider")
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        // Add new fallback entry (including Local Offline + duplicate providers with distinct keys)
                                        Flow {
                                            Layout.fillWidth: true; spacing: 6
                                            Repeater {
                                                model: HermesService.providersData.llm_catalog || []
                                                delegate: PillButton {
                                                    required property var modelData
                                                    implicitHeight: 26
                                                    text: modelData.id === "local" ? "󰍛 Local Offline" : modelData.label
                                                    active: page.fbProviderDraft === modelData.id
                                                    onClicked: {
                                                        page.fbProviderDraft = modelData.id
                                                        page.fbBaseUrlDraft = modelData.base_url || ""
                                                        page.fbModelDraft = modelData.id === "local"
                                                            ? (HermesService.llmAlias || "Ternary-Bonsai-2-4B-PQ2_0")
                                                            : (modelData.default_model || "")
                                                    }
                                                }
                                            }
                                        }
                                        RowLayout {
                                            Layout.fillWidth: true; spacing: 8
                                            TextField {
                                                visible: page.fbProviderDraft !== "local"
                                                Layout.fillWidth: true
                                                text: page.fbApiKeyDraft
                                                echoMode: page.fbShowKey ? TextInput.Normal : TextInput.Password
                                                placeholderText: "Fallback API key (paste another key even for same provider, or blank for default .env key)"
                                                onTextChanged: page.fbApiKeyDraft = text
                                            }
                                            PillButton {
                                                visible: page.fbProviderDraft !== "local"
                                                implicitHeight: 30
                                                text: page.fbShowKey ? "Hide" : "Show"
                                                onClicked: page.fbShowKey = !page.fbShowKey
                                            }
                                            TextField {
                                                Layout.preferredWidth: page.fbProviderDraft === "local" ? 360 : 210
                                                text: page.fbModelDraft
                                                placeholderText: "Fallback Model ID..."
                                                onTextChanged: page.fbModelDraft = text
                                            }
                                            TextField {
                                                visible: page.fbProviderDraft === "custom"
                                                Layout.preferredWidth: 190
                                                text: page.fbBaseUrlDraft
                                                placeholderText: "Base URL..."
                                                onTextChanged: page.fbBaseUrlDraft = text
                                            }
                                            PillButton {
                                                implicitHeight: 30
                                                text: "+ Add Fallback"
                                                active: true
                                                onClicked: {
                                                    const arr = JSON.parse(JSON.stringify(HermesService.fallbackProviders || []))
                                                    const item = {
                                                        id: page.fbProviderDraft,
                                                        model: page.fbModelDraft.trim(),
                                                        base_url: page.fbBaseUrlDraft.trim()
                                                    }
                                                    if (page.fbProviderDraft !== "local" && page.fbApiKeyDraft.trim() !== "")
                                                        item.api_key = page.fbApiKeyDraft.trim()
                                                    arr.push(item)
                                                    HermesService.saveFallbackProviders(arr, "Added fallback #" + arr.length + ": " + page.fbProviderDraft)
                                                    page.fbApiKeyDraft = ""
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // 1. Local Inference Engine + Hardware Backends (Local Mode ONLY)
                            PanelCard {
                                visible: !page.llmApiMode
                                Layout.fillWidth: true
                                ColumnLayout {
                                    width: parent.width; spacing: 8
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Text {
                                            Layout.fillWidth: true
                                            text: "Local Inference Engine & Hardware"
                                            font.family: Theme.fontFamily; font.pixelSize: 15; font.weight: Font.Bold; color: Theme.text
                                            elide: Text.ElideRight
                                        }
                                        Rectangle {
                                            visible: !!(HermesService.vllmInfo && HermesService.vllmInfo.version)
                                            radius: 6
                                            color: Qt.alpha((HermesService.vllmInfo && HermesService.vllmInfo.ready) ? Theme.green : Theme.yellow, 0.16)
                                            implicitWidth: vllmBadgeTxt.implicitWidth + 12; implicitHeight: 20
                                            Text {
                                                id: vllmBadgeTxt
                                                anchors.centerIn: parent
                                                text: (HermesService.vllmInfo && HermesService.vllmInfo.ready)
                                                    ? "vllm.cpp Ready"
                                                    : "vllm.cpp Missing"
                                                font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.Bold
                                                color: (HermesService.vllmInfo && HermesService.vllmInfo.ready) ? Theme.green : Theme.yellow
                                            }
                                        }
                                    }
                                    Flow {
                                        Layout.fillWidth: true; spacing: 8
                                        PillButton {
                                            implicitHeight: 30
                                            icon: "󰘚"
                                            text: "PrismML llama.cpp (Ternary + Standard)"
                                            active: page.selectedEngine === "prism-llama"
                                            enabled: !HermesService.llmBusy
                                            onClicked: {
                                                page.selectedEngine = "prism-llama"
                                                if (["f32", "f16", "q8_0", "q5_0", "q4_0"].indexOf(page.selectedKvCache) === -1)
                                                    page.selectedKvCache = "q8_0"
                                                HermesService.switchLocalEngine("prism-llama")
                                            }
                                        }
                                        PillButton {
                                            implicitHeight: 30
                                            icon: "󰙅"
                                            text: "vllm.cpp (Non-Ternary Batching)"
                                            active: page.selectedEngine === "vllm-cpp"
                                            enabled: !HermesService.llmBusy
                                            onClicked: {
                                                page.selectedEngine = "vllm-cpp"
                                                if (["auto", "sycl", "cuda", "rocm"].indexOf(page.selectedBackend) !== -1)
                                                    page.selectedBackend = "vulkan"
                                                if (["auto", "bfloat16", "fp8", "fp8_e4m3"].indexOf(page.selectedKvCache) === -1)
                                                    page.selectedKvCache = "auto"
                                                HermesService.switchLocalEngine("vllm-cpp")
                                            }
                                        }
                                        PillButton {
                                            visible: page.selectedEngine === "vllm-cpp" && !(HermesService.vllmInfo && HermesService.vllmInfo.ready)
                                            implicitHeight: 30
                                            text: HermesService.vllmInstallBusy ? "Installing vllm.cpp..." : "Install vllm.cpp"
                                            enabled: !HermesService.vllmInstallBusy
                                            onClicked: HermesService.installVllmRuntime("vulkan")
                                        }
                                    }
                                    Rectangle {
                                        visible: page.selectedEngine === "vllm-cpp" && page.selectedModelPath.toLowerCase().indexOf("pq2") !== -1
                                        Layout.fillWidth: true; radius: 8
                                        implicitHeight: vllmWarnTxt.implicitHeight + 12
                                        color: Qt.alpha(Theme.yellow, 0.14)
                                        border.color: Qt.alpha(Theme.yellow, 0.5); border.width: 1
                                        Text {
                                            id: vllmWarnTxt
                                            anchors.fill: parent; anchors.margins: 6; wrapMode: Text.Wrap
                                            text: "vllm.cpp only loads non-ternary GGUFs (Q2_K / IQ2_M / Q4_K_M). Pick or download a standard non-ternary GGUF below, then click Apply & Restart."
                                            font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.yellow
                                        }
                                    }
                                    Text {
                                        Layout.fillWidth: true; wrapMode: Text.Wrap
                                        text: (HermesService.hardwareInfo.cpu || "Detecting CPU...") + " · "
                                            + (HermesService.hardwareInfo.gpu || "") + " · Budget: "
                                            + ((HermesService.hardwareInfo.gpu_budget_mb || 0) / 1024).toFixed(1) + " GB"
                                            + (HermesService.hardwareInfo.npu ? " · NPU Ready" : "")
                                        font.family: Theme.fontMono; font.pixelSize: 11; color: Theme.textMuted
                                    }

                                    Flow {
                                        id: hwFlow
                                        Layout.fillWidth: true; spacing: 8
                                        Repeater {
                                            model: (HermesService.hardwareInfo.backends || []).filter(b => !!b.compatible && (page.selectedEngine !== "vllm-cpp" || b.id === "vulkan" || b.id === "cpu"))
                                            delegate: Rectangle {
                                                id: bCard
                                                required property var modelData
                                                readonly property bool chosen: page.selectedBackend === modelData.id
                                                radius: Theme.radiusMedium
                                                color: chosen ? Qt.alpha(Theme.accent, 0.16) : Theme.cardElevatedIn(QsWindow.window)
                                                border.color: chosen ? Theme.accent : Theme.cardBorderIn(QsWindow.window)
                                                border.width: 1
                                                implicitWidth: Math.min(hwFlow.width, bCol.implicitWidth + 20)
                                                implicitHeight: bCol.implicitHeight + 16
                                                opacity: modelData.compatible ? 1.0 : 0.45

                                                ColumnLayout {
                                                    id: bCol
                                                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                                    anchors.margins: 8
                                                    spacing: 4
                                                    RowLayout {
                                                        spacing: 6
                                                        Text {
                                                            text: bCard.modelData.label
                                                            font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.Bold; color: Theme.text
                                                        }
                                                        Rectangle {
                                                            visible: !!bCard.modelData.recommended
                                                            radius: 5; color: Qt.alpha(Theme.green, 0.22)
                                                            implicitWidth: recT.implicitWidth + 8; implicitHeight: 16
                                                            Text { id: recT; anchors.centerIn: parent; text: "RECOMMENDED"; font.pixelSize: 9; font.weight: Font.Bold; color: Theme.green }
                                                        }
                                                    }
                                                    Text {
                                                        Layout.maximumWidth: Math.max(180, hwFlow.width - 20)
                                                        wrapMode: Text.Wrap
                                                        text: bCard.modelData.notes || ""
                                                        font.family: Theme.fontMono; font.pixelSize: 10; color: bCard.modelData.ready ? Theme.green : Theme.textMuted
                                                    }
                                                    RowLayout {
                                                        spacing: 6
                                                        PillButton {
                                                            implicitHeight: 24
                                                            text: bCard.chosen ? "Selected" : "Select"
                                                            active: bCard.chosen
                                                            enabled: bCard.modelData.compatible
                                                            onClicked: page.selectedBackend = bCard.modelData.id
                                                        }
                                                        PillButton {
                                                            visible: bCard.modelData.compatible && !bCard.modelData.runtime_ready && (bCard.modelData.missing_packages || []).length > 0
                                                            implicitHeight: 24
                                                            text: HermesService.hardwareBusy ? "Installing..." : "Install Runtime"
                                                            enabled: !HermesService.hardwareBusy
                                                            onClicked: HermesService.installBackendRuntime(bCard.modelData.id)
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    // Multi-line readable installer error box (never clipped)
                                    Rectangle {
                                        visible: HermesService.hardwareError !== ""
                                        Layout.fillWidth: true
                                        implicitHeight: hwErrTxt.implicitHeight + 16
                                        radius: 8
                                        color: Qt.alpha(Theme.red, 0.14)
                                        border.color: Theme.red; border.width: 1
                                        Text {
                                            id: hwErrTxt
                                            anchors.fill: parent; anchors.margins: 8
                                            wrapMode: Text.Wrap
                                            text: HermesService.hardwareError
                                            font.family: Theme.fontMono; font.pixelSize: 11; color: Theme.red
                                        }
                                    }
                                }
                            }

                            // 2. Context Length, KV Quant & Technical VRAM Controls inside Collapsible Advanced
                            AnidCollapsibleAdvanced {
                                visible: !page.llmApiMode
                                title: "Advanced Engine, Context & KV Configuration"
                                icon: "󰘚"
                                summary: `${page.selectedCtx.toLocaleString()} tok · ${page.selectedKvCache.toUpperCase()} · ${((HermesService.vramEstimate.total_mb || 0) / 1024).toFixed(1)} GB`

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 10
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text {
                                            text: "Context Window & Live VRAM Footprint"
                                            font.family: Theme.fontFamily; font.pixelSize: 14; font.weight: Font.Bold; color: Theme.text
                                        }
                                        Item { Layout.fillWidth: true }
                                        Text {
                                            text: page.selectedCtx.toLocaleString() + " tokens"
                                            font.family: Theme.fontMono; font.pixelSize: 12; font.weight: Font.Bold; color: Theme.accent
                                        }
                                    }

                                    Slider {
                                        Layout.fillWidth: true
                                        from: 4096; to: 131072; stepSize: 4096
                                        value: page.selectedCtx
                                        onMoved: {
                                            page.selectedCtx = Math.round(value)
                                            vramDebounce.restart()
                                        }
                                    }

                                    // VRAM Usage Bar
                                    Rectangle {
                                        Layout.fillWidth: true; height: 10; radius: 5; color: Theme.cardElevatedIn(QsWindow.window); clip: true
                                        Rectangle {
                                            height: parent.height; radius: 5
                                            width: parent.width * Math.min(1.0, (HermesService.vramEstimate.pct_used || 0) / 100.0)
                                            color: HermesService.vramEstimate.fits_vram === false ? Theme.red
                                                : ((HermesService.vramEstimate.pct_used || 0) > 80 ? Theme.yellow : Theme.green)
                                        }
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Text {
                                            Layout.fillWidth: true
                                            wrapMode: Text.Wrap
                                            text: "Model: " + (HermesService.vramEstimate.model_mb || 0) + " MB · mmproj: "
                                                + (HermesService.vramEstimate.mmproj_mb || 0) + " MB"
                                                + ((HermesService.vramEstimate.mtp_mb || 0) > 0 ? (" · MTP: " + HermesService.vramEstimate.mtp_mb + " MB") : "")
                                                + ((HermesService.vramEstimate.lora_mb || 0) > 0 ? (" · LoRA: " + HermesService.vramEstimate.lora_mb + " MB") : "")
                                                + " · " + (HermesService.vramEstimate.kv_dtype || page.selectedKvCache).toUpperCase() + " KV: "
                                                + (HermesService.vramEstimate.kv_mb || 0) + " MB"
                                            font.family: Theme.fontMono; font.pixelSize: 11; color: Theme.textMuted
                                        }
                                        Text {
                                            text: "Total: " + ((HermesService.vramEstimate.total_mb || 0) / 1024).toFixed(2) + " / "
                                                + ((HermesService.vramEstimate.gpu_budget_mb || 8192) / 1024).toFixed(1) + " GB ("
                                                + (HermesService.vramEstimate.pct_used || 0) + "%)"
                                            font.family: Theme.fontMono; font.pixelSize: 11; font.weight: Font.Bold
                                            color: HermesService.vramEstimate.fits_vram === false ? Theme.red : Theme.green
                                        }
                                    }

                                    // Quantized KV Cache Selector
                                    Flow {
                                        Layout.fillWidth: true; spacing: 8
                                        Text {
                                            text: "KV Cache Quantization:"
                                            font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.text
                                            height: 28; verticalAlignment: Text.AlignVCenter
                                        }
                                        Repeater {
                                            model: page.selectedEngine === "vllm-cpp"
                                                ? [
                                                    { id: "auto", label: "Auto (BF16/F16)" },
                                                    { id: "turboquant_k8v4", label: "TurboQuant K8V4" },
                                                    { id: "bfloat16", label: "BFloat16" },
                                                    { id: "fp8", label: "FP8 (Low VRAM)" }
                                                ]
                                                : [
                                                    { id: "f16",  label: "F16 (Full)" },
                                                    { id: "q8_0", label: "Q8_0 (Balanced)" },
                                                    { id: "turboquant_k8v4", label: "TurboQuant K8V4 (K8/V4)" },
                                                    { id: "q5_0", label: "Q5_0 (Compact)" },
                                                    { id: "q4_0", label: "Q4_0 (Low VRAM)" }
                                                ]
                                            delegate: PillButton {
                                                required property var modelData
                                                implicitHeight: 28
                                                text: modelData.label
                                                active: page.selectedKvCache === modelData.id
                                                onClicked: {
                                                    page.selectedKvCache = modelData.id
                                                    vramDebounce.restart()
                                                }
                                            }
                                        }
                                    }

                                    Flow {
                                        Layout.fillWidth: true; spacing: 10
                                        PillButton {
                                            visible: page.selectedEngine === "prism-llama"
                                            implicitHeight: 32
                                            icon: "󰑓"
                                            text: "Use MTP Speculative Decode"
                                            active: page.selectedUseMtp
                                            onClicked: {
                                                page.selectedUseMtp = !page.selectedUseMtp
                                                vramDebounce.restart()
                                            }
                                        }
                                        PillButton {
                                            implicitHeight: 32
                                            icon: "󰸞"
                                            text: "Apply & Restart"
                                            active: true
                                            enabled: !HermesService.llmBusy && page.selectedModelPath !== ""
                                            onClicked: HermesService.applyModelSettings(
                                                page.selectedModelPath, page.selectedMmprojPath,
                                                page.selectedBackend, page.selectedCtx,
                                                HermesService.reasoningEffort, page.selectedUseMtp,
                                                page.selectedKvCache, page.selectedEngine,
                                                page.selectedLoraPath, page.selectedLoraScale,
                                                page.selectedLoraAbliterated && page.loraDisableThinking
                                            )
                                        }
                                    }
                                }
                            }

                            // 3. Installed Local Models — two full-width separated boxes: Ternary vs Binary
                            // Box A: Ternary Models (PQ, PTQ1, TQ, BitNet -> PrismML llama.cpp)
                            PanelCard {
                                visible: !page.llmApiMode
                                Layout.fillWidth: true
                                ColumnLayout {
                                    width: parent.width; spacing: 8
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Text {
                                            text: "Ternary Models (PQ · PTQ1 · TQ)"
                                            font.family: Theme.fontFamily; font.pixelSize: 14; font.weight: Font.Bold; color: Theme.accent
                                        }
                                        Item { Layout.fillWidth: true }
                                        Text {
                                            text: ((HermesService.llmModels || []).filter(m => m.quant_family === "ternary" || m.is_ternary)).length + " installed · PrismML llama.cpp"
                                            font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.textMuted
                                        }
                                    }
                                    Text {
                                        visible: ((HermesService.llmModels || []).filter(m => m.quant_family === "ternary" || m.is_ternary)).length === 0
                                        text: "No ternary GGUFs installed. Download Bonsai 2 PQ2_0 below."
                                        font.pixelSize: 11; color: Theme.textMuted; wrapMode: Text.Wrap; Layout.fillWidth: true
                                    }
                                    Repeater {
                                        model: (HermesService.llmModels || []).filter(m => m.quant_family === "ternary" || m.is_ternary)
                                        delegate: Rectangle {
                                            id: tRow
                                            required property var modelData
                                            readonly property bool sel: page.selectedModelPath === modelData.path
                                            Layout.fillWidth: true; height: 48; radius: Theme.radiusMedium
                                            color: sel ? Qt.alpha(Theme.accent, 0.18) : Theme.cardElevatedIn(QsWindow.window)
                                            TapHandler {
                                                onTapped: {
                                                    page.selectedModelPath = tRow.modelData.path
                                                    page.selectedMmprojPath = tRow.modelData.suggested_mmproj || ""
                                                    vramDebounce.restart()
                                                }
                                            }
                                            RowLayout {
                                                anchors.fill: parent; anchors.margins: 10; spacing: 8
                                                Text {
                                                    Layout.fillWidth: true; elide: Text.ElideRight
                                                    text: tRow.modelData.name
                                                    font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text
                                                }
                                                Rectangle {
                                                    radius: 6; color: Qt.alpha(Theme.accent, 0.18)
                                                    implicitWidth: tqLbl.implicitWidth + 10; implicitHeight: 18
                                                    Text {
                                                        id: tqLbl; anchors.centerIn: parent
                                                        text: (tRow.modelData.quant && tRow.modelData.quant !== "unknown" ? tRow.modelData.quant : "PQ2") + " · Ternary"
                                                        font.pixelSize: 9; font.weight: Font.Bold; color: Theme.accent
                                                    }
                                                }
                                                Rectangle {
                                                    visible: !!tRow.modelData.suggested_mmproj
                                                    radius: 6; color: Qt.alpha(Theme.green, 0.2)
                                                    implicitWidth: tmmLbl.implicitWidth + 10; implicitHeight: 18
                                                    Text { id: tmmLbl; anchors.centerIn: parent; text: "+VISION"; font.pixelSize: 9; font.weight: Font.Bold; color: Theme.green }
                                                }
                                                Rectangle {
                                                    visible: !!tRow.modelData.has_mtp
                                                    radius: 6; color: Qt.alpha(Theme.blue, 0.2)
                                                    implicitWidth: tmtpLbl.implicitWidth + 10; implicitHeight: 18
                                                    Text { id: tmtpLbl; anchors.centerIn: parent; text: "+MTP"; font.pixelSize: 9; font.weight: Font.Bold; color: Theme.blue }
                                                }
                                                Text { text: tRow.modelData.size_gb + " GB"; font.family: Theme.fontMono; font.pixelSize: 12; color: Theme.textMuted }
                                                PillButton { implicitHeight: 24; text: "×"; onClicked: HermesService.deleteModel("llm", tRow.modelData.folder) }
                                            }
                                        }
                                    }
                                }
                            }

                            // Box B: Binary Models (Q, IQ, INT, FP, BF -> vllm.cpp & llama.cpp)
                            PanelCard {
                                visible: !page.llmApiMode
                                Layout.fillWidth: true
                                ColumnLayout {
                                    width: parent.width; spacing: 8
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Text {
                                            text: "Binary Models (Q · IQ · INT · FP · BF)"
                                            font.family: Theme.fontFamily; font.pixelSize: 14; font.weight: Font.Bold; color: Theme.green
                                        }
                                        Item { Layout.fillWidth: true }
                                        Text {
                                            text: ((HermesService.llmModels || []).filter(m => m.quant_family !== "ternary" && !m.is_ternary)).length + " installed · vllm.cpp & llama.cpp"
                                            font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.textMuted
                                        }
                                    }
                                    Text {
                                        visible: ((HermesService.llmModels || []).filter(m => m.quant_family !== "ternary" && !m.is_ternary)).length === 0
                                        text: "No binary GGUFs installed yet. Download Qwen 3.5 / Qwen 3 Q/IQ/INT/FP models below for vllm.cpp."
                                        font.pixelSize: 11; color: Theme.textMuted; wrapMode: Text.Wrap; Layout.fillWidth: true
                                    }
                                    Repeater {
                                        model: (HermesService.llmModels || []).filter(m => m.quant_family !== "ternary" && !m.is_ternary)
                                        delegate: Rectangle {
                                            id: bRow
                                            required property var modelData
                                            readonly property bool sel: page.selectedModelPath === modelData.path
                                            Layout.fillWidth: true; height: 48; radius: Theme.radiusMedium
                                            color: sel ? Qt.alpha(Theme.green, 0.18) : Theme.cardElevatedIn(QsWindow.window)
                                            TapHandler {
                                                onTapped: {
                                                    page.selectedModelPath = bRow.modelData.path
                                                    page.selectedMmprojPath = bRow.modelData.suggested_mmproj || ""
                                                    vramDebounce.restart()
                                                }
                                            }
                                            RowLayout {
                                                anchors.fill: parent; anchors.margins: 10; spacing: 8
                                                Text {
                                                    Layout.fillWidth: true; elide: Text.ElideRight
                                                    text: bRow.modelData.name
                                                    font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text
                                                }
                                                Rectangle {
                                                    radius: 6; color: Qt.alpha(Theme.green, 0.18)
                                                    implicitWidth: bqLbl.implicitWidth + 10; implicitHeight: 18
                                                    Text {
                                                        id: bqLbl; anchors.centerIn: parent
                                                        text: (bRow.modelData.quant && bRow.modelData.quant !== "unknown" ? bRow.modelData.quant + " · " : "") + "vllm.cpp Ready"
                                                        font.pixelSize: 9; font.weight: Font.Bold; color: Theme.green
                                                    }
                                                }
                                                Rectangle {
                                                    visible: !!bRow.modelData.suggested_mmproj
                                                    radius: 6; color: Qt.alpha(Theme.green, 0.2)
                                                    implicitWidth: bmmLbl.implicitWidth + 10; implicitHeight: 18
                                                    Text { id: bmmLbl; anchors.centerIn: parent; text: "+VISION"; font.pixelSize: 9; font.weight: Font.Bold; color: Theme.green }
                                                }
                                                Text { text: bRow.modelData.size_gb + " GB"; font.family: Theme.fontMono; font.pixelSize: 12; color: Theme.textMuted }
                                                PillButton { implicitHeight: 24; text: "×"; onClicked: HermesService.deleteModel("llm", bRow.modelData.folder) }
                                            }
                                        }
                                    }
                                }
                            }

                            // Box C: LoRA GGUF Adapters (PrismML llama.cpp --lora-scaled)
                            PanelCard {
                                visible: !page.llmApiMode
                                Layout.fillWidth: true
                                ColumnLayout {
                                    width: parent.width; spacing: 8
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Text {
                                            text: "LoRA GGUF Adapters"
                                            font.family: Theme.fontFamily; font.pixelSize: 14; font.weight: Font.Bold; color: Theme.accent
                                        }
                                        Rectangle {
                                            visible: page.selectedLoraPath !== ""
                                            radius: 6; color: Qt.alpha(Theme.accent, 0.2)
                                            implicitWidth: activeLoraBadge.implicitWidth + 12; implicitHeight: 20
                                            Text {
                                                id: activeLoraBadge
                                                anchors.centerIn: parent
                                                text: page.selectedLoraPath.split("/").pop() + " · ×" + page.selectedLoraScale.toFixed(2)
                                                font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.Bold; color: Theme.accent
                                            }
                                        }
                                        Item { Layout.fillWidth: true }
                                        PillButton {
                                            visible: page.selectedLoraPath !== ""
                                            implicitHeight: 26; text: "Disable LoRA"
                                            onClicked: {
                                                page.selectedLoraPath = ""
                                                vramDebounce.restart()
                                            }
                                        }
                                        PillButton {
                                            implicitHeight: 26; icon: "󰉋"; text: "Browse .gguf"
                                            onClicked: HermesService.pickLoraFile()
                                        }
                                    }

                                    Rectangle {
                                        visible: page.selectedEngine === "vllm-cpp" && page.selectedLoraPath !== ""
                                        Layout.fillWidth: true; radius: 8
                                        implicitHeight: loraVllmWarn.implicitHeight + 12
                                        color: Qt.alpha(Theme.yellow, 0.14)
                                        border.color: Qt.alpha(Theme.yellow, 0.5); border.width: 1
                                        Text {
                                            id: loraVllmWarn
                                            anchors.fill: parent; anchors.margins: 6; wrapMode: Text.Wrap
                                            text: "LoRA GGUF adapters require the PrismML llama.cpp engine. Switch Local Engine above before clicking Apply & Restart."
                                            font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.yellow
                                        }
                                    }

                                    RowLayout {
                                        visible: page.selectedLoraPath !== "" || (HermesService.loraModels || []).length > 0
                                        Layout.fillWidth: true; spacing: 10
                                        Text {
                                            text: "LoRA Adapter Scale"
                                            font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.text
                                        }
                                        Slider {
                                            Layout.fillWidth: true
                                            from: 0.10; to: 2.00; stepSize: 0.05
                                            value: page.selectedLoraScale
                                            onMoved: page.selectedLoraScale = Math.round(value * 20) / 20
                                            onPressedChanged: {
                                                if (!pressed && page.selectedLoraPath !== "" && page.selectedLoraPath === HermesService.activeLoraPath && HermesService.llmRunning)
                                                    HermesService.setLoraScaleLive(page.selectedLoraScale)
                                            }
                                        }
                                        Text {
                                            text: "×" + page.selectedLoraScale.toFixed(2)
                                            font.family: Theme.fontMono; font.pixelSize: 12; font.weight: Font.Bold; color: Theme.accent
                                        }
                                        PillButton {
                                            visible: Math.abs(page.selectedLoraScale - 1.0) > 0.01
                                            implicitHeight: 24
                                            text: "1.00× Exact"
                                            onClicked: {
                                                page.selectedLoraScale = 1.0
                                                if (page.selectedLoraPath !== "" && page.selectedLoraPath === HermesService.activeLoraPath && HermesService.llmRunning)
                                                    HermesService.setLoraScaleLive(1.0)
                                            }
                                        }
                                    }

                                    Rectangle {
                                        visible: page.selectedLoraAbliterated
                                        Layout.fillWidth: true; radius: 8
                                        implicitHeight: ablRow.implicitHeight + 14
                                        color: Qt.alpha(Theme.accent, 0.10)
                                        border.color: Qt.alpha(Theme.accent, 0.35); border.width: 1
                                        RowLayout {
                                            id: ablRow
                                            anchors.fill: parent; anchors.margins: 7; spacing: 8
                                            Text {
                                                Layout.fillWidth: true; wrapMode: Text.Wrap
                                                text: "Uncensored / Abliteration LoRA: 1.00× zeroes the refusal projection cleanly (2.00× overshoots). Disabling <think> keeps chain-of-thought from re-triggering refusals."
                                                font.family: Theme.fontFamily; font.pixelSize: 11; color: Theme.textMuted
                                            }
                                            PillButton {
                                                implicitHeight: 26
                                                text: page.loraDisableThinking ? "Disable <think>: ON" : "Disable <think>: OFF"
                                                active: page.loraDisableThinking
                                                onClicked: page.loraDisableThinking = !page.loraDisableThinking
                                            }
                                        }
                                    }

                                    Text {
                                        visible: (HermesService.loraModels || []).length === 0
                                        text: "No LoRA GGUF adapters found in ~/.hermes/.models/lora or ~/Downloads. Browse a local .gguf LoRA file or download one from Hugging Face below."
                                        font.pixelSize: 11; color: Theme.textMuted; wrapMode: Text.Wrap; Layout.fillWidth: true
                                    }

                                    Repeater {
                                        model: HermesService.loraModels || []
                                        delegate: Rectangle {
                                            id: lRow
                                            required property var modelData
                                            readonly property bool sel: page.selectedLoraPath === modelData.path
                                            Layout.fillWidth: true; height: 46; radius: Theme.radiusMedium
                                            color: sel ? Qt.alpha(Theme.accent, 0.18) : Theme.cardElevatedIn(QsWindow.window)
                                            TapHandler {
                                                onTapped: {
                                                    const deselecting = (page.selectedLoraPath === lRow.modelData.path)
                                                    page.selectedLoraPath = deselecting ? "" : lRow.modelData.path
                                                    if (!deselecting && lRow.modelData.is_abliterated)
                                                        page.selectedLoraScale = 1.0
                                                    vramDebounce.restart()
                                                }
                                            }
                                            RowLayout {
                                                anchors.fill: parent; anchors.margins: 10; spacing: 8
                                                Text {
                                                    Layout.fillWidth: true; elide: Text.ElideRight
                                                    text: lRow.modelData.name
                                                    font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.DemiBold; color: Theme.text
                                                }
                                                Rectangle {
                                                    radius: 6; color: Qt.alpha(Theme.accent, 0.18)
                                                    implicitWidth: lqLbl.implicitWidth + 10; implicitHeight: 18
                                                    Text {
                                                        id: lqLbl; anchors.centerIn: parent
                                                        text: (lRow.modelData.architecture ? (lRow.modelData.architecture.toUpperCase() + " · ") : "") + "LoRA GGUF"
                                                        font.pixelSize: 9; font.weight: Font.Bold; color: Theme.accent
                                                    }
                                                }
                                                Text { text: lRow.modelData.size_mb + " MB"; font.family: Theme.fontMono; font.pixelSize: 12; color: Theme.textMuted }
                                                PillButton { implicitHeight: 24; text: "×"; onClicked: HermesService.deleteModel("lora", lRow.modelData.folder) }
                                            }
                                        }
                                    }
                                }
                            }

                            // 4. Recommended Ternary Bonsai 2 (PQ2_0 + optional MTP) & Full HF Library (Local Mode ONLY)
                            PanelCard {
                                visible: !page.llmApiMode
                                Layout.fillWidth: true
                                ColumnLayout {
                                    width: parent.width; spacing: 10
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Text {
                                            Layout.fillWidth: true; elide: Text.ElideRight
                                            text: "Hugging Face Library (Download Models)"
                                            font.family: Theme.fontFamily; font.pixelSize: 15; font.weight: Font.Bold; color: Theme.text
                                        }
                                        PillButton {
                                            implicitHeight: 28
                                            text: page.showHfLlmHub ? "Hide HF Hub" : "Browse HF Models"
                                            active: page.showHfLlmHub
                                            onClicked: page.showHfLlmHub = !page.showHfLlmHub
                                        }
                                    }

                                    // Always-ready compact search bar
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        TextField {
                                            id: hfSearchField
                                            Layout.fillWidth: true
                                            placeholderText: "Search ALL Hugging Face GGUF models (e.g. qwen3, gemma, mistral, llama)..."
                                            color: Theme.text
                                            onAccepted: {
                                                page.showHfLlmHub = true
                                                HermesService.searchHf("llm", text)
                                            }
                                        }
                                        PillButton {
                                            implicitHeight: 34; text: "Search HF"
                                            onClicked: {
                                                page.showHfLlmHub = true
                                                HermesService.searchHf("llm", hfSearchField.text)
                                            }
                                        }
                                    }

                                    ColumnLayout {
                                        visible: page.showHfLlmHub || !!HermesService.hfProgress.active
                                        Layout.fillWidth: true; spacing: 10

                                        Flow {
                                            Layout.fillWidth: true; spacing: 8
                                            PillButton {
                                                implicitHeight: 26
                                                text: page.hfWithMmproj ? "Auto mmproj: ON" : "Auto mmproj: OFF"
                                                active: page.hfWithMmproj
                                                onClicked: page.hfWithMmproj = !page.hfWithMmproj
                                            }
                                            PillButton {
                                                implicitHeight: 26
                                                text: page.hfWithMtp ? "Include MTP: ON" : "Include MTP: OFF"
                                                active: page.hfWithMtp
                                                onClicked: page.hfWithMtp = !page.hfWithMtp
                                            }
                                        }

                                        // Download Progress Strip
                                        ColumnLayout {
                                            visible: !!HermesService.hfProgress.active
                                            Layout.fillWidth: true; spacing: 4
                                            Rectangle {
                                                Layout.fillWidth: true; height: 8; radius: 4; color: Theme.cardElevatedIn(QsWindow.window); clip: true
                                                Rectangle {
                                                    height: parent.height; radius: 4; color: Theme.accent
                                                    width: parent.width * Math.max(0.02, Math.min(1.0, HermesService.hfProgress.progress || 0))
                                                }
                                            }
                                            Text {
                                                text: "Downloading " + (HermesService.hfProgress.current_file || "") + " — "
                                                    + (HermesService.hfProgress.downloaded_mb || 0) + " / " + (HermesService.hfProgress.total_mb || "?") + " MB"
                                                font.family: Theme.fontMono; font.pixelSize: 11; color: Theme.accent
                                            }
                                        }

                                        // Recommended Ternary (PQ/PTQ1) & Binary (Q/IQ/INT/FP) Grids
                                        Text {
                                            text: "Ternary GGUF Presets (PQ2_0 / PTQ1 · PrismML)"
                                            font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.Bold; color: Theme.accent
                                        }
                                        Flow {
                                            Layout.fillWidth: true; spacing: 8
                                            Repeater {
                                                model: (HermesService.hfRecommended || []).filter(r => r.quant_family === "ternary")
                                                delegate: Rectangle {
                                                    id: recCardT
                                                    required property var modelData
                                                    width: Math.max(240, (parent.width - 24) / 2)
                                                    implicitHeight: recColT.implicitHeight + 16
                                                    radius: Theme.radiusMedium
                                                    color: Qt.alpha(Theme.accent, 0.12)
                                                    ColumnLayout {
                                                        id: recColT
                                                        anchors.fill: parent; anchors.margins: 10; spacing: 4
                                                        Text { text: recCardT.modelData.title || ""; font.weight: Font.Bold; font.pixelSize: 13; color: Theme.text }
                                                        Text { text: recCardT.modelData.size_label || ""; font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.textMuted }
                                                        PillButton {
                                                            Layout.fillWidth: true; implicitHeight: 26
                                                            text: "Install PQ2_0" + (recCardT.modelData.mtp && page.hfWithMtp ? " + MTP" : "")
                                                            enabled: !HermesService.hfBusy
                                                            onClicked: HermesService.installHfLlm(
                                                                recCardT.modelData.repo_id,
                                                                recCardT.modelData.filename,
                                                                page.hfWithMmproj,
                                                                page.hfWithMtp && !!recCardT.modelData.mtp
                                                            )
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        Text {
                                            text: "Binary GGUF Presets (Q / IQ / INT / FP · vllm.cpp & llama.cpp)"
                                            font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.Bold; color: Theme.green
                                        }
                                        Flow {
                                            Layout.fillWidth: true; spacing: 8
                                            Repeater {
                                                model: (HermesService.hfRecommended || []).filter(r => r.quant_family !== "ternary")
                                                delegate: Rectangle {
                                                    id: recCardB
                                                    required property var modelData
                                                    width: Math.max(240, (parent.width - 24) / 2)
                                                    implicitHeight: recColB.implicitHeight + 16
                                                    radius: Theme.radiusMedium
                                                    color: Qt.alpha(Theme.green, 0.12)
                                                    ColumnLayout {
                                                        id: recColB
                                                        anchors.fill: parent; anchors.margins: 10; spacing: 4
                                                        Text { text: recCardB.modelData.title || ""; font.weight: Font.Bold; font.pixelSize: 13; color: Theme.text }
                                                        Text { text: recCardB.modelData.size_label || ""; font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.textMuted }
                                                        PillButton {
                                                            Layout.fillWidth: true; implicitHeight: 26
                                                            text: "Install " + (recCardB.modelData.quant || "GGUF") + " (vllm.cpp)"
                                                            enabled: !HermesService.hfBusy
                                                            onClicked: HermesService.installHfLlm(
                                                                recCardB.modelData.repo_id,
                                                                recCardB.modelData.filename,
                                                                page.hfWithMmproj,
                                                                false
                                                            )
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        Repeater {
                                            model: HermesService.hfResults.slice(0, 12)
                                            delegate: Rectangle {
                                                id: hfRow
                                                required property var modelData
                                                Layout.fillWidth: true; height: 42; radius: 10
                                                color: Theme.cardElevatedIn(QsWindow.window)
                                                border.width: 1; border.color: Theme.cardBorderIn(QsWindow.window)
                                                RowLayout {
                                                    anchors.fill: parent; anchors.margins: 8; spacing: 8
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: hfRow.modelData.title || hfRow.modelData.repo_id
                                                        font.family: Theme.fontMono; font.pixelSize: 12; color: Theme.text
                                                        elide: Text.ElideRight
                                                    }
                                                    Text { text: hfRow.modelData.size_label || ""; font.pixelSize: 10; color: Theme.textMuted }
                                                    PillButton {
                                                        implicitHeight: 26; text: "Browse Files"
                                                        onClicked: HermesService.inspectHfRepo(hfRow.modelData.repo_id)
                                                    }
                                                }
                                            }
                                        }

                                        // Repo file inspector when user clicks "Browse Files"
                                        ColumnLayout {
                                            visible: (HermesService.hfRepoFiles.gguf || []).length > 0 || (HermesService.hfRepoFiles.lora || []).length > 0
                                            Layout.fillWidth: true; spacing: 6
                                            Text {
                                                text: "Files in " + (HermesService.hfRepoFiles.repo_id || "")
                                                font.family: Theme.fontMono; font.pixelSize: 12; font.weight: Font.Bold; color: Theme.accent
                                            }
                                            Repeater {
                                                model: HermesService.hfRepoFiles.lora || []
                                                delegate: Rectangle {
                                                    id: flRow
                                                    required property var modelData
                                                    Layout.fillWidth: true; height: 36; radius: 8
                                                    color: Qt.alpha(Theme.accent, 0.14); border.color: Theme.accent; border.width: 1
                                                    RowLayout {
                                                        anchors.fill: parent; anchors.margins: 8
                                                        Text { Layout.fillWidth: true; text: "[LoRA] " + flRow.modelData.path; font.family: Theme.fontMono; font.pixelSize: 11; color: Theme.text; elide: Text.ElideMiddle }
                                                        Text { text: flRow.modelData.size_mb + " MB"; font.family: Theme.fontMono; font.pixelSize: 11; color: Theme.textMuted }
                                                        PillButton {
                                                            implicitHeight: 24; text: "Download LoRA"
                                                            enabled: !HermesService.hfBusy
                                                            onClicked: HermesService.installHfLora(HermesService.hfRepoFiles.repo_id, flRow.modelData.path)
                                                        }
                                                    }
                                                }
                                            }
                                            Repeater {
                                                model: HermesService.hfRepoFiles.gguf || []
                                                delegate: Rectangle {
                                                    id: fRow
                                                    required property var modelData
                                                    Layout.fillWidth: true; height: 36; radius: 8
                                                    color: Qt.alpha(Theme.accent, 0.1); border.color: Theme.border; border.width: 1
                                                    RowLayout {
                                                        anchors.fill: parent; anchors.margins: 8
                                                        Text { Layout.fillWidth: true; text: fRow.modelData.path; font.family: Theme.fontMono; font.pixelSize: 11; color: Theme.text; elide: Text.ElideMiddle }
                                                        Text { text: fRow.modelData.size_mb + " MB"; font.family: Theme.fontMono; font.pixelSize: 11; color: Theme.textMuted }
                                                        PillButton {
                                                            implicitHeight: 24; text: "Download"
                                                            enabled: !HermesService.hfBusy
                                                            onClicked: HermesService.installHfLlm(HermesService.hfRepoFiles.repo_id, fRow.modelData.path, page.hfWithMmproj, page.hfWithMtp)
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // 5. Quiet Runtime Benchmark (Local Mode ONLY, collapsible)
                            PanelCard {
                                visible: !page.llmApiMode
                                Layout.fillWidth: true
                                ColumnLayout {
                                    width: parent.width; spacing: 10

                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Text {
                                            text: "Quiet Runtime Benchmark"
                                            font.family: Theme.fontFamily; font.pixelSize: 15; font.weight: Font.Bold; color: Theme.text
                                        }
                                        Item { Layout.fillWidth: true }
                                        PillButton {
                                            visible: HermesService.benchmarkResults.length > 0
                                            implicitHeight: 26
                                            text: "Clear Results"
                                            onClicked: HermesService.clearBenchmarks()
                                        }
                                        PillButton {
                                            implicitHeight: 28
                                            text: (page.showBenchmarkPanel || HermesService.benchmarkBusy || HermesService.benchmarkResults.length > 0) ? "Hide" : "Benchmark"
                                            active: page.showBenchmarkPanel
                                            onClicked: page.showBenchmarkPanel = !page.showBenchmarkPanel
                                        }
                                    }

                                    ColumnLayout {
                                        visible: page.showBenchmarkPanel || HermesService.benchmarkBusy || HermesService.benchmarkResults.length > 0 || HermesService.benchmarkError !== ""
                                        Layout.fillWidth: true; spacing: 10

                                        Text {
                                            Layout.fillWidth: true; wrapMode: Text.Wrap
                                            text: "Reloads " + (page.selectedModelPath ? page.selectedModelPath.split("/").pop() : "none")
                                                + " (" + page.selectedKvCache.toUpperCase() + " KV" + (page.selectedUseMtp ? " + MTP" : "")
                                                + ") quietly to measure startup & token/s."
                                            font.family: Theme.fontFamily; font.pixelSize: 11; color: Theme.textMuted
                                        }

                                        Flow {
                                            Layout.fillWidth: true; spacing: 8
                                            Repeater {
                                                model: (HermesService.hardwareInfo.backends || []).filter(b => !!b.compatible && (page.selectedEngine !== "vllm-cpp" || b.id === "vulkan" || b.id === "cpu"))
                                                delegate: PillButton {
                                                    required property var modelData
                                                    implicitHeight: 30
                                                    text: modelData.label + (modelData.ready ? "" : " (Not Ready)")
                                                    active: page.benchBackend === modelData.id
                                                    enabled: !HermesService.benchmarkBusy
                                                    onClicked: page.benchBackend = modelData.id
                                                }
                                            }
                                        }

                                    PillButton {
                                        implicitHeight: 32
                                        icon: "󰓅"
                                        text: HermesService.benchmarkBusy ? ("Benchmarking " + page.benchBackend.toUpperCase() + "...") : ("Run " + page.benchBackend.toUpperCase() + " Benchmark")
                                        active: true
                                        enabled: !HermesService.benchmarkBusy && !HermesService.llmBusy && page.selectedModelPath !== ""
                                        onClicked: HermesService.runRuntimeBenchmark(
                                            page.benchBackend,
                                            page.selectedModelPath,
                                            page.selectedMmprojPath,
                                            page.selectedCtx,
                                            page.selectedKvCache,
                                            page.selectedUseMtp,
                                            page.selectedEngine,
                                            page.selectedLoraPath,
                                            page.selectedLoraScale
                                        )
                                    }

                                    Rectangle {
                                        visible: HermesService.benchmarkError !== ""
                                        Layout.fillWidth: true
                                        implicitHeight: benchErrTxt.implicitHeight + 16
                                        radius: 8
                                        color: Qt.alpha(Theme.red, 0.14)
                                        border.color: Theme.red; border.width: 1
                                        Text {
                                            id: benchErrTxt
                                            anchors.fill: parent; anchors.margins: 8
                                            text: HermesService.benchmarkError
                                            wrapMode: Text.Wrap
                                            font.family: Theme.fontMono; font.pixelSize: 11; color: Theme.red
                                        }
                                    }

                                    // Comparison Table of Benchmarked Runtimes
                                    ColumnLayout {
                                        visible: HermesService.benchmarkResults.length > 0
                                        Layout.fillWidth: true; spacing: 6

                                        Rectangle {
                                            Layout.fillWidth: true; height: 28; radius: 6
                                            color: Qt.alpha(Theme.accent, 0.14)
                                            RowLayout {
                                                anchors.fill: parent; anchors.margins: 8; spacing: 6
                                                Text { Layout.preferredWidth: 64; text: "Runtime"; font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.Bold; color: Theme.accent }
                                                Text { Layout.preferredWidth: 62; text: "Startup"; font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.Bold; color: Theme.accent }
                                                Text { Layout.preferredWidth: 80; text: "Prompt"; font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.Bold; color: Theme.accent }
                                                Text { Layout.preferredWidth: 82; text: "Decode"; font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.Bold; color: Theme.accent }
                                                Text { Layout.preferredWidth: 62; text: "TTFT"; font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.Bold; color: Theme.accent }
                                                Text { Layout.preferredWidth: 58; text: "RSS"; font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.Bold; color: Theme.accent }
                                                Text { Layout.fillWidth: true; text: "KV / MTP"; font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.Bold; color: Theme.accent }
                                            }
                                        }

                                        Repeater {
                                            model: HermesService.benchmarkResults
                                            delegate: Rectangle {
                                                required property var modelData
                                                Layout.fillWidth: true; height: 34; radius: 6
                                                color: Theme.cardElevatedIn(QsWindow.window)
                                                border.color: Theme.cardBorderIn(QsWindow.window); border.width: 1
                                                RowLayout {
                                                    anchors.fill: parent; anchors.margins: 8; spacing: 6
                                                    Text { Layout.preferredWidth: 64; text: String(modelData.backend || "").toUpperCase(); font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.Bold; color: Theme.text }
                                                    Text { Layout.preferredWidth: 62; text: (modelData.startup_s || 0) + "s"; font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.text }
                                                    Text { Layout.preferredWidth: 80; text: (modelData.prompt_tok_s || 0) + " t/s"; font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.blue }
                                                    Text { Layout.preferredWidth: 82; text: (modelData.tok_s || 0) + " t/s"; font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.Bold; color: Theme.green }
                                                    Text { Layout.preferredWidth: 62; text: Math.round(modelData.ttft_ms || 0) + "ms"; font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.textMuted }
                                                    Text { Layout.preferredWidth: 58; text: (modelData.rss_mb || 0) + "MB"; font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.textMuted }
                                                    Text {
                                                        Layout.fillWidth: true; elide: Text.ElideRight
                                                        text: String(modelData.kv_cache || "q8_0").toUpperCase()
                                                            + (modelData.use_mtp ? (" · MTP " + (modelData.draft_accept_pct || 0) + "%") : "")
                                                        font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.textMuted
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    }
                                }
                            }
                        }
                    }

                    // ══ TAB 3: VOICE (STT / TTS / VOICE CLONE — LOCAL VS API) ═
                    ScrollView {
                        visible: HermesService.activeTab === "voices"
                        anchors.fill: parent
                        anchors.margins: 18
                        contentWidth: availableWidth
                        clip: true

                        ColumnLayout {
                            width: parent.width; spacing: 14

                            Row {
                                spacing: 8
                                PillButton {
                                    implicitHeight: 30
                                    icon: "󰔊"
                                    text: "Voice Studio (STT & TTS)"
                                    active: HermesService.activeTab === "voices"
                                    onClicked: { HermesService.activeTab = "voices"; root._refreshTabData("voices") }
                                }
                                PillButton {
                                    implicitHeight: 30
                                    icon: "󰍬"
                                    text: "Wake Word Spotter"
                                    active: HermesService.activeTab === "wakeword"
                                    onClicked: { HermesService.activeTab = "wakeword"; root._refreshTabData("wakeword") }
                                }
                            }

                            // 1. Speech-to-Text (STT) — Clean Local vs API Switcher
                            PanelCard {
                                Layout.fillWidth: true
                                ColumnLayout {
                                    width: parent.width; spacing: 10
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Text { text: "Speech-to-Text (STT)"; font.pixelSize: 15; font.weight: Font.Bold; color: Theme.text }
                                        Item { Layout.fillWidth: true }
                                        Text { text: "Active: " + HermesService.sttProvider; font.family: Theme.fontMono; font.pixelSize: 11; color: Theme.accent }
                                    }

                                    // Segmented toggle: Local ONNX vs Cloud API
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        PillButton {
                                            implicitHeight: 30; icon: "󰍛"; text: "Local ONNX"
                                            active: !page.sttApiMode
                                            onClicked: {
                                                page.sttApiMode = false
                                                if ((HermesService.sttProvider || "").indexOf("sherpa_") !== 0 && (HermesService.sttModels || []).length > 0) {
                                                    const m = HermesService.sttModels[0]
                                                    HermesService.setSttModel(m.provider, m.path, "en")
                                                }
                                            }
                                        }
                                        PillButton {
                                            implicitHeight: 30; icon: "󰅟"; text: "Cloud API"
                                            active: page.sttApiMode
                                            onClicked: page.sttApiMode = true
                                        }
                                        Item { Layout.fillWidth: true }
                                        PillButton {
                                            visible: !page.sttApiMode
                                            implicitHeight: 28
                                            text: page.showSttHf ? "Hide HF" : "Download More"
                                            active: page.showSttHf
                                            onClicked: page.showSttHf = !page.showSttHf
                                        }
                                    }

                                    // Local ONNX STT section ONLY
                                    ColumnLayout {
                                        visible: !page.sttApiMode
                                        Layout.fillWidth: true; spacing: 8

                                        Flow {
                                            Layout.fillWidth: true; spacing: 8
                                            Repeater {
                                                model: HermesService.sttModels
                                                delegate: RowLayout {
                                                    required property var modelData
                                                    spacing: 3
                                                    PillButton {
                                                        implicitHeight: 30
                                                        text: modelData.name + " (" + modelData.provider.replace("sherpa_", "") + ")"
                                                        active: HermesService.sttProvider === modelData.provider && HermesService.sttModelDir === modelData.path
                                                        onClicked: HermesService.setSttModel(modelData.provider, modelData.path, "en")
                                                    }
                                                    PillButton {
                                                        implicitHeight: 30
                                                        text: "×"
                                                        onClicked: HermesService.deleteModel("stt", modelData.path)
                                                    }
                                                }
                                            }
                                        }

                                        ColumnLayout {
                                            visible: page.showSttHf
                                            Layout.fillWidth: true; spacing: 6
                                            RowLayout {
                                                Layout.fillWidth: true; spacing: 8
                                                TextField {
                                                    id: sttSearchBox
                                                    Layout.fillWidth: true
                                                    placeholderText: "Search SenseVoice or Whisper (sherpa-onnx)..."
                                                    onAccepted: {
                                                        page.showSttHf = true
                                                        HermesService.searchHf("stt", text)
                                                    }
                                                }
                                                PillButton {
                                                    implicitHeight: 32; text: "Search HF"
                                                    onClicked: {
                                                        page.showSttHf = true
                                                        HermesService.searchHf("stt", sttSearchBox.text)
                                                    }
                                                }
                                            }
                                            Repeater {
                                                model: (HermesService.hfResults || []).filter(r => r.provider && r.provider.indexOf("sherpa_") === 0)
                                                delegate: Rectangle {
                                                    id: sttHfRow
                                                    required property var modelData
                                                    Layout.fillWidth: true; height: 40; radius: 8
                                                    color: Theme.cardElevatedIn(QsWindow.window); border.color: Theme.cardBorderIn(QsWindow.window); border.width: 1
                                                    RowLayout {
                                                        anchors.fill: parent; anchors.margins: 8; spacing: 8
                                                        ColumnLayout {
                                                            Layout.fillWidth: true; spacing: 0
                                                            Text { text: sttHfRow.modelData.title; font.weight: Font.DemiBold; font.pixelSize: 12; color: Theme.text }
                                                            Text { text: sttHfRow.modelData.note || ""; font.pixelSize: 10; color: Theme.textMuted; elide: Text.ElideRight }
                                                        }
                                                        PillButton {
                                                            implicitHeight: 26
                                                            text: sttHfRow.modelData.installed ? "Reinstall" : "Install"
                                                            enabled: !HermesService.hfBusy
                                                            onClicked: HermesService.installHfSherpa("stt", sttHfRow.modelData.repo_id)
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // Cloud STT API section ONLY
                                    ColumnLayout {
                                        id: sttCloudBox
                                        visible: page.sttApiMode
                                        Layout.fillWidth: true; spacing: 8
                                        readonly property var selSttCat: ((HermesService.providersData.stt_catalog || []).find(c => c.id === page.sttCloudDraft)) || null
                                        readonly property string sttEnvKey: selSttCat ? (selSttCat.env_key || "") : ""
                                        readonly property var sttKeyInfo: ((HermesService.providersData.keys || {})[sttEnvKey]) || null

                                        Flow {
                                            Layout.fillWidth: true; spacing: 6
                                            Repeater {
                                                model: HermesService.providersData.stt_catalog || []
                                                delegate: PillButton {
                                                    required property var modelData
                                                    readonly property bool hasKey: modelData.env_key
                                                        ? !!(((HermesService.providersData.keys || {})[modelData.env_key] || {}).has_key)
                                                        : false
                                                    implicitHeight: 28
                                                    text: modelData.label + (hasKey ? " ✓" : "")
                                                    active: page.sttCloudDraft === modelData.id
                                                    onClicked: page.sttCloudDraft = modelData.id
                                                }
                                            }
                                        }
                                        RowLayout {
                                            Layout.fillWidth: true; spacing: 8
                                            TextField {
                                                Layout.fillWidth: true
                                                text: page.sttApiKeyDraft
                                                echoMode: page.sttShowKey ? TextInput.Normal : TextInput.Password
                                                placeholderText: sttCloudBox.sttEnvKey
                                                    + ((sttCloudBox.sttKeyInfo && sttCloudBox.sttKeyInfo.has_key)
                                                        ? (" (Saved: " + sttCloudBox.sttKeyInfo.mask + " — leave blank to keep)")
                                                        : " (Paste API key...)")
                                                onTextChanged: page.sttApiKeyDraft = text
                                            }
                                            PillButton {
                                                implicitHeight: 30; text: page.sttShowKey ? "Hide" : "Show"
                                                onClicked: page.sttShowKey = !page.sttShowKey
                                            }
                                            PillButton {
                                                implicitHeight: 30; text: "Save & Use STT"; active: true
                                                onClicked: {
                                                    const ko = {}
                                                    if (sttCloudBox.sttEnvKey && page.sttApiKeyDraft.trim() !== "")
                                                        ko[sttCloudBox.sttEnvKey] = page.sttApiKeyDraft.trim()
                                                    HermesService.saveProviderConfig({
                                                        api_keys: ko,
                                                        stt_provider: page.sttCloudDraft
                                                    }, "Active STT: " + page.sttCloudDraft)
                                                    page.sttApiKeyDraft = ""
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // 2. Text-to-Speech (TTS) — Clean Local vs API Switcher
                            PanelCard {
                                Layout.fillWidth: true
                                ColumnLayout {
                                    width: parent.width; spacing: 10
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Text { text: "Text-to-Speech (TTS)"; font.pixelSize: 15; font.weight: Font.Bold; color: Theme.text }
                                        Item { Layout.fillWidth: true }
                                        Text {
                                            text: HermesService.ttsProvider === "omnivoice" && !page.ttsApiMode
                                                ? ("Active: OmniVoice GPU" + (HermesService.activeVoiceRef ? " (Clone)" : ""))
                                                : (HermesService.ttsProvider === "zonos3" && !page.ttsApiMode
                                                    ? ("Active: ZONOS3-Mini" + (HermesService.activeVoiceRef ? " (Clone)" : ""))
                                                    : ((HermesService.ttsProvider === "pocket" || HermesService.activeVoiceRef) && !page.ttsApiMode
                                                        ? ("Active: Pocket TTS HQ Clone (" + HermesService.cloneSteps + " steps)")
                                                        : ("Active: " + HermesService.ttsProvider)))
                                            font.family: Theme.fontMono; font.pixelSize: 11; color: Theme.green
                                        }
                                    }

                                    // Segmented toggle: Local Voices vs Cloud API
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        PillButton {
                                            implicitHeight: 30; icon: "󰍛"; text: "Local Voices"
                                            active: !page.ttsApiMode
                                            onClicked: {
                                                page.ttsApiMode = false
                                                const localProvs = ["supertonic", "kokoro", "piper_sherpa", "omnivoice", "zonos3", "pocket", "piper", "neutts"]
                                                if (localProvs.indexOf(HermesService.ttsProvider || "") === -1 && (HermesService.ttsModels || []).length > 0) {
                                                    const m = (HermesService.ttsModels || []).find(x => x.valid !== false) || HermesService.ttsModels[0]
                                                    HermesService.setTtsModel(m.provider, m.path, 0, HermesService.ttsSpeed, false)
                                                }
                                            }
                                        }
                                        PillButton {
                                            implicitHeight: 30; icon: "󰅟"; text: "Cloud API"
                                            active: page.ttsApiMode
                                            onClicked: page.ttsApiMode = true
                                        }
                                        Item { Layout.fillWidth: true }
                                        PillButton {
                                            visible: !page.ttsApiMode
                                            implicitHeight: 28
                                            text: page.showTtsHf ? "Hide HF" : "Download More"
                                            active: page.showTtsHf
                                            onClicked: page.showTtsHf = !page.showTtsHf
                                        }
                                    }

                                    // Local TTS Engines, Built-in Speakers & Collapsible HF Downloader ONLY
                                    ColumnLayout {
                                        visible: !page.ttsApiMode
                                        Layout.fillWidth: true; spacing: 10

                                        // OmniVoice (Lightweight C++ GGML — CUDA/Vulkan/CPU · Clone + SFX Tags)
                                        Rectangle {
                                            Layout.fillWidth: true; implicitHeight: ovCol.implicitHeight + 16
                                            radius: Theme.radiusMedium
                                            color: HermesService.ttsProvider === "omnivoice" ? Qt.alpha(Theme.accent, 0.14) : Theme.cardElevatedIn(QsWindow.window)
                                            border.color: HermesService.ttsProvider === "omnivoice" ? Theme.accent : Theme.cardBorderIn(QsWindow.window); border.width: 1
                                            ColumnLayout {
                                                id: ovCol
                                                anchors.fill: parent; anchors.margins: 8; spacing: 6
                                                RowLayout {
                                                    Layout.fillWidth: true; spacing: 8
                                                    Text {
                                                        text: "OmniVoice (C++ · Clone + SFX Tags)"
                                                        font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.Bold; color: Theme.text
                                                    }
                                                    Rectangle {
                                                        radius: 6
                                                        color: Qt.alpha(HermesService.omnivoiceInfo.ready ? Theme.green : Theme.accent, 0.18)
                                                        implicitWidth: ovBadgeTxt.implicitWidth + 10; implicitHeight: 18
                                                        Text {
                                                            id: ovBadgeTxt; anchors.centerIn: parent
                                                            text: HermesService.omnivoiceInfo.ready
                                                                ? ("Ready · " + (HermesService.omnivoiceInfo.gpu_backend || "CPU").toUpperCase() + (HermesService.omnivoiceInfo.quant ? (" " + HermesService.omnivoiceInfo.quant) : ""))
                                                                : ("Not Installed · Will build " + ((HermesService.omnivoiceInfo.recommended_backend || HermesService.omnivoiceInfo.gpu_backend || "CPU").toUpperCase()))
                                                            font.pixelSize: 9; font.weight: Font.Bold
                                                            color: HermesService.omnivoiceInfo.ready ? Theme.green : Theme.accent
                                                        }
                                                    }
                                                    Item { Layout.fillWidth: true }
                                                    PillButton {
                                                        implicitHeight: 28
                                                        text: HermesService.omnivoiceInstallBusy
                                                            ? "Building..."
                                                            : (HermesService.omnivoiceInfo.ready
                                                                ? ("Rebuild " + (HermesService.omnivoiceInfo.gpu_backend || "GGML").toUpperCase())
                                                                : ("Download (" + ((HermesService.omnivoiceInfo.recommended_backend || HermesService.omnivoiceInfo.gpu_backend || "CPU").toUpperCase()) + ")"))
                                                        enabled: !HermesService.omnivoiceInstallBusy
                                                        onClicked: HermesService.installOmnivoice()
                                                    }
                                                    PillButton {
                                                        implicitHeight: 28
                                                        text: HermesService.ttsProvider === "omnivoice" ? "Active" : "Use OmniVoice"
                                                        active: HermesService.ttsProvider === "omnivoice"
                                                        enabled: !!HermesService.omnivoiceInfo.ready
                                                        onClicked: HermesService.saveProviderConfig({ tts_provider: "omnivoice" }, "Active TTS: OmniVoice (" + (HermesService.omnivoiceInfo.gpu_backend || "GGML").toUpperCase() + ")")
                                                    }
                                                    PillButton {
                                                        visible: HermesService.ttsProvider === "omnivoice"
                                                        implicitHeight: 28
                                                        text: "Test SFX"
                                                        onClicked: HermesService.speakText("Whoa! [surprise-ah] Wait, that actually worked! [laughter]", HermesService.activeVoiceRef)
                                                    }
                                                }
                                                Text {
                                                    visible: !!HermesService.omnivoiceInfo.error && !HermesService.omnivoiceInfo.ready
                                                    Layout.fillWidth: true; wrapMode: Text.Wrap
                                                    text: HermesService.omnivoiceInfo.error || ""
                                                    font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.textMuted
                                                }
                                            }
                                        }

                                        // Zyphra ZONOS3-Mini (C++ GGML · Vulkan/CPU · 44.1kHz · 43 Languages + Zero-Shot Clone)
                                        Rectangle {
                                            Layout.fillWidth: true; implicitHeight: z3Col.implicitHeight + 16
                                            radius: Theme.radiusMedium
                                            color: HermesService.ttsProvider === "zonos3" ? Qt.alpha(Theme.accent, 0.14) : Theme.cardElevatedIn(QsWindow.window)
                                            border.color: HermesService.ttsProvider === "zonos3" ? Theme.accent : Theme.cardBorderIn(QsWindow.window); border.width: 1
                                            ColumnLayout {
                                                id: z3Col
                                                anchors.fill: parent; anchors.margins: 8; spacing: 6
                                                RowLayout {
                                                    Layout.fillWidth: true; spacing: 6
                                                    Text {
                                                        Layout.fillWidth: true
                                                        elide: Text.ElideRight
                                                        text: "ZONOS3-Mini (44.1kHz + Clone)"
                                                        font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.Bold; color: Theme.text
                                                    }
                                                    Rectangle {
                                                        radius: 6
                                                        color: Qt.alpha(HermesService.zonos3Info.ready ? Theme.green : Theme.accent, 0.18)
                                                        implicitWidth: z3BadgeTxt.implicitWidth + 10; implicitHeight: 18
                                                        Text {
                                                            id: z3BadgeTxt; anchors.centerIn: parent
                                                            text: HermesService.zonos3Info.ready
                                                                ? ("Ready · " + (HermesService.zonos3Info.gpu_backend || "CPU").toUpperCase() + (HermesService.zonos3Info.has_cloning ? " + Clone" : ""))
                                                                : (((HermesService.zonos3Info.recommended_backend || HermesService.zonos3Info.gpu_backend || "CPU").toUpperCase()) + " · ~1.16 GB")
                                                            font.pixelSize: 9; font.weight: Font.Bold
                                                            color: HermesService.zonos3Info.ready ? Theme.green : Theme.accent
                                                        }
                                                    }
                                                    PillButton {
                                                        implicitHeight: 28
                                                        text: HermesService.zonos3InstallBusy
                                                            ? "Building..."
                                                            : (HermesService.zonos3Info.ready
                                                                ? ("Rebuild " + (HermesService.zonos3Info.gpu_backend || "GGML").toUpperCase())
                                                                : ("Install (" + ((HermesService.zonos3Info.recommended_backend || HermesService.zonos3Info.gpu_backend || "CPU").toUpperCase()) + ")"))
                                                        enabled: !HermesService.zonos3InstallBusy
                                                        onClicked: HermesService.installZonos3()
                                                    }
                                                    PillButton {
                                                        implicitHeight: 28
                                                        text: HermesService.ttsProvider === "zonos3" ? "Active" : "Use ZONOS3"
                                                        active: HermesService.ttsProvider === "zonos3"
                                                        enabled: !!HermesService.zonos3Info.ready
                                                        onClicked: HermesService.saveProviderConfig({ tts_provider: "zonos3" }, "Active TTS: ZONOS3-Mini (" + (HermesService.zonos3Info.gpu_backend || "GGML").toUpperCase() + ")")
                                                    }
                                                }
                                                Text {
                                                    visible: !!HermesService.zonos3Info.error && !HermesService.zonos3Info.ready
                                                    Layout.fillWidth: true; wrapMode: Text.Wrap
                                                    text: HermesService.zonos3Info.error || ""
                                                    font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.textMuted
                                                }
                                            }
                                        }

                                        Flow {
                                            Layout.fillWidth: true; spacing: 8
                                            Repeater {
                                                model: HermesService.ttsModels
                                                delegate: RowLayout {
                                                    required property var modelData
                                                    spacing: 3
                                                    PillButton {
                                                        implicitHeight: 30
                                                        text: modelData.name + " (" + modelData.provider + (modelData.is_ncnn ? " · NCNN invalid" : "") + ")"
                                                        active: HermesService.ttsProvider === modelData.provider && HermesService.ttsModelDir === modelData.path
                                                        onClicked: {
                                                            if (modelData.is_ncnn)
                                                                HermesService.statusNotice = "NCNN model incompatible with sherpa-onnx — delete & install ONNX vits-piper instead"
                                                            else
                                                                HermesService.setTtsModel(modelData.provider, modelData.path, 0, HermesService.ttsSpeed, true)
                                                        }
                                                    }
                                                    PillButton {
                                                        implicitHeight: 30
                                                        text: "×"
                                                        onClicked: HermesService.deleteModel("tts", modelData.path)
                                                    }
                                                }
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true; spacing: 10
                                            Text { text: "Speaker (" + (HermesService.builtinSpeakers || []).length + "):"; font.pixelSize: 12; color: Theme.text }
                                            ComboBox {
                                                id: speakerCombo
                                                Layout.fillWidth: true
                                                textRole: "name"
                                                valueRole: "id"
                                                model: HermesService.builtinSpeakers
                                                currentIndex: Math.max(0, (HermesService.builtinSpeakers || []).findIndex(s => s.id === HermesService.ttsSid))
                                                onActivated: {
                                                    const item = HermesService.builtinSpeakers[currentIndex]
                                                    if (item)
                                                        HermesService.setTtsModel(HermesService.ttsProvider, HermesService.ttsModelDir, item.id, HermesService.ttsSpeed, true)
                                                }
                                            }
                                            PillButton {
                                                implicitHeight: 32; text: "Test Voice"
                                                onClicked: HermesService.speakText("Hello, I am Atrium AI, your local operating system assistant.", "")
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true; spacing: 10
                                            Text { text: "Speed: " + HermesService.ttsSpeed.toFixed(2) + "x"; font.family: Theme.fontMono; font.pixelSize: 11; color: Theme.textMuted }
                                            Slider {
                                                Layout.fillWidth: true; from: 0.7; to: 1.6; stepSize: 0.05; value: HermesService.ttsSpeed
                                                onMoved: HermesService.setTtsModel(HermesService.ttsProvider, HermesService.ttsModelDir, HermesService.ttsSid, Number(value.toFixed(2)), false)
                                            }
                                        }

                                        ColumnLayout {
                                            visible: page.showTtsHf
                                            Layout.fillWidth: true; spacing: 6
                                            RowLayout {
                                                Layout.fillWidth: true; spacing: 8
                                                TextField {
                                                    id: ttsSearchBox
                                                    Layout.fillWidth: true
                                                    placeholderText: "Search Piper or Kokoro (sherpa) on Hugging Face..."
                                                    onAccepted: {
                                                        page.showTtsHf = true
                                                        HermesService.searchHf("tts", text)
                                                    }
                                                }
                                                PillButton {
                                                    implicitHeight: 32; text: "Search HF"
                                                    onClicked: {
                                                        page.showTtsHf = true
                                                        HermesService.searchHf("tts", ttsSearchBox.text)
                                                    }
                                                }
                                            }
                                            Repeater {
                                                model: (HermesService.hfResults || []).filter(r => r.provider === "kokoro" || r.provider === "piper_sherpa")
                                                delegate: Rectangle {
                                                    id: ttsHfRow
                                                    required property var modelData
                                                    Layout.fillWidth: true; height: 40; radius: 8
                                                    color: Theme.cardElevatedIn(QsWindow.window); border.color: Theme.cardBorderIn(QsWindow.window); border.width: 1
                                                    RowLayout {
                                                        anchors.fill: parent; anchors.margins: 8; spacing: 8
                                                        ColumnLayout {
                                                            Layout.fillWidth: true; spacing: 0
                                                            Text { text: ttsHfRow.modelData.title; font.weight: Font.DemiBold; font.pixelSize: 12; color: Theme.text }
                                                            Text { text: ttsHfRow.modelData.note || ""; font.pixelSize: 10; color: Theme.textMuted; elide: Text.ElideRight }
                                                        }
                                                        PillButton {
                                                            implicitHeight: 26
                                                            text: ttsHfRow.modelData.installed ? "Reinstall" : "Install"
                                                            enabled: !HermesService.hfBusy
                                                            onClicked: HermesService.installHfSherpa("tts", ttsHfRow.modelData.repo_id)
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // Cloud TTS API Providers & Edge Neural ONLY
                                    ColumnLayout {
                                        id: ttsCloudBox
                                        visible: page.ttsApiMode
                                        Layout.fillWidth: true; spacing: 8
                                        readonly property var selTtsCat: ((HermesService.providersData.tts_catalog || []).find(c => c.id === page.ttsCloudDraft)) || null
                                        readonly property string ttsEnvKey: selTtsCat ? (selTtsCat.env_key || "") : ""
                                        readonly property var ttsKeyInfo: ((HermesService.providersData.keys || {})[ttsEnvKey]) || null

                                        Flow {
                                            Layout.fillWidth: true; spacing: 6
                                            Repeater {
                                                model: HermesService.providersData.tts_catalog || []
                                                delegate: PillButton {
                                                    required property var modelData
                                                    readonly property bool hasKey: modelData.env_key
                                                        ? !!(((HermesService.providersData.keys || {})[modelData.env_key] || {}).has_key)
                                                        : true
                                                    implicitHeight: 28
                                                    text: modelData.label + (modelData.env_key && hasKey ? " ✓" : "")
                                                    active: page.ttsCloudDraft === modelData.id
                                                    onClicked: {
                                                        page.ttsCloudDraft = modelData.id
                                                        const vs = modelData.voices || []
                                                        const savedV = ((HermesService.providersData.tts_voices || {})[modelData.id]) || ""
                                                        page.ttsVoiceDraft = savedV || (vs.length > 0 ? vs[0] : "")
                                                    }
                                                }
                                            }
                                        }
                                        Flow {
                                            visible: !!(ttsCloudBox.selTtsCat && (ttsCloudBox.selTtsCat.voices || []).length > 0)
                                            Layout.fillWidth: true; spacing: 6
                                            Repeater {
                                                model: (ttsCloudBox.selTtsCat && ttsCloudBox.selTtsCat.voices) ? ttsCloudBox.selTtsCat.voices : []
                                                delegate: PillButton {
                                                    required property string modelData
                                                    implicitHeight: 24; text: modelData
                                                    active: page.ttsVoiceDraft === modelData
                                                    onClicked: page.ttsVoiceDraft = modelData
                                                }
                                            }
                                        }
                                        RowLayout {
                                            Layout.fillWidth: true; spacing: 8
                                            TextField {
                                                visible: ttsCloudBox.ttsEnvKey !== ""
                                                Layout.fillWidth: true
                                                text: page.ttsApiKeyDraft
                                                echoMode: page.ttsShowKey ? TextInput.Normal : TextInput.Password
                                                placeholderText: ttsCloudBox.ttsEnvKey
                                                    + ((ttsCloudBox.ttsKeyInfo && ttsCloudBox.ttsKeyInfo.has_key)
                                                        ? (" (Saved: " + ttsCloudBox.ttsKeyInfo.mask + " — leave blank to keep)")
                                                        : " (Paste API key...)")
                                                onTextChanged: page.ttsApiKeyDraft = text
                                            }
                                            TextField {
                                                Layout.preferredWidth: page.ttsCloudDraft === "fish" ? 190 : 160
                                                text: page.ttsVoiceDraft
                                                placeholderText: page.ttsCloudDraft === "fish" ? "Reference ID (or clone below)" : "Voice ID..."
                                                onTextChanged: page.ttsVoiceDraft = text
                                            }
                                            PillButton {
                                                visible: ttsCloudBox.ttsEnvKey !== ""
                                                implicitHeight: 30; text: page.ttsShowKey ? "Hide" : "Show"
                                                onClicked: page.ttsShowKey = !page.ttsShowKey
                                            }
                                            PillButton {
                                                implicitHeight: 30; text: "Test"
                                                onClicked: HermesService.speakText("Hello, I am Atrium AI.", "")
                                            }
                                            PillButton {
                                                implicitHeight: 30; text: "Save & Use TTS"; active: true
                                                onClicked: {
                                                    const ko = {}
                                                    if (ttsCloudBox.ttsEnvKey && page.ttsApiKeyDraft.trim() !== "")
                                                        ko[ttsCloudBox.ttsEnvKey] = page.ttsApiKeyDraft.trim()
                                                    HermesService.saveProviderConfig({
                                                        api_keys: ko,
                                                        tts_provider: page.ttsCloudDraft,
                                                        tts_voice: page.ttsVoiceDraft.trim()
                                                    }, "Active TTS: " + page.ttsCloudDraft)
                                                    page.ttsApiKeyDraft = ""
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // 3. Zero-Shot Voice Cloning (Pocket TTS locally, or Fish Audio s2.1-pro-free in Cloud API)
                            PanelCard {
                                visible: !page.ttsApiMode || page.ttsCloudDraft === "fish" || HermesService.ttsProvider === "fish"
                                Layout.fillWidth: true
                                ColumnLayout {
                                    width: parent.width; spacing: 8
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text {
                                            text: (page.ttsApiMode && (page.ttsCloudDraft === "fish" || HermesService.ttsProvider === "fish"))
                                                ? "Zero-Shot Voice Cloning (Fish Audio s2.1-pro-free)"
                                                : (HermesService.ttsProvider === "omnivoice"
                                                    ? "Zero-Shot Voice Cloning (OmniVoice C++ · +SFX Tags)"
                                                    : (HermesService.ttsProvider === "zonos3"
                                                        ? "Zero-Shot Voice Cloning (ZONOS3-Mini · 44.1kHz)"
                                                        : "Zero-Shot Voice Cloning (Pocket TTS · HQ Flow)"))
                                            font.pixelSize: 15; font.weight: Font.Bold; color: Theme.text
                                        }
                                        Item { Layout.fillWidth: true }
                                        Text {
                                            text: HermesService.activeVoiceRef ? ("Active: " + HermesService.activeVoiceRef.split("/").pop()) : (HermesService.ttsProvider === "pocket" ? "Sample (Bria)" : "Off")
                                            font.family: Theme.fontMono; font.pixelSize: 11
                                            color: (HermesService.activeVoiceRef || HermesService.ttsProvider === "pocket") ? Theme.green : Theme.textMuted
                                        }
                                    }
                                    RowLayout {
                                        visible: !page.ttsApiMode && HermesService.ttsProvider !== "omnivoice" && HermesService.ttsProvider !== "zonos3"
                                        Layout.fillWidth: true; spacing: 6
                                        Text {
                                            text: "Pocket Flow Quality:"
                                            font.pixelSize: 11; font.weight: Font.DemiBold; color: Theme.textMuted
                                        }
                                        Repeater {
                                            model: [
                                                { steps: 5, label: "Fast (5)" },
                                                { steps: 8, label: "Balanced (8)" },
                                                { steps: 12, label: "HQ (12)" },
                                                { steps: 18, label: "Studio Ultra (18)" }
                                            ]
                                            delegate: PillButton {
                                                required property var modelData
                                                implicitHeight: 24
                                                active: HermesService.cloneSteps === modelData.steps
                                                text: modelData.label
                                                onClicked: {
                                                    HermesService.cloneSteps = modelData.steps
                                                    HermesService.updateConfig({ clone_steps: modelData.steps })
                                                    if (HermesService.ttsProvider !== "pocket" && !HermesService.activeVoiceRef)
                                                        HermesService.saveProviderConfig({ tts_provider: "pocket" }, "Pocket TTS HQ Clone (" + modelData.steps + " steps)")
                                                }
                                            }
                                        }
                                        Item { Layout.fillWidth: true }
                                        PillButton {
                                            implicitHeight: 24
                                            active: HermesService.ttsProvider === "pocket"
                                            text: HermesService.ttsProvider === "pocket" ? "Pocket Active" : "Use Pocket TTS"
                                            onClicked: HermesService.saveProviderConfig({ tts_provider: "pocket" }, "Active TTS: Pocket TTS HQ Clone")
                                        }
                                    }
                                    Text {
                                        Layout.fillWidth: true; wrapMode: Text.Wrap
                                        text: "1) Type what you will say below  →  2) Record (auto-denoised + loudness-leveled 24kHz WAV)  →  3) Paired with exact transcript, RVQ & ZONOS3 speaker embeddings."
                                        font.pixelSize: 11; color: Theme.textMuted
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        TextField { id: cloneNameField; Layout.fillWidth: true; placeholderText: "Voice profile name..." }
                                        PillButton {
                                            implicitHeight: 34
                                            text: "Sample Script"
                                            onClicked: cloneScriptField.text = "Hello! I'm calibrating my custom voice right now, speaking clearly with natural rhythm and expression."
                                        }
                                        PillButton {
                                            implicitHeight: 34
                                            icon: "󰍬"
                                            enabled: !HermesService.voiceCloneBusy
                                            text: HermesService.voiceCloneBusy
                                                ? "Building Clone..."
                                                : (HermesService.recordingCloneMic ? "Stop & Synthesize Clone" : "Record Script")
                                            active: HermesService.recordingCloneMic
                                            onClicked: HermesService.recordingCloneMic
                                                ? HermesService.stopVoiceCloneRecord(cloneScriptField.text)
                                                : HermesService.startVoiceCloneRecord(cloneNameField.text, cloneScriptField.text)
                                        }
                                        PillButton { implicitHeight: 34; enabled: !HermesService.voiceCloneBusy; text: "Import Audio"; onClicked: voiceImportDialog.open() }
                                        PillButton {
                                            visible: HermesService.activeVoiceRef !== ""
                                            implicitHeight: 34; text: "Clear Clone"
                                            onClicked: HermesService.setActiveVoiceRef("")
                                        }
                                    }
                                    TextArea {
                                        id: cloneScriptField
                                        Layout.fillWidth: true
                                        implicitHeight: 68
                                        wrapMode: TextArea.Wrap
                                        color: Theme.text
                                        placeholderText: "Type the exact lines you will speak (or leave blank to auto-transcribe)..."
                                        text: "Hello! I'm calibrating my custom voice right now, speaking clearly with natural rhythm and expression."
                                        background: Rectangle {
                                            radius: 8
                                            color: Theme.cardElevatedIn(QsWindow.window)
                                            border.color: cloneScriptField.activeFocus ? Theme.accent : Theme.cardBorderIn(QsWindow.window)
                                            border.width: 1
                                        }
                                    }
                                    Text {
                                        visible: HermesService.recordingCloneMic || HermesService.voiceCloneBusy
                                        Layout.fillWidth: true; wrapMode: Text.Wrap
                                        text: HermesService.recordingCloneMic
                                            ? "● Recording mic... Read the typed script above clearly (4–9s works best), then click Stop & Synthesize Clone."
                                            : "⏳ Aligning typed transcript & encoding high-precision RVQ voice codes (taking full quality pass)..."
                                        font.pixelSize: 11; font.weight: Font.Medium
                                        color: HermesService.recordingCloneMic ? Theme.red : Theme.accent
                                    }
                                    Repeater {
                                        model: HermesService.voices
                                        delegate: Rectangle {
                                            id: vRow
                                            required property var modelData
                                            Layout.fillWidth: true; height: 40; radius: 8
                                            color: modelData.active ? Qt.alpha(Theme.accent, 0.16) : Theme.cardElevatedIn(QsWindow.window)
                                            border.color: modelData.active ? Theme.accent : Theme.cardBorderIn(QsWindow.window); border.width: 1
                                            RowLayout {
                                                anchors.fill: parent; anchors.margins: 8; spacing: 8
                                                Text {
                                                    Layout.fillWidth: true
                                                    elide: Text.ElideRight
                                                    text: vRow.modelData.name + " (" + vRow.modelData.size_kb + " KB" + (vRow.modelData.has_rvq ? " · HQ RVQ" : "") + (vRow.modelData.has_emb ? " · Z3 Emb" : "") + ")"
                                                    font.pixelSize: 12; color: Theme.text
                                                }
                                                PillButton { implicitHeight: 24; text: "Test"; onClicked: HermesService.speakText("Voice clone check complete.", vRow.modelData.path) }
                                                PillButton { implicitHeight: 24; text: vRow.modelData.active ? "Active" : "Use"; active: vRow.modelData.active; onClicked: HermesService.setActiveVoiceRef(vRow.modelData.path) }
                                                PillButton { visible: !vRow.modelData.builtin; implicitHeight: 24; text: "×"; onClicked: HermesService.deleteVoice(vRow.modelData.path) }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ══ TAB 4: WAKEWORD & SHERPA TTS CALIBRATION ═══════════
                    ScrollView {
                        visible: HermesService.activeTab === "wakeword"
                        anchors.fill: parent
                        anchors.margins: 18
                        contentWidth: availableWidth
                        clip: true

                        ColumnLayout {
                            width: parent.width; spacing: 14

                            Row {
                                spacing: 8
                                PillButton {
                                    implicitHeight: 30
                                    icon: "󰔊"
                                    text: "Voice Studio (STT & TTS)"
                                    active: HermesService.activeTab === "voices"
                                    onClicked: { HermesService.activeTab = "voices"; root._refreshTabData("voices") }
                                }
                                PillButton {
                                    implicitHeight: 30
                                    icon: "󰍬"
                                    text: "Wake Word Spotter"
                                    active: HermesService.activeTab === "wakeword"
                                    onClicked: { HermesService.activeTab = "wakeword"; root._refreshTabData("wakeword") }
                                }
                            }

                            PanelCard {
                                Layout.fillWidth: true
                                ColumnLayout {
                                    width: parent.width; spacing: 10
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Text {
                                            Layout.fillWidth: true; wrapMode: Text.Wrap
                                            text: "Always-On Wakeword Spotter (Phonetic + TTS Calibrated)"
                                            font.pixelSize: 15; font.weight: Font.Bold; color: Theme.text
                                        }
                                        PillButton {
                                            implicitHeight: 30
                                            text: HermesService.wakewordEnabled ? "Wakeword: ON" : "Wakeword: OFF"
                                            active: HermesService.wakewordEnabled
                                            onClicked: HermesService.setWakeword(!HermesService.wakewordEnabled, page.wakePhraseDraft, page.wakeSensDraft)
                                        }
                                    }

                                    Text {
                                        text: "Presets (all calibrated & phonetic-aliased):"
                                        font.pixelSize: 12; color: Theme.textMuted
                                    }
                                    Flow {
                                        Layout.fillWidth: true; spacing: 8
                                        Repeater {
                                            model: ["hey atrium", "atrium", "hey computer", "jarvis", "hey anid", "hermes"]
                                            delegate: PillButton {
                                                required property string modelData
                                                implicitHeight: 30
                                                text: modelData
                                                active: page.wakePhraseDraft === modelData
                                                onClicked: {
                                                    page.wakePhraseDraft = modelData
                                                    HermesService.previewWakewordTokens(modelData)
                                                }
                                            }
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        TextField {
                                            id: wakeField
                                            Layout.fillWidth: true
                                            text: page.wakePhraseDraft
                                            placeholderText: "Type ANY custom wakeword phrase..."
                                            onTextEdited: page.wakePhraseDraft = text
                                        }
                                        PillButton {
                                            implicitHeight: 34; text: "Apply"; active: true
                                            onClicked: HermesService.setWakeword(true, page.wakePhraseDraft, page.wakeSensDraft)
                                        }
                                        PillButton {
                                            implicitHeight: 34
                                            text: HermesService.calibratingWakeword ? "Calibrating..." : "Calibrate TTS"
                                            enabled: !HermesService.calibratingWakeword
                                            onClicked: {
                                                HermesService.setWakeword(true, page.wakePhraseDraft, page.wakeSensDraft)
                                                HermesService.calibrateWakeword(page.wakePhraseDraft)
                                            }
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 10
                                        Text { text: "Sensitivity: " + page.wakeSensDraft.toFixed(2); font.family: Theme.fontMono; font.pixelSize: 11; color: Theme.textMuted }
                                        Slider {
                                            Layout.fillWidth: true; from: 0.1; to: 0.9; stepSize: 0.05; value: page.wakeSensDraft
                                            onMoved: page.wakeSensDraft = Number(value.toFixed(2))
                                        }
                                    }

                                    Text {
                                        visible: HermesService.lastCalibrationInfo !== ""
                                        text: HermesService.lastCalibrationInfo
                                        font.family: Theme.fontMono; font.pixelSize: 11; color: Theme.green
                                    }
                                    Text {
                                        text: "BPE Tokens: " + (HermesService.wakewordTokens || []).join(" · ")
                                        font.family: Theme.fontMono; font.pixelSize: 11; color: Theme.textMuted
                                    }
                                }
                            }
                        }
                    }

                    // ══ TAB 5: MEMORY, NOTES & ARTIFACTS ════════════════════
                    ScrollView {
                        visible: HermesService.activeTab === "memory"
                        anchors.fill: parent
                        anchors.margins: 18
                        contentWidth: availableWidth
                        clip: true

                        ColumnLayout {
                            width: parent.width; spacing: 14

                            Row {
                                spacing: 8
                                PillButton { implicitHeight: 30; icon: "󰒓"; text: "Preferences"; active: HermesService.activeTab === "settings"; onClicked: { HermesService.activeTab = "settings"; root._refreshTabData("settings") } }
                                PillButton { implicitHeight: 30; icon: "󰠮"; text: "Memory & Notes"; active: HermesService.activeTab === "memory"; onClicked: { HermesService.activeTab = "memory"; root._refreshTabData("memory") } }
                                PillButton { implicitHeight: 30; icon: "󰒋"; text: "Bridges & Tools"; active: HermesService.activeTab === "bridges"; onClicked: { HermesService.activeTab = "bridges"; root._refreshTabData("bridges") } }
                            }

                            PanelCard {
                                Layout.fillWidth: true
                                ColumnLayout {
                                    width: parent.width; spacing: 8
                                    Text { text: "Atrium AI Persistent Memory (~/.hermes/memories/MEMORY.md)"; font.pixelSize: 15; font.weight: Font.Bold; color: Theme.text }
                                    Repeater {
                                        model: HermesService.memoryData.memory_entries || []
                                        delegate: Rectangle {
                                            id: meRow
                                            required property string modelData
                                            required property int index
                                            Layout.fillWidth: true; implicitHeight: meTxt.implicitHeight + 14; radius: 8
                                            color: Theme.cardElevatedIn(QsWindow.window); border.color: Theme.cardBorderIn(QsWindow.window); border.width: 1
                                            RowLayout {
                                                anchors.fill: parent; anchors.margins: 8
                                                Text { id: meTxt; Layout.fillWidth: true; text: meRow.modelData; wrapMode: Text.Wrap; font.pixelSize: 12; color: Theme.text }
                                                Text {
                                                    text: "Delete"; color: Theme.red; font.pixelSize: 11
                                                    MouseArea {
                                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                        onClicked: {
                                                            const next = (HermesService.memoryData.memory_entries || []).slice()
                                                            next.splice(meRow.index, 1)
                                                            HermesService.saveMemory({ memory_entries: next })
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        TextField { Layout.fillWidth: true; text: page.newMemEntry; placeholderText: "Add persistent memory note..."; onTextEdited: page.newMemEntry = text }
                                        PillButton {
                                            implicitHeight: 32; text: "Add Memory"
                                            onClicked: {
                                                if (!page.newMemEntry.trim()) return
                                                const next = (HermesService.memoryData.memory_entries || []).slice()
                                                next.push(page.newMemEntry.trim())
                                                page.newMemEntry = ""
                                                HermesService.saveMemory({ memory_entries: next })
                                            }
                                        }
                                    }
                                }
                            }

                            PanelCard {
                                Layout.fillWidth: true
                                ColumnLayout {
                                    width: parent.width; spacing: 8
                                    Text { text: "User Profile Notes (~/.hermes/memories/USER.md)"; font.pixelSize: 15; font.weight: Font.Bold; color: Theme.text }
                                    Repeater {
                                        model: HermesService.memoryData.user_entries || []
                                        delegate: Rectangle {
                                            id: ueRow
                                            required property string modelData
                                            required property int index
                                            Layout.fillWidth: true; implicitHeight: ueTxt.implicitHeight + 14; radius: 8
                                            color: Theme.cardElevatedIn(QsWindow.window); border.color: Theme.cardBorderIn(QsWindow.window); border.width: 1
                                            RowLayout {
                                                anchors.fill: parent; anchors.margins: 8
                                                Text { id: ueTxt; Layout.fillWidth: true; text: ueRow.modelData; wrapMode: Text.Wrap; font.pixelSize: 12; color: Theme.text }
                                                Text {
                                                    text: "Delete"; color: Theme.red; font.pixelSize: 11
                                                    MouseArea {
                                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                        onClicked: {
                                                            const next = (HermesService.memoryData.user_entries || []).slice()
                                                            next.splice(ueRow.index, 1)
                                                            HermesService.saveMemory({ user_entries: next })
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        TextField { Layout.fillWidth: true; text: page.newUserEntry; placeholderText: "Add user preference / profile note..."; onTextEdited: page.newUserEntry = text }
                                        PillButton {
                                            implicitHeight: 32; text: "Add User Note"
                                            onClicked: {
                                                if (!page.newUserEntry.trim()) return
                                                const next = (HermesService.memoryData.user_entries || []).slice()
                                                next.push(page.newUserEntry.trim())
                                                page.newUserEntry = ""
                                                HermesService.saveMemory({ user_entries: next })
                                            }
                                        }
                                    }
                                }
                            }

                            PanelCard {
                                Layout.fillWidth: true
                                ColumnLayout {
                                    width: parent.width; spacing: 8
                                    Text { text: "System Identity (SOUL.md) & Workspace Artifacts"; font.pixelSize: 15; font.weight: Font.Bold; color: Theme.text }
                                    TextArea {
                                        id: soulArea
                                        Layout.fillWidth: true; Layout.preferredHeight: 110
                                        text: page.soulDraft
                                        wrapMode: TextEdit.Wrap
                                        color: Theme.text
                                        font.family: Theme.fontMono; font.pixelSize: 12
                                        onTextChanged: page.soulDraft = text
                                    }
                                    PillButton {
                                        implicitHeight: 30; text: "Save SOUL.md"; active: true
                                        onClicked: HermesService.saveMemory({ soul_text: page.soulDraft })
                                    }
                                    Repeater {
                                        model: (HermesService.memoryData.artifacts || []).slice(0, 12)
                                        delegate: Text {
                                            required property var modelData
                                            text: "• " + modelData.name + " (" + modelData.size_kb + " KB) — " + modelData.path
                                            font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.textMuted
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ══ TAB 6: OS TOOLS & TELEGRAM / DISCORD BRIDGES ══════
                    ScrollView {
                        visible: HermesService.activeTab === "bridges"
                        anchors.fill: parent
                        anchors.margins: 18
                        contentWidth: availableWidth
                        clip: true

                        ColumnLayout {
                            width: parent.width; spacing: 14

                            Row {
                                spacing: 8
                                PillButton { implicitHeight: 30; icon: "󰒓"; text: "Preferences"; active: HermesService.activeTab === "settings"; onClicked: { HermesService.activeTab = "settings"; root._refreshTabData("settings") } }
                                PillButton { implicitHeight: 30; icon: "󰠮"; text: "Memory & Notes"; active: HermesService.activeTab === "memory"; onClicked: { HermesService.activeTab = "memory"; root._refreshTabData("memory") } }
                                PillButton { implicitHeight: 30; icon: "󰒋"; text: "Bridges & Tools"; active: HermesService.activeTab === "bridges"; onClicked: { HermesService.activeTab = "bridges"; root._refreshTabData("bridges") } }
                            }

                            PanelCard {
                                Layout.fillWidth: true
                                ColumnLayout {
                                    width: parent.width; spacing: 8
                                    Text { text: "Live Screen Overlay, 2nd AI Cursor & Atrium OS Tools"; font.pixelSize: 15; font.weight: Font.Bold; color: Theme.text }
                                    Text {
                                        Layout.fillWidth: true; wrapMode: Text.Wrap
                                        text: "Tools active: screen_vision (100px/200px grid), screen_control (2nd AI cursor + click ripples), screen_annotate (instant vector overlay), anidos_system (RAM/CPU/volume/brightness/workspace/apps), anidos_clipboard (wl-copy/paste/cliphist), terminal, web_search."
                                        font.pixelSize: 12; color: Theme.textMuted
                                    }
                                    RowLayout {
                                        spacing: 8
                                        PillButton {
                                            implicitHeight: 32; text: "Test 2nd Cursor & Annotate"
                                            onClicked: {
                                                Quickshell.execDetached(["qs", "ipc", "call", "aiOverlay", "command",
                                                    JSON.stringify({ action: "cursor", x: 960, y: 540, state: "click", visible: true })])
                                                Quickshell.execDetached(["qs", "ipc", "call", "aiOverlay", "command",
                                                    JSON.stringify({ action: "ripple", x: 960, y: 540, button: "click" })])
                                                Quickshell.execDetached(["qs", "ipc", "call", "aiOverlay", "command",
                                                    JSON.stringify({ action: "annotate", op: "draw", banner: "Atrium AI Cursor & Annotation Layer Ready", duration_ms: 4000, shapes: [{ kind: "box", x: 840, y: 490, w: 240, h: 100, step: 1, text: "Target" }] })])
                                            }
                                        }
                                        PillButton {
                                            implicitHeight: 32; text: "Clear Overlay"
                                            onClicked: Quickshell.execDetached(["qs", "ipc", "call", "aiOverlay", "command", "{\"action\":\"clear\"}"])
                                        }
                                    }
                                }
                            }

                            PanelCard {
                                Layout.fillWidth: true
                                ColumnLayout {
                                    width: parent.width; spacing: 10
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Text {
                                            Layout.fillWidth: true; wrapMode: Text.Wrap
                                            text: "Hermes Messaging Bridges (Telegram / Discord / Slack)"
                                            font.pixelSize: 15; font.weight: Font.Bold; color: Theme.text
                                        }
                                        Text { text: HermesService.gatewayState; font.family: Theme.fontMono; font.pixelSize: 11; color: HermesService.gatewayState === "active" ? Theme.green : Theme.yellow }
                                        PillButton { implicitHeight: 26; text: "Restart"; onClicked: HermesService.controlGateway("restart") }
                                    }

                                    // Telegram
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 6
                                        PillButton { implicitHeight: 30; text: page.tgEnabledDraft ? "TG: ON" : "TG: OFF"; active: page.tgEnabledDraft; onClicked: page.tgEnabledDraft = !page.tgEnabledDraft }
                                        TextField { Layout.fillWidth: true; echoMode: TextInput.Password; placeholderText: (HermesService.bridgesData.telegram && HermesService.bridgesData.telegram.token_mask) || "TELEGRAM_BOT_TOKEN (@BotFather)"; onTextEdited: page.tgTokenDraft = text }
                                        TextField { Layout.preferredWidth: 112; text: page.tgUsersDraft; placeholderText: "User IDs"; onTextEdited: page.tgUsersDraft = text }
                                    }

                                    // Discord
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 6
                                        PillButton { implicitHeight: 30; text: page.dcEnabledDraft ? "DC: ON" : "DC: OFF"; active: page.dcEnabledDraft; onClicked: page.dcEnabledDraft = !page.dcEnabledDraft }
                                        TextField { Layout.fillWidth: true; echoMode: TextInput.Password; placeholderText: (HermesService.bridgesData.discord && HermesService.bridgesData.discord.token_mask) || "DISCORD_BOT_TOKEN"; onTextEdited: page.dcTokenDraft = text }
                                        TextField { Layout.preferredWidth: 112; text: page.dcUsersDraft; placeholderText: "User IDs"; onTextEdited: page.dcUsersDraft = text }
                                    }

                                    // Slack
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        PillButton { implicitHeight: 30; text: page.slackEnabledDraft ? "Slack: ON" : "Slack: OFF"; active: page.slackEnabledDraft; onClicked: page.slackEnabledDraft = !page.slackEnabledDraft }
                                        TextField { Layout.fillWidth: true; echoMode: TextInput.Password; placeholderText: (HermesService.bridgesData.slack && HermesService.bridgesData.slack.token_mask) || "SLACK_BOT_TOKEN (xoxb-...)"; onTextEdited: page.slackTokenDraft = text }
                                    }

                                    PillButton {
                                        implicitHeight: 34; text: "Save Bridge Config & Restart Gateway"; active: true
                                        onClicked: HermesService.saveBridges({
                                            telegram: { enabled: page.tgEnabledDraft, token: page.tgTokenDraft, allowed_users: page.tgUsersDraft, allow_all: page.tgAllowAllDraft },
                                            discord: { enabled: page.dcEnabledDraft, token: page.dcTokenDraft, allowed_users: page.dcUsersDraft, allow_all: page.dcAllowAllDraft },
                                            slack: { enabled: page.slackEnabledDraft, token: page.slackTokenDraft },
                                            restart_gateway: true
                                        })
                                    }
                                }
                            }
                        }
                    }

                    // ══ TAB 7: SETTINGS ═════════════════════════════════════
                    ScrollView {
                        visible: HermesService.activeTab === "settings"
                        anchors.fill: parent
                        anchors.margins: 18
                        contentWidth: availableWidth
                        clip: true

                        ColumnLayout {
                            width: parent.width; spacing: 14

                            Row {
                                spacing: 8
                                PillButton { implicitHeight: 30; icon: "󰒓"; text: "Preferences"; active: HermesService.activeTab === "settings"; onClicked: { HermesService.activeTab = "settings"; root._refreshTabData("settings") } }
                                PillButton { implicitHeight: 30; icon: "󰠮"; text: "Memory & Notes"; active: HermesService.activeTab === "memory"; onClicked: { HermesService.activeTab = "memory"; root._refreshTabData("memory") } }
                                PillButton { implicitHeight: 30; icon: "󰒋"; text: "Bridges & Tools"; active: HermesService.activeTab === "bridges"; onClicked: { HermesService.activeTab = "bridges"; root._refreshTabData("bridges") } }
                            }

                            PanelCard {
                                Layout.fillWidth: true
                                ColumnLayout {
                                    width: parent.width; spacing: 10
                                    Text { text: "Assistant & Dynamic Island Behavior"; font.pixelSize: 15; font.weight: Font.Bold; color: Theme.text }

                                    SettingRow {
                                        label: "Dynamic Island AI Widget"
                                        reading: "Show streaming response, Markdown tables, glow & voice waveform in place of clock"
                                        ToggleSwitch {
                                            checked: SettingsService.islandAiWidget
                                            onToggled: val => SettingsService.set("islandAiWidget", val)
                                        }
                                    }
                                    SettingRow {
                                        label: "Keep Listening in System Tray on Close"
                                        reading: "Minimize to tray bar & keep wakeword + voice responses running continuously"
                                        ToggleSwitch {
                                            checked: SettingsService.assistantCloseToTray
                                            onToggled: val => SettingsService.set("assistantCloseToTray", val)
                                        }
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Text { text: "Reasoning Effort:"; font.pixelSize: 13; color: Theme.text }
                                        Repeater {
                                            model: ["low", "medium", "high"]
                                            delegate: PillButton {
                                                required property string modelData
                                                implicitHeight: 28; text: modelData.toUpperCase()
                                                active: HermesService.reasoningEffort === modelData
                                                onClicked: HermesService.updateConfig({ reasoning_effort: modelData })
                                            }
                                        }
                                    }
                                    Flow {
                                        Layout.fillWidth: true; spacing: 8
                                        Text { text: "Idle VRAM/RAM Auto-Offload:"; font.pixelSize: 13; color: Theme.text; height: 28; verticalAlignment: Text.AlignVCenter }
                                        Repeater {
                                            model: [3, 5, 10, 15, 30, 0]
                                            delegate: PillButton {
                                                required property int modelData
                                                implicitHeight: 28
                                                text: modelData === 0 ? "Never" : (modelData === 10 ? "10m (Default)" : (modelData + "m"))
                                                active: HermesService.idleOffloadMinutes === modelData
                                                onClicked: HermesService.updateConfig({ idle_offload_minutes: modelData })
                                            }
                                        }
                                        PillButton {
                                            implicitHeight: 28
                                            text: "Offload Now"
                                            onClicked: {
                                                Quickshell.execDetached([`${Quickshell.env("HOME")}/.local/bin/anid-ai-engine`, "--offload-now"])
                                                HermesService.offloadLlm()
                                            }
                                        }
                                    }
                                }
                            }

                            AnidCollapsibleAdvanced {
                                title: "Advanced Telemetry, Subagents & Local Server Logs"
                                icon: "󰆍"
                                summary: `Max ${HermesService.maxSubagents || 3} subagents · llama-server.log`

                                SettingRow {
                                    label: "Verbose Telemetry (tok/s)"
                                    reading: "Display real-time token/sec, generated tokens, and timing"
                                    ToggleSwitch {
                                        checked: HermesService.verbose
                                        onToggled: val => HermesService.updateConfig({ verbose: val })
                                    }
                                }
                                SettingRow {
                                    label: "Show Thinking Trace"
                                    reading: "Display model reasoning traces inside chat messages"
                                    ToggleSwitch {
                                        checked: HermesService.showThinking
                                        onToggled: val => HermesService.updateConfig({ show_thinking: val })
                                    }
                                }
                                RowLayout {
                                    Layout.fillWidth: true; spacing: 8
                                    Text { text: "Subagent Deployment Limit:"; font.pixelSize: 13; color: Theme.text }
                                    Repeater {
                                        model: [1, 2, 3, 4, 5, 6, 8]
                                        delegate: PillButton {
                                            required property int modelData
                                            implicitHeight: 28
                                            text: modelData === 3 ? "3 (Default)" : String(modelData)
                                            active: (HermesService.maxSubagents || 3) === modelData
                                            onClicked: HermesService.updateConfig({ max_subagents: modelData })
                                        }
                                    }
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: "Local Server Log (~/.hermes/logs/llama-server.log)"; font.pixelSize: 13; font.weight: Font.Bold; color: Theme.text }
                                    Item { Layout.fillWidth: true }
                                    PillButton { implicitHeight: 26; text: "Refresh"; onClicked: HermesService.refreshServerLog() }
                                }
                                TextArea {
                                    Layout.fillWidth: true; Layout.preferredHeight: 160
                                    readOnly: true
                                    text: HermesService.serverLogText
                                    color: Theme.textMuted
                                    font.family: Theme.fontMono; font.pixelSize: 10
                                }
                            }
                        }
                    }
                }
                }
            }
        }
    }
}
