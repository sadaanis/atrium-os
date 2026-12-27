pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell

import "../../theme"

// Visual option card for choosing presets, layout styles, themes, or modes at a glance.
Rectangle {
    id: root

    property string title: ""
    property string subtitle: ""
    property string description: ""
    property string icon: ""
    property string badgeText: ""
    property bool selected: false
    property color accentColor: Theme.accent

    default property alias preview: previewSlot.data

    signal picked()

    Layout.fillWidth: true
    Layout.minimumWidth: 0
    implicitHeight: Math.max(76, optCol.implicitHeight + 24)
    radius: Theme.radiusLarge
    clip: true
    border.width: root.selected ? 1.5 : (Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0)
    border.color: root.selected ? root.accentColor : Theme.cardBorderIn(QsWindow.window)
    color: root.selected
        ? Qt.alpha(root.accentColor, 0.16)
        : (optMouse.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window))

    Behavior on color { ColorAnimation { duration: Theme.durationFast } }

    // Subtle left selection bar when active
    Rectangle {
        visible: root.selected
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: 4
        height: Math.min(34, parent.height - 20)
        radius: 2
        color: root.accentColor
    }

    RowLayout {
        anchors.fill: parent
        anchors.margins: 14
        spacing: 12

        Rectangle {
            visible: root.icon !== "" && previewSlot.children.length === 0
            Layout.preferredWidth: 40
            Layout.preferredHeight: 40
            radius: 11
            color: root.selected ? Qt.alpha(root.accentColor, 0.22) : Qt.alpha(Theme.text, 0.06)

            Text {
                anchors.centerIn: parent
                text: root.icon
                font.family: Theme.fontMono
                font.pixelSize: 19
                color: root.selected ? root.accentColor : Theme.text
            }
        }

        Item {
            id: previewSlot
            visible: children.length > 0
            Layout.preferredWidth: children.length > 0 ? childrenRect.width : 0
            Layout.preferredHeight: children.length > 0 ? childrenRect.height : 0
        }

        ColumnLayout {
            id: optCol
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: 2

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Text {
                    Layout.fillWidth: true
                    text: root.title
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    font.weight: Font.Bold
                    color: Theme.text
                    elide: Text.ElideRight
                }

                Rectangle {
                    visible: root.badgeText !== "" || root.selected
                    height: 18
                    radius: 9
                    implicitWidth: obTxt.implicitWidth + 12
                    color: root.selected ? root.accentColor : Qt.alpha(Theme.text, 0.08)

                    Text {
                        id: obTxt
                        anchors.centerIn: parent
                        text: root.selected ? (root.badgeText || "Active") : root.badgeText
                        font.family: Theme.fontFamily
                        font.pixelSize: 9
                        font.weight: Font.Bold
                        color: root.selected ? Theme.accentText : Theme.textMuted
                    }
                }
            }

            Text {
                visible: root.subtitle !== ""
                Layout.fillWidth: true
                text: root.subtitle
                font.family: Theme.fontFamily
                font.pixelSize: 11
                font.weight: Font.Medium
                color: root.selected ? root.accentColor : Theme.textMuted
                elide: Text.ElideRight
            }

            Text {
                visible: root.description !== ""
                Layout.fillWidth: true
                text: root.description
                font.family: Theme.fontFamily
                font.pixelSize: 10
                color: Theme.textMuted
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
        }
    }

    MouseArea {
        id: optMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.picked()
    }
}
