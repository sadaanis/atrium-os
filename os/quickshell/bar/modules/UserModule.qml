// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   U S E R   M O D U L E                                                  │
// │   top bar user profile avatar & name chip · links to user settings       │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Layouts
import Quickshell

import "../../theme"
import "../../services"
import "../../components"

Item {
    id: root

    property bool compact: false

    implicitWidth: layout.implicitWidth + 10
    implicitHeight: Theme.capsuleHeight

    RowLayout {
        id: layout
        anchors.centerIn: parent
        spacing: 7

        Item {
            Layout.preferredWidth: 20
            Layout.preferredHeight: 20
            Layout.alignment: Qt.AlignVCenter

            Avatar {
                anchors.fill: parent
                source: AccountService.avatar
                initials: AccountService.initials
            }
        }

        Text {
            visible: !root.compact
            text: AccountService.name
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSizeSmall
            font.weight: Font.Medium
            color: mouseArea.containsMouse ? Theme.accent : Theme.textIn(QsWindow.window)
            Layout.alignment: Qt.AlignVCenter
            elide: Text.ElideRight
            Layout.maximumWidth: 110

            Behavior on color { ColorAnimation { duration: Theme.durationFast } }
        }
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            const proc = Qt.createQmlObject('import Quickshell.Io; Process {}', root)
            proc.command = ["anidos-settings", "account"]
            proc.exited.connect(() => proc.destroy())
            proc.running = true
        }
    }
}
