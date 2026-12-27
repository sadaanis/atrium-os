// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   S E T T I N G S   W I N D O W                                          │
// │   settings window · a regular, movable window                            │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import Quickshell

import "../components"
import "../theme"
import "../services"

// Settings is a window rather than an island panel, so the bar and island stay
// visible and react live while their own settings change.
//
// It is an xdg-shell toplevel, not a layer surface: Hyprland moves, resizes,
// focuses and closes it like any other window, and draws its rounding and
// shadow. Dynamically follows the system palette and wallpaper colors.
FloatingWindow {
    id: root
    CornerGuard {}

    // Kept in sync with `visible` both ways, so closing the window from the
    // compositor resets it and it can be opened again.
    property bool shown: false
    readonly property bool materialExcluded: SettingsService.isClassInList(SettingsService.windowGroundExcluded, root.title)
        || SettingsService.isClassInList(SettingsService.windowGroundExcluded, "org.quickshell")
    readonly property bool seeThroughActive: Theme.windowSeeThrough && !root.materialExcluded
    readonly property bool glassy: root.seeThroughActive || (!root.materialExcluded && SettingsService.windowGlass && CompositorService.glassAvailable)
    readonly property string effectiveGround: root.seeThroughActive ? Theme.windowStyle : (root.glassy ? "glass" : "classic")
    readonly property string groundStyle: root.effectiveGround
    // Hyprbars follow SettingsService.hyprbarsEnabled unless explicitly excluded.
    readonly property bool hasHyprbar: SettingsService.hyprbarsEnabled
        && !SettingsService.isClassInList(SettingsService.hyprbarsExcluded, "org.quickshell")
    property string targetSection: ""
    property string targetTab: ""

    function open(): void { root.shown = true }
    function close(): void { root.shown = false }
    function toggle(): void { root.shown = !root.shown }
    function showSection(name: string, tab): void {
        let sec = name
        let t = tab ? String(tab) : ""
        if (sec.indexOf("/") >= 0) {
            const parts = sec.split("/")
            sec = parts[0]
            t = parts[1]
        }
        root.targetSection = sec
        root.targetTab = t
        root.open()
        if (panelLoader.item && panelLoader.item.navigateTo)
            panelLoader.item.navigateTo(sec, t)
    }

    function scrollToBottom(): void {
        if (panelLoader.item && panelLoader.item.scrollToBottom)
            panelLoader.item.scrollToBottom()
    }

    // Island panels are opened by the shell, not by this window.
    signal panelRequested(string panel)

    // Matched by the window rule in `windowrules.lua`.
    title: "Settings"

    implicitWidth: 920
    implicitHeight: 660

    color: "transparent"
    visible: root.shown

    onVisibleChanged: {
        if (!root.visible && root.shown)
            root.shown = false
        if (!root.visible && typeof root.releaseResources === "function")
            root.releaseResources()
        if (!root.visible && typeof gc === "function")
            Qt.callLater(gc)
    }

    // Dynamic background matching windowGround / dynamic wallpaper colors
    Rectangle {
        id: windowSurface
        anchors.fill: parent
        radius: root.hasHyprbar ? 0 : Theme.windowFrameRadius
        color: root.seeThroughActive ? Theme.windowGroundColor : (root.glassy ? Theme.terminalGround : Theme.background)
        border.color: root.seeThroughActive ? Theme.rimOf(root.effectiveGround) : Theme.border
        border.width: (root.hasHyprbar || Theme.compositorBorderSize > 0) ? 0 : 1
        clip: true

        Behavior on color { ColorAnimation { duration: Theme.durationFast } }
        Behavior on border.color { ColorAnimation { duration: Theme.durationFast } }

        GlassSheen {
            shape: windowSurface
            style: root.effectiveGround
            visible: root.seeThroughActive
        }

        // Built on open and destroyed on close, so pages query state when created
        // and release their subscriptions when gone.
        Loader {
            id: panelLoader
            anchors.fill: parent
            active: root.visible
            sourceComponent: panel
        }
    }

    Component {
        id: panel

        SettingsPanel {
            initialSection: root.targetSection
            initialTab: root.targetTab
            onClosed: root.close()
            onPanelRequested: name => root.panelRequested(name)
        }
    }
}
