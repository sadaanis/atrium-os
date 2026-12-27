pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell

import "../../theme"

// Standardized borderless tonal surface card (`radius: 15`, `16px` padding, `10px` inner spacing).
Rectangle {
    id: root

    property int padding: 16
    property int innerSpacing: 10
    property bool elevated: false
    property bool interactive: false
    property bool selected: false
    property color accentColor: Theme.accent
    property color customColor: "transparent"

    default property alias content: body.data

    signal clicked()

    readonly property color baseFill: root.customColor.a > 0
        ? root.customColor
        : (root.selected
            ? Qt.alpha(root.accentColor, 0.16)
            : (root.elevated ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)))

    Layout.fillWidth: true
    Layout.minimumWidth: 0
    implicitHeight: body.implicitHeight + root.padding * 2
    radius: Theme.radiusLarge
    clip: true
    border.width: root.selected ? 1.5 : (Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0)
    border.color: root.selected ? root.accentColor : Theme.cardBorderIn(QsWindow.window)
    color: (root.interactive && cardMouse.containsMouse && !root.selected)
        ? Theme.cardElevatedIn(QsWindow.window)
        : root.baseFill

    Behavior on color { ColorAnimation { duration: Theme.durationFast } }

    MouseArea {
        id: cardMouse
        anchors.fill: parent
        enabled: root.interactive
        hoverEnabled: root.interactive
        cursorShape: root.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.clicked()
    }

    ColumnLayout {
        id: body
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: root.padding
        spacing: root.innerSpacing
    }
}
