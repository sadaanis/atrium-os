// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   A L T + T A B   S W I T C H E R                                        │
// │   per-workspace window switcher triggered by Alt+Tab                     │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland

import "../theme"
import "../services"

// Centered overlay listing ONLY windows on the currently active workspace of
// the focused monitor, cycling on Alt+Tab / Alt+Shift+Tab and focusing on Alt
// release.
PanelWindow {
    id: root

    property bool open: false
    property int selectedIndex: 0
    property int targetWorkspaceId: 0
    property string targetWorkspaceName: ""
    property var entries: []

    readonly property int cardWidth: 224
    readonly property int cardHeight: 168
    readonly property int columns: Math.max(1, Math.min(4, root.entries.length))

    function openOrStep(delta: int): void {
        const monitor = HyprlandService.focusedMonitor
        const wsId = (monitor ? HyprlandService.activeOn(monitor) : 0) || HyprlandService.activeId
        HyprlandService.loadClients()

        if (!root.open || root.targetWorkspaceId !== wsId) {
            const wsClients = HyprlandService.clientsOn(wsId)
                .filter(c => c && c.mapped && c.workspace && c.workspace.id > 0)
                .slice()
                .sort((a, b) => (a.focusHistoryID ?? 999) - (b.focusHistoryID ?? 999))

            if (wsClients.length === 0) {
                root.open = false
                root.entries = []
                return
            }

            const namedWs = HyprlandService.named.find(w => w.id === wsId)
            root.targetWorkspaceId = wsId
            root.targetWorkspaceName = namedWs ? String(namedWs.name) : String(wsId)
            root.entries = wsClients
            if (wsClients.length === 1)
                root.selectedIndex = 0
            else
                root.selectedIndex = delta >= 0 ? 1 : wsClients.length - 1
            root.open = true
        } else if (root.entries.length > 0) {
            root.selectedIndex = (root.selectedIndex + delta + root.entries.length) % root.entries.length
        }
    }

    function commit(): void {
        if (!root.open)
            return
        const chosen = root.entries[root.selectedIndex]
        root.open = false
        root.entries = []
        if (chosen && chosen.address)
            HyprlandService.focusWindow(chosen.address)
    }

    function cancel(): void {
        root.open = false
        root.entries = []
    }

    function toplevelFor(client: var): var {
        if (!client)
            return null
        const entries = ToplevelManager.toplevels.values
        return entries.find(entry => entry.appId === client.class && entry.title === client.title)
            ?? entries.find(entry => entry.title === client.title)
            ?? entries.find(entry => entry.appId === client.class)
            ?? null
    }

    visible: root.open
    color: "transparent"

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    WlrLayershell.namespace: "impasto-alttab"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore

    mask: Region {
        x: 0
        y: 0
        width: root.open ? root.width : 0
        height: root.open ? root.height : 0
    }

    MouseArea {
        anchors.fill: parent
        onClicked: root.cancel()
    }

    Rectangle {
        id: panel

        anchors.centerIn: parent
        width: Math.min(root.width - 64, root.columns * root.cardWidth + Math.max(0, root.columns - 1) * 12 + 32)
        height: contentCol.implicitHeight + 28
        radius: Theme.radiusLarge
        color: Theme.groundOf(Theme.surfaceStyle)
        border.color: Theme.rimOf(Theme.surfaceStyle)
        border.width: 1
        focus: root.open

        GlassSheen {
            shape: panel
            style: Theme.surfaceStyle
            visible: Theme.seeThrough(Theme.surfaceStyle)
        }

        Keys.onEscapePressed: root.cancel()
        Keys.onReturnPressed: root.commit()
        Keys.onEnterPressed: root.commit()
        Keys.onLeftPressed: root.openOrStep(-1)
        Keys.onRightPressed: root.openOrStep(1)
        Keys.onReleased: event => {
            if (event.key === Qt.Key_Alt)
                root.commit()
        }

        // Absorb clicks on panel body so outside MouseArea doesn't cancel
        MouseArea {
            anchors.fill: parent
            z: -1
        }

        ColumnLayout {
            id: contentCol

            anchors.fill: parent
            anchors.margins: 14
            spacing: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Text {
                    text: Tr.t("Workspace") + " " + root.targetWorkspaceName
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Font.DemiBold
                    color: Theme.textIn(QsWindow.window)
                }

                Item { Layout.fillWidth: true }

                Text {
                    text: `${root.entries.length} ${root.entries.length === 1 ? Tr.t("window") : Tr.t("windows")}`
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeLabel
                    color: Theme.textMutedIn(QsWindow.window)
                }
            }

            GridLayout {
                id: cardsGrid

                Layout.alignment: Qt.AlignHCenter
                columns: root.columns
                columnSpacing: 12
                rowSpacing: 12

                Repeater {
                    model: root.entries

                    delegate: Rectangle {
                        id: card

                        required property var modelData
                        required property int index

                        readonly property bool selected: card.index === root.selectedIndex
                        readonly property var toplevel: root.toplevelFor(card.modelData)
                        readonly property string iconSource: card.modelData.class
                            ? Theme.appIcon(card.modelData.class) : ""

                        Layout.preferredWidth: root.cardWidth
                        Layout.preferredHeight: root.cardHeight
                        radius: Theme.radiusMedium
                        color: card.selected
                            ? Qt.alpha(Theme.accent, Theme.isLightIn(QsWindow.window) ? 0.16 : 0.22)
                            : (cardMouse.containsMouse ? Theme.surfaceHoverIn(QsWindow.window) : Theme.surfaceIn(QsWindow.window))
                        border.color: card.selected ? Theme.accent : Theme.borderIn(QsWindow.window)
                        border.width: card.selected ? 2 : 1

                        Behavior on color { ColorAnimation { duration: Theme.durationFast } }

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 6

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                Image {
                                    Layout.preferredWidth: 16
                                    Layout.preferredHeight: 16
                                    source: card.iconSource
                                    sourceSize: Qt.size(32, 32)
                                    visible: card.iconSource !== "" && status === Image.Ready
                                    fillMode: Image.PreserveAspectFit
                                    asynchronous: true
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: card.modelData.title || card.modelData.class || "Window"
                                    elide: Text.ElideRight
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeLabel
                                    font.weight: card.selected ? Font.DemiBold : Font.Medium
                                    color: Theme.textIn(QsWindow.window)
                                }
                            }

                            Rectangle {
                                id: thumbFrame

                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: Theme.radiusSmall - 2
                                color: Theme.isLightIn(QsWindow.window) ? "#dfe3ec" : "#0b0b0e"
                                border.color: Theme.hairlineIn(QsWindow.window)
                                border.width: 1
                                clip: true

                                ScreencopyView {
                                    anchors.fill: parent
                                    captureSource: card.toplevel
                                    live: true
                                    paintCursor: false
                                    visible: card.toplevel !== null
                                    constraintSize: Qt.size(
                                        Math.max(1, Math.round(thumbFrame.width)),
                                        Math.max(1, Math.round(thumbFrame.height)))
                                }

                                Text {
                                    anchors.centerIn: parent
                                    visible: card.toplevel === null
                                    text: card.modelData.class || "󰖯"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.textMutedIn(QsWindow.window)
                                }
                            }
                        }

                        MouseArea {
                            id: cardMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: root.selectedIndex = card.index
                            onClicked: {
                                root.selectedIndex = card.index
                                root.commit()
                            }
                        }
                    }
                }
            }
        }
    }
}
