import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

import "../theme"
import "../services"

// Windows-11-style Top-Edge Snap Layouts + Snap Assist overlay.
// Works across ALL desktop presets (Atrium, macOS, Windows, Classic Hyprland).
// Activated by dragging a floating window near the top edge (IPC: `snap show` / `snap drag`)
// or manually via `qs ipc call snap toggle`.
PanelWindow {
    id: root

    required property bool live

    readonly property bool isBar: true
    readonly property bool glassy: true
    readonly property string groundStyle: Theme.surfaceStyle

    property bool active: false
    property string targetAddress: ""
    property string activeLayoutId: ""
    property int hoveredLayoutIdx: -1
    property int hoveredZoneIdx: -1
    property bool assistMode: false
    property var placedAddresses: []
    property var remainingZones: []
    property int currentAssistIdx: 0

    // Normalized [x, y, w, h] zone layouts
    readonly property var layouts: [
        { id: "halves", label: "50 / 50", zones: [
            [0.0, 0.0, 0.5, 1.0], [0.5, 0.0, 0.5, 1.0]
        ]},
        { id: "wide-narrow", label: "60 / 40", zones: [
            [0.0, 0.0, 0.6, 1.0], [0.6, 0.0, 0.4, 1.0]
        ]},
        { id: "thirds", label: "33 / 33 / 33", zones: [
            [0.0, 0.0, 0.333, 1.0], [0.333, 0.0, 0.334, 1.0], [0.667, 0.0, 0.333, 1.0]
        ]},
        { id: "half-split", label: "50 / 25 / 25", zones: [
            [0.0, 0.0, 0.5, 1.0], [0.5, 0.0, 0.5, 0.5], [0.5, 0.5, 0.5, 0.5]
        ]},
        { id: "quarters", label: "Quarters", zones: [
            [0.0, 0.0, 0.5, 0.5], [0.5, 0.0, 0.5, 0.5],
            [0.0, 0.5, 0.5, 0.5], [0.5, 0.5, 0.5, 0.5]
        ]},
        { id: "max", label: "Maximize", zones: [
            [0.0, 0.0, 1.0, 1.0]
        ]}
    ]

    readonly property var otherWindows: {
        const list = HyprlandService.clients || []
        const placed = root.placedAddresses || []
        const out = []
        for (let i = 0; i < list.length; i++) {
            const c = list[i]
            if (!c || !c.address || c.mapped === false) continue
            if (placed.indexOf(c.address) !== -1) continue
            out.push(c)
        }
        return out
    }

    function openForWindow(addr: string): void {
        root.targetAddress = addr || (HyprlandService.activeClient?.address || "")
        root.activeLayoutId = ""
        root.hoveredLayoutIdx = -1
        root.hoveredZoneIdx = -1
        root.assistMode = false
        root.placedAddresses = []
        root.remainingZones = []
        root.currentAssistIdx = 0
        root.active = true
    }

    function close(): void {
        root.active = false
        root.assistMode = false
        root.hoveredLayoutIdx = -1
        root.hoveredZoneIdx = -1
        root.placedAddresses = []
        root.remainingZones = []
    }

    function usableRect(): var {
        const topInset = SettingsService.waybarEnabled
            ? 32
            : (DockService.taskbarActive ? 0 : Theme.barReserve)
        const botInset = DockService.taskbarActive
            ? Theme.taskbarHeight
            : (DockService.edge === "bottom" ? DockService.zone : 0)
        const gap = 10
        return {
            x: gap,
            y: topInset + gap,
            w: Math.max(400, root.width - gap * 2),
            h: Math.max(300, root.height - topInset - botInset - gap * 2),
            gap: gap
        }
    }

    function zonePixelRect(zone: var): var {
        const u = root.usableRect()
        const g = u.gap
        const x = Math.round(u.x + zone[0] * u.w + (zone[0] > 0.01 ? g * 0.5 : 0))
        const y = Math.round(u.y + zone[1] * u.h + (zone[1] > 0.01 ? g * 0.5 : 0))
        const w = Math.max(160, Math.round(zone[2] * u.w - (zone[0] > 0.01 ? g * 0.5 : 0) - (zone[0] + zone[2] < 0.99 ? g * 0.5 : 0)))
        const h = Math.max(120, Math.round(zone[3] * u.h - (zone[1] > 0.01 ? g * 0.5 : 0) - (zone[1] + zone[3] < 0.99 ? g * 0.5 : 0)))
        return { x: x, y: y, w: w, h: h }
    }

    function snapWindowToZone(addr: string, zone: var): void {
        if (!addr) return
        const r = root.zonePixelRect(zone)
        // Single fast Hyprland batch dispatch (no python3 fork!)
        const batch = `dispatch setfloating address:${addr}; dispatch resizewindowpixel exact ${r.w} ${r.h},address:${addr}; dispatch movewindowpixel exact ${r.x} ${r.y},address:${addr}; dispatch focuswindow address:${addr}`
        Quickshell.execDetached(["hyprctl", "--batch", batch])
    }

    function pickZone(layoutIdx: int, zoneIdx: int): void {
        const layout = root.layouts[layoutIdx]
        if (!layout || !layout.zones[zoneIdx]) return
        const chosenZone = layout.zones[zoneIdx]
        const addr = root.targetAddress || (HyprlandService.activeClient?.address || "")
        if (!addr) {
            root.close()
            return
        }
        root.snapWindowToZone(addr, chosenZone)
        const placed = [addr]
        const rest = []
        for (let i = 0; i < layout.zones.length; i++) {
            if (i !== zoneIdx) rest.push(layout.zones[i])
        }
        if (rest.length > 0) {
            root.placedAddresses = placed
            root.remainingZones = rest
            root.currentAssistIdx = 0
            root.assistMode = true
        } else {
            root.close()
        }
    }

    function pickAssistWindow(addr: string): void {
        const z = root.remainingZones[root.currentAssistIdx]
        if (!z) {
            root.close()
            return
        }
        root.snapWindowToZone(addr, z)
        const nextPlaced = root.placedAddresses.concat([addr])
        root.placedAddresses = nextPlaced
        if (root.currentAssistIdx + 1 < root.remainingZones.length && root.otherWindows.length > 1) {
            root.currentAssistIdx += 1
        } else {
            root.close()
        }
    }

    WlrLayershell.namespace: "impasto-snap"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.active ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    exclusiveZone: 0
    color: "transparent"

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    visible: root.live && root.active

    Shortcut {
        sequence: "Escape"
        enabled: root.active
        onActivated: root.close()
    }

    MouseArea {
        anchors.fill: parent
        onClicked: root.close()
    }

    // Live full-screen translucent drop zone preview when hovering a Snap Layout slot
    Rectangle {
        id: previewRect
        readonly property bool hasPreview: !root.assistMode
            && root.hoveredLayoutIdx >= 0
            && root.hoveredZoneIdx >= 0
            && Boolean(root.layouts[root.hoveredLayoutIdx]?.zones[root.hoveredZoneIdx])
        readonly property var px: hasPreview
            ? root.zonePixelRect(root.layouts[root.hoveredLayoutIdx].zones[root.hoveredZoneIdx])
            : { x: 0, y: 0, w: 0, h: 0 }

        visible: hasPreview
        x: px.x
        y: px.y
        width: px.w
        height: px.h
        radius: Math.max(12, Theme.compositorRounding)
        color: Qt.alpha(Theme.accent, 0.16)
        border.color: Qt.alpha(Theme.accent, 0.85)
        border.width: 2

        Behavior on x { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
        Behavior on y { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
        Behavior on width { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
        Behavior on height { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
    }

    // Top-center Windows-11 Snap Layouts picker bar
    Rectangle {
        id: snapBar
        visible: !root.assistMode
        anchors.top: parent.top
        anchors.topMargin: SettingsService.waybarEnabled ? 38 : (DockService.taskbarActive ? 14 : Theme.barReserve + 12)
        anchors.horizontalCenter: parent.horizontalCenter
        width: layoutRow.implicitWidth + 32
        height: 118
        radius: 20
        color: Theme.islandGround
        border.color: Qt.rgba(1, 1, 1, 0.16)
        border.width: 1

        MouseArea { anchors.fill: parent; onClicked: {} }

        GlassSheen {
            shape: snapBar
            style: Theme.surfaceStyle
            visible: Theme.dockGlass
        }

        ColumnLayout {
            anchors.centerIn: parent
            spacing: 8

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: Tr.t("Drop into a Snap Layout")
                font.family: Theme.fontFamily
                font.pixelSize: 11
                font.weight: Font.DemiBold
                color: Theme.textMutedIn(QsWindow.window)
            }

            RowLayout {
                id: layoutRow
                spacing: 10

                Repeater {
                    model: root.layouts

                    delegate: Item {
                        id: card
                        required property var modelData
                        required property int index
                        width: 96
                        height: 62

                        Rectangle {
                            anchors.fill: parent
                            radius: 10
                            color: Qt.rgba(1, 1, 1, root.hoveredLayoutIdx === card.index ? 0.08 : 0.03)
                            border.color: Qt.rgba(1, 1, 1, 0.10)
                            border.width: 1
                        }

                        Repeater {
                            model: card.modelData.zones

                            delegate: Rectangle {
                                id: zoneCell
                                required property var modelData
                                required property int index
                                readonly property bool hot: root.hoveredLayoutIdx === card.index && root.hoveredZoneIdx === zoneCell.index

                                x: Math.round(6 + zoneCell.modelData[0] * (card.width - 12)) + 1
                                y: Math.round(6 + zoneCell.modelData[1] * (card.height - 12)) + 1
                                width: Math.max(8, Math.round(zoneCell.modelData[2] * (card.width - 12)) - 2)
                                height: Math.max(8, Math.round(zoneCell.modelData[3] * (card.height - 12)) - 2)
                                radius: 5
                                color: zoneCell.hot ? Theme.accent : Qt.alpha(Theme.textIn(QsWindow.window), 0.16)
                                border.color: zoneCell.hot ? Qt.lighter(Theme.accent, 1.3) : Qt.alpha(Theme.textIn(QsWindow.window), 0.25)
                                border.width: 1

                                MouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onEntered: {
                                        root.hoveredLayoutIdx = card.index
                                        root.hoveredZoneIdx = zoneCell.index
                                    }
                                    onClicked: root.pickZone(card.index, zoneCell.index)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Snap Assist: tile remaining open apps inside the next empty layout slot
    Rectangle {
        id: assistPanel
        readonly property var zoneRect: root.assistMode && root.remainingZones[root.currentAssistIdx]
            ? root.zonePixelRect(root.remainingZones[root.currentAssistIdx])
            : { x: 0, y: 0, w: 0, h: 0 }

        visible: root.assistMode && root.remainingZones.length > 0
        x: zoneRect.x
        y: zoneRect.y
        width: zoneRect.w
        height: zoneRect.h
        radius: Math.max(16, Theme.compositorRounding)
        color: Qt.alpha(Theme.isLight ? "#f4f6fb" : "#111318", 0.90)
        border.color: Qt.alpha(Theme.accent, 0.55)
        border.width: 1.5
        clip: true

        MouseArea { anchors.fill: parent; onClicked: {} }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 20
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: Tr.t("Pick an app for this space")
                    font.family: Theme.fontFamily
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                    color: Theme.textIn(QsWindow.window)
                    Layout.fillWidth: true
                }
                Text {
                    text: Tr.t("Esc to finish")
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    color: Theme.textMutedIn(QsWindow.window)
                }
            }

            Flickable {
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentHeight: assistGrid.implicitHeight
                clip: true

                GridLayout {
                    id: assistGrid
                    width: parent.width
                    columns: Math.max(1, Math.min(3, Math.floor(parent.width / 190)))
                    rowSpacing: 10
                    columnSpacing: 10

                    Repeater {
                        model: root.otherWindows

                        delegate: Rectangle {
                            id: winCard
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: 90
                            radius: 12
                            color: winHover.containsMouse
                                ? Qt.alpha(Theme.accent, 0.18)
                                : Theme.surfaceHoverIn(QsWindow.window)
                            border.color: winHover.containsMouse
                                ? Theme.accent
                                : Theme.hairline
                            border.width: 1

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 12
                                spacing: 6

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Image {
                                        width: 24
                                        height: 24
                                        sourceSize: Qt.size(48, 48)
                                        source: Theme.appIcon(String(winCard.modelData.class || ""))
                                        visible: status === Image.Ready
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: String(winCard.modelData.class || "Window")
                                        elide: Text.ElideRight
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                        color: Theme.textMutedIn(QsWindow.window)
                                    }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: String(winCard.modelData.title || winCard.modelData.class || "Untitled")
                                    elide: Text.ElideRight
                                    maximumLineCount: 2
                                    wrapMode: Text.Wrap
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: Theme.textIn(QsWindow.window)
                                }
                            }

                            MouseArea {
                                id: winHover
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.pickAssistWindow(winCard.modelData.address)
                            }
                        }
                    }
                }
            }
        }
    }
}
