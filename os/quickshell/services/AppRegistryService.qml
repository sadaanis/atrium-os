pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool loading: false
    property bool busy: false
    property var apps: []
    property var stats: ({
        totalApps: 0,
        counts: { wam: 0, mam: 0, dam: 0, lam: 0 },
        bytes: { wam: 0, mam: 0, dam: 0, lam: 0 },
        runtimes: {
            wineserverRunning: false,
            waydroidInstalled: false,
            waydroidRunning: false,
            darlingInstalled: false,
            darlingRunning: false,
            flatpakInstalled: false
        }
    })
    property var runners: []

    property string activePage: "apps"    // "apps" | "runners"
    property string activeFilter: "all"   // "all" | "wam" | "mam" | "dam" | "lam"
    property string searchQuery: ""
    property var selectedApp: null        // object currently open in Edit drawer
    property var deleteCandidate: null    // object currently awaiting Delete confirm
    property bool deleteRemoveFiles: true

    // Wine & Proton Runners (ProtonPlus-style page)
    property var installedRunners: []
    property var runnerSources: []
    property var runnerDefaults: ({ defaultGameRunner: "", defaultAppRunner: "" })
    property bool runnersLoading: false
    property string selectedRunnerSource: "proton-cachyos"
    property bool runnerV3Only: false
    property bool runnerDownloading: false
    property string downloadingRunnerName: ""
    property int downloadPercent: 0
    property string downloadMessage: ""

    property string statusMessage: ""
    property bool statusError: false

    readonly property string binPath: `${Quickshell.env("HOME")}/.local/bin/anid-apps`

    readonly property var filteredApps: {
        const f = root.activeFilter
        const q = (root.searchQuery || "").trim().toLowerCase()
        const out = []
        for (const app of root.apps) {
            if (f !== "all" && app.manager !== f)
                continue
            if (q !== "") {
                const hay = `${app.name || ""} ${app.comment || ""} ${app.format || ""} ${app.packageId || ""} ${app.packageName || ""} ${app.manager || ""}`.toLowerCase()
                if (hay.indexOf(q) < 0)
                    continue
            }
            out.push(app)
        }
        return out
    }

    function formatBytes(bytes: real): string {
        if (!(bytes > 0)) return "—"
        if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(0)} KB`
        if (bytes < 1024 * 1024 * 1024) return `${(bytes / (1024 * 1024)).toFixed(1)} MB`
        return `${(bytes / (1024 * 1024 * 1024)).toFixed(2)} GB`
    }

    function totalStorageBytes(): real {
        const b = root.stats.bytes || ({})
        return (b.wam || 0) + (b.mam || 0) + (b.dam || 0) + (b.lam || 0)
    }

    function refresh(): void {
        if (listProc.running)
            return
        root.loading = true
        listProc.exec([root.binPath, "list"])
    }

    function launchApp(app: var): void {
        if (!app) return
        root.setStatus(`Launching ${app.name}…`, false)
        runAction([root.binPath, "launch", "--id", app.id, "--manager", app.manager], false)
    }

    function openEdit(app: var): void {
        root.deleteCandidate = null
        root.selectedApp = Object.assign({}, app)
    }

    function closeEdit(): void {
        root.selectedApp = null
    }

    function saveEdit(payload: var): void {
        if (!payload || root.busy) return
        const encoded = JSON.stringify(payload)
        root.runAction([root.binPath, "edit", "--payload-json", encoded], true)
    }

    function promptDelete(app: var): void {
        root.selectedApp = null
        root.deleteRemoveFiles = true
        root.deleteCandidate = app
    }

    function cancelDelete(): void {
        root.deleteCandidate = null
    }

    function confirmDelete(): void {
        const app = root.deleteCandidate
        if (!app || root.busy) return
        const rmFlag = root.deleteRemoveFiles ? "1" : "0"
        root.deleteCandidate = null
        root.runAction([root.binPath, "delete", "--id", app.id, "--manager", app.manager, "--remove-files", rmFlag], true)
    }

    function runMaintenance(action: string, label: string): void {
        if (root.busy) return
        root.setStatus(label, false)
        root.runAction([root.binPath, "maintenance", "--action", action], true)
    }

    function openInstallPicker(): void {
        Quickshell.execDetached([root.binPath, "pick-install"])
    }

    function loadRunners(forceRefresh: bool): void {
        if (runnersProc.running) {
            if (!forceRefresh) return
            runnersProc.running = false
        }
        root.runnersLoading = true
        let cmd = [root.binPath, "runners"]
        if (forceRefresh) cmd.push("--refresh")
        runnersProc.exec(cmd)
    }

    function installRunner(rel: var): void {
        if (!rel || !rel.downloadUrl || root.runnerDownloading) return
        if (runnerInstallProc.running)
            runnerInstallProc.running = false
        root.runnerDownloading = true
        root.downloadingRunnerName = rel.name || rel.tag || "Runner"
        root.downloadPercent = 4
        root.downloadMessage = `Preparing download for ${root.downloadingRunnerName}…`
        runnerInstallProc.exec([
            root.binPath, "runner-install",
            "--url", rel.downloadUrl,
            "--name", rel.name || rel.tag,
            "--kind", rel.kind || "proton"
        ])
    }

    function deleteRunner(runnerId: string): void {
        if (!runnerId || root.busy) return
        root.runAction([root.binPath, "runner-delete", "--id", runnerId], true)
    }

    function setDefaultRunner(mode: string, runnerId: string): void {
        if (root.busy) return
        root.runAction([root.binPath, "runner-default", "--mode", mode, "--id", runnerId], true)
    }

    function setStatus(msg: string, isErr: bool): void {
        root.statusMessage = msg
        root.statusError = isErr
        if (msg !== "")
            statusClearTimer.restart()
    }

    function runAction(cmd: var, reloadAfter: bool): void {
        if (actionProc.running)
            actionProc.running = false
        actionProc.reloadAfter = reloadAfter
        root.busy = true
        actionProc.exec(cmd)
    }

    Timer {
        id: statusClearTimer
        interval: 6000
        onTriggered: {
            root.statusMessage = ""
            root.statusError = false
        }
    }

    Process {
        id: listProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.loading = false
                try {
                    const d = JSON.parse(text.trim())
                    if (d && d.ok) {
                        root.apps = d.apps || []
                        if (d.stats) root.stats = d.stats
                        if (d.runners) {
                            root.runners = d.runners
                            if (root.installedRunners.length === 0) {
                                root.installedRunners = d.runners.map(r => ({
                                    id: r.id,
                                    name: r.label || r.id,
                                    kind: r.kind,
                                    archTag: (r.id || "").toLowerCase().indexOf("v3") >= 0 ? "x86_64_v3" : "x86_64",
                                    path: r.path,
                                    removable: false,
                                    sizeBytes: 0,
                                    isDefaultGame: false,
                                    isDefaultApp: false
                                }))
                            }
                        }
                        if (root.statusError && root.statusMessage === "Failed to load managed apps.") {
                            root.statusError = false
                            root.statusMessage = ""
                        }
                    }
                } catch (e) {
                    console.warn("AppRegistryService list parse error:", e)
                }
            }
        }
        onExited: (code, _status) => {
            root.loading = false
            if (code !== 0 && !root.statusError)
                root.setStatus("Failed to load managed apps.", true)
        }
    }

    Process {
        id: actionProc
        property bool reloadAfter: true
        stdout: StdioCollector {
            onStreamFinished: {
                root.busy = false
                try {
                    const d = JSON.parse(text.trim())
                    if (d) {
                        if (d.ok) {
                            root.setStatus(d.message || (d.launched ? `Launched ${d.launched}` : "Done"), false)
                            if (actionProc.reloadAfter) {
                                root.selectedApp = null
                                root.refresh()
                                if (root.activePage === "runners")
                                    root.loadRunners(false)
                            }
                        } else {
                            root.setStatus(d.error || "Action failed", true)
                        }
                    }
                } catch (e) {
                    if (actionProc.reloadAfter)
                        root.refresh()
                }
            }
        }
        onExited: (code, _status) => {
            root.busy = false
            if (code !== 0 && !root.statusError)
                root.setStatus(`Action exited with code ${code}`, true)
        }
    }

    Process {
        id: runnersProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.runnersLoading = false
                try {
                    const d = JSON.parse(text.trim())
                    if (d && d.ok) {
                        root.installedRunners = d.installed || []
                        root.runnerSources = d.sources || []
                        root.runnerDefaults = d.defaults || ({ defaultGameRunner: "", defaultAppRunner: "" })
                    }
                } catch (e) {
                    console.warn("AppRegistryService runners parse error:", e)
                }
            }
        }
        onExited: (_code, _status) => {
            root.runnersLoading = false
        }
    }

    Process {
        id: runnerInstallProc
        stdout: SplitParser {
            onRead: line => {
                const raw = (line || "").trim()
                if (!raw.startsWith("{")) return
                try {
                    const ev = JSON.parse(raw)
                    if (ev.percent !== undefined) root.downloadPercent = ev.percent
                    if (ev.message) root.downloadMessage = ev.message
                    if (ev.stage === "error") root.statusError = true
                    if (ev.done) {
                        root.runnerDownloading = false
                        if (ev.stage !== "error") {
                            root.setStatus(ev.message || "Runner installed.", false)
                            root.loadRunners(false)
                            root.refresh()
                        } else {
                            root.setStatus(ev.message || "Runner install failed.", true)
                        }
                    }
                } catch (e) {}
            }
        }
        onExited: (code, _status) => {
            root.runnerDownloading = false
            if (code !== 0 && !root.statusError)
                root.setStatus(`Runner installer exited with code ${code}`, true)
        }
    }
}
