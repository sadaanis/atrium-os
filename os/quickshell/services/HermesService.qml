pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

import "../theme"

Singleton {
    id: root

    // UI navigation tab: "chat" | "models" | "voices" | "wakeword" | "memory" | "bridges" | "settings"
    property string activeTab: "chat"
    property bool windowOpen: false

    // LLM state
    property bool llmRunning: false
    property bool llmBusy: false
    property bool llmIsLocal: true
    property string llmProvider: "custom"
    property int llmRssMb: 0
    property string llmAlias: "Ternary-Bonsai-2-4B-PQ2_0"
    property string activeModelPath: ""
    property string activeMmprojPath: ""
    property string activeLoraPath: ""
    property real activeLoraScale: 1.0
    property string llmEngine: "prism-llama"
    property string activeEngine: "prism-llama"
    property bool activeModelTernary: true
    property var vllmInfo: ({ installed: false, ready: false, version: "", error: "" })
    property bool vllmInstallBusy: false
    property string llmBackend: "auto"
    property bool llmUseMtp: false
    property string kvCacheType: "q8_0"
    property int ctxSize: 32768
    property bool supportsVision: true
    property string endpoint: "http://127.0.0.1:8089/v1"
    property string serverLogText: ""

    // Hardware, VRAM estimation & quiet runtime benchmarking
    property var hardwareInfo: ({ cpu: "", gpu: "", gpu_budget_mb: 8192, backends: [] })
    property bool hardwareBusy: false
    property string hardwareError: ""
    property var vramEstimate: ({ model_mb: 0, mmproj_mb: 0, mtp_mb: 0, kv_mb: 0, kv_dtype: "q8_0", total_mb: 0, gpu_budget_mb: 8192, fits_vram: true, pct_used: 0 })
    property bool benchmarkBusy: false
    property var benchmarkResults: []
    property string benchmarkError: ""
    property var providersData: ({
        keys: {},
        active_llm: { id: "local", provider: "custom", model: "", base_url: "", is_local: true },
        fallback_providers: [],
        active_stt: "sherpa_qwen3",
        active_tts: "supertonic",
        tts_voices: {},
        llm_catalog: [],
        stt_catalog: [],
        tts_catalog: []
    })
    property var fallbackProviders: []
    property var nousPortal: ({ signed_in: false, tier: "none", email: "", active: false, login: { phase: "idle" } })
    property var kiloPortal: ({ signed_in: false, active: false, model: "", login: { phase: "idle" } })
    property var nousModels: []
    property var kiloModels: []
    property bool nousFreeOnly: false
    property bool portalBusy: false
    property bool kiloModelsBusy: false
    property string portalError: ""
    property var omnivoiceInfo: ({ installed: false, ready: false, gpu_supported: false, gpu_backend: "none", device: "", model_cached: false, error: "" })
    property bool omnivoiceInstallBusy: false
    property var zonos3Info: ({ installed: false, ready: false, gpu_supported: false, gpu_backend: "none", device: "", model_cached: false, error: "" })
    property bool zonos3InstallBusy: false

    // Discovered local models
    property var llmModels: []
    property var mmprojModels: []
    property var mtpModels: []
    property var loraModels: []
    property var sttModels: []
    property var ttsModels: []

    // Hugging Face Hub browser & downloader (Zero GitHub)
    property var hfRecommended: []
    property var hfResults: []
    property var hfRepoFiles: ({ repo_id: "", gguf: [], mmproj: [], mtp: [], lora: [] })
    property bool hfBusy: false
    property var hfProgress: ({ active: false, progress: 0, downloaded_mb: 0, total_mb: 0, current_file: "" })

    // TTS / Voice cloning state
    property string ttsProvider: "supertonic"
    property string ttsModelDir: ""
    property int ttsSid: 0
    property real ttsSpeed: 1.1
    property int ttsSteps: 8
    property int cloneSteps: 5
    property string activeVoiceRef: ""
    property var builtinSpeakers: []
    property var voices: []
    property bool speakingBusy: false
    property bool voiceCloneBusy: false

    // STT / Mic recording state
    property string sttProvider: "sherpa_qwen3"
    property string sttModelDir: ""
    property string sttLanguage: "en"
    property bool recordingChatMic: false
    property bool recordingCloneMic: false
    property string pendingCloneName: ""
    property string pendingCloneTranscript: ""
    property string lastTranscript: ""
    property string chatDraftPrefix: ""

    // Wakeword state
    property bool wakewordEnabled: true
    property string wakewordPhrase: "hey anid"
    property real wakewordSensitivity: 0.5
    property var wakewordTokens: []
    property bool wakewordListening: false
    property int wakewordHitCount: 0
    property string lastWakewordHit: ""
    property bool calibratingWakeword: false
    property string lastCalibrationInfo: ""

    // Memory & Artifacts + Bridges
    property var memoryData: ({ memory_entries: [], user_entries: [], soul_text: "", artifacts: [], sessions: [] })
    property var bridgesData: ({ gateway: "unknown", telegram: {}, discord: {}, slack: {} })

    // Agent / Settings state
    property string reasoningEffort: "medium"
    property bool verbose: false
    property bool showThinking: true
    property int maxTurns: 150
    property int idleOffloadMinutes: 10
    property bool memoryEnabled: true
    property bool userProfileEnabled: true
    property string gatewayState: "unknown"

    // Live persistent daemon state (drives Dynamic Island + Tray sync)
    property bool daemonRunning: false
    property string daemonPhase: "idle" // idle | wake | listening | thinking | responding | speaking
    property real daemonSttRms: 0.0
    property real daemonTtsRms: 0.0
    property string daemonTtsText: ""
    property string daemonReplyText: ""
    property string daemonPromptText: ""
    property string daemonToolStatus: ""
    property bool daemonWakeDetected: false
    property int islandMeasuredHeight: 0

    // Dynamic Island computed reactivity — expands continuously as prompt/reply grows & supports user interaction
    readonly property string islandDisplayText: {
        if (root.daemonReplyText !== "") return root.daemonReplyText
        if (root.daemonTtsText !== "") return root.daemonTtsText
        if (root.daemonToolStatus !== "") return root.daemonToolStatus
        if (root.daemonPromptText !== "") return root.daemonPromptText
        if (root.daemonPhase === "listening") return "Listening..."
        if (root.daemonPhase === "wake") return "Heard '" + root.wakewordPhrase + "'"
        if (root.daemonPhase === "thinking") return "Atrium is thinking..."
        return ""
    }
    readonly property bool islandAiActive: SettingsService.islandAiWidget && root.daemonPhase !== "idle" && root.islandDisplayText !== ""
    readonly property bool islandGlowActive: SettingsService.islandAiWidget && (root.daemonPhase === "wake" || root.daemonPhase === "listening" || root.daemonPhase === "speaking" || root.daemonPhase === "responding" || root.daemonPhase === "thinking")
    readonly property bool islandHasTable: root.islandDisplayText.indexOf("\n|") !== -1 || root.islandDisplayText.trim().startsWith("|") || root.islandDisplayText.indexOf("```") !== -1
    readonly property bool islandHasLongText: root.islandHasTable || root.daemonPromptText !== "" || root.daemonReplyText !== "" || root.islandDisplayText.length > 52 || root.islandDisplayText.indexOf("\n") !== -1
    readonly property bool islandAiExpanded: root.islandAiActive && root.islandHasLongText
    readonly property int islandExpandedWidth: {
        if (!root.islandAiActive) return 0
        if (root.islandHasTable) return 700
        if (root.islandHasLongText) {
            const combinedLen = Math.max(root.islandDisplayText.length, root.daemonPromptText.length)
            return Math.min(680, Math.max(440, 380 + Math.round(combinedLen * 0.45)))
        }
        return Math.min(360, Math.max(240, 146 + root.islandDisplayText.length * 6))
    }
    readonly property int islandExpandedHeight: {
        if (!root.islandAiActive) return Theme.capsuleHeight
        if (root.islandHasLongText) {
            if (root.islandMeasuredHeight > 0)
                return Math.min(540, Math.max(96, root.islandMeasuredHeight + 62))
            const promptLines = root.daemonPromptText !== "" ? Math.max(1, Math.ceil(root.daemonPromptText.length / 64)) : 0
            const lineCount = Math.max(2, root.islandDisplayText.split("\n").length)
            const est = 72 + (promptLines > 0 ? promptLines * 18 + 14 : 0) + lineCount * (root.islandHasTable ? 22 : 19)
            return Math.min(540, Math.max(96, est))
        }
        return Theme.capsuleHeight
    }

    // Chat state
    property string chatMode: "agent" // "fast" | "agent" | "orchestrator"
    readonly property bool agentToolsEnabled: chatMode !== "fast"
    property int maxSubagents: 3
    property var orchestratorConfig: ({
        subagent_mode: "api",
        subagent_api_provider: "",
        subagent_api_model: "",
        subagent_api_base_url: "",
        subagent_api_key_env: "",
        subagent_local_model_path: "",
        subagent_local_mmproj_path: "",
        subagent_local_backend: "vulkan",
        subagent_local_ctx: 32768,
        subagent_local_kv: "auto",
        max_subagents: 3,
        inherit_all_tools: true,
        last_reporter: true
    })
    property bool autoSpeakReplies: SettingsService.assistantAutoSpeak
    property bool chatBusy: false
    property bool autoVision: true
    property string chatStatusText: ""
    property real liveTokPerSec: 0
    property int liveGenTokens: 0
    property int livePromptTokens: 0
    property real liveElapsedSec: 0
    property string activeSessionId: ""
    property var chatMessages: []
    property var recentSessions: []
    property string attachedImagePath: ""
    property string statusNotice: ""

    readonly property string ctlScript: Quickshell.shellPath("scripts/hermes_ctl.py")
    readonly property string backendScript: Quickshell.shellPath("scripts/backend_manager.py")
    readonly property string hfScript: Quickshell.shellPath("scripts/hf_models.py")
    readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || "/run/user/1000"
    readonly property string daemonStatePath: root.runtimeDir + "/anid-state.json"
    readonly property string hfProgressPath: root.runtimeDir + "/anid-hf-download.json"
    readonly property string chatMicPath: "/tmp/hermes_chat_mic.wav"
    readonly property string cloneMicPath: "/tmp/hermes_clone_mic.wav"

    Component.onCompleted: {
        // Zero idle mic/RAM bloat: only launch the always-on KWS mic watchdog
        // when wakeword listening is actually enabled. PTT spawns on demand (<2ms).
        Quickshell.execDetached(["sh", "-c", "if grep -qE 'wakeword_enabled:[[:space:]]*true' ~/.hermes/config.yaml 2>/dev/null; then pgrep -x anid-ai-engine >/dev/null || exec ~/.local/bin/anid-ai-engine --watchdog; fi"])
        refreshStatus()
    }

    function refreshAll(): void {
        refreshStatus()
        refreshModels()
        refreshHardware()
        refreshProviders()
        refreshBuiltinSpeakers()
        refreshVoices()
        refreshSessions()
    }

    function _applyStatusPayload(data): void {
        if (!data || data.error)
            return
        if (data.daemon_running !== undefined)
            root.daemonRunning = !!data.daemon_running
        if (data.llm) {
            root.llmRunning = !!data.llm.running
            root.llmIsLocal = data.llm.is_local !== undefined ? !!data.llm.is_local : true
            root.llmProvider = data.llm.provider || "custom"
            root.llmRssMb = data.llm.rss_mb || 0
            root.llmAlias = data.llm.alias || "Ternary-Bonsai-2-4B-PQ2_0"
            root.activeModelPath = data.llm.model_path || ""
            root.activeMmprojPath = data.llm.mmproj_path || ""
            root.activeLoraPath = data.llm.lora_path || ""
            root.activeLoraScale = data.llm.lora_scale !== undefined ? Number(data.llm.lora_scale) : 1.0
            root.llmEngine = data.llm.engine || "prism-llama"
            root.activeEngine = data.llm.active_engine || root.llmEngine
            root.activeModelTernary = !!data.llm.is_ternary
            if (data.llm.vllm)
                root.vllmInfo = data.llm.vllm
            root.llmBackend = data.llm.backend || "auto"
            root.llmUseMtp = !!data.llm.use_mtp
            root.kvCacheType = data.llm.kv_cache || "q8_0"
            root.ctxSize = data.llm.ctx_size || 32768
            root.supportsVision = !!data.llm.supports_vision
            root.endpoint = data.llm.endpoint || "http://127.0.0.1:8089/v1"
        }
        if (data.tts) {
            root.ttsProvider = data.tts.provider || "supertonic"
            root.ttsModelDir = data.tts.model_dir || ""
            root.ttsSid = data.tts.sid || 0
            root.ttsSpeed = data.tts.speed !== undefined ? data.tts.speed : 1.1
            root.ttsSteps = data.tts.num_steps || 8
            root.cloneSteps = data.tts.clone_steps || 12
            root.activeVoiceRef = data.tts.ref_audio || ""
            if (data.tts.omnivoice)
                root.omnivoiceInfo = data.tts.omnivoice
            if (data.tts.zonos3)
                root.zonos3Info = data.tts.zonos3
        }
        if (data.stt) {
            root.sttProvider = data.stt.provider || "sherpa_qwen3"
            root.sttModelDir = data.stt.model_dir || ""
            root.sttLanguage = data.stt.language || "en"
        }
        if (data.wakeword) {
            root.wakewordEnabled = !!data.wakeword.enabled
            root.wakewordPhrase = data.wakeword.phrase || "hey anid"
            root.wakewordSensitivity = data.wakeword.sensitivity !== undefined ? data.wakeword.sensitivity : 0.5
        }
        if (data.settings) {
            root.reasoningEffort = data.settings.reasoning_effort || "medium"
            root.verbose = !!data.settings.verbose
            root.showThinking = data.settings.show_thinking !== undefined ? !!data.settings.show_thinking : true
            root.maxTurns = data.settings.max_turns || 150
            root.maxSubagents = data.settings.max_subagents || 3
            root.idleOffloadMinutes = data.settings.idle_offload_minutes !== undefined ? Number(data.settings.idle_offload_minutes) : 10
            root.memoryEnabled = !!data.settings.memory_enabled
            root.userProfileEnabled = !!data.settings.user_profile_enabled
        }
        if (data.orchestrator) {
            root.orchestratorConfig = data.orchestrator
            if (data.orchestrator.max_subagents)
                root.maxSubagents = data.orchestrator.max_subagents
        }
        if (data.gateway !== undefined)
            root.gatewayState = data.gateway
        if (root.activeModelPath)
            root.estimateVram(root.activeModelPath, root.ctxSize, root.activeMmprojPath, root.kvCacheType, root.llmUseMtp, root.activeLoraPath)
    }

    // ── STATUS / MODELS / LOG ───────────────────────────────────────────────

    readonly property Process statusProc: Process {
        command: [root.ctlScript, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root._applyStatusPayload(JSON.parse(this.text))
                } catch (_e) {}
            }
        }
    }

    function refreshStatus(): void {
        if (!statusProc.running)
            statusProc.running = true
    }

    readonly property Process modelsProc: Process {
        command: [root.ctlScript, "models"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(this.text)
                    if (data.ok) {
                        root.llmModels = data.llms || []
                        root.mmprojModels = data.mmprojs || []
                        root.mtpModels = data.mtps || []
                        root.loraModels = data.loras || []
                        root.sttModels = data.stt_models || []
                        root.ttsModels = data.tts_models || []
                    }
                } catch (_e) {}
            }
        }
    }

    function refreshModels(): void {
        if (!modelsProc.running)
            modelsProc.running = true
    }

    readonly property Process deleteModelProc: Process {
        property string payloadJson: "{}"
        command: [root.ctlScript, "models", "delete", payloadJson]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(this.text)
                    if (data.ok) {
                        root.llmModels = data.llms || []
                        root.mmprojModels = data.mmprojs || []
                        root.mtpModels = data.mtps || []
                        root.loraModels = data.loras || []
                        root.sttModels = data.stt_models || []
                        root.ttsModels = data.tts_models || []
                        root._applyStatusPayload(data)
                        root.refreshBuiltinSpeakers()
                        root.statusNotice = "Deleted " + (data.deleted || "model")
                    } else if (data.error) {
                        root.statusNotice = data.error
                    }
                } catch (_e) {}
            }
        }
    }

    function deleteModel(kind: string, path: string): void {
        if (!kind || !path || deleteModelProc.running) return
        deleteModelProc.payloadJson = JSON.stringify({ kind: kind, path: path })
        deleteModelProc.running = true
    }

    signal loraImported(string loraPath)

    readonly property Process addLoraProc: Process {
        property string srcPath: ""
        command: [root.ctlScript, "models", "add-lora", srcPath]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(this.text)
                    if (data.ok) {
                        root.llmModels = data.llms || []
                        root.mmprojModels = data.mmprojs || []
                        root.mtpModels = data.mtps || []
                        root.loraModels = data.loras || []
                        if (data.path) {
                            root.loraImported(data.path)
                            root.statusNotice = "Imported LoRA: " + data.path.split("/").pop()
                        }
                    } else if (data.error) {
                        root.statusNotice = data.error
                    }
                } catch (_e) {}
            }
        }
    }

    readonly property Process pickLoraProc: Process {
        command: ["zenity", "--file-selection", "--title=Select LoRA GGUF Adapter", "--file-filter=GGUF LoRA Adapters (*.gguf) | *.gguf"]
        stdout: StdioCollector {
            onStreamFinished: {
                const picked = (this.text || "").trim()
                if (picked !== "")
                    root.importLoraFile(picked)
            }
        }
    }

    function importLoraFile(srcPath: string): void {
        if (!srcPath || addLoraProc.running) return
        addLoraProc.srcPath = srcPath
        addLoraProc.running = true
    }

    function pickLoraFile(): void {
        if (!pickLoraProc.running)
            pickLoraProc.running = true
    }

    readonly property Process logProc: Process {
        command: [root.ctlScript, "log", "70"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(this.text)
                    if (data.ok)
                        root.serverLogText = data.text || ""
                } catch (_e) {}
            }
        }
    }

    function refreshServerLog(): void {
        if (!logProc.running)
            logProc.running = true
    }

    readonly property Process llmActionProc: Process {
        property var pendingArgs: ["status"]
        command: [root.ctlScript, "llm"].concat(pendingArgs)
        stdout: StdioCollector {
            onStreamFinished: {
                root.llmBusy = false
                try {
                    const data = JSON.parse(this.text)
                    if (data.error) {
                        if (data.llm || data.orchestrator)
                            root._applyStatusPayload(data)
                        root.statusNotice = data.error
                    } else {
                        root._applyStatusPayload(data)
                        root.statusNotice = data.llm && data.llm.local_server_running ? "Model loaded" : "Model offloaded"
                    }
                } catch (_e) {}
                root.refreshServerLog()
            }
        }
    }

    function switchLocalEngine(engineId: string): void {
        if (llmActionProc.running) return
        root.llmBusy = true
        root.statusNotice = "Switching local engine to " + (engineId === "vllm-cpp" ? "vllm.cpp" : "PrismML llama.cpp") + "..."
        llmActionProc.pendingArgs = ["engine", engineId]
        llmActionProc.running = true
    }

    function startLlm(): void {
        if (llmActionProc.running) return
        root.llmBusy = true
        root.statusNotice = "Loading local LLM..."
        llmActionProc.pendingArgs = ["start"]
        llmActionProc.running = true
    }

    function offloadLlm(): void {
        if (llmActionProc.running) return
        root.llmBusy = true
        root.statusNotice = "Offloading local LLM..."
        llmActionProc.pendingArgs = ["offload"]
        llmActionProc.running = true
    }

    function applyModelSettings(modelPath: string, mmprojPath: string, backend: string, ctxSizeVal: int, reasoning: string, useMtp = false, kvCache = "q8_0", engineVal = "", loraPath = "", loraScale = 1.0, disableThinking = false): void {
        if (llmActionProc.running) return
        root.llmBusy = true
        const eng = engineVal || root.llmEngine || "prism-llama"
        root.statusNotice = "Applying " + (eng === "vllm-cpp" ? "vllm.cpp" : "llama.cpp") + " config & restarting server..."
        const payload = JSON.stringify({
            model_path: modelPath,
            mmproj_path: mmprojPath,
            lora_path: loraPath || "",
            lora_scale: loraScale !== undefined ? Number(loraScale) : 1.0,
            disable_thinking: !!disableThinking,
            engine: eng,
            backend: backend,
            ctx_size: ctxSizeVal,
            reasoning_effort: reasoning,
            use_mtp: useMtp,
            kv_cache: kvCache || "q8_0"
        })
        llmActionProc.pendingArgs = ["apply", payload]
        llmActionProc.running = true
    }

    readonly property Process loraScaleProc: Process {
        property var pendingArgs: ["lora-scale", "1.00"]
        command: [root.ctlScript, "llm"].concat(pendingArgs)
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(this.text)
                    root._applyStatusPayload(data)
                    if (data.lora_hot_updated)
                        root.statusNotice = "LoRA scale updated live (" + root.activeLoraScale.toFixed(2) + "×)"
                } catch (_e) {}
            }
        }
    }

    function setLoraScaleLive(scaleVal: real): void {
        if (loraScaleProc.running) return
        loraScaleProc.pendingArgs = ["lora-scale", Number(scaleVal).toFixed(2)]
        loraScaleProc.running = true
    }

    readonly property Timer statusPoll: Timer {
        interval: 20000
        repeat: true
        running: root.windowOpen || root.llmRunning || root.llmBusy
        onTriggered: root.refreshStatus()
    }

    // ── CHAT STREAMING ──────────────────────────────────────────────────────

    readonly property Process chatProc: Process {
        property string payloadArg: "{}"
        command: [root.ctlScript, "chat", payloadArg]
        stdout: SplitParser {
            onRead: line => root._handleChatEvent(line)
        }
        onRunningChanged: {
            if (!running && root.chatBusy) {
                root.chatBusy = false
                root.chatStatusText = ""
            }
        }
    }

    function _handleChatEvent(rawLine: string): void {
        const line = (rawLine || "").trim()
        if (!line.startsWith("{"))
            return
        let ev = null
        try {
            ev = JSON.parse(line)
        } catch (_e) {
            return
        }
        const list = root.chatMessages.slice()
        const lastIdx = list.length - 1
        if (ev.type === "status") {
            root.chatStatusText = ev.text || ""
        } else if (ev.type === "delta" && lastIdx >= 0) {
            const msg = Object.assign({}, list[lastIdx])
            msg.content = (msg.content || "") + (ev.text || "")
            list[lastIdx] = msg
            root.chatMessages = list
        } else if (ev.type === "reasoning" && lastIdx >= 0) {
            const msg = Object.assign({}, list[lastIdx])
            msg.reasoning = (msg.reasoning || "") + (ev.text || "")
            list[lastIdx] = msg
            root.chatMessages = list
        } else if (ev.type === "tool" && lastIdx >= 0) {
            const msg = Object.assign({}, list[lastIdx])
            const tools = (msg.tools || []).slice()
            tools.push({ name: ev.name || "tool", done: false })
            msg.tools = tools
            list[lastIdx] = msg
            root.chatMessages = list
            root.chatStatusText = "Running tool: " + (ev.name || "")
        } else if (ev.type === "tool_done" && lastIdx >= 0) {
            const msg = Object.assign({}, list[lastIdx])
            const tools = (msg.tools || []).slice()
            for (let i = tools.length - 1; i >= 0; --i) {
                if (tools[i].name === ev.name && !tools[i].done) {
                    tools[i] = Object.assign({}, tools[i], { done: true })
                    break
                }
            }
            msg.tools = tools
            list[lastIdx] = msg
            root.chatMessages = list
            root.chatStatusText = "Generating reply..."
        } else if (ev.type === "stats") {
            root.liveTokPerSec = ev.tok_s || 0
            root.liveGenTokens = ev.gen_tokens || 0
            root.livePromptTokens = ev.prompt_tokens || 0
            root.liveElapsedSec = ev.elapsed_s || 0
            if (lastIdx >= 0) {
                const msg = Object.assign({}, list[lastIdx])
                msg.stats = {
                    tok_s: root.liveTokPerSec,
                    gen_tokens: root.liveGenTokens,
                    prompt_tokens: root.livePromptTokens,
                    elapsed_s: root.liveElapsedSec
                }
                list[lastIdx] = msg
                root.chatMessages = list
            }
        } else if (ev.type === "subagent" && lastIdx >= 0) {
            const msg = Object.assign({}, list[lastIdx])
            const subs = (msg.subagents || []).slice()
            const sid = ev.subagent_id || ("task-" + (ev.task_index !== undefined ? ev.task_index : subs.length))
            let idx = subs.findIndex(s => s.subagent_id === sid || (ev.task_index !== undefined && s.task_index === ev.task_index))
            const existing = idx >= 0 ? Object.assign({}, subs[idx]) : {
                task_index: ev.task_index !== undefined ? ev.task_index : subs.length,
                subagent_id: sid,
                goal: ev.goal || "",
                model: ev.model || "",
                status: "running",
                currentTool: "",
                toolsUsed: [],
                toolCount: 0,
                duration: 0,
                isFinalReporter: false,
                thinkingPreview: ""
            }
            if (ev.goal) existing.goal = ev.goal
            if (ev.model) existing.model = ev.model
            if (ev.ledger_path) msg.ledgerPath = ev.ledger_path
            if (ev.event === "subagent.spawn_requested" || ev.event === "subagent.start") {
                existing.status = "running"
                root.chatStatusText = "Subagent #" + ((existing.task_index || 0) + 1) + " started..."
            } else if (ev.event === "subagent.tool") {
                existing.currentTool = ev.tool || ""
                existing.toolCount = ev.tool_count || ((existing.toolCount || 0) + 1)
                const tu = (existing.toolsUsed || []).slice()
                if (ev.tool && (tu.length === 0 || tu[tu.length - 1] !== ev.tool))
                    tu.push(ev.tool)
                if (tu.length > 6) tu.shift()
                existing.toolsUsed = tu
                root.chatStatusText = "Subagent #" + ((existing.task_index || 0) + 1) + " • " + (ev.tool || "")
            } else if (ev.event === "subagent.thinking") {
                existing.thinkingPreview = ev.preview || ""
            } else if (ev.event === "subagent.complete") {
                existing.status = ev.status || "completed"
                existing.currentTool = ""
                if (ev.duration_seconds !== undefined && ev.duration_seconds !== null)
                    existing.duration = ev.duration_seconds
            } else if (ev.event === "subagent.final_report") {
                existing.isFinalReporter = true
                existing.status = "completed"
                root.chatStatusText = "Last subagent finished — delivering report..."
            }
            if (idx >= 0) subs[idx] = existing
            else subs.push(existing)
            subs.sort((a, b) => (a.task_index || 0) - (b.task_index || 0))
            msg.subagents = subs
            list[lastIdx] = msg
            root.chatMessages = list
        } else if (ev.type === "done") {
            if (ev.session_id)
                root.activeSessionId = ev.session_id
            if (ev.stats) {
                root.liveTokPerSec = ev.stats.tok_s || root.liveTokPerSec
                root.liveGenTokens = ev.stats.gen_tokens || root.liveGenTokens
                root.livePromptTokens = ev.stats.prompt_tokens || root.livePromptTokens
                root.liveElapsedSec = ev.stats.elapsed_s || root.liveElapsedSec
            }
            if (lastIdx >= 0) {
                const msg = Object.assign({}, list[lastIdx])
                if (ev.text && !msg.content)
                    msg.content = ev.text
                if (ev.stats)
                    msg.stats = ev.stats
                if (ev.ledger_path)
                    msg.ledgerPath = ev.ledger_path
                list[lastIdx] = msg
                root.chatMessages = list
                // Persist every completed turn into ~/.hermes/state.db so chat history survives restarts!
                const sid = root.activeSessionId || ("atrium_" + Date.now() + "_" + Math.floor(Math.random() * 1000))
                root.activeSessionId = sid
                const prevUser = (lastIdx >= 1 && list[lastIdx - 1] && list[lastIdx - 1].role === "user")
                    ? String(list[lastIdx - 1].content || "") : ""
                const asstTxt = String(msg.content || ev.text || "")
                if (prevUser || asstTxt) {
                    const p = Qt.createQmlObject('import Quickshell.Io; Process {}', root)
                    p.command = [root.ctlScript, "save-turn", JSON.stringify({
                        session_id: sid,
                        user: prevUser,
                        assistant: asstTxt,
                        model: root.llmAlias || root.llmProvider || ""
                    })]
                    p.exited.connect(() => {
                        p.destroy()
                        root.refreshSessions()
                    })
                    p.running = true
                }
            }
            root.chatBusy = false
            root.chatStatusText = ""
            root.refreshStatus()
            root.refreshSessions()
        } else if (ev.type === "error") {
            if (lastIdx >= 0) {
                const msg = Object.assign({}, list[lastIdx])
                msg.content = (msg.content ? msg.content + "\n\n" : "") + "Error: " + (ev.error || "Unknown error")
                list[lastIdx] = msg
                root.chatMessages = list
            }
            root.chatBusy = false
            root.chatStatusText = ""
        }
    }

    function sendMessage(text: string): void {
        const clean = (text || "").trim()
        if (!clean && !root.attachedImagePath)
            return
        if (root.chatBusy)
            return

        const img = root.attachedImagePath
        root.attachedImagePath = ""

        const next = root.chatMessages.slice()
        next.push({ role: "user", content: clean, reasoning: "", tools: [], subagents: [], ledgerPath: "", image: img })
        next.push({ role: "assistant", content: "", reasoning: "", tools: [], subagents: [], ledgerPath: "", image: "" })
        root.chatMessages = next
        root.chatBusy = true
        root.liveTokPerSec = 0
        root.liveGenTokens = 0
        root.livePromptTokens = 0
        root.liveElapsedSec = 0
        root.chatStatusText = root.chatMode === "orchestrator"
            ? ("Orchestrator planning (max " + root.maxSubagents + " subagents)...")
            : (root.chatMode === "agent" ? "Agent thinking (with tools)..." : "Generating...")

        chatProc.payloadArg = JSON.stringify({
            prompt: clean,
            image_path: img,
            auto_vision: root.autoVision,
            mode: root.chatMode,
            agent_mode: root.chatMode !== "fast",
            speak: root.autoSpeakReplies,
            session_id: root.activeSessionId,
            messages: next.slice(0, -1).map(m => ({ role: m.role, content: m.content }))
        })
        chatProc.running = true
    }

    function interruptAi(): void {
        if (chatProc.running)
            chatProc.running = false
        root.chatBusy = false
        root.chatStatusText = ""
        root.daemonPhase = "idle"
        root.daemonTtsText = ""
        root.daemonReplyText = ""
        root.daemonToolStatus = ""
        root.daemonPromptText = ""
        root.islandMeasuredHeight = 0
        Quickshell.execDetached([root.ctlScript, "daemon", "interrupt"])
    }

    function triggerIslandMic(): void {
        Quickshell.execDetached([root.ctlScript, "daemon", "mic-listen"])
    }

    function startPtt(): void {
        Quickshell.execDetached(["anid-sysd", "ptt-rpc", "ptt_start"])
    }

    function stopPtt(): void {
        Quickshell.execDetached(["anid-sysd", "ptt-rpc", "ptt_stop"])
    }

    function stopChat(): void {
        root.interruptAi()
    }

    function newChat(): void {
        stopChat()
        root.chatMessages = []
        root.activeSessionId = ""
        root.attachedImagePath = ""
    }

    readonly property Process snapProc: Process {
        property string outPath: "/tmp/hermes_screen_attach.png"
        command: ["grim", outPath]
        onRunningChanged: {
            if (!running)
                root.attachedImagePath = outPath
        }
    }

    function captureScreenAttachment(): void {
        if (!snapProc.running)
            snapProc.running = true
    }

    readonly property Process sessionsProc: Process {
        command: [root.ctlScript, "sessions"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(this.text)
                    if (data.ok)
                        root.recentSessions = data.sessions || []
                } catch (_e) {}
            }
        }
    }

    function refreshSessions(): void {
        if (!sessionsProc.running)
            sessionsProc.running = true
    }

    readonly property Process sessionMessagesProc: Process {
        property string targetId: ""
        command: [root.ctlScript, "session-messages", targetId]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(this.text)
                    if (data && data.ok && Array.isArray(data.messages)) {
                        root.activeSessionId = data.session_id || ""
                        root.chatMessages = data.messages.map(m => ({
                            role: m.role || "assistant",
                            content: m.text || "",
                            reasoning: m.thinking || "",
                            tools: [],
                            subagents: [],
                            ledgerPath: ""
                        }))
                        root.activeTab = "chat"
                    }
                } catch (_e) {}
            }
        }
    }

    function loadSession(sessionId: string): void {
        if (!sessionId) return
        stopChat()
        sessionMessagesProc.targetId = sessionId
        if (!sessionMessagesProc.running)
            sessionMessagesProc.running = true
    }

    function deleteSession(sessionId: string): void {
        if (!sessionId) return
        const p = Qt.createQmlObject('import Quickshell.Io; Process {}', root)
        p.command = [root.ctlScript, "delete-session", sessionId]
        p.exited.connect(() => {
            p.destroy()
            if (root.activeSessionId === sessionId)
                root.newChat()
            root.refreshSessions()
        })
        p.running = true
    }

    // ── VOICE / CLONING / STT ───────────────────────────────────────────────

    readonly property Process voicesProc: Process {
        property var pendingArgs: ["list"]
        command: [root.ctlScript, "voices"].concat(pendingArgs)
        stdout: StdioCollector {
            onStreamFinished: {
                root.speakingBusy = false
                root.voiceCloneBusy = false
                try {
                    const data = JSON.parse(this.text)
                    if (data.llm || data.tts)
                        root._applyStatusPayload(data)
                    if (data.voices !== undefined) {
                        root.voices = data.voices || []
                        root.activeVoiceRef = data.active_ref || ""
                    }
                    if (data.imported) {
                        const meta = data.clone_meta || {}
                        root.statusNotice = meta.has_rvq ? "High-quality RVQ clone ready & activated" : "Cloned voice activated"
                    } else if (data.error) {
                        root.statusNotice = data.error
                    } else if (data.success) {
                        root.statusNotice = "Spoken via " + (data.provider || "supertonic")
                    }
                } catch (_e) {}
            }
        }
    }

    function refreshVoices(): void {
        if (voicesProc.running) return
        voicesProc.pendingArgs = ["list"]
        voicesProc.running = true
    }

    function setActiveVoiceRef(refPath: string): void {
        if (voicesProc.running) return
        voicesProc.pendingArgs = ["set_active", refPath]
        voicesProc.running = true
    }

    function deleteVoice(refPath: string): void {
        if (voicesProc.running) return
        voicesProc.pendingArgs = ["delete", refPath]
        voicesProc.running = true
    }

    function importVoiceFile(path: string, voiceName = "", transcript = ""): void {
        if (!path || voicesProc.running) return
        root.voiceCloneBusy = true
        voicesProc.pendingArgs = ["clone_build", JSON.stringify({
            path: path,
            name: voiceName || "",
            transcript: (transcript || "").trim()
        })]
        voicesProc.running = true
    }

    function speakText(text: string, refOverride = undefined): void {
        const clean = (text || "").trim()
        if (!clean || voicesProc.running) return
        root.speakingBusy = true
        const ref = refOverride !== undefined ? refOverride : root.activeVoiceRef
        voicesProc.pendingArgs = ["speak", JSON.stringify({
            text: clean,
            clone_voice: ref,
            speed: root.ttsSpeed,
            play: true
        })]
        voicesProc.running = true
    }

    function toggleChatMic(): void {
        if (sttRecordProc.running)
            return
        root.lastTranscript = ""
        root.recordingChatMic = true
        sttRecordProc.running = true
    }

    readonly property Process sttRecordProc: Process {
        command: [root.ctlScript, "stt", "record", "12"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.recordingChatMic = false
                try {
                    const data = JSON.parse(this.text)
                    if (data.ok && data.transcript) {
                        root.lastTranscript = data.transcript
                        root.chatDraftPrefix = data.transcript
                    } else if (data.error) {
                        root.statusNotice = data.error
                    }
                } catch (_e) {}
            }
        }
    }

    readonly property Process cloneMicProc: Process {
        property bool importOnExit: false
        command: ["pw-record", "--format=s16", "--rate=24000", "--channels=1", root.cloneMicPath]
        onExited: {
            if (importOnExit) {
                importOnExit = false
                cloneFinishTimer.stop()
                root.importVoiceFile(root.cloneMicPath, root.pendingCloneName, root.pendingCloneTranscript)
            }
        }
    }

    function startVoiceCloneRecord(name: string, transcript = ""): void {
        if (root.recordingChatMic)
            toggleChatMic()
        cloneMicProc.importOnExit = false
        root.pendingCloneName = (name || "").trim() || ("voice_" + Math.floor(Date.now() / 1000))
        root.pendingCloneTranscript = (transcript || "").trim()
        root.recordingCloneMic = true
        cloneMicProc.running = true
    }

    function stopVoiceCloneRecord(transcript = undefined): void {
        if (transcript !== undefined)
            root.pendingCloneTranscript = String(transcript || "").trim()
        cloneMicProc.importOnExit = true
        cloneMicProc.running = false
        root.recordingCloneMic = false
        root.voiceCloneBusy = true
        cloneFinishTimer.restart()
    }

    readonly property Timer cloneFinishTimer: Timer {
        interval: 450
        repeat: false
        onTriggered: {
            if (cloneMicProc.importOnExit) {
                cloneMicProc.importOnExit = false
                root.importVoiceFile(root.cloneMicPath, root.pendingCloneName, root.pendingCloneTranscript)
            }
        }
    }

    // ── WAKEWORD ────────────────────────────────────────────────────────────

    readonly property Process wakewordCfgProc: Process {
        property var pendingArgs: ["compile", "hey hermes"]
        command: [root.ctlScript, "wakeword"].concat(pendingArgs)
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(this.text)
                    if (data.tokens)
                        root.wakewordTokens = data.tokens
                    if (data.phrase !== undefined)
                        root.wakewordPhrase = data.phrase
                    if (data.enabled !== undefined)
                        root.wakewordEnabled = !!data.enabled
                    if (data.sensitivity !== undefined)
                        root.wakewordSensitivity = data.sensitivity
                } catch (_e) {}
            }
        }
    }

    function setWakeword(enabled: bool, phrase: string, sensitivity: real): void {
        wakewordCfgProc.pendingArgs = ["set", JSON.stringify({
            enabled: enabled,
            phrase: phrase,
            sensitivity: sensitivity
        })]
        wakewordCfgProc.running = true
    }

    function previewWakewordTokens(phrase: string): void {
        wakewordCfgProc.pendingArgs = ["compile", phrase]
        wakewordCfgProc.running = true
    }

    readonly property Process wakewordListenProc: Process {
        running: root.wakewordListening
        command: [root.ctlScript, "wakeword", "listen"]
        stdout: SplitParser {
            onRead: line => {
                const raw = (line || "").trim()
                if (!raw.startsWith("{"))
                    return
                try {
                    const ev = JSON.parse(raw)
                    if (ev.type === "wakeword") {
                        root.wakewordHitCount += 1
                        root.lastWakewordHit = ev.phrase || root.wakewordPhrase
                    }
                } catch (_e) {}
            }
        }
    }

    function toggleWakewordTest(): void {
        root.wakewordListening = !root.wakewordListening
    }

    // ── SETTINGS / GATEWAY ──────────────────────────────────────────────────

    readonly property Process configProc: Process {
        property string patchJson: "{}"
        command: [root.ctlScript, "config", "set", patchJson]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root._applyStatusPayload(JSON.parse(this.text))
                } catch (_e) {}
            }
        }
    }

    function updateConfig(patchObj): void {
        configProc.patchJson = JSON.stringify(patchObj)
        configProc.running = true
    }

    readonly property Process gatewayProc: Process {
        property string action: "status"
        command: [root.ctlScript, "gateway", action]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(this.text)
                    if (data.gateway !== undefined)
                        root.gatewayState = data.gateway
                } catch (_e) {}
            }
        }
    }

    function controlGateway(action: string): void {
        gatewayProc.action = action
        gatewayProc.running = true
    }

    // ── DAEMON LIVE STATE (Dynamic Island + Tray + Reactive Bars) ───────────

    readonly property Process daemonProc: Process {
        property var pendingArgs: ["ensure"]
        command: [root.ctlScript, "daemon"].concat(pendingArgs)
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(this.text)
                    if (data.ok !== undefined)
                        root.daemonRunning = !!data.ok || !!data.running
                } catch (_e) {}
            }
        }
    }

    function ensureDaemon(bootOnly): void {
        if (!daemonProc.running) {
            daemonProc.pendingArgs = [bootOnly ? "boot-ensure" : "ensure"]
            daemonProc.running = true
        }
    }

    function stopSpeaking(): void {
        if (!daemonProc.running) {
            daemonProc.pendingArgs = ["tts-stop"]
            daemonProc.running = true
        } else {
            Quickshell.execDetached([root.ctlScript, "daemon", "tts-stop"])
        }
    }

    function dismissIslandAi(): void {
        root.daemonPhase = "idle"
        root.daemonTtsText = ""
        root.daemonReplyText = ""
        root.daemonToolStatus = ""
        root.daemonPromptText = ""
        root.islandMeasuredHeight = 0
        Quickshell.execDetached([root.ctlScript, "daemon", "dismiss-island"])
    }

    function syncDaemonStateFromDisk(): void {
        daemonStateFile.reload()
        const raw = (daemonStateFile.text() || "").trim()
        if (!raw.startsWith("{"))
            return
        try {
            const st = JSON.parse(raw)
            root.daemonRunning = !!st.running
            if (st.wake_enabled !== undefined)
                root.wakewordEnabled = !!st.wake_enabled
            if (st.wake_phrase !== undefined)
                root.wakewordPhrase = st.wake_phrase
            root.daemonPhase = st.phase || "idle"
            root.daemonSttRms = st.stt_rms || 0.0
            root.daemonTtsRms = st.tts_rms || 0.0
            root.daemonTtsText = st.tts_text || ""
            root.daemonReplyText = st.reply_text || ""
            root.daemonToolStatus = st.tool_status || ""
            root.daemonPromptText = st.last_prompt || ""
            root.daemonWakeDetected = (st.phase === "wake")
            if (root.daemonPhase === "idle")
                root.islandMeasuredHeight = 0
            if (st.last_transcript && st.last_transcript !== root.lastTranscript)
                root.lastTranscript = st.last_transcript
        } catch (_e) {}
    }

    readonly property FileView daemonStateFile: FileView {
        path: root.daemonStatePath
        watchChanges: true
        printErrors: false
        onFileChanged: root.syncDaemonStateFromDisk()
        onLoaded: root.syncDaemonStateFromDisk()
    }

    // Smooth fallback poller so reactive RMS waves animate smoothly at ~75ms when active; paused when daemon & window are off
    readonly property Timer daemonWaveTimer: Timer {
        interval: (root.daemonPhase === "listening" || root.daemonPhase === "speaking" || root.daemonPhase === "responding" || root.daemonPhase === "thinking" || root.daemonPhase === "wake") ? 75 : 4000
        repeat: true
        running: root.daemonRunning || root.windowOpen
        onTriggered: root.syncDaemonStateFromDisk()
    }

    // ── HARDWARE / RUNTIME BACKENDS / VRAM ESTIMATION ──────────────────────

    readonly property Process hwProc: Process {
        command: [root.backendScript, "hardware"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.hardwareBusy = false
                try {
                    root.hardwareInfo = JSON.parse(this.text)
                } catch (_e) {}
            }
        }
    }

    function refreshHardware(): void {
        if (!hwProc.running) {
            root.hardwareBusy = true
            hwProc.running = true
        }
    }

    readonly property Process runtimeInstallProc: Process {
        property string backendId: "sycl"
        command: [root.backendScript, "install-runtime", backendId]
        stderr: StdioCollector {
            id: runtimeInstallErr
        }
        stdout: StdioCollector {
            onStreamFinished: {
                root.hardwareBusy = false
                try {
                    const data = JSON.parse(this.text)
                    if (data.hardware)
                        root.hardwareInfo = data.hardware
                    root.hardwareError = data.ok ? "" : (data.error || "Runtime install failed")
                    root.statusNotice = data.ok
                        ? ("Installed " + runtimeInstallProc.backendId.toUpperCase() + " runtime")
                        : ("Runtime install error (" + runtimeInstallProc.backendId.toUpperCase() + ")")
                } catch (err) {
                    const raw = (runtimeInstallErr.text || this.text || "").trim()
                    root.hardwareError = raw
                        ? ("Runtime installer error: " + raw.slice(0, 450))
                        : ("Runtime installer failed: " + String(err))
                }
                root.refreshHardware()
            }
        }
    }

    function installBackendRuntime(backendId: string): void {
        if (runtimeInstallProc.running) return
        root.hardwareBusy = true
        root.hardwareError = ""
        root.statusNotice = "Installing " + backendId.toUpperCase() + " runtime packages..."
        runtimeInstallProc.backendId = backendId
        runtimeInstallProc.running = true
    }

    readonly property Process vramProc: Process {
        property var pendingArgs: ["vram", "", "32768", "", "q8_0", "0", ""]
        command: [root.backendScript].concat(pendingArgs)
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.vramEstimate = JSON.parse(this.text)
                } catch (_e) {}
            }
        }
    }

    function estimateVram(modelPath: string, ctxVal: int, mmprojPath = "", kvType = "q8_0", useMtp = false, loraPath = ""): void {
        vramProc.pendingArgs = ["vram", modelPath || "", String(ctxVal || 32768), mmprojPath || "", kvType || "q8_0", useMtp ? "1" : "0", loraPath || ""]
        vramProc.running = true
    }

    readonly property Process benchmarkProc: Process {
        property string payloadJson: "{}"
        command: [root.ctlScript, "benchmark", payloadJson]
        stdout: StdioCollector {
            onStreamFinished: {
                root.benchmarkBusy = false
                root.llmBusy = false
                try {
                    const data = JSON.parse(this.text)
                    if (data.status)
                        root._applyStatusPayload(data.status)
                    if (data.ok) {
                        root.benchmarkError = ""
                        const next = root.benchmarkResults.filter(r => !(r.backend === data.backend && r.model_name === data.model_name && r.kv_cache === data.kv_cache && r.use_mtp === data.use_mtp))
                        next.unshift(data)
                        root.benchmarkResults = next
                        root.statusNotice = data.backend.toUpperCase() + " benchmark: " + data.tok_s + " tok/s (" + data.startup_s + "s startup)"
                    } else {
                        root.benchmarkError = data.error || "Benchmark failed"
                        root.statusNotice = root.benchmarkError
                        root.refreshStatus()
                    }
                } catch (_e) {
                    root.benchmarkError = "Failed to parse benchmark output"
                }
                root.refreshServerLog()
            }
        }
    }

    function runRuntimeBenchmark(backendId: string, modelPath: string, mmprojPath: string, ctxVal: int, kvCache: string, useMtp: bool, engineVal = "", loraPath = "", loraScale = 1.0): void {
        if (benchmarkProc.running || root.llmBusy) return
        root.benchmarkBusy = true
        root.llmBusy = true
        root.benchmarkError = ""
        const eng = engineVal || root.llmEngine || "prism-llama"
        root.statusNotice = "Benchmarking " + backendId.toUpperCase() + " (" + eng + ") quietly..."
        benchmarkProc.payloadJson = JSON.stringify({
            engine: eng,
            backend: backendId,
            model_path: modelPath || root.activeModelPath,
            mmproj_path: mmprojPath !== undefined ? mmprojPath : root.activeMmprojPath,
            lora_path: loraPath !== undefined ? loraPath : root.activeLoraPath,
            lora_scale: loraScale !== undefined ? Number(loraScale) : root.activeLoraScale,
            ctx_size: ctxVal || root.ctxSize,
            kv_cache: kvCache || root.kvCacheType,
            use_mtp: useMtp
        })
        benchmarkProc.running = true
    }

    readonly property Process orchestratorProc: Process {
        property var pendingArgs: ["get"]
        command: [root.ctlScript, "orchestrator"].concat(pendingArgs)
        stdout: StdioCollector {
            onStreamFinished: {
                root.vllmInstallBusy = false
                try {
                    const data = JSON.parse(this.text)
                    if (data.orchestrator) {
                        root.orchestratorConfig = data.orchestrator
                        if (data.orchestrator.max_subagents)
                            root.maxSubagents = data.orchestrator.max_subagents
                    }
                    if (data.vllm)
                        root.vllmInfo = data.vllm
                    if (data.status)
                        root._applyStatusPayload(data.status)
                    if (data.error)
                        root.statusNotice = data.error
                } catch (_e) {}
            }
        }
    }

    function saveOrchestratorConfig(patchObj, noticeText = "Saved Orchestrator configuration"): void {
        if (orchestratorProc.running) return
        orchestratorProc.pendingArgs = ["set", JSON.stringify(patchObj)]
        orchestratorProc.running = true
        if (noticeText)
            root.statusNotice = noticeText
    }

    function installVllmRuntime(backendId = "vulkan"): void {
        if (orchestratorProc.running) return
        root.vllmInstallBusy = true
        root.statusNotice = "Installing vllm.cpp runtime..."
        orchestratorProc.pendingArgs = ["install-vllm", backendId]
        orchestratorProc.running = true
    }

    function clearBenchmarks(): void {
        root.benchmarkResults = []
        root.benchmarkError = ""
    }

    // ── HUGGING FACE HUB BROWSER & DOWNLOADER ──────────────────────────────

    readonly property Process hfSearchProc: Process {
        property var pendingArgs: ["search", "llm", ""]
        command: [root.hfScript].concat(pendingArgs)
        stdout: StdioCollector {
            onStreamFinished: {
                root.hfBusy = false
                try {
                    const data = JSON.parse(this.text)
                    if (data.recommended)
                        root.hfRecommended = data.recommended
                    if (data.results !== undefined)
                        root.hfResults = data.results
                } catch (_e) {}
            }
        }
    }

    readonly property Process hfFilesProc: Process {
        property var pendingArgs: ["files", ""]
        command: [root.hfScript].concat(pendingArgs)
        stdout: StdioCollector {
            onStreamFinished: {
                root.hfBusy = false
                try {
                    const data = JSON.parse(this.text)
                    if (data.gguf !== undefined)
                        root.hfRepoFiles = data
                } catch (_e) {}
            }
        }
    }

    function searchHf(kind: string, query: string): void {
        root.hfBusy = true
        if (hfSearchProc.running) hfSearchProc.running = false
        hfSearchProc.pendingArgs = ["search", kind || "llm", query || ""]
        hfSearchProc.running = true
    }

    function inspectHfRepo(repoId: string): void {
        if (!repoId) return
        root.hfBusy = true
        if (hfFilesProc.running) hfFilesProc.running = false
        hfFilesProc.pendingArgs = ["files", repoId]
        hfFilesProc.running = true
    }

    readonly property Process hfInstallProc: Process {
        property var pendingArgs: []
        command: [root.hfScript].concat(pendingArgs)
        stdout: StdioCollector {
            onStreamFinished: {
                root.hfBusy = false
                root.hfProgress = ({ active: false, progress: 0, downloaded_mb: 0, total_mb: 0, current_file: "" })
                try {
                    const data = JSON.parse(this.text)
                    if (data.ok) {
                        root.statusNotice = "Downloaded " + (data.slug || data.repo_id || "model")
                        root.refreshModels()
                        root.refreshBuiltinSpeakers()
                    } else if (data.error) {
                        root.statusNotice = data.error
                    }
                } catch (_e) {}
            }
        }
    }

    function installHfLlm(repoId: string, filename: string, withMmproj: bool, withMtp: bool): void {
        if (hfInstallProc.running) return
        root.hfBusy = true
        root.statusNotice = "Downloading " + filename + " from Hugging Face..."
        hfInstallProc.pendingArgs = ["install-llm", JSON.stringify({
            repo_id: repoId, filename: filename, include_mmproj: withMmproj, include_mtp: withMtp
        })]
        hfInstallProc.running = true
    }

    function installHfLora(repoId: string, filename: string): void {
        if (hfInstallProc.running) return
        root.hfBusy = true
        root.statusNotice = "Downloading LoRA " + filename + " from Hugging Face..."
        hfInstallProc.pendingArgs = ["install-lora", JSON.stringify({
            repo_id: repoId, filename: filename
        })]
        hfInstallProc.running = true
    }

    function installHfSherpa(kind: string, repoId: string): void {
        if (hfInstallProc.running) return
        root.hfBusy = true
        root.statusNotice = "Installing " + repoId + " from Hugging Face..."
        hfInstallProc.pendingArgs = ["install-sherpa", kind, repoId]
        hfInstallProc.running = true
    }

    readonly property FileView hfProgressFile: FileView {
        path: root.hfProgressPath
        watchChanges: true
        printErrors: false
        onFileChanged: {
            reload()
            try {
                const raw = (text() || "").trim()
                if (raw.startsWith("{"))
                    root.hfProgress = JSON.parse(raw)
            } catch (_e) {}
        }
    }

    // ── TTS SPEAKERS / STT SWITCHERS / WAKEWORD CALIBRATION ──────────────────

    readonly property Process speakersProc: Process {
        property var pendingArgs: ["builtin"]
        command: [root.ctlScript, "voices"].concat(pendingArgs)
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(this.text)
                    if (data.speakers)
                        root.builtinSpeakers = data.speakers
                    if (data.llm || data.tts)
                        root._applyStatusPayload(data)
                } catch (_e) {}
            }
        }
    }

    function refreshBuiltinSpeakers(prov = "", modelDir = ""): void {
        speakersProc.pendingArgs = prov ? ["builtin", prov, modelDir] : ["builtin"]
        speakersProc.running = true
    }

    function setTtsModel(provider: string, modelDir: string, sidVal: int, speedVal: real, clearClone = false): void {
        speakersProc.pendingArgs = ["set_model", JSON.stringify({
            provider: provider, model_dir: modelDir, sid: sidVal, speed: speedVal, clear_clone: clearClone
        })]
        speakersProc.running = true
    }

    readonly property Process sttSwitchProc: Process {
        property string payloadJson: "{}"
        command: [root.ctlScript, "stt", "set_model", payloadJson]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(this.text)
                    root._applyStatusPayload(data)
                    root.statusNotice = "Active STT: " + root.sttProvider
                } catch (_e) {}
            }
        }
    }

    function setSttModel(provider: string, modelDir: string, lang = "en"): void {
        sttSwitchProc.payloadJson = JSON.stringify({ provider: provider, model_dir: modelDir, language: lang })
        sttSwitchProc.running = true
    }

    readonly property Process calibrateProc: Process {
        property string targetPhrase: "hey anid"
        command: [root.ctlScript, "wakeword", "calibrate", targetPhrase]
        stdout: StdioCollector {
            onStreamFinished: {
                root.calibratingWakeword = false
                try {
                    const data = JSON.parse(this.text)
                    root.lastCalibrationInfo = data.ok
                        ? ("Calibrated '" + data.phrase + "' (boost " + data.boost + ", thr " + data.threshold + ", hits " + data.pos_hits + "/" + data.pos_total + ")")
                        : ("Calibration incomplete: " + (data.error || "no hits"))
                    root.statusNotice = root.lastCalibrationInfo
                } catch (_e) {}
            }
        }
    }

    function calibrateWakeword(phrase: string): void {
        if (calibrateProc.running) return
        root.calibratingWakeword = true
        root.lastCalibrationInfo = "Synthesizing Sherpa TTS calibration samples..."
        calibrateProc.targetPhrase = phrase || root.wakewordPhrase
        calibrateProc.running = true
    }

    // ── MEMORY & ARTIFACTS + MESSAGING BRIDGES ─────────────────────────────

    readonly property Process memoryProc: Process {
        property var pendingArgs: ["get"]
        command: [root.ctlScript, "memory"].concat(pendingArgs)
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(this.text)
                    if (data.ok)
                        root.memoryData = data
                } catch (_e) {}
            }
        }
    }

    function refreshMemory(): void {
        memoryProc.pendingArgs = ["get"]
        memoryProc.running = true
    }

    function saveMemory(payloadObj): void {
        memoryProc.pendingArgs = ["save", JSON.stringify(payloadObj)]
        memoryProc.running = true
        root.statusNotice = "Saved memory / identity notes"
    }

    readonly property Process bridgesProc: Process {
        property var pendingArgs: ["get"]
        command: [root.ctlScript, "bridges"].concat(pendingArgs)
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(this.text)
                    if (data.ok) {
                        root.bridgesData = data
                        if (data.gateway !== undefined)
                            root.gatewayState = data.gateway
                    }
                } catch (_e) {}
            }
        }
    }

    function refreshBridges(): void {
        bridgesProc.pendingArgs = ["get"]
        bridgesProc.running = true
    }

    function saveBridges(payloadObj): void {
        bridgesProc.pendingArgs = ["set", JSON.stringify(payloadObj)]
        bridgesProc.running = true
        root.statusNotice = "Saved bridge credentials & restarted gateway"
    }

    // ── CLOUD API PROVIDERS (LLM, STT & TTS) ────────────────────────────────

    readonly property Process providersProc: Process {
        property var pendingArgs: ["get"]
        command: [root.ctlScript, "providers"].concat(pendingArgs)
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(this.text)
                    if (data.ok) {
                        root.providersData = data
                        if (Array.isArray(data.fallback_providers))
                            root.fallbackProviders = data.fallback_providers
                        if (data.portals) {
                            if (data.portals.nous) {
                                root.nousPortal = data.portals.nous
                                if (root.nousPortal.signed_in && root.nousModels.length === 0)
                                    root.refreshNousModels()
                            }
                            if (data.portals.kilo) {
                                root.kiloPortal = data.portals.kilo
                                if (root.kiloModels.length === 0)
                                    root.refreshKiloModels(false)
                            }
                        }
                        if (data.status)
                            root._applyStatusPayload(data.status)
                        if (data.active_stt)
                            root.sttProvider = data.active_stt
                        if (data.active_tts)
                            root.ttsProvider = data.active_tts
                    } else if (data.error) {
                        root.statusNotice = data.error
                    }
                } catch (_e) {}
            }
        }
    }

    readonly property Process omnivoiceInstallProc: Process {
        command: [root.ctlScript, "omnivoice", "install"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.omnivoiceInstallBusy = false
                try {
                    const data = JSON.parse(this.text)
                    root.omnivoiceInfo = data
                    if (data.ok)
                        root.statusNotice = "OmniVoice GPU runtime ready (" + (data.gpu_backend || "gpu").toUpperCase() + ")"
                    else if (data.error)
                        root.statusNotice = data.error
                } catch (_e) {
                    root.statusNotice = "OmniVoice GPU install finished"
                }
                root.refreshStatus()
            }
        }
    }

    function installOmnivoice(): void {
        if (omnivoiceInstallProc.running) return
        root.omnivoiceInstallBusy = true
        root.statusNotice = "Installing OmniVoice GPU runtime & model (may take a few minutes)..."
        omnivoiceInstallProc.running = true
    }

    readonly property Process zonos3InstallProc: Process {
        command: [root.ctlScript, "zonos3", "install"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.zonos3InstallBusy = false
                try {
                    const data = JSON.parse(this.text)
                    root.zonos3Info = data
                    if (data.ok)
                        root.statusNotice = "ZONOS3-Mini ready (" + (data.gpu_backend || "gpu").toUpperCase() + ")"
                    else if (data.error)
                        root.statusNotice = data.error
                } catch (_e) {
                    root.statusNotice = "ZONOS3-Mini setup finished"
                }
                root.refreshStatus()
            }
        }
    }

    function installZonos3(): void {
        if (zonos3InstallProc.running) return
        root.zonos3InstallBusy = true
        root.statusNotice = "Building ZONOS3-Mini C++ engine & downloading GGUF weights (~1.16 GB)..."
        zonos3InstallProc.running = true
    }

    function saveFallbackProviders(chainList, noticeText = "Saved fallback provider chain"): void {
        saveProviderConfig({ fallback_providers: chainList }, noticeText)
    }

    function refreshProviders(): void {
        if (!providersProc.running) {
            providersProc.pendingArgs = ["get"]
            providersProc.running = true
        }
    }

    function saveProviderConfig(payloadObj, noticeText = "Saved API provider configuration"): void {
        providersProc.pendingArgs = ["set", JSON.stringify(payloadObj)]
        providersProc.running = true
        root.statusNotice = noticeText
    }

    // ── NOUS PORTAL & KILO AI FREE PORTALS ───────────────────────────────────

    function _portalInFlight(portalObj): bool {
        const ph = ((portalObj || {}).login || {}).phase || "idle"
        return ph === "starting" || ph === "code" || ph === "waiting"
    }

    readonly property Process portalProc: Process {
        property string activePortal: ""
        property string activeAction: ""
        property var pendingArgs: ["nous-status"]
        property var queue: []
        command: [root.ctlScript, "portal"].concat(pendingArgs)
        stdout: StdioCollector {
            onStreamFinished: {
                const act = portalProc.activeAction
                const ptl = portalProc.activePortal
                root.portalBusy = false
                try {
                    const data = JSON.parse(this.text)
                    if (data.error) {
                        root.portalError = data.error
                        root.statusNotice = data.error
                    } else {
                        root.portalError = ""
                    }
                    if (act === "login" && data.ok) {
                        if (ptl === "nous") {
                            root.nousPortal = Object.assign({}, root.nousPortal, { login: data })
                        } else if (ptl === "kilo") {
                            root.kiloPortal = Object.assign({}, root.kiloPortal, { login: data })
                        }
                        root.statusNotice = "Browser sign-in started for " + (ptl === "nous" ? "Nous Portal" : "Kilo AI")
                    } else if (act === "cancel") {
                        if (ptl === "nous")
                            root.nousPortal = Object.assign({}, root.nousPortal, { login: data })
                        else if (ptl === "kilo")
                            root.kiloPortal = Object.assign({}, root.kiloPortal, { login: data })
                        root.statusNotice = "Cancelled sign-in"
                    } else {
                        if (ptl === "nous" && data.ok)
                            root.nousPortal = data
                        if (ptl === "kilo" && data.ok)
                            root.kiloPortal = data
                        if (act === "free" && data.ok)
                            root.statusNotice = "Nous Free Tier active (" + (data.model || "nous/welcome") + ")"
                        else if (act === "use" && data.ok)
                            root.statusNotice = "Active model: " + (data.model || "")
                        else if (act === "logout" && data.ok) {
                            if (ptl === "nous") root.nousModels = []
                            root.statusNotice = "Signed out of " + (ptl === "nous" ? "Nous Portal" : "Kilo AI")
                        }
                        if (data.ok) {
                            root.refreshStatus()
                            root.refreshProviders()
                            if (ptl === "nous" && data.signed_in)
                                root.refreshNousModels()
                        }
                    }
                } catch (_e) {
                    root.portalError = "Failed to parse portal response"
                }
                if (portalProc.queue.length > 0) {
                    const next = portalProc.queue.shift()
                    root._runPortalCmd(next.portal, next.action, next.args)
                }
            }
        }
    }

    function _runPortalCmd(portal: string, action: string, args): void {
        if (portalProc.running) {
            portalProc.queue.push({ portal: portal, action: action, args: args })
            return
        }
        root.portalBusy = true
        portalProc.activePortal = portal
        portalProc.activeAction = action
        portalProc.pendingArgs = args
        portalProc.running = true
    }

    readonly property Process portalLoginPollProc: Process {
        property string targetPortal: "nous"
        command: [root.ctlScript, "portal", targetPortal === "kilo" ? "kilo-login-status" : "nous-login-status"]
        stdout: StdioCollector {
            onStreamFinished: {
                const ptl = portalLoginPollProc.targetPortal
                try {
                    const data = JSON.parse(this.text)
                    if (ptl === "nous")
                        root.nousPortal = Object.assign({}, root.nousPortal, { login: data })
                    else
                        root.kiloPortal = Object.assign({}, root.kiloPortal, { login: data })
                    if (data.phase === "done") {
                        root.portalError = ""
                        root.statusNotice = "Signed in to " + (ptl === "nous" ? "Nous Portal" : "Kilo AI") + (data.email ? (" (" + data.email + ")") : "")
                        root.refreshStatus()
                        root.refreshProviders()
                        if (ptl === "nous") root.refreshNousModels()
                        else root.refreshKiloModels(true)
                    } else if (data.phase === "failed") {
                        root.portalError = data.error || "Sign-in failed"
                        root.statusNotice = root.portalError
                    }
                } catch (_e) {}
            }
        }
    }

    readonly property Timer portalPollTimer: Timer {
        interval: 1200
        repeat: true
        running: root._portalInFlight(root.nousPortal) || root._portalInFlight(root.kiloPortal)
        onTriggered: {
            if (portalLoginPollProc.running)
                return
            if (root._portalInFlight(root.nousPortal)) {
                portalLoginPollProc.targetPortal = "nous"
                portalLoginPollProc.running = true
            } else if (root._portalInFlight(root.kiloPortal)) {
                portalLoginPollProc.targetPortal = "kilo"
                portalLoginPollProc.running = true
            }
        }
    }

    readonly property Process nousModelsProc: Process {
        command: [root.ctlScript, "portal", "nous-models"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(this.text)
                    if (data.ok && Array.isArray(data.models))
                        root.nousModels = data.models
                } catch (_e) {}
            }
        }
    }

    readonly property Process kiloModelsProc: Process {
        property var pendingArgs: ["kilo-models"]
        command: [root.ctlScript, "portal"].concat(pendingArgs)
        stdout: StdioCollector {
            onStreamFinished: {
                root.kiloModelsBusy = false
                try {
                    const data = JSON.parse(this.text)
                    if (data.ok && Array.isArray(data.models))
                        root.kiloModels = data.models
                } catch (_e) {}
            }
        }
    }

    function activateNousFree(): void {
        root.portalError = ""
        root._runPortalCmd("nous", "free", ["nous-free"])
    }

    function startNousLogin(): void {
        root.portalError = ""
        root._runPortalCmd("nous", "login", ["nous-login"])
    }

    function cancelNousLogin(): void {
        root._runPortalCmd("nous", "cancel", ["nous-login-cancel"])
    }

    function logoutNous(): void {
        root._runPortalCmd("nous", "logout", ["nous-logout"])
    }

    function useNousModel(modelId = ""): void {
        root.portalError = ""
        root._runPortalCmd("nous", "use", modelId ? ["nous-use", modelId] : ["nous-use"])
    }

    function refreshNousModels(): void {
        if (!nousModelsProc.running)
            nousModelsProc.running = true
    }

    function startKiloLogin(): void {
        root.portalError = ""
        root._runPortalCmd("kilo", "login", ["kilo-login"])
    }

    function cancelKiloLogin(): void {
        root._runPortalCmd("kilo", "cancel", ["kilo-login-cancel"])
    }

    function logoutKilo(): void {
        root._runPortalCmd("kilo", "logout", ["kilo-logout"])
    }

    function useKiloModel(modelId = "kilo-auto/free"): void {
        root.portalError = ""
        root._runPortalCmd("kilo", "use", ["kilo-use", modelId || "kilo-auto/free"])
    }

    function refreshKiloModels(force = false): void {
        if (kiloModelsProc.running)
            return
        root.kiloModelsBusy = true
        kiloModelsProc.pendingArgs = force ? ["kilo-models", "--refresh"] : ["kilo-models"]
        kiloModelsProc.running = true
    }
}
