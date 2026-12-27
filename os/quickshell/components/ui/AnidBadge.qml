pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell

import "../../theme"

// Compact borderless tonal pill badge (`tone`: "muted" | "accent" | "good" | "warn" | "bad").
Rectangle {
    id: root

    property string text: ""
    property string icon: ""
    property string tone: "muted"

    readonly property color fgColor: {
        switch (root.tone) {
        case "accent": return Theme.accent
        case "good":   return Theme.green
        case "warn":   return Theme.yellow
        case "bad":    return Theme.red
        default:       return Theme.textMuted
        }
    }

    readonly property color bgColor: {
        switch (root.tone) {
        case "accent": return Qt.alpha(Theme.accent, 0.15)
        case "good":   return Qt.alpha(Theme.green, 0.15)
        case "warn":   return Qt.alpha(Theme.yellow, 0.16)
        case "bad":    return Qt.alpha(Theme.red, 0.16)
        default:       return Qt.alpha(Theme.text, 0.08)
        }
    }

    visible: root.text !== "" || root.icon !== ""
    implicitWidth: badgeRow.implicitWidth + 14
    implicitHeight: 22
    radius: 11
    color: root.bgColor

    Behavior on color { ColorAnimation { duration: Theme.durationFast } }

    RowLayout {
        id: badgeRow
        anchors.centerIn: parent
        spacing: 5

        Text {
            visible: root.icon !== ""
            text: root.icon
            font.family: Theme.fontMono
            font.pixelSize: 11
            color: root.fgColor
        }

        Text {
            visible: root.text !== ""
            text: root.text
            font.family: Theme.fontFamily
            font.pixelSize: 10
            font.weight: Font.DemiBold
            color: root.fgColor
        }
    }
}
