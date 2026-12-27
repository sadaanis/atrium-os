pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell

import "../../theme"

// Standardized responsive page header: `20px` Bold title, `12px` Muted subtitle, wrapping actions slot.
Item {
    id: root

    property string title: ""
    property string subtitle: ""
    property string icon: ""
    property color iconAccent: Theme.accent

    default property alias actions: actionsSlot.data

    Layout.fillWidth: true
    Layout.minimumWidth: 0
    implicitHeight: headerFlow.implicitHeight

    Flow {
        id: headerFlow
        width: parent.width
        spacing: 12

        RowLayout {
            id: leftCluster
            width: actionsSlot.children.length > 0 && headerFlow.width >= 600
                ? Math.max(240, headerFlow.width - actionsSlot.implicitWidth - 16)
                : headerFlow.width
            spacing: 12

            Rectangle {
                visible: root.icon !== ""
                Layout.preferredWidth: 38
                Layout.preferredHeight: 38
                radius: 11
                color: Qt.alpha(root.iconAccent, 0.14)

                Text {
                    anchors.centerIn: parent
                    text: root.icon
                    font.family: Theme.fontMono
                    font.pixelSize: 18
                    color: root.iconAccent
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

        Row {
            id: actionsSlot
            spacing: 8
            visible: children.length > 0
        }
    }
}
