// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   W A Y B A R   S E R V I C E                                            │
// │   manages waybar top bar integration, themes and process lifecycle       │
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

    readonly property string script: Quickshell.shellPath("scripts/waybar_manager.py")

    readonly property bool enabled: SettingsService.waybarEnabled
    readonly property string currentStyle: SettingsService.waybarStyle

    readonly property var styles: [
        { id: "pill",    label: "Floating Island", note: "Rounded floating capsule with status badges" },
        { id: "classic", label: "Edge-to-Edge",    note: "Full-width classic desktop top bar" },
        { id: "glass",   label: "Cyber Glass",     note: "Frosted glass bar with vibrant accents" },
        { id: "split",   label: "Modular Split",   note: "Disconnected floating island blocks" },
        { id: "omarchy", label: "Hyprland Classic", note: "Crisp theme-synced Hyprland status bar" }
    ]

    property bool running: false
    property bool pendingSync: false

    readonly property Timer syncDebounce: Timer {
        interval: 90
        onTriggered: root.syncNow()
    }

    readonly property Process runner: Process {
        id: proc
        onExited: {
            if (root.pendingSync) {
                root.pendingSync = false
                root.syncDebounce.restart()
            }
        }
    }

    function syncNow(): void {
        if (proc.running) {
            root.pendingSync = true
            return
        }
        if (root.enabled) {
            proc.command = [root.script, "start", root.currentStyle]
            proc.running = true
            root.running = true
        } else {
            proc.command = [root.script, "stop"]
            proc.running = true
            root.running = false
        }
    }

    function start(): void {
        root.syncDebounce.restart()
    }

    function stop(): void {
        root.syncDebounce.restart()
    }

    function applyStyle(styleName: string): void {
        if (proc.running) {
            root.pendingSync = true
            return
        }
        proc.command = [root.script, "set-style", styleName]
        proc.running = true
    }

    onEnabledChanged: {
        SettingsService.set("barHidden", root.enabled)
        root.syncDebounce.restart()
    }

    onCurrentStyleChanged: {
        if (root.enabled)
            root.syncDebounce.restart()
    }

    Component.onCompleted: {
        // Always sync on boot so orphaned waybar instances are cleanly stopped
        // whenever waybarEnabled is false.
        root.syncNow()
    }
}
