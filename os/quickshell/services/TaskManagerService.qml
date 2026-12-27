// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   T A S K   M A N A G E R   S E R V I C E                                │
// │   live processes, subsystem I/O, startup apps & systemd services         │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string script: Quickshell.shellPath("scripts/taskmanager.py")
    readonly property int historyLength: 60

    property int watchers: 0
    property bool ready: false
    property string lastMessage: ""
    property string lastError: ""

    property var cpuInfo: ({ model: "", logicalCores: 0, freqGhz: 0 })
    property var memory: ({ total: 0, used: 0, available: 0, cached: 0, buffers: 0, swapTotal: 0, swapUsed: 0 })
    property var gpu: ({ available: false, name: "", util: 0, vramUsedMb: 0, vramTotalMb: 0, temp: 0 })
    property int processCount: 0
    property int threadCount: 0
    property var processes: []
    property var diskIo: []
    property var netIo: []
    property var gpuHistory: []
    property var diskReadHistory: []
    property var diskWriteHistory: []

    property var startupApps: []
    property var userServices: []
    property var systemServices: []
    property bool loadingUnits: false

    function subscribe(): void {
        root.watchers += 1
        if (root.watchers === 1)
            root.refreshUnits()
    }

    function release(): void {
        root.watchers = Math.max(0, root.watchers - 1)
    }

    function push(series: var, val: real): var {
        const base = series.length === 0 ? [val, val] : series
        const next = base.concat([val])
        return next.length > root.historyLength ? next.slice(next.length - root.historyLength) : next
    }

    function ingest(line: string): void {
        if (!line || line.trim() === "")
            return
        try {
            const d = JSON.parse(line)
            root.cpuInfo = d.cpuInfo || root.cpuInfo
            root.memory = d.memory || root.memory
            root.gpu = d.gpu || root.gpu
            root.processCount = d.processCount || 0
            root.threadCount = d.threadCount || 0
            root.processes = d.processes || []
            root.diskIo = d.diskIo || []
            root.netIo = d.netIo || []

            let dr = 0
            let dw = 0
            for (const dsk of root.diskIo) {
                dr += dsk.readBps || 0
                dw += dsk.writeBps || 0
            }
            root.diskReadHistory = root.push(root.diskReadHistory, dr)
            root.diskWriteHistory = root.push(root.diskWriteHistory, dw)
            root.gpuHistory = root.push(root.gpuHistory, (root.gpu && root.gpu.available) ? (root.gpu.util || 0) : 0)
            root.ready = true
        } catch (e) {
            console.warn("TaskManagerService ingest error:", e)
        }
    }

    function refreshUnits(): void {
        if (unitsProc.running)
            return
        root.loadingUnits = true
        unitsProc.running = true
    }

    function runAction(args: var, okNote: string, refreshUnitsAfter: bool): void {
        root.lastError = ""
        root.lastMessage = ""
        const proc = Qt.createQmlObject('import Quickshell.Io; Process { stdout: StdioCollector {}; stderr: StdioCollector {} }', root)
        proc.command = [root.script].concat(args)
        proc.exited.connect((code) => {
            if (code === 0) {
                root.lastMessage = okNote
                if (refreshUnitsAfter)
                    root.refreshUnits()
            } else {
                let txt = ((proc.stderr && proc.stderr.text) || (proc.stdout && proc.stdout.text) || "").trim()
                if (txt.startsWith("{")) {
                    try {
                        const parsed = JSON.parse(txt)
                        if (parsed && parsed.error) txt = String(parsed.error)
                    } catch (_e) {}
                }
                root.lastError = txt || `Action failed (exit ${code})`
            }
            proc.destroy()
        })
        proc.running = true
    }

    function killProcess(pid: int, force: bool, tree: bool): void {
        const args = ["kill", String(pid)]
        if (force) args.push("--force")
        if (tree) args.push("--tree")
        root.runAction(args, force ? `Force-killed PID ${pid}` : `Sent terminate signal to PID ${pid}`, false)
    }

    function reniceProcess(pid: int, nice: int): void {
        root.runAction(["renice", String(pid), String(nice)], `Set priority (${nice}) on PID ${pid}`, false)
    }

    function toggleStartup(id: string, enable: bool): void {
        root.runAction(["startup", id, enable ? "1" : "0"], `${enable ? "Enabled" : "Disabled"} startup entry ${id}`, true)
    }

    function serviceAction(scope: string, unit: string, action: string): void {
        root.runAction(["service", scope, unit, action], `${action} ${unit}`, true)
    }

    readonly property Process watcher: Process {
        command: [root.script, "watch", "2"]
        running: root.watchers > 0
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: line => root.ingest(line)
        }
    }

    readonly property Process unitsProc: Process {
        command: [root.script, "units"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.loadingUnits = false
                if (!text || text.trim() === "")
                    return
                try {
                    const u = JSON.parse(text)
                    root.startupApps = u.startup || []
                    const svcs = u.services || {}
                    root.userServices = svcs.user || []
                    root.systemServices = svcs.system || []
                } catch (e) {
                    console.warn("TaskManagerService units error:", e)
                }
            }
        }
    }
}
