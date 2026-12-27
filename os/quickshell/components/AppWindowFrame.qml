// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   A P P   W I N D O W   F R A M E                                        │
// │   shared FloatingWindow chrome for standalone AnidOS Quickshell apps     │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import Quickshell

import "../theme"
import "../services"

// Shared FloatingWindow chrome matching SettingsWindow: CornerGuard,
// Hyprbar corner adaptation, glassy / solid dynamic surface, and lazy Loader.
FloatingWindow {
    id: root
    CornerGuard {}

    property bool shown: false
    property alias contentComponent: contentLoader.sourceComponent
    readonly property bool materialExcluded: SettingsService.isClassInList(SettingsService.windowGroundExcluded, root.title)
        || SettingsService.isClassInList(SettingsService.windowGroundExcluded, "org.quickshell")
    readonly property bool seeThroughActive: Theme.windowSeeThrough && !root.materialExcluded
    readonly property bool glassy: root.seeThroughActive || (!root.materialExcluded && SettingsService.windowGlass && CompositorService.glassAvailable)
    readonly property string effectiveGround: root.seeThroughActive ? Theme.windowStyle : (root.glassy ? "glass" : "classic")
    readonly property string groundStyle: root.effectiveGround
    // Hyprbars follow SettingsService.hyprbarsEnabled unless explicitly excluded.
    readonly property bool hasHyprbar: SettingsService.hyprbarsEnabled
        && !SettingsService.isClassInList(SettingsService.hyprbarsExcluded, "org.quickshell")

    function open(): void { root.shown = true }
    function close(): void { root.shown = false }
    function toggle(): void { root.shown = !root.shown }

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

        Loader {
            id: contentLoader
            anchors.fill: parent
            focus: true
            active: root.visible
            onLoaded: {
                if (item && item.focus)
                    item.forceActiveFocus()
            }
        }
    }
}
