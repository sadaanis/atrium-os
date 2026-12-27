// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   P O P   M E N U                                                        │
// │   context menu · opened at the click position                            │
// │                                                                          │
// │   github.com/andreumassanet/impasto                                      │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Layouts
import Quickshell

import "../theme"

// A small context menu with the dock menu's look (plate, row height, fixed
// width), so right-click menus on the wallpaper, widgets and dock match.
//
// Drawn inside the owning surface, not as a popup (see `DockMenu`). It never
// takes the keyboard: it closes on a click outside, a right click, or a
// choice.
//
//   rows   [{ id, label, icon, warn, hint, checked, separator }]
Item {
    id: root

    property var rows: []

    signal chosen(string id)

    implicitWidth: Math.max(Theme.dockMenuWidth, 224)
    implicitHeight: column.implicitHeight + 2 * Theme.dockMenuPadding
    width: implicitWidth
    height: implicitHeight

    Rectangle {
        anchors.fill: parent
        radius: Theme.radiusMedium
        color: Theme.island
        border.color: Theme.borderIn(QsWindow.window)
        border.width: 1
    }

    ColumnLayout {
        id: column

        anchors.fill: parent
        anchors.margins: Theme.dockMenuPadding
        spacing: 1

        Repeater {
            model: ScriptModel {
                values: root.rows
            }

            Item {
                id: entryWrap
                required property var modelData
                readonly property bool isSep: !!entryWrap.modelData.separator

                Layout.fillWidth: true
                Layout.preferredHeight: isSep ? 9 : Theme.dockMenuRow

                Rectangle {
                    visible: entryWrap.isSep
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    height: 1
                    color: Theme.hairline
                }

                Rectangle {
                    id: row

                    visible: !entryWrap.isSep
                    anchors.fill: parent
                    radius: Theme.radiusSmall
                    color: rowMouse.containsMouse
                        ? Theme.surfaceHoverIn(QsWindow.window)
                        : (entryWrap.modelData.checked ? Qt.alpha(Theme.accent, 0.12) : Qt.alpha(Theme.surfaceHoverIn(QsWindow.window), 0))

                    Behavior on color { ColorAnimation { duration: Theme.durationFast } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 10

                        Text {
                            Layout.preferredWidth: 16
                            horizontalAlignment: Text.AlignHCenter
                            text: entryWrap.modelData.icon ?? ""
                            font.family: Theme.fontMono
                            font.pixelSize: 12
                            color: entryWrap.modelData.warn && rowMouse.containsMouse
                                ? Theme.red
                                : (entryWrap.modelData.checked ? Theme.accent : Theme.textMutedIn(QsWindow.window))
                        }

                        Text {
                            Layout.fillWidth: true
                            text: entryWrap.modelData.label ?? ""
                            elide: Text.ElideRight
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            font.weight: entryWrap.modelData.checked ? Font.DemiBold : Font.Normal
                            color: entryWrap.modelData.warn && rowMouse.containsMouse
                                ? Theme.red
                                : (entryWrap.modelData.checked ? Theme.accent : Theme.textIn(QsWindow.window))
                        }

                        Text {
                            visible: (entryWrap.modelData.hint ?? "") !== "" || !!entryWrap.modelData.checked
                            text: entryWrap.modelData.checked ? ("󰄬" + (entryWrap.modelData.hint ? " " + entryWrap.modelData.hint : "")) : (entryWrap.modelData.hint ?? "")
                            font.family: Theme.fontMono
                            font.pixelSize: 10
                            color: entryWrap.modelData.checked ? Theme.accent : Theme.textMutedIn(QsWindow.window)
                        }
                    }

                    MouseArea {
                        id: rowMouse

                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: !entryWrap.isSep && entryWrap.modelData.disabled !== true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.chosen(entryWrap.modelData.id)
                    }
                }
            }
        }
    }
}
