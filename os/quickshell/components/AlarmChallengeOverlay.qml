import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland

import "../components"
import "../services"
import "../theme"

PanelWindow {
    id: root

    readonly property bool active: ClockService.activeAlarm !== null

    visible: root.active
    color: "transparent"

    WlrLayershell.namespace: "anidos-alarm-challenge"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.active ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    onVisibleChanged: {
        if (visible) {
            challengeInput.text = ""
            challengeInput.forceActiveFocus()
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Qt.alpha("#05070c", 0.76)

        Rectangle {
            anchors.centerIn: parent
            width: 480
            implicitHeight: cardCol.implicitHeight + 44
            radius: 26
            color: Theme.background
            border.width: 2
            border.color: ClockService.challengeSolved ? Theme.green : Theme.accent

            ColumnLayout {
                id: cardCol
                anchors.fill: parent
                anchors.margins: 22
                spacing: 14

                // Header Badge
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Rectangle {
                        width: 42
                        height: 42
                        radius: 21
                        color: Qt.alpha(Theme.accent, 0.18)

                        Text {
                            anchors.centerIn: parent
                            text: "󰀠"
                            font.family: Theme.fontMono
                            font.pixelSize: 22
                            color: Theme.accent
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1

                        Text {
                            text: "ALARM RINGING"
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            color: Theme.accent
                        }

                        Text {
                            text: ClockService.activeAlarm ? ClockService.activeAlarm.label : "Alarm"
                            font.family: Theme.fontFamily
                            font.pixelSize: 20
                            font.weight: Font.Bold
                            color: Theme.text
                        }
                    }

                    Text {
                        text: ClockService.activeAlarm
                            ? ClockService.formatAlarmTime(ClockService.activeAlarm.hour, ClockService.activeAlarm.minute)
                            : ""
                        font.family: Theme.fontMono
                        font.pixelSize: 28
                        font.weight: Font.Bold
                        color: Theme.text
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 1
                    color: Theme.border
                }

                // ── CUSTOM SNOOZE / DISMISS TASK SECTION ────────────────────
                Rectangle {
                    Layout.fillWidth: true
                    visible: ClockService.activeAlarm !== null && ClockService.activeAlarm.taskType !== "none"
                    implicitHeight: taskCol.implicitHeight + 28
                    radius: 18
                    color: Theme.surface
                    border.width: 1
                    border.color: ClockService.challengeSolved ? Theme.green : Theme.border

                    ColumnLayout {
                        id: taskCol
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: ClockService.activeAlarm ? ClockService.taskLabel(ClockService.activeAlarm.taskType).toUpperCase() : ""
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                color: ClockService.challengeSolved ? Theme.green : Theme.accent
                            }
                            Item { Layout.fillWidth: true }
                            Text {
                                text: ClockService.challengeSolved ? "✓ UNLOCKED" : "🔒 Solve to unlock Snooze & Dismiss"
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                                color: ClockService.challengeSolved ? Theme.green : Theme.textMuted
                            }
                        }

                        // Prompt box
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 50
                            radius: 12
                            color: Theme.background
                            border.width: 1
                            border.color: Theme.border

                            Text {
                                anchors.centerIn: parent
                                text: ClockService.challengePrompt
                                font.family: Theme.fontMono
                                font.pixelSize: (ClockService.activeAlarm && ClockService.activeAlarm.taskType === "math") ? 22 : 14
                                font.weight: Font.Bold
                                color: Theme.text
                            }
                        }

                        // Math or Typing Input Field
                        Rectangle {
                            Layout.fillWidth: true
                            height: 42
                            visible: ClockService.activeAlarm !== null
                                && (ClockService.activeAlarm.taskType === "math" || ClockService.activeAlarm.taskType === "typing")
                            radius: 12
                            color: Theme.background
                            border.width: 1.5
                            border.color: ClockService.challengeSolved ? Theme.green : Theme.accent

                            TextInput {
                                id: challengeInput
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 14
                                verticalAlignment: TextInput.AlignVCenter
                                font.family: Theme.fontMono
                                font.pixelSize: 16
                                font.weight: Font.Bold
                                color: Theme.text
                                onTextChanged: ClockService.checkChallengeInput(text)
                                onAccepted: {
                                    if (ClockService.challengeSolved)
                                        ClockService.dismissActiveAlarm()
                                }

                                Text {
                                    anchors.fill: parent
                                    verticalAlignment: Text.AlignVCenter
                                    visible: !parent.text && !parent.activeFocus
                                    text: (ClockService.activeAlarm && ClockService.activeAlarm.taskType === "math")
                                        ? "Type numeric answer…"
                                        : "Type the exact phrase above…"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    color: Theme.textMuted
                                }
                            }
                        }

                        // 3x3 Memory Grid Challenge
                        GridLayout {
                            Layout.alignment: Qt.AlignHCenter
                            visible: ClockService.activeAlarm !== null && ClockService.activeAlarm.taskType === "memory"
                            columns: 3
                            rowSpacing: 8
                            columnSpacing: 8

                            Repeater {
                                model: 9

                                Rectangle {
                                    required property int index
                                    width: 62
                                    height: 62
                                    radius: 12
                                    readonly property bool isTarget: ClockService.challengeMemoryTargets.includes(index)
                                    readonly property bool isPicked: ClockService.challengeMemoryPicked.includes(index)
                                    readonly property bool lit: (ClockService.challengeMemoryRevealing && isTarget) || isPicked

                                    color: lit ? Theme.accent : Theme.background
                                    border.width: 1.5
                                    border.color: lit ? Theme.accent : Theme.border

                                    Text {
                                        anchors.centerIn: parent
                                        visible: parent.isPicked
                                        text: "✓"
                                        font.family: Theme.fontMono
                                        font.pixelSize: 20
                                        font.weight: Font.Bold
                                        color: Theme.accentText
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: ClockService.tapMemoryTile(parent.index)
                                    }
                                }
                            }
                        }
                    }
                }

                // ── SNOOZE & DISMISS BUTTONS ────────────────────────────────
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    Rectangle {
                        Layout.fillWidth: true
                        height: 44
                        radius: 14
                        opacity: ClockService.challengeSolved ? 1.0 : 0.42
                        color: Theme.surface
                        border.width: 1
                        border.color: Theme.border

                        Text {
                            anchors.centerIn: parent
                            text: ClockService.activeAlarm
                                ? `󰒲  Snooze (${ClockService.activeAlarm.snoozeMinutes} min)`
                                : "Snooze"
                            font.family: Theme.fontFamily
                            font.pixelSize: 14
                            font.weight: Font.Bold
                            color: Theme.text
                        }

                        MouseArea {
                            anchors.fill: parent
                            enabled: ClockService.challengeSolved
                            cursorShape: ClockService.challengeSolved ? Qt.PointingHandCursor : Qt.ForbiddenCursor
                            onClicked: ClockService.snoozeActiveAlarm()
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        height: 44
                        radius: 14
                        opacity: ClockService.challengeSolved ? 1.0 : 0.42
                        color: ClockService.challengeSolved ? Theme.accent : Theme.surface
                        border.width: 1
                        border.color: ClockService.challengeSolved ? Theme.accent : Theme.border

                        Text {
                            anchors.centerIn: parent
                            text: "󰄬  Dismiss Alarm"
                            font.family: Theme.fontFamily
                            font.pixelSize: 14
                            font.weight: Font.Bold
                            color: ClockService.challengeSolved ? Theme.accentText : Theme.textMuted
                        }

                        MouseArea {
                            anchors.fill: parent
                            enabled: ClockService.challengeSolved
                            cursorShape: ClockService.challengeSolved ? Qt.PointingHandCursor : Qt.ForbiddenCursor
                            onClicked: ClockService.dismissActiveAlarm()
                        }
                    }
                }
            }
        }
    }
}
