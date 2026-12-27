// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   S C R E E N   T I M E   P A N E L                                      │
// │   island overlay wrapping ScreenTimeChartView + shortcut to Settings     │
// │                                                                          │
// │   github.com/andreumassanet/impasto                                      │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Layouts
import Quickshell

import "../../theme"
import "../../services"
import "../../components"

ColumnLayout {
    id: root

    signal closed()

    spacing: 10

    ScreenTimeChartView {
        id: chart
        Layout.fillWidth: true
        Layout.fillHeight: true
        focus: true
        onClosed: root.closed()
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        Text {
            visible: ScreenTimeService.guardEnabled
            text: Tr.t("App Disabler & Daily Limits active")
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSizeLabel
            color: Theme.accent
        }

        Item { Layout.fillWidth: true }

        PillButton {
            text: Tr.t("Screen Time Settings & Limits")
            icon: "󰒓"
            implicitHeight: 26
            onClicked: {
                Quickshell.execDetached(["qs", "ipc", "call", "settings", "section", "screentime/limits"])
                root.closed()
            }
        }
    }
}
