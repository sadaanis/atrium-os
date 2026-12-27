// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   V P N   S E R V I C E                                                  │
// │   manage VPN & WireGuard connections via NetworkManager                  │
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

    readonly property string script: Quickshell.shellPath("scripts/vpn.py")

    property var vpns: []
    readonly property int connectedCount: vpns.filter(v => v.active).length
    readonly property bool hasActive: connectedCount > 0
    readonly property var activeVpn: vpns.find(v => v.active) ?? null
    readonly property string activeName: activeVpn ? (activeVpn.name ?? "") : ""

    readonly property string icon: hasActive ? "󰞀" : "󰦞"
    readonly property string statusText: hasActive ? activeName : "Disconnected"

    Component.onCompleted: root.refresh()

    readonly property Process listProcess: Process {
        command: [root.script, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!text || text.trim() === "")
                    return
                try {
                    root.vpns = JSON.parse(text)
                } catch (e) {
                    console.warn("VpnService: failed to parse list", e)
                }
            }
        }
    }

    // Refreshed on startup, after VPN actions, and when Network/Settings opens (no 24/7 8s fork).

    function refresh(): void {
        if (!root.listProcess.running)
            root.listProcess.running = true
    }

    function connectVpn(target: string): void {
        if (!target) return
        const p = Qt.createQmlObject('import Quickshell.Io; Process {}', root)
        p.command = [root.script, "connect", target]
        p.exited.connect(() => {
            p.destroy()
            root.refresh()
        })
        p.running = true
    }

    function disconnectVpn(target: string): void {
        if (!target) return
        const p = Qt.createQmlObject('import Quickshell.Io; Process {}', root)
        p.command = [root.script, "disconnect", target]
        p.exited.connect(() => {
            p.destroy()
            root.refresh()
        })
        p.running = true
    }

    function deleteVpn(target: string): void {
        if (!target) return
        const p = Qt.createQmlObject('import Quickshell.Io; Process {}', root)
        p.command = [root.script, "delete", target]
        p.exited.connect(() => {
            p.destroy()
            root.refresh()
        })
        p.running = true
    }

    function importConfig(filePath: string): void {
        if (!filePath) return
        const p = Qt.createQmlObject('import Quickshell.Io; Process {}', root)
        p.command = [root.script, "import", filePath]
        p.exited.connect(() => {
            p.destroy()
            root.refresh()
        })
        p.running = true
    }

    function openEditor(): void {
        const p = Qt.createQmlObject('import Quickshell.Io; Process {}', root)
        p.command = [root.script, "editor"]
        p.exited.connect(() => p.destroy())
        p.running = true
    }
}
