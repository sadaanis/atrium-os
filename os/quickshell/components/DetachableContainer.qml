// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   D E T A C H A B L E   C O N T A I N E R                                │
// │   allows any island tool to deform & detach into a floating window       │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Layouts
import Quickshell

import "../theme"
import "../services"

Item {
    id: root

    property string title: "Utility"
    property string icon: "󰘔"
    property int detachedWidth: 640
    property int detachedHeight: 480
    property bool isDetached: false

    default property alias content: contentSlot.data

    signal closed()
    signal reattached()

    implicitWidth: isDetached ? 0 : contentSlot.implicitWidth
    implicitHeight: isDetached ? 0 : (contentSlot.implicitHeight + 42)

    // Inline Island Container (Attached mode)
    ColumnLayout {
        id: attachedLayout
        anchors.fill: parent
        spacing: 6
        visible: !root.isDetached

        // Island Header with Detach Button
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 32
            spacing: 8

            Text {
                text: root.icon
                font.family: Theme.fontFamily
                font.pixelSize: 14
                color: Theme.accent
            }

            Text {
                text: root.title
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Font.DemiBold
                color: Theme.text
                Layout.fillWidth: true
            }

            // Detach button
            Rectangle {
                Layout.preferredHeight: 24
                implicitWidth: detachRow.implicitWidth + 12
                radius: 12
                color: detachMouse.containsMouse ? Qt.alpha(Theme.accent, 0.25) : Qt.rgba(1, 1, 1, 0.08)
                border.color: detachMouse.containsMouse ? Theme.accent : Theme.border
                border.width: 1

                RowLayout {
                    id: detachRow
                    anchors.centerIn: parent
                    spacing: 4

                    Text {
                        text: "󰍍"
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        color: Theme.accent
                    }

                    Text {
                        text: "Detach"
                        font.family: Theme.fontFamily
                        font.pixelSize: 10
                        font.weight: Font.Medium
                        color: Theme.text
                    }
                }

                MouseArea {
                    id: detachMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.isDetached = true
                        detachedWindow.visible = true
                    }
                }
            }
        }

        Item {
            id: contentSlot
            Layout.fillWidth: true
            Layout.fillHeight: true
        }
    }

    // Detached Floating Window
    FloatingWindow {
        id: detachedWindow
        title: root.title
        implicitWidth: root.detachedWidth
        implicitHeight: root.detachedHeight
        visible: root.isDetached
        color: "transparent"

        onVisibleChanged: {
            if (!visible && root.isDetached) {
                root.isDetached = false
                root.reattached()
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: Theme.windowFrameRadius
            color: Theme.islandGround
            border.color: Theme.border
            border.width: Theme.compositorBorderSize > 0 ? 0 : 1
            clip: true

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                // Window Header Bar
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 44
                    color: Qt.rgba(0.1, 0.11, 0.14, 0.96)

                    Rectangle {
                        anchors.bottom: parent.bottom
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: 1
                        color: Theme.border
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        spacing: 8

                        Text {
                            text: root.icon
                            font.family: Theme.fontFamily
                            font.pixelSize: 15
                            color: Theme.accent
                        }

                        Text {
                            text: root.title
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: Theme.text
                            Layout.fillWidth: true
                        }

                        // Reattach button
                        Rectangle {
                            Layout.preferredWidth: 26
                            Layout.preferredHeight: 26
                            radius: 6
                            color: reattachMouse.containsMouse ? Qt.alpha(Theme.accent, 0.25) : "transparent"
                            Text {
                                anchors.centerIn: parent
                                text: "󰍌"
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                color: Theme.accent
                            }
                            MouseArea {
                                id: reattachMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    detachedWindow.visible = false
                                    root.isDetached = false
                                    root.reattached()
                                }
                            }
                        }

                        // Close button
                        Rectangle {
                            Layout.preferredWidth: 26
                            Layout.preferredHeight: 26
                            radius: 6
                            color: closeWinMouse.containsMouse ? Qt.rgba(1, 0.3, 0.3, 0.3) : "transparent"
                            Text {
                                anchors.centerIn: parent
                                text: "✕"
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                color: closeWinMouse.containsMouse ? "#ff6b6b" : Theme.textMuted
                            }
                            MouseArea {
                                id: closeWinMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    detachedWindow.visible = false
                                    root.isDetached = false
                                    root.closed()
                                }
                            }
                        }
                    }
                }

                // Window Body
                Item {
                    id: detachedBody
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.margins: 12

                    // When detached, contentSlot is reparented here
                    Binding {
                        target: contentSlot
                        property: "parent"
                        value: root.isDetached ? detachedBody : attachedLayout
                    }
                }
            }
        }
    }
}
