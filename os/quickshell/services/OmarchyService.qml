// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   O M A R C H Y   S E R V I C E                                          │
// │   manages the ported Omarchy 4.5.0 Quickshell DE when preset === omarchy │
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

    // Omarchy external shell has been replaced by native Atrium OS "Hyprland Classic".
    // Keep active = false permanently and stop any stale omarchy-shell on startup.
    readonly property bool active: false
    readonly property string homeDir: Quickshell.env("HOME")
    readonly property string omarchyPath: root.homeDir + "/.local/share/omarchy"
    readonly property string binDir: root.homeDir + "/.local/bin"
    readonly property string flagPath: (Quickshell.env("XDG_STATE_HOME") || (root.homeDir + "/.local/state"))
        + "/quickshell/omarchy-active"

    property bool running: false

    readonly property string ctlScript: Quickshell.shellPath("scripts/omarchy_ctl.sh")

    readonly property Timer syncDebounce: Timer {
        interval: 180
        onTriggered: root._applyState()
    }

    function _shellWrap(cmdBody: string): void {}

    function _applyState(): void {
        if (SettingsService.desktopPreset === "omarchy")
            SettingsService.set("desktopPreset", "hyprland")
        Quickshell.execDetached([root.ctlScript, "stop"])
        root.running = false
    }

    function syncNow(): void {
        root.syncDebounce.restart()
    }

    function toggleApps(): void {
        root._shellWrap(`"${root.binDir}/omarchy-shell" omarchy.dock apps`)
    }

    function toggleMenu(route = "root"): void {
        const clean = String(route || "root").replace(/[^a-zA-Z0-9._-]/g, "")
        root._shellWrap(`"${root.binDir}/omarchy-menu" toggle "${clean || "root"}"`)
    }

    function togglePower(): void {
        root.toggleMenu("system")
    }

    function openKeybindings(): void {
        root._shellWrap(`"${root.binDir}/omarchy-menu-keybindings"`)
    }

    function setTheme(name: string): void {
        const safe = String(name || "").replace(/["`$\\]/g, "")
        if (!safe) return
        root._shellWrap(`"${root.binDir}/omarchy-theme-set" "${safe}"`)
    }

    onActiveChanged: {
        if (root.active)
            root.syncDebounce.restart()
        else {
            root.syncDebounce.stop()
            root._applyState()
        }
    }

    Component.onCompleted: {
        if (root.active)
            root.syncDebounce.restart()
        else
            Quickshell.execDetached([root.ctlScript, "stop"])
    }
}
