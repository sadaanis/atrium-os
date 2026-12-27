pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property string manager: "wam" // "wam" | "mam" | "dam" | "lam"
    property string filePath: ""
    property bool busy: false
    property bool done: false
    property bool hasError: false
    property int progressPercent: 0
    property string progressStage: ""
    property string statusMessage: ""
    property var meta: ({})

    // WAM controls state
    property string wamMode: "app"          // "game" | "app" | "installer" | "cli"
    property string wamRunner: ""
    property string wamSpace: "shared-app"  // "shared-app" | "shared-game"
    property bool wamGamescope: false
    property bool wamRemember: true
    property var wamSelectedTricks: []
    property string wamCustomVerb: ""
    property bool advancedExpanded: false

    // Completion / post-install launch target (MAM / LAM)
    property string installedPackageId: ""
    property string installedExecPath: ""
    property bool suggestVm: false

    readonly property string binDir: `${Quickshell.env("HOME")}/.local/bin`

    function scriptFor(mgr: string): string {
        return `${root.binDir}/anid-${mgr}`
    }

    function openTarget(mgr: string, path: string): void {
        const cleanMgr = (mgr || "wam").toLowerCase().trim()
        root.manager = (cleanMgr === "mam" || cleanMgr === "dam" || cleanMgr === "lam") ? cleanMgr : "wam"
        root.filePath = path || ""
        root.busy = false
        root.done = false
        root.hasError = false
        root.progressPercent = 0
        root.progressStage = ""
        root.statusMessage = ""
        root.installedPackageId = ""
        root.installedExecPath = ""
        root.advancedExpanded = false
        root.wamMode = ""
        root.wamRunner = ""
        root.wamSpace = "shared-app"
        root.wamGamescope = false
        root.wamSelectedTricks = []
        root.meta = ({ path: root.filePath, name: root.basename(root.filePath) })

        if (root.filePath !== "") {
            inspectProc.exec([root.scriptFor(root.manager), "--inspect", root.filePath])
        }
    }

    function basename(p: string): string {
        if (!p) return ""
        const parts = p.split("/")
        return parts[parts.length - 1] || p
    }

    function formatBytes(bytes: real): string {
        if (!(bytes > 0)) return "—"
        if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(0)} KB`
        if (bytes < 1024 * 1024 * 1024) return `${(bytes / (1024 * 1024)).toFixed(1)} MB`
        return `${(bytes / (1024 * 1024 * 1024)).toFixed(2)} GB`
    }

    function toggleTrick(verb: string): void {
        const list = root.wamSelectedTricks.slice()
        const idx = list.indexOf(verb)
        if (idx >= 0) list.splice(idx, 1)
        else list.push(verb)
        root.wamSelectedTricks = list
    }

    function applyWamTricks(): void {
        if (root.busy) return
        let list = root.wamSelectedTricks.slice()
        const extra = (root.wamCustomVerb || "").trim()
        if (extra !== "") {
            for (const part of extra.split(/[\s,]+/)) {
                if (part && list.indexOf(part) < 0)
                    list.push(part)
            }
        }
        if (list.length === 0) {
            root.statusMessage = "Select at least one winetricks/protontricks verb first."
            return
        }
        root.startStreamAction([
            root.scriptFor("wam"),
            "--apply-tricks", list.join(","),
            "--space", root.wamSpace,
            "--runner", root.wamRunner,
            "--json-progress"
        ], "Applying runtime libraries…")
    }

    function setupTiny11(isoPath: string): void {
        if (root.busy || !isoPath) return
        root.startStreamAction([`${root.binDir}/atrium-tiny11-vm`, "setup", isoPath.trim()], "Initializing Tiny11 Seamless VM…")
    }

    function snapshotTiny11(): void {
        if (root.busy) return
        root.startStreamAction([`${root.binDir}/atrium-tiny11-vm`, "snapshot"], "Saving instant-resume Tiny11 snapshot…")
    }

    function launchWam(): void {
        if (root.busy || !root.filePath) return
        if (root.wamMode === "vm") {
            root.startStreamAction([`${root.binDir}/atrium-tiny11-vm`, "run", root.filePath], "Resuming Tiny11 Seamless VM…")
            return
        }
        let args = [
            root.scriptFor("wam"),
            "--launch",
            "--mode", root.wamMode,
            "--space", root.wamMode === "game" ? "shared-game" : root.wamSpace,
            "--json-progress"
        ]
        if (root.wamRunner !== "") {
            args.push("--runner", root.wamRunner)
        }
        if (root.wamSelectedTricks.length > 0) {
            args.push("--tricks", root.wamSelectedTricks.join(","))
        }
        if (root.wamGamescope && root.wamMode === "game") {
            args.push("--gamescope")
        }
        if (root.wamRemember) {
            args.push("--remember")
        }
        args.push(root.filePath)
        root.startStreamAction(args, root.wamMode === "installer" ? "Running Windows installer…" : "Launching in Atrium Windows space…")
    }

    function installMam(): void {
        if (root.busy || !root.filePath) return
        root.startStreamAction([root.scriptFor("mam"), "--install", root.filePath], "Starting Waydroid installation…")
    }

    function launchMamApp(): void {
        const pkg = root.installedPackageId || (root.meta.packageId || "")
        if (!pkg) return
        Quickshell.execDetached([root.scriptFor("mam"), "--launch", pkg])
    }

    function runDam(): void {
        if (root.busy || !root.filePath) return
        root.startStreamAction([root.scriptFor("dam"), "--run", root.filePath], "Starting VibeDarling runtime…")
    }

    function setupDamRuntime(): void {
        Quickshell.execDetached([root.scriptFor("dam"), "--setup-runtime"])
        root.statusMessage = "Opened VibeDarling setup in terminal."
    }

    function reclaimDamMemory(): void {
        Quickshell.execDetached([root.scriptFor("dam"), "--shutdown"])
        root.statusMessage = "Reclaimed idle Darwin background processes."
    }

    function installLam(): void {
        if (root.busy || !root.filePath) return
        root.startStreamAction([root.scriptFor("lam"), "--install", root.filePath], "Processing Linux package…")
    }

    function launchLamApp(): void {
        if (!root.installedExecPath) return
        Quickshell.execDetached([root.installedExecPath])
    }

    function startStreamAction(cmd: var, initialMessage: string): void {
        if (actionProc.running)
            actionProc.running = false
        root.busy = true
        root.done = false
        root.hasError = false
        root.progressPercent = 8
        root.statusMessage = initialMessage
        actionProc.exec(cmd)
    }

    Process {
        id: inspectProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text.trim())
                    if (d && d.ok) {
                        if (d.iconPath && !d.iconUri) {
                            d.iconUri = "file://" + d.iconPath
                        }
                        root.meta = d
                        if (d.manager === "wam") {
                            const saved = d.savedRule
                            let m = saved ? saved.mode : (d.detectedMode || "app")
                            if (m === "batch") m = "cli"
                            root.wamMode = m
                            root.wamSpace = saved ? saved.space : (m === "game" ? "shared-game" : "shared-app")
                            root.wamGamescope = saved ? !!saved.gamescope : false
                            root.wamSelectedTricks = saved && saved.tricks && saved.tricks.length > 0
                                ? saved.tricks
                                : (d.recommendedTricks || [])
                            const runners = d.runners || []
                            const cfgDefault = m === "game" ? (d.defaultGameRunner || "") : (d.defaultAppRunner || "")
                            if (saved && saved.runner) {
                                root.wamRunner = saved.runner
                            } else if (m === "vm") {
                                root.wamRunner = "vm:tiny11"
                            } else if (cfgDefault !== "" && runners.find(r => r.id === cfgDefault)) {
                                root.wamRunner = cfgDefault
                            } else if (runners.length > 0) {
                                const preferred = m === "game"
                                    ? (runners.find(r => r.kind === "proton" && r.id.toLowerCase().includes("cachy")) || runners.find(r => r.kind === "proton") || runners[0])
                                    : (runners.find(r => r.id === "wine-system") || runners.find(r => r.kind === "wine") || runners[0])
                                root.wamRunner = preferred.id
                            }
                        } else if (d.manager === "mam") {
                            root.installedPackageId = d.packageId || ""
                        }
                    }
                } catch (e) {
                    console.warn("AppRunnerService inspect parse error:", e)
                }
            }
        }
    }

    Process {
        id: actionProc
        stdout: SplitParser {
            onRead: line => {
                const raw = (line || "").trim()
                if (!raw.startsWith("{")) return
                try {
                    const ev = JSON.parse(raw)
                    if (ev.percent !== undefined) root.progressPercent = ev.percent
                    if (ev.stage) root.progressStage = ev.stage
                    if (ev.message) root.statusMessage = ev.message
                    if (ev.packageId) root.installedPackageId = ev.packageId
                    if (ev.execPath) root.installedExecPath = ev.execPath
                    if (ev.suggestVm !== undefined) root.suggestVm = Boolean(ev.suggestVm)
                    if (ev.stage === "error") {
                        root.hasError = true
                        root.done = false
                    }
                    if (ev.done) {
                        root.busy = false
                        root.done = !root.hasError
                    }
                } catch (e) {}
            }
        }
        onExited: (code, _status) => {
            root.busy = false
            if (code !== 0) {
                root.hasError = true
                root.done = false
                if (!root.statusMessage || /finished|completed|success/i.test(root.statusMessage))
                    root.statusMessage = `Installation failed (exit code ${code})`
            } else if (!root.hasError) {
                root.done = true
                root.progressPercent = 100
            }
        }
    }
}
