pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell

import "../../theme"

// Standardized 2-pane scaffold: adaptive left sidebar (<=228px) + padded scrollable/main stage.
Item {
    id: root

    property string appTitle: ""
    property string appSubtitle: ""
    property string appIcon: ""
    property int preferredSidebarWidth: 224
    property var navItems: [] // [{ id, label, sub?, icon?, badge?, accent? }]
    property string activeNavId: ""
    property int stagePadding: 20

    default property alias stage: stageHolder.data
    property alias sidebarTop: topSlot.data
    property alias sidebarBottom: bottomSlot.data

    signal navSelected(string id)

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // ── LEFT SIDEBAR ─────────────────────────────────────────────────────
        Rectangle {
            Layout.preferredWidth: Math.min(root.preferredSidebarWidth, Math.max(178, root.width * 0.23))
            Layout.fillHeight: true
            color: Theme.sidebarIn(QsWindow.window)

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 10

                // Brand Row
                RowLayout {
                    visible: root.appTitle !== ""
                    Layout.fillWidth: true
                    spacing: 10

                    Rectangle {
                        visible: root.appIcon !== ""
                        width: 34
                        height: 34
                        radius: 10
                        color: Qt.alpha(Theme.accent, 0.16)

                        Text {
                            anchors.centerIn: parent
                            text: root.appIcon
                            font.family: Theme.fontMono
                            font.pixelSize: 17
                            color: Theme.accent
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 1

                        Text {
                            Layout.fillWidth: true
                            text: root.appTitle
                            font.family: Theme.fontFamily
                            font.pixelSize: 15
                            font.weight: Font.Bold
                            color: Theme.text
                            elide: Text.ElideRight
                        }

                        Text {
                            visible: root.appSubtitle !== ""
                            Layout.fillWidth: true
                            text: root.appSubtitle
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            color: Theme.textMuted
                            elide: Text.ElideRight
                        }
                    }
                }

                ColumnLayout {
                    id: topSlot
                    Layout.fillWidth: true
                    spacing: 8
                    visible: children.length > 0
                }

                ListView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 3
                    boundsBehavior: Flickable.StopAtBounds
                    model: root.navItems

                    delegate: Rectangle {
                        id: navItem
                        required property var modelData
                        readonly property bool active: modelData.id === root.activeNavId
                        readonly property color accentClr: modelData.accent || Theme.accent

                        width: ListView.view.width
                        height: modelData.sub ? 44 : 38
                        radius: Theme.radiusMedium
                        color: active
                            ? Qt.alpha(accentClr, 0.16)
                            : (navMouse.containsMouse ? Theme.surfaceHoverIn(QsWindow.window) : "transparent")

                        Behavior on color { ColorAnimation { duration: Theme.durationFast } }

                        Rectangle {
                            visible: navItem.active
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            width: 3
                            height: 18
                            radius: 2
                            color: navItem.accentClr
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 10
                            spacing: 9

                            Text {
                                visible: (navItem.modelData.icon || "") !== ""
                                text: navItem.modelData.icon || ""
                                font.family: Theme.fontMono
                                font.pixelSize: 15
                                color: navItem.active ? navItem.accentClr : Theme.textMuted
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 1

                                Text {
                                    Layout.fillWidth: true
                                    text: navItem.modelData.label || ""
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    font.weight: navItem.active ? Font.DemiBold : Font.Normal
                                    color: navItem.active ? Theme.text : Theme.textMuted
                                    elide: Text.ElideRight
                                }

                                Text {
                                    visible: (navItem.modelData.sub || "") !== ""
                                    Layout.fillWidth: true
                                    text: navItem.modelData.sub || ""
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    color: Theme.textMuted
                                    elide: Text.ElideRight
                                }
                            }

                            Rectangle {
                                visible: (navItem.modelData.badge || "") !== ""
                                height: 18
                                radius: 9
                                implicitWidth: nbTxt.implicitWidth + 10
                                color: navItem.active ? Qt.alpha(navItem.accentClr, 0.24) : Qt.alpha(Theme.text, 0.08)

                                Text {
                                    id: nbTxt
                                    anchors.centerIn: parent
                                    text: navItem.modelData.badge || ""
                                    font.family: Theme.fontMono
                                    font.pixelSize: 9
                                    font.weight: Font.Bold
                                    color: navItem.active ? navItem.accentClr : Theme.textMuted
                                }
                            }
                        }

                        MouseArea {
                            id: navMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.navSelected(navItem.modelData.id)
                        }
                    }
                }

                ColumnLayout {
                    id: bottomSlot
                    Layout.fillWidth: true
                    spacing: 8
                    visible: children.length > 0
                }
            }
        }

        // ── MAIN CONTENT STAGE ───────────────────────────────────────────────
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Item {
                id: stageHolder
                anchors.fill: parent
                anchors.margins: root.stagePadding
            }
        }
    }
}
