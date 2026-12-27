// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   P I L L   B U T T O N                                                  │
// │   capsule action · fills with the accent when active                     │
// │                                                                          │
// │   github.com/andreumassanet/impasto                                      │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import Quickshell
import QtQuick.Layouts

import "../theme"

// Capsule action button. `active` fills it with the accent, which is how the
// Quick Controls show a radio or profile that is currently on.
Rectangle {
    id: root

    property string text: ""
    property string icon: ""
    property bool active: false
    property bool enabled: true
    property int horizontalPadding: 12
    property real minWidth: 0
    property bool darkSurface: false

    signal clicked()

    readonly property bool filled: root.active
    readonly property color foreground: root.filled
        ? Theme.accentText
        : (root.darkSurface ? "#f4f6fb" : Theme.textIn(QsWindow.window))

    implicitHeight: 30
    implicitWidth: Math.max(root.minWidth, layout.implicitWidth + root.horizontalPadding * 2)
    radius: Theme.radiusPill
    opacity: root.enabled ? 1 : 0.4

    color: root.filled
        ? (mouse.containsMouse ? Theme.accentHover : Theme.accent)
        : (root.darkSurface
            ? Qt.rgba(1, 1, 1, mouse.containsMouse ? 0.22 : 0.12)
            : Qt.tint(Theme.surfaceHoverIn(QsWindow.window), Qt.alpha(Theme.text, mouse.containsMouse ? 0.11 : 0.03)))
    border.width: 0

    Behavior on color { ColorAnimation { duration: Theme.durationFast } }
    Behavior on opacity { NumberAnimation { duration: Theme.durationFast } }

    RowLayout {
        id: layout
        anchors.centerIn: parent
        spacing: 6

        Text {
            visible: root.icon !== ""
            text: root.icon
            font.family: Theme.fontMono
            font.pixelSize: 12
            color: root.filled ? Theme.accentText : Theme.accent
        }

        Text {
            visible: root.text !== ""
            text: root.text
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSizeSmall
            font.weight: root.filled ? Font.DemiBold : Font.Normal
            color: root.foreground
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        enabled: root.enabled
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
