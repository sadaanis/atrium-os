// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   S E T T I N G S   H E R O                                              │
// │   settings page heading                                                  │
// │                                                                          │
// │   github.com/andreumassanet/impasto                                      │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Layouts

import "../theme"

// Settings page header: mark and name, left-aligned, a step larger than the
// group headings.
RowLayout {
    id: root

    property string icon: ""
    property string title: ""
    property string subtitle: ""

    spacing: 12

    Rectangle {
        visible: root.icon !== ""
        Layout.preferredWidth: 40
        Layout.preferredHeight: 40
        radius: 12
        color: Qt.alpha(Theme.accent, 0.14)

        Text {
            anchors.centerIn: parent
            text: root.icon
            font.family: Theme.fontMono
            font.pixelSize: 18
            color: Theme.accent
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        spacing: 2

        Text {
            Layout.fillWidth: true
            text: root.title
            font.family: Theme.fontFamily
            font.pixelSize: 20
            font.weight: Font.Bold
            color: Theme.text
            elide: Text.ElideRight
        }

        Text {
            visible: root.subtitle !== ""
            Layout.fillWidth: true
            text: root.subtitle
            font.family: Theme.fontFamily
            font.pixelSize: 12
            color: Theme.textMuted
            elide: Text.ElideRight
        }
    }
}
