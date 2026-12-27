// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   P L U G I N   S E R V I C E                                            │
// │   inotify hot-reloading plugin host for AnidOS SDK                       │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

import "../theme"

Singleton {
    id: root

    readonly property string pluginsDir: Quickshell.env("HOME") + "/.local/share/anidos/plugins"
    readonly property string scanScript: Quickshell.shellPath("scripts/plugins_scan.py")
    readonly property string watchScript: Quickshell.shellPath("scripts/plugins_watch.py")
    readonly property string widgetPosPath: `${SettingsService.stateDirectory}/plugin-widgets.json`

    property var allPlugins: []
    readonly property var plugins: root.allPlugins.filter(p => p.enabled !== false)
    readonly property var appPlugins: root.plugins.filter(p => p.kind === "app")
    readonly property var widgetPlugins: root.plugins.filter(p => p.kind === "widget")
    readonly property var islandPlugins: root.plugins.filter(p => p.kind === "island")
    readonly property var toolPlugins: root.plugins.filter(p => p.kind === "tool")

    property var openAppIds: []
    readonly property var openAppPlugins: {
        const list = []
        for (const id of root.openAppIds) {
            const found = root.findPlugin(id)
            if (found && found.kind === "app")
                list.push(found)
        }
        return list
    }

    property string activeIslandPluginId: ""
    readonly property var activeIslandPlugin: {
        const direct = root.islandPlugins.find(p => p.id === root.activeIslandPluginId)
        return direct ?? (root.islandPlugins.length > 0 ? root.islandPlugins[0] : null)
    }

    property var widgetPositions: ({})
    property int reloadCount: 0
    property double lastReloadMs: 0
    property string lastWatchEvent: ""
    property double _reloadStartedAt: 0

    signal reloaded()

    function findPlugin(id: string): var {
        return root.plugins.find(p => p.id === id) ?? null
    }

    function isAppOpen(id: string): bool {
        return root.openAppIds.indexOf(id) >= 0
    }

    function openApp(id: string): bool {
        const plugin = root.findPlugin(id)
        if (!plugin || plugin.kind !== "app")
            return false
        if (!root.isAppOpen(id))
            root.openAppIds = root.openAppIds.concat([id])
        return true
    }

    function closeApp(id: string): bool {
        if (!root.isAppOpen(id))
            return false
        root.openAppIds = root.openAppIds.filter(item => item !== id)
        return true
    }

    function toggleApp(id: string): bool {
        return root.isAppOpen(id) ? root.closeApp(id) : root.openApp(id)
    }

    function openIslandPlugin(id: string): bool {
        const found = root.islandPlugins.find(p => p.id === id)
        if (!found)
            return false
        root.activeIslandPluginId = found.id
        ModuleService.requestPanel("plugin")
        return true
    }

    function widgetPosOf(plugin: var): var {
        if (!plugin)
            return { x: 28, y: 96 }
        const saved = root.widgetPositions[plugin.id]
        if (saved && typeof saved.x === "number" && typeof saved.y === "number")
            return saved
        const def = plugin.widget ?? ({})
        return { x: def.x ?? 28, y: def.y ?? 96 }
    }

    function setWidgetPos(id: string, x: real, y: real): void {
        if (!id)
            return
        const next = Object.assign({}, root.widgetPositions)
        next[id] = { x: Math.round(x), y: Math.round(y) }
        root.widgetPositions = next
        widgetPosFile.setText(JSON.stringify(next, null, 2))
    }

    function reload(): void {
        root._reloadStartedAt = Date.now()
        if (scanProc.running) {
            reloadDebounce.restart()
            return
        }
        scanProc.running = true
    }

    // 60ms debounce gives sub-150ms live QML / manifest hot-reload
    readonly property Timer reloadDebounce: Timer {
        interval: 60
        repeat: false
        onTriggered: root.reload()
    }

    readonly property Process inotifyProc: Process {
        command: ["anid-sysd", "plugins-watch"]
        running: true
        stdout: SplitParser {
            onRead: line => {
                const msg = (line || "").trim()
                if (!msg)
                    return
                root.lastWatchEvent = msg
                if (msg.startsWith("READY|"))
                    root.reload()
                else
                    reloadDebounce.restart()
            }
        }
        onExited: (code, status) => restartTimer.restart()
    }

    readonly property Timer restartTimer: Timer {
        interval: 1000
        repeat: false
        onTriggered: {
            if (!inotifyProc.running)
                inotifyProc.running = true
        }
    }

    readonly property Process scanProc: Process {
        command: [root.scanScript]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = (text || "").trim()
                if (!raw)
                    return
                try {
                    const parsed = JSON.parse(raw)
                    if (!Array.isArray(parsed))
                        return
                    root.allPlugins = parsed
                    // Close apps whose plugin was removed or disabled
                    const activeAppIds = parsed
                        .filter(p => p.enabled !== false && p.kind === "app")
                        .map(p => p.id)
                    const filteredOpen = root.openAppIds.filter(id => activeAppIds.indexOf(id) >= 0)
                    if (filteredOpen.length !== root.openAppIds.length)
                        root.openAppIds = filteredOpen

                    if (root._reloadStartedAt > 0)
                        root.lastReloadMs = Math.max(1, Date.now() - root._reloadStartedAt)
                    root.reloadCount += 1
                    root.reloaded()
                } catch (err) {
                    console.warn("PluginService scan parse error:", err)
                }
            }
        }
    }

    readonly property FileView widgetPosFile: FileView {
        path: root.widgetPosPath
        watchChanges: false
        onLoaded: {
            try {
                const raw = text().trim()
                if (raw !== "")
                    root.widgetPositions = JSON.parse(raw)
            } catch (e) {}
        }
        onLoadFailed: error => {
            if (error === FileViewError.FileNotFound)
                setText("{}")
        }
    }
}
