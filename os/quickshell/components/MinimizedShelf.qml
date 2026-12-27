// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   M I N I M I Z E D   S H E L F                                          │
// │   compact window staging dock & island shelf for minimized apps           │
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

    readonly property var windows: HyprlandService.minimizedWindows
    readonly property int windowCount: root.windows.length
    visible: root.windowCount > 0

    implicitWidth: layout.implicitWidth
    implicitHeight: 36

    RowLayout {
        id: layout
        anchors.centerIn: parent
        spacing: 6

        Repeater {
            model: root.windows

            delegate: Rectangle {
                id: itemRect
                required property var modelData

                Layout.preferredHeight: 32
                implicitWidth: Math.min(180, itemContent.implicitWidth + 20)
                radius: Theme.radiusSmall
                color: mouseArea.containsMouse ? Qt.alpha(Theme.accent, 0.22) : Qt.rgba(1, 1, 1, 0.08)
                border.color: mouseArea.containsMouse ? Theme.accent : Theme.border
                border.width: 1
                clip: true

                Behavior on color { ColorAnimation { duration: Theme.durationFast } }
                Behavior on border.color { ColorAnimation { duration: Theme.durationFast } }

                RowLayout {
                    id: itemContent
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    spacing: 6

                    Text {
                        text: "󰖰"
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        color: mouseArea.containsMouse ? Theme.accent : Theme.textMuted
                        Layout.alignment: Qt.AlignVCenter
                    }

                    Text {
                        text: itemRect.modelData.title || itemRect.modelData.class || "Window"
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        font.weight: Font.Medium
                        color: Theme.text
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                    }

                    Rectangle {
                        Layout.preferredWidth: 16
                        Layout.preferredHeight: 16
                        radius: 8
                        color: closeMouse.containsMouse ? Qt.rgba(1, 0.3, 0.3, 0.4) : "transparent"

                        Text {
                            anchors.centerIn: parent
                            text: "✕"
                            font.pixelSize: 9
                            color: closeMouse.containsMouse ? "#ff6b6b" : Theme.textMuted
                        }

                        MouseArea {
                            id: closeMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: HyprlandService.closeWindow(itemRect.modelData.address)
                        }
                    }
                }

                MouseArea {
                    id: mouseArea
                    anchors.fill: parent
                    anchors.rightMargin: 22
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: HyprlandService.restoreWindow(itemRect.modelData.address)
                }
            }
        }
    }
}
