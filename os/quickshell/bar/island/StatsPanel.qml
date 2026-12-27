// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   S T A T S   P A N E L                                                  │
// │   island overlay wrapping StatsOverviewView + Task Manager shortcut      │
// │                                                                          │
// │   github.com/andreumassanet/impasto                                      │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Layouts
import Quickshell

import "../../theme"
import "../../components"

ColumnLayout {
    id: root

    signal closed()

    spacing: 10

    StatsOverviewView {
        Layout.fillWidth: true
        Layout.fillHeight: true
        onClosed: root.closed()
    }

    RowLayout {
        Layout.fillWidth: true

        Item { Layout.fillWidth: true }

        PillButton {
            text: Tr.t("Open Full Task Manager")
            icon: "󰊓"
            implicitHeight: 26
            onClicked: {
                Quickshell.execDetached(["qs", "ipc", "call", "app", "open", "taskmanager"])
                root.closed()
            }
        }
    }
}
