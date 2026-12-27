import QtQuick
import Quickshell
import Quickshell.Wayland

import "../theme"
import "../services"
import "../bar/island"

// Standalone top-corner notification toast surface (Top Right / Top Left).
// Reuses NotificationLayer.qml inside an Atrium Liquid Glass card.
PanelWindow {
    id: root

    required property bool live

    readonly property bool isBar: true
    readonly property bool glassy: true
    readonly property string groundStyle: Theme.surfaceStyle

    readonly property string position: SettingsService.notificationPosition
    readonly property bool cornerActive: root.live
        && root.position !== "island"
        && NotificationService.active
        && !LockService.locked

    WlrLayershell.namespace: "impasto-notifications"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    exclusiveZone: 0
    color: "transparent"

    anchors.top: true
    anchors.right: root.position === "top-right"
    anchors.left: root.position === "top-left"

    margins.top: SettingsService.waybarEnabled
        ? 38
        : (!SettingsService.barHidden && SettingsService.barEdge === "top"
            ? Theme.barReserve + 10
            : Theme.desktopGutter)
    margins.right: root.position === "top-right" ? Theme.desktopGutter : 0
    margins.left: root.position === "top-left" ? Theme.desktopGutter : 0

    implicitWidth: NotificationService.toastWidth + 8
    implicitHeight: Math.max(88, NotificationService.toastHeight + 8)
    visible: root.cornerActive

    Rectangle {
        id: card

        anchors.centerIn: parent
        width: NotificationService.toastWidth
        height: NotificationService.toastHeight
        radius: Theme.radiusLarge
        color: Theme.islandGround
        border.color: Theme.dockGlass ? "transparent" : Theme.islandRim
        border.width: Theme.dockGlass ? 0 : 1
        clip: true

        opacity: root.cornerActive ? 1 : 0
        transform: Translate {
            y: root.cornerActive ? 0 : -12
            Behavior on y { NumberAnimation { duration: Theme.durationMedium; easing.type: Theme.easing } }
        }
        Behavior on opacity { NumberAnimation { duration: Theme.durationFast } }

        GlassSheen {
            shape: card
            style: Theme.surfaceStyle
            visible: Theme.dockGlass
        }

        NotificationLayer {
            anchors.fill: parent
        }
    }
}
