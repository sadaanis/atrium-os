// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   A P P   B L O C K E D   O V E R L A Y                                  │
// │   screen time passcode gate shown when a disabled / limited app runs     │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland

import "../theme"
import "../services"

PanelWindow {
    id: root

    readonly property var prompt: ScreenTimeService.blockedPrompt
    readonly property bool active: !!(prompt && prompt.active)

    visible: root.active
    color: Qt.rgba(0, 0, 0, 0.58)
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.active ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors { top: true; bottom: true; left: true; right: true }

    property string pinInput: ""
    property string errText: ""
    property int bypassMinutes: 15

    onVisibleChanged: {
        if (root.visible) {
            root.pinInput = ""
            root.errText = ""
            pinField.forceActiveFocus()
        }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: {}
    }

    Rectangle {
        anchors.centerIn: parent
        width: Math.min(parent.width - 48, 430)
        implicitHeight: col.implicitHeight + 48
        radius: Theme.radiusLarge
        color: Theme.background
        border.color: Theme.border
        border.width: 1

        ColumnLayout {
            id: col
            anchors.fill: parent
            anchors.margins: 24
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Rectangle {
                    width: 44
                    height: 44
                    radius: Theme.radiusMedium
                    color: Qt.alpha(Theme.red, 0.16)
                    border.color: Qt.alpha(Theme.red, 0.4)
                    border.width: 1

                    Text {
                        anchors.centerIn: parent
                        text: "󰔛"
                        font.family: Theme.fontMono
                        font.pixelSize: 22
                        color: Theme.red
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        text: Tr.t("Screen Time Limit")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeLarge
                        font.weight: Font.Bold
                        color: Theme.text
                    }

                    Text {
                        Layout.fillWidth: true
                        text: root.prompt.disabled
                            ? `${root.prompt.name} ${Tr.t("is disabled by Screen Time.")}`
                            : `${root.prompt.name} ${Tr.t("reached its daily limit")} (${root.prompt.limitMinutes} min).`
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.textMuted
                        wrapMode: Text.WordWrap
                    }
                }
            }

            // Duration choice for unlock bypass
            SegmentedControl {
                Layout.fillWidth: true
                options: [
                    { id: "15", label: Tr.t("15 minutes") },
                    { id: "60", label: Tr.t("1 hour") },
                    { id: "-1", label: Tr.t("Rest of today") }
                ]
                current: String(root.bypassMinutes)
                onSelected: id => root.bypassMinutes = Number(id)
            }

            // Passcode input
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 38
                radius: Theme.radiusSmall
                color: Theme.surface
                border.color: pinField.activeFocus ? Theme.accent : Theme.border
                border.width: 1

                TextInput {
                    id: pinField
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    verticalAlignment: TextInput.AlignVCenter
                    echoMode: TextInput.Password
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeMedium
                    color: Theme.text
                    text: root.pinInput
                    onTextEdited: {
                        root.pinInput = text
                        root.errText = ""
                    }
                    onAccepted: unlockBtn.trigger()
                    Keys.onEscapePressed: ScreenTimeService.dismissBlockedPrompt()

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: pinField.text === ""
                        text: Tr.t("Enter Screen Time passcode…")
                        font: pinField.font
                        color: Theme.textMuted
                    }
                }
            }

            Text {
                visible: root.errText !== ""
                text: root.errText
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.red
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Item { Layout.fillWidth: true }

                PillButton {
                    text: Tr.t("Close")
                    onClicked: ScreenTimeService.dismissBlockedPrompt()
                }

                PillButton {
                    id: unlockBtn
                    text: Tr.t("Allow App")
                    icon: "󰌿"
                    active: true
                    enabled: root.pinInput.length >= 1
                    function trigger(): void {
                        if (root.pinInput.length < 1) return
                        ScreenTimeService.grantBypass(root.prompt.ruleId, root.bypassMinutes, root.pinInput, (ok, res) => {
                            if (!ok)
                                root.errText = (res && res.error) ? res.error : Tr.t("Incorrect passcode")
                        })
                    }
                    onClicked: trigger()
                }
            }
        }
    }
}
