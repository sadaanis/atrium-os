// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   P R E V I E W   T I L E                                                │
// │   settings option shown as a preview                                     │
// │                                                                          │
// │   github.com/andreumassanet/impasto                                      │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import Quickshell
import QtQuick.Layouts

import "../theme"

// An option shown as a live miniature of the real component (a bar, a chip,
// the clock in the offered format) above its caption. Built from the same
// components, so it follows the palette and cannot go stale the way a
// screenshot would.
Rectangle {
    id: root

    property bool selected: false
    property string caption: ""
    // Fixed stage height so tiles in a row line up.
    property int stageHeight: 62

    default property alias stage: stage.data

    signal picked()

    // For previews that react to hover.
    readonly property alias hovered: mouse.containsMouse

    implicitWidth: 128
    implicitHeight: root.stageHeight + 34
    // Share a row's width evenly.
    Layout.fillWidth: true
    Layout.preferredWidth: 1
    radius: Theme.radiusMedium
    color: root.selected
        ? Qt.alpha(Theme.accent, 0.16)
        : (mouse.containsMouse ? Theme.surfaceHoverIn(QsWindow.window) : Theme.surfaceIn(QsWindow.window))

    Behavior on color { ColorAnimation { duration: Theme.durationFast } }

    Item {
        id: stage

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 1
        height: root.stageHeight
        clip: true
    }

    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 9
        width: Math.max(0, parent.width - 12)
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        text: root.caption
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSizeLabel
        font.weight: root.selected ? Font.DemiBold : Font.Normal
        color: root.selected ? Theme.accent : Theme.textMuted
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.picked()
    }
}
