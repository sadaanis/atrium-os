// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   S N A P S H O T S   S E R V I C E                                      │
// │   btrfs snapper snapshots & limine bootloader integration                │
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

    property bool loading: false
    property bool busy: false
    property bool snapshotsLoaded: false
    property string lastMessage: ""
    property string lastError: ""

    property bool snapperInstalled: false
    property bool limineInstalled: false
    property bool limineSyncInstalled: false

    property var rootFs: null
    property var bootFs: null
    property var configs: []
    property var limine: ({
        esp_path: "/boot",
        boot_order: "",
        limit_usage_percent: 85,
        max_snapshot_entries: "",
        sync_service_enabled: false,
        timeline_timer_enabled: false,
        cleanup_timer_enabled: false
    })
    property var snapshots: ({})
    property var limineEntries: []

    Component.onCompleted: root.refresh()

    function refresh(): void {
        if (baseReader.running || elevatedReader.running)
            return
        root.loading = true
        baseReader.running = true
    }

    function loadSnapshots(): void {
        if (elevatedReader.running)
            return
        root.busy = true
        root.lastError = ""
        elevatedReader.running = true
    }

    function applyData(data: var): void {
        root.snapperInstalled = !!data.snapper_installed
        root.limineInstalled = !!data.limine_installed
        root.limineSyncInstalled = !!data.limine_sync_installed
        root.rootFs = data.root_fs || null
        root.bootFs = data.boot_fs || null
        root.configs = data.configs || []
        root.limine = data.limine || root.limine
        if (data.snapshots_loaded) {
            root.snapshotsLoaded = true
            root.snapshots = data.snapshots || ({})
            root.limineEntries = data.limine_entries || []
        }
        if (data.error && data.error !== "")
            root.lastError = data.error
    }

    function snapshotsFor(cfg: string): var {
        return (root.snapshots && root.snapshots[cfg]) ? root.snapshots[cfg] : []
    }

    function runElevated(cmd: var, okNote: string, reloadSnapshots: bool): void {
        if (root.busy)
            return
        root.busy = true
        root.lastError = ""
        root.lastMessage = ""
        const proc = Qt.createQmlObject('import Quickshell.Io; Process { stdout: StdioCollector {}; stderr: StdioCollector {} }', root)
        proc.command = cmd
        proc.exited.connect((code) => {
            root.busy = false
            const err = (proc.stderr.text || proc.stdout.text || "").trim()
            if (code === 0) {
                root.lastMessage = okNote
                if (reloadSnapshots)
                    root.loadSnapshots()
                else
                    root.refresh()
            } else {
                root.lastError = err || `Action failed (exit ${code})`
            }
            proc.destroy()
        })
        proc.running = true
    }

    function createSnapshot(cfg: string, description: string): void {
        if (!/^[A-Za-z0-9_.-]+$/.test(cfg))
            return
        const desc = (description || "").trim() || "Manual Atrium OS snapshot"
        root.runElevated(
            ["pkexec", "snapper", "-c", cfg, "create", "-c", "number", "-d", desc],
            `Created snapshot on "${cfg}"`,
            true
        )
    }

    function deleteSnapshot(cfg: string, snapId: int): void {
        if (!/^[A-Za-z0-9_.-]+$/.test(cfg) || snapId <= 0)
            return
        root.runElevated(
            ["pkexec", "snapper", "-c", cfg, "delete", String(snapId)],
            `Deleted snapshot #${snapId} from "${cfg}"`,
            true
        )
    }

    function syncLimine(): void {
        root.runElevated(["pkexec", "limine-snapper-sync"], "Limine snapshot boot entries synced", root.snapshotsLoaded)
    }

    function setLimitPercent(pct: int): void {
        const clamped = Math.max(10, Math.min(95, Math.round(pct)))
        const py = [
            "import re, sys",
            "pct = sys.argv[1]",
            "p = '/etc/limine-snapper-sync.conf'",
            "txt = open(p).read() if __import__('os').path.exists(p) else ''",
            "if re.search(r'^LIMIT_USAGE_PERCENT=.*$', txt, re.M):",
            "    txt = re.sub(r'^LIMIT_USAGE_PERCENT=.*$', f'LIMIT_USAGE_PERCENT={pct}', txt, flags=re.M)",
            "else:",
            "    txt += f'\\nLIMIT_USAGE_PERCENT={pct}\\n'",
            "open(p, 'w').write(txt)",
        ].join("\n")
        root.runElevated(["pkexec", "python3", "-c", py, String(clamped)],
                         `ESP usage limit updated to ${clamped}%`, false)
    }

    function toggleUnit(unitName: string, enable: bool): void {
        const action = enable ? "enable" : "disable"
        root.runElevated(["pkexec", "systemctl", action, "--now", unitName],
                         `${unitName} ${enable ? "enabled" : "disabled"}`, false)
    }

    function restoreInteractive(cfg: string, snapId: int): void {
        if (!/^[A-Za-z0-9_.-]+$/.test(cfg) || snapId <= 0)
            return
        const cmd = root.limineSyncInstalled && cfg === "root"
            ? `echo "Snapshot #${snapId} (${cfg}) — Limine/Snapper Rollback"; echo "Review changes or confirm restore:"; sudo limine-snapper-restore || sudo snapper -c ${cfg} rollback ${snapId}; echo ""; read -n 1 -s -r -p "Press any key to close..."`
            : `echo "Rolling back ${cfg} to snapshot #${snapId}"; sudo snapper -c ${cfg} rollback ${snapId}; echo ""; read -n 1 -s -r -p "Press any key to close..."`
        const proc = Qt.createQmlObject('import Quickshell.Io; Process {}', root)
        proc.command = ["kitty", "--class", "impasto-update", "--title", "Atrium OS Snapshot Restore", "bash", "-c", cmd]
        proc.exited.connect(() => {
            proc.destroy()
            if (root.snapshotsLoaded)
                root.loadSnapshots()
        })
        proc.running = true
    }

    readonly property Process baseReader: Process {
        command: [Quickshell.shellPath("scripts/snapshots_limine.py")]
        stdout: StdioCollector {
            onStreamFinished: {
                root.loading = false
                if (!text || text.trim() === "")
                    return
                try {
                    root.applyData(JSON.parse(text))
                } catch (e) {
                    root.lastError = `SnapshotsService parse error: ${e}`
                }
            }
        }
    }

    readonly property Process elevatedReader: Process {
        command: [Quickshell.shellPath("scripts/snapshots_limine.py"), "--with-snapshots"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.busy = false
                if (!text || text.trim() === "")
                    return
                try {
                    root.applyData(JSON.parse(text))
                } catch (e) {
                    root.lastError = `SnapshotsService parse error: ${e}`
                }
            }
        }
    }
}
