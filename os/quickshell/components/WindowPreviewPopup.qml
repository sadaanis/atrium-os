// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   W I N D O W   P R E V I E W   P O P U P                                │
// │   live Screencopy thumbnails for dock & taskbar app hover                │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland

import "../theme"
import "../services"

// Floating preview strip showing live window thumbnails for a hovered dock or
// taskbar application, with direct focus and close controls.
Item {
    id: root

    property var clients: []
    property string appName: ""
    property bool shown: false
    property int maxCards: 4
    property int cardWidth: 210
    property int thumbHeight: 118

    readonly property bool hovered: popupHover.hovered || root.anyChildHovered
    property bool anyChildHovered: false

    readonly property var visibleClients: {
        const list = Array.isArray(root.clients) ? root.clients : []
        return list.slice(0, root.maxCards)
    }

    signal windowActivated(string address)
    signal windowClosed(string address)

    function toplevelFor(client: var): var {
        if (!client)
            return null
        const entries = ToplevelManager.toplevels.values
        return entries.find(entry => entry.appId === client.class && entry.title === client.title)
            ?? entries.find(entry => entry.title === client.title)
            ?? entries.find(entry => entry.appId === client.class)
            ?? null
    }

    implicitWidth: Math.max(160, cardsRow.implicitWidth + 16)
    implicitHeight: cardsRow.implicitHeight + 16
    width: implicitWidth
    height: implicitHeight
    visible: root.shown && root.visibleClients.length > 0
    opacity: root.visible ? 1 : 0

    Behavior on opacity {
        NumberAnimation { duration: Theme.durationFast; easing.type: Theme.easing }
    }

    HoverHandler {
        id: popupHover
    }

    Rectangle {
        id: plate

        anchors.fill: parent
        radius: Theme.radiusMedium
        color: Theme.groundOf(Theme.surfaceStyle)
        border.color: Theme.rimOf(Theme.surfaceStyle)
        border.width: 1

        GlassSheen {
            shape: plate
            style: Theme.surfaceStyle
            visible: Theme.seeThrough(Theme.surfaceStyle)
        }
    }

    Row {
        id: cardsRow

        anchors.centerIn: parent
        spacing: 8

        Repeater {
            model: root.visibleClients

            delegate: Rectangle {
                id: card

                required property var modelData

                readonly property bool isFocused: card.modelData.address === HyprlandService.focusedAddress
                readonly property var toplevel: root.toplevelFor(card.modelData)

                width: root.cardWidth
                height: root.thumbHeight + 36
                radius: Theme.radiusSmall
                color: cardMouse.containsMouse
                    ? Theme.surfaceHoverIn(QsWindow.window)
                    : Theme.surfaceIn(QsWindow.window)
                border.color: card.isFocused ? Theme.accent : Theme.borderIn(QsWindow.window)
                border.width: card.isFocused ? 1.5 : 1

                Behavior on color { ColorAnimation { duration: Theme.durationFast } }

                ColumnLayout {
                    z: 2
                    anchors.fill: parent
                    anchors.margins: 6
                    spacing: 6

                    // Title + close button row
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            Layout.fillWidth: true
                            text: card.modelData.title || root.appName || card.modelData.class || ""
                            elide: Text.ElideRight
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeLabel
                            font.weight: card.isFocused ? Font.DemiBold : Font.Medium
                            color: Theme.textIn(QsWindow.window)
                        }

                        Rectangle {
                            z: 2
                            Layout.preferredWidth: 18
                            Layout.preferredHeight: 18
                            radius: 4
                            color: closeMouse.containsMouse ? Theme.red : "transparent"

                            Text {
                                anchors.centerIn: parent
                                text: "✕"
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: closeMouse.containsMouse
                                    ? "#ffffff" : Theme.textMutedIn(QsWindow.window)
                            }

                            MouseArea {
                                id: closeMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: mouse => {
                                    mouse.accepted = true
                                    HyprlandService.closeWindow(card.modelData.address)
                                    root.windowClosed(card.modelData.address)
                                }
                            }
                        }
                    }

                    // Live Screencopy window frame
                    Rectangle {
                        id: frame

                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: Math.max(4, Theme.radiusSmall - 2)
                        color: Theme.isLightIn(QsWindow.window) ? "#dfe3ec" : "#0b0b0e"
                        border.color: Theme.hairlineIn(QsWindow.window)
                        border.width: 1
                        clip: true

                        ScreencopyView {
                            readonly property bool captureActive: root.visible && root.shown && card.toplevel !== null
                            anchors.fill: parent
                            captureSource: captureActive ? card.toplevel : null
                            live: captureActive
                            paintCursor: false
                            visible: captureActive
                            constraintSize: Qt.size(
                                Math.max(1, Math.round(frame.width)),
                                Math.max(1, Math.round(frame.height)))
                        }

                        Text {
                            anchors.centerIn: parent
                            visible: card.toplevel === null
                            text: card.modelData.class || "Window"
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeLabel
                            color: Theme.textMutedIn(QsWindow.window)
                        }
                    }
                }

                MouseArea {
                    id: cardMouse
                    anchors.fill: parent
                    z: 1
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        HyprlandService.focusWindow(card.modelData.address)
                        root.windowActivated(card.modelData.address)
                    }
                }
            }
        }
    }
}
