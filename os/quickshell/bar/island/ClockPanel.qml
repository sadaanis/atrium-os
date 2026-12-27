import QtQuick
import QtQuick.Layouts
import Quickshell

import "../../components"
import "../../services"
import "../../theme"

ColumnLayout {
    id: root

    signal closed()

    implicitWidth: 460
    implicitHeight: 300
    spacing: 10

    property string tab: "timer" // "timer" | "stopwatch" | "alarms" | "world"

    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        Text {
            text: "󰥔"
            font.family: Theme.fontMono
            font.pixelSize: 16
            color: Theme.accent
        }

        Repeater {
            model: [
                { id: "timer", label: "Timer", icon: "󰔛" },
                { id: "stopwatch", label: "Stopwatch", icon: "󱎫" },
                { id: "alarms", label: "Alarms", icon: "󰀠" },
                { id: "world", label: "World", icon: "󰖟" }
            ]

            Rectangle {
                required property var modelData
                height: 26
                radius: 13
                implicitWidth: subLbl.implicitWidth + 16
                readonly property bool active: root.tab === modelData.id
                color: active ? Theme.accent : Theme.surfaceIn(QsWindow.window)

                Text {
                    id: subLbl
                    anchors.centerIn: parent
                    text: `${parent.modelData.icon} ${parent.modelData.label}`
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    font.weight: parent.active ? Font.Bold : Font.Medium
                    color: parent.active ? Theme.accentText : Theme.textIn(QsWindow.window)
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.tab = parent.modelData.id
                }
            }
        }

        Item { Layout.fillWidth: true }

        PillButton {
            icon: "󰥔"
            text: Tr.t("Open Clock")
            active: true
            implicitHeight: 26
            onClicked: {
                Quickshell.execDetached(["qs", "ipc", "call", "app", "open", "clock"])
                root.closed()
            }
        }
    }

    // 1. Timer Quick View
    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        visible: root.tab === "timer"
        spacing: 10

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 96
            radius: 14
            color: Theme.surfaceIn(QsWindow.window)
            border.width: 1
            border.color: Theme.borderIn(QsWindow.window)

            RowLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 14

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        text: TimerService.running ? (TimerService.label || "Timer Running") : "Quick Countdown"
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        color: Theme.textMutedIn(QsWindow.window)
                    }
                    Text {
                        text: TimerService.running ? TimerService.display : "05:00"
                        font.family: Theme.fontMono
                        font.pixelSize: 32
                        font.weight: Font.Bold
                        color: Theme.textIn(QsWindow.window)
                    }
                }

                PillButton {
                    visible: TimerService.running
                    icon: TimerService.paused ? "󰐊" : "󰏤"
                    text: TimerService.paused ? "Resume" : "Pause"
                    active: true
                    implicitHeight: 30
                    onClicked: TimerService.toggle()
                }

                PillButton {
                    visible: TimerService.running
                    icon: "󰅖"
                    text: "Stop"
                    implicitHeight: 30
                    onClicked: TimerService.cancel()
                }

                PillButton {
                    icon: "󰹑"
                    text: TimerService.overlayEnabled ? "Overlay: ON" : "Overlay: OFF"
                    active: TimerService.overlayEnabled
                    implicitHeight: 30
                    onClicked: {
                        TimerService.overlayEnabled = !TimerService.overlayEnabled
                        if (TimerService.overlayEnabled && !TimerService.running)
                            TimerService.overlayPreview = true
                        else if (!TimerService.overlayEnabled)
                            TimerService.overlayPreview = false
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                model: [
                    { label: "1m", ms: 60000 },
                    { label: "3m", ms: 180000 },
                    { label: "5m", ms: 300000 },
                    { label: "10m", ms: 600000 },
                    { label: "15m", ms: 900000 },
                    { label: "25m Focus", ms: 1500000 }
                ]

                Rectangle {
                    required property var modelData
                    Layout.fillWidth: true
                    height: 36
                    radius: 10
                    color: Theme.surfaceIn(QsWindow.window)
                    border.width: 1
                    border.color: Theme.borderIn(QsWindow.window)

                    Text {
                        anchors.centerIn: parent
                        text: parent.modelData.label
                        font.family: Theme.fontMono
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        color: Theme.textIn(QsWindow.window)
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: TimerService.start(parent.modelData.ms, parent.modelData.label)
                    }
                }
            }
        }
    }

    // 2. Stopwatch Quick View
    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        visible: root.tab === "stopwatch"
        spacing: 10

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 14
            color: Theme.surfaceIn(QsWindow.window)
            border.width: 1
            border.color: Theme.borderIn(QsWindow.window)

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 10

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: ClockService.swDisplay
                    font.family: Theme.fontMono
                    font.pixelSize: 38
                    font.weight: Font.Bold
                    color: ClockService.swRunning ? Theme.accent : Theme.textIn(QsWindow.window)
                }

                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 8

                    PillButton {
                        icon: ClockService.swRunning ? "󰏤" : "󰐊"
                        text: ClockService.swRunning ? "Stop" : "Start"
                        active: true
                        implicitHeight: 30
                        onClicked: ClockService.toggleStopwatch()
                    }
                    PillButton {
                        icon: "󰈻"
                        text: "Lap"
                        enabled: ClockService.swElapsedMs > 0
                        implicitHeight: 30
                        onClicked: ClockService.lapStopwatch()
                    }
                    PillButton {
                        icon: "󰑐"
                        text: "Reset"
                        enabled: ClockService.swElapsedMs > 0
                        implicitHeight: 30
                        onClicked: ClockService.resetStopwatch()
                    }
                }
            }
        }
    }

    // 3. Alarms Quick View
    ListView {
        Layout.fillWidth: true
        Layout.fillHeight: true
        visible: root.tab === "alarms"
        clip: true
        spacing: 6
        model: ClockService.alarms

        delegate: Rectangle {
            required property var modelData
            width: ListView.view.width
            height: 48
            radius: 12
            color: Theme.surfaceIn(QsWindow.window)
            border.width: 1
            border.color: modelData.enabled ? Theme.accent : Theme.borderIn(QsWindow.window)

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                spacing: 10

                Text {
                    text: ClockService.formatAlarmTime(modelData.hour, modelData.minute)
                    font.family: Theme.fontMono
                    font.pixelSize: 18
                    font.weight: Font.Bold
                    color: Theme.textIn(QsWindow.window)
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Text {
                        text: modelData.label
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        color: Theme.textIn(QsWindow.window)
                    }
                    Text {
                        text: ClockService.taskLabel(modelData.taskType)
                        font.family: Theme.fontFamily
                        font.pixelSize: 10
                        color: Theme.accent
                    }
                }

                ToggleSwitch {
                    checked: modelData.enabled
                    onToggled: ClockService.toggleAlarm(modelData.id)
                }
            }
        }
    }

    // 4. World Clocks Quick View
    GridView {
        Layout.fillWidth: true
        Layout.fillHeight: true
        visible: root.tab === "world"
        clip: true
        cellWidth: 148
        cellHeight: 74
        model: ClockService.worldClocksComputed.slice(0, 6)

        delegate: Item {
            required property var modelData
            width: 142
            height: 68

            Rectangle {
                anchors.fill: parent
                radius: 12
                color: Theme.surfaceIn(QsWindow.window)
                border.width: 1
                border.color: Theme.borderIn(QsWindow.window)

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 1

                    Text {
                        Layout.fillWidth: true
                        text: `${modelData.isDay ? "☀" : "🌙"} ${modelData.city}`
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        color: Theme.textIn(QsWindow.window)
                        elide: Text.ElideRight
                    }

                    Text {
                        text: modelData.time24
                        font.family: Theme.fontMono
                        font.pixelSize: 18
                        font.weight: Font.Bold
                        color: Theme.accent
                    }
                }
            }
        }
    }
}
