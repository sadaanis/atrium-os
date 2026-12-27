pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell

import "../../theme"

// Disclosure drawer keeping low-level technical settings tucked away until expanded.
Rectangle {
    id: root

    property string title: "Advanced Configuration"
    property string summary: ""
    property string icon: "󰒓"
    property bool expanded: false
    property int padding: 14

    default property alias content: drawerBody.data

    Layout.fillWidth: true
    Layout.minimumWidth: 0
    implicitHeight: root.expanded
        ? (headerRow.implicitHeight + drawerBody.implicitHeight + root.padding * 2 + 12)
        : (headerRow.implicitHeight + root.padding * 2)
    radius: Theme.radiusLarge
    border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
    border.color: Theme.cardBorderIn(QsWindow.window)
    color: drawerMouse.containsMouse && !root.expanded
        ? Theme.cardElevatedIn(QsWindow.window)
        : Theme.cardIn(QsWindow.window)
    clip: true

    Behavior on color { ColorAnimation { duration: Theme.durationFast } }
    Behavior on implicitHeight { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

    RowLayout {
        id: headerRow
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: root.padding
        spacing: 10

        Text {
            visible: root.icon !== ""
            text: root.icon
            font.family: Theme.fontMono
            font.pixelSize: 15
            color: root.expanded ? Theme.accent : Theme.textMuted
        }

        Text {
            Layout.fillWidth: true
            text: root.title
            font.family: Theme.fontFamily
            font.pixelSize: 13
            font.weight: Font.DemiBold
            color: Theme.text
            elide: Text.ElideRight
        }

        Text {
            visible: root.summary !== "" && !root.expanded
            text: root.summary
            font.family: Theme.fontMono
            font.pixelSize: 10
            color: Theme.textMuted
            elide: Text.ElideRight
        }

        Text {
            text: "󰅂"
            font.family: Theme.fontMono
            font.pixelSize: 14
            color: Theme.textMuted
            rotation: root.expanded ? 90 : 0
            Behavior on rotation { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        }
    }

    MouseArea {
        id: drawerMouse
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: headerRow.implicitHeight + root.padding * 2
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.expanded = !root.expanded
    }

    ColumnLayout {
        id: drawerBody
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: headerRow.bottom
        anchors.topMargin: 12
        anchors.leftMargin: root.padding
        anchors.rightMargin: root.padding
        spacing: 10
        visible: root.expanded
    }
}
