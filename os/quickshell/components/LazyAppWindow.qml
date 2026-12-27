// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   L A Z Y   A P P   W I N D O W                                          │
// │   on-demand LazyLoader wrapper that destroys FloatingWindow GL contexts  │
// │   and QSGRenderThreads when closed to prevent multi-hundred-MB RAM leak  │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import Quickshell

QtObject {
    id: root

    property bool shown: false
    property alias sourceComponent: loader.component
    readonly property var item: loader.item
    readonly property bool loaded: loader.item !== null

    property var _pendingCalls: []

    function _invoke(methodName: string, args: var): void {
        unloadTimer.stop()
        if (!loader.active)
            loader.active = true
        if (loader.item && typeof loader.item[methodName] === "function") {
            loader.item[methodName].apply(loader.item, args || [])
        } else {
            const next = root._pendingCalls.slice()
            next.push({ method: methodName, args: args || [] })
            root._pendingCalls = next
        }
    }

    function _flushPending(): void {
        if (!loader.item || root._pendingCalls.length === 0)
            return
        const queue = root._pendingCalls.slice()
        root._pendingCalls = []
        for (let i = 0; i < queue.length; i++) {
            const entry = queue[i]
            if (typeof loader.item[entry.method] === "function")
                loader.item[entry.method].apply(loader.item, entry.args)
        }
    }

    function open(): void {
        root.shown = true
        root._invoke("open", [])
    }

    function close(): void {
        root.shown = false
        root._pendingCalls = []
        if (loader.item && typeof loader.item.close === "function")
            loader.item.close()
        unloadTimer.restart()
    }

    function toggle(arg): void {
        if (arg !== undefined) {
            if (root.shown && loader.item && typeof loader.item.toggle === "function") {
                loader.item.toggle(arg)
                return
            }
            root.shown = true
            root._invoke("toggle", [arg])
            return
        }
        if (root.shown)
            root.close()
        else
            root.open()
    }

    function show(arg): void {
        root.shown = true
        root._invoke("show", [arg])
    }

    function showSection(section: string): void {
        root.shown = true
        root._invoke("showSection", [section])
    }

    function scrollToBottom(): void {
        root._invoke("scrollToBottom", [])
    }

    function openOn(mode: string, extra: string): void {
        root.shown = true
        root._invoke("openOn", [mode, extra])
    }

    function openOnDate(dateStr: string): void {
        root.shown = true
        root._invoke("openOnDate", [dateStr])
    }

    function openOnTab(tab: string): void {
        root.shown = true
        root._invoke("openOnTab", [tab])
    }

    function openManager(manager: string, path: string): void {
        root.shown = true
        root._invoke("openManager", [manager, path])
    }

    readonly property LazyLoader _loader: LazyLoader {
        id: loader
        active: false

        onItemChanged: {
            if (item) {
                root._flushPending()
            }
        }
    }

    readonly property Connections _itemConn: Connections {
        target: loader.item
        ignoreUnknownSignals: true

        function onVisibleChanged(): void {
            if (!loader.item)
                return
            if (loader.item.visible) {
                unloadTimer.stop()
                if (!root.shown)
                    root.shown = true
            } else {
                if (root.shown)
                    root.shown = false
                unloadTimer.restart()
            }
        }

        function onShownChanged(): void {
            if (!loader.item || loader.item.shown === undefined)
                return
            if (loader.item.shown) {
                unloadTimer.stop()
                if (!root.shown)
                    root.shown = true
            } else {
                if (root.shown)
                    root.shown = false
                unloadTimer.restart()
            }
        }
    }

    readonly property Timer _unloadTimer: Timer {
        id: unloadTimer
        interval: 220
        repeat: false
        onTriggered: {
            if (!root.shown && (!loader.item || !loader.item.visible)) {
                loader.active = false
                if (typeof gc === "function")
                    Qt.callLater(gc)
            }
        }
    }
}
