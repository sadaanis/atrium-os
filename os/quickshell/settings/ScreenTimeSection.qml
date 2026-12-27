// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   S C R E E N   T I M E   S E C T I O N                                  │
// │   analytics from Super+Y + passcode-protected app disabler & limits      │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Layouts
import Quickshell

import "../theme"
import "../services"
import "../components"

SettingsSection {
    id: root

    property string tab: "usage"
    property string unlockPin: ""
    property string newPin: ""
    property string confirmPin: ""
    property string currentPin: ""
    property string appFilter: ""
    property string localStatus: ""
    property string localError: ""

    readonly property bool isLocked: ScreenTimeService.hasPasscode && !ScreenTimeService.guardUnlocked

    readonly property var appsList: {
        const term = root.appFilter.trim().toLowerCase()
        const rules = ScreenTimeService.guardRules || {}
        const list = (LauncherService.applications || []).slice()
        const filtered = term === "" ? list : list.filter(app =>
            (app.name || "").toLowerCase().includes(term)
            || (app.id || "").toLowerCase().includes(term)
            || (app.wmclass || "").toLowerCase().includes(term)
        )
        // Put configured/disabled/limited apps first so they are easy to spot
        return filtered.sort((a, b) => {
            const ra = !!ScreenTimeService.ruleFor(a.id)
            const rb = !!ScreenTimeService.ruleFor(b.id)
            if (ra !== rb) return ra ? -1 : 1
            return (a.name || "").localeCompare(b.name || "")
        })
    }

    Component.onCompleted: {
        ScreenTimeService.refreshGuard()
    }

    // Relock Screen Time configuration when leaving Settings
    Component.onDestruction: {
        ScreenTimeService.lockGuardSettings()
    }

    // ── TAB 1: SCREEN TIME ANALYTICS (Super+Y) ──────────────────────────────

    ColumnLayout {
        visible: root.tab === "usage"
        Layout.fillWidth: true
        spacing: 16

        ScreenTimeChartView {
            Layout.fillWidth: true
            Layout.preferredHeight: 540
        }
    }

    // ── TAB 2: APP LIMITS & DISABLER (PASSCODE PROTECTED) ───────────────────

    ColumnLayout {
        visible: root.tab === "limits"
        Layout.fillWidth: true
        spacing: 20

        // Feedback banner
        Rectangle {
            visible: root.localError !== "" || ScreenTimeService.guardError !== "" || root.localStatus !== ""
            Layout.fillWidth: true
            implicitHeight: msgRow.implicitHeight + 16
            radius: Theme.radiusMedium
            color: Theme.surfaceIn(QsWindow.window)
            border.color: (root.localError !== "" || ScreenTimeService.guardError !== "") ? Theme.red : Theme.accent
            border.width: 1

            RowLayout {
                id: msgRow
                anchors.fill: parent
                anchors.margins: 8
                spacing: 8

                Text {
                    Layout.fillWidth: true
                    text: root.localError || ScreenTimeService.guardError || root.localStatus
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSmall
                    color: (root.localError !== "" || ScreenTimeService.guardError !== "") ? Theme.red : Theme.text
                    wrapMode: Text.WordWrap
                }

                PillButton {
                    text: Tr.t("Dismiss")
                    implicitHeight: 24
                    onClicked: {
                        root.localError = ""
                        root.localStatus = ""
                        ScreenTimeService.guardError = ""
                    }
                }
            }
        }

        // Passcode Lock / Setup Group
        SettingGroup {
            title: Tr.t("Screen Time Passcode")
            note: Tr.t("Separate passcode required to disable apps, change daily limits or turn off Screen Time restrictions.")

            // When locked with existing passcode
            SettingRow {
                visible: root.isLocked
                label: Tr.t("Screen Time Settings Locked")
                reading: Tr.t("Enter your Screen Time passcode to modify app limits or disable enforcement")

                RowLayout {
                    spacing: 8

                    Rectangle {
                        Layout.preferredWidth: 190
                        Layout.preferredHeight: 30
                        radius: Theme.radiusSmall
                        color: Theme.island
                        border.color: unlockInput.activeFocus ? Theme.accent : Theme.borderIn(QsWindow.window)
                        border.width: 1

                        TextInput {
                            id: unlockInput
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            verticalAlignment: TextInput.AlignVCenter
                            echoMode: TextInput.Password
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.text
                            text: root.unlockPin
                            onTextEdited: {
                                root.unlockPin = text
                                root.localError = ""
                            }
                            onAccepted: unlockAction.click()

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: unlockInput.text === ""
                                text: Tr.t("Screen Time passcode…")
                                font: unlockInput.font
                                color: Theme.textMuted
                            }
                        }
                    }

                    PillButton {
                        id: unlockAction
                        text: Tr.t("Unlock")
                        icon: "󰌿"
                        active: true
                        function click(): void {
                            ScreenTimeService.unlockGuardSettings(root.unlockPin, ok => {
                                if (ok) {
                                    root.unlockPin = ""
                                    root.localStatus = Tr.t("Screen Time controls unlocked")
                                }
                            })
                        }
                        onClicked: click()
                    }

                    PillButton {
                        text: Tr.t("Admin Reset")
                        icon: "󰑐"
                        onClicked: ScreenTimeService.resetPasscodeAdmin(ok => {
                            if (ok) root.localStatus = Tr.t("Screen Time passcode reset")
                        })
                    }
                }
            }

            // First-time passcode creation or Change Passcode when unlocked
            SettingRow {
                visible: !ScreenTimeService.hasPasscode
                label: Tr.t("No Screen Time Passcode Set")
                reading: Tr.t("Set a separate passcode before enabling app limits so restrictions stay locked")
            }

            SettingRow {
                visible: ScreenTimeService.hasPasscode && ScreenTimeService.guardUnlocked
                label: Tr.t("Current Passcode")
                reading: Tr.t("Required only when changing to a new passcode")

                Rectangle {
                    Layout.preferredWidth: 220
                    Layout.preferredHeight: 30
                    radius: Theme.radiusSmall
                    color: Theme.island
                    border.color: oldPinInput.activeFocus ? Theme.accent : Theme.borderIn(QsWindow.window)
                    border.width: 1

                    TextInput {
                        id: oldPinInput
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        verticalAlignment: TextInput.AlignVCenter
                        echoMode: TextInput.Password
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.text
                        text: root.currentPin
                        onTextEdited: root.currentPin = text
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: oldPinInput.text === ""
                            text: Tr.t("Current passcode…")
                            font: oldPinInput.font
                            color: Theme.textMuted
                        }
                    }
                }
            }

            SettingRow {
                visible: !root.isLocked
                label: ScreenTimeService.hasPasscode ? Tr.t("Change Screen Time Passcode") : Tr.t("Set Screen Time Passcode")
                reading: Tr.t("Minimum 4 characters · independent from your user password")

                RowLayout {
                    spacing: 8

                    Rectangle {
                        Layout.preferredWidth: 145
                        Layout.preferredHeight: 30
                        radius: Theme.radiusSmall
                        color: Theme.island
                        border.color: newPinInput.activeFocus ? Theme.accent : Theme.borderIn(QsWindow.window)
                        border.width: 1
                        TextInput {
                            id: newPinInput
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            verticalAlignment: TextInput.AlignVCenter
                            echoMode: TextInput.Password
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.text
                            text: root.newPin
                            onTextEdited: root.newPin = text
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: newPinInput.text === ""
                                text: Tr.t("New passcode…")
                                font: newPinInput.font
                                color: Theme.textMuted
                            }
                        }
                    }

                    Rectangle {
                        Layout.preferredWidth: 145
                        Layout.preferredHeight: 30
                        radius: Theme.radiusSmall
                        color: Theme.island
                        border.color: confPinInput.activeFocus ? Theme.accent : Theme.borderIn(QsWindow.window)
                        border.width: 1
                        TextInput {
                            id: confPinInput
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            verticalAlignment: TextInput.AlignVCenter
                            echoMode: TextInput.Password
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.text
                            text: root.confirmPin
                            onTextEdited: root.confirmPin = text
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: confPinInput.text === ""
                                text: Tr.t("Confirm…")
                                font: confPinInput.font
                                color: Theme.textMuted
                            }
                        }
                    }

                    PillButton {
                        text: Tr.t("Save Passcode")
                        icon: "󰆓"
                        active: true
                        onClicked: {
                            root.localError = ""
                            if (root.newPin.length < 4) {
                                root.localError = Tr.t("Passcode must be at least 4 characters")
                                return
                            }
                            if (root.newPin !== root.confirmPin) {
                                root.localError = Tr.t("Passcodes do not match")
                                return
                            }
                            const oldP = ScreenTimeService.hasPasscode
                                ? (root.currentPin || ScreenTimeService.guardPinSession) : ""
                            ScreenTimeService.setPasscode(root.newPin, oldP, ok => {
                                if (ok) {
                                    root.newPin = ""
                                    root.confirmPin = ""
                                    root.currentPin = ""
                                    root.localStatus = Tr.t("Screen Time passcode saved")
                                }
                            })
                        }
                    }

                    PillButton {
                        visible: ScreenTimeService.hasPasscode && ScreenTimeService.guardUnlocked
                        text: Tr.t("Lock Now")
                        icon: "󰌾"
                        onClicked: ScreenTimeService.lockGuardSettings()
                    }
                }
            }
        }

        // Master Enforcement + App Disabler Table
        SettingGroup {
            title: Tr.t("App Disabler & Daily Time Limits")
            note: Tr.t("Disabled apps are blocked at launch and automatically closed if active until unlocked with the Screen Time passcode.")

            SettingRow {
                locked: root.isLocked || !ScreenTimeService.hasPasscode
                reason: !ScreenTimeService.hasPasscode ? Tr.t("Set a Screen Time passcode above first") : Tr.t("Unlock Screen Time Settings above")
                label: Tr.t("Enforce App Limits & Disabler")
                reading: ScreenTimeService.guardEnabled
                    ? Tr.t("Active — blocking disabled and over-limit apps")
                    : Tr.t("Inactive")

                ToggleSwitch {
                    checked: ScreenTimeService.guardEnabled
                    onToggled: checked => ScreenTimeService.setGuardEnabled(checked)
                }
            }

            SettingField {
                label: Tr.t("Filter Applications")
                reading: `${root.appsList.length} ${Tr.t("applications")}`
                placeholder: Tr.t("Search app name or class…")
                value: root.appFilter
                onEdited: value => root.appFilter = value
            }

            Repeater {
                model: root.appsList

                SettingRow {
                    required property var modelData
                    readonly property var rule: ScreenTimeService.ruleFor(modelData.id)
                    readonly property bool isDisabled: rule ? !!rule.disabled : false
                    readonly property int limitMin: rule ? Number(rule.dailyLimitMinutes || 0) : 0
                    readonly property int usedSec: rule ? ScreenTimeService.effectiveUsedSeconds(rule) : 0

                    locked: root.isLocked || !ScreenTimeService.hasPasscode
                    label: modelData.name
                    reading: {
                        const parts = []
                        if (isDisabled) parts.push(Tr.t("Disabled"))
                        else if (limitMin > 0) parts.push(`${Tr.t("Limit")}: ${limitMin}m`)
                        else parts.push(Tr.t("No limit"))
                        if (usedSec > 0)
                            parts.push(`${Tr.t("Used today")}: ${ScreenTimeService.duration(usedSec)}`)
                        return parts.join(" · ")
                    }

                    RowLayout {
                        spacing: 8

                        SegmentedControl {
                            options: [
                                { id: "0",   label: Tr.t("Unlimited") },
                                { id: "15",  label: "15m" },
                                { id: "30",  label: "30m" },
                                { id: "60",  label: "1h" },
                                { id: "120", label: "2h" }
                            ]
                            current: isDisabled ? "" : String(limitMin)
                            onSelected: id => {
                                const min = Number(id)
                                if (min === 0 && !isDisabled)
                                    ScreenTimeService.removeAppRule(modelData.id)
                                else
                                    ScreenTimeService.setAppRule(
                                        modelData.id, modelData.name,
                                        modelData.wmclass || "", modelData.icon || "",
                                        false, min
                                    )
                            }
                        }

                        PillButton {
                            text: isDisabled ? Tr.t("Disabled") : Tr.t("Disable")
                            icon: isDisabled ? "󰜺" : "󰅙"
                            active: isDisabled
                            onClicked: {
                                const nextDis = !isDisabled
                                if (!nextDis && limitMin === 0)
                                    ScreenTimeService.removeAppRule(modelData.id)
                                else
                                    ScreenTimeService.setAppRule(
                                        modelData.id, modelData.name,
                                        modelData.wmclass || "", modelData.icon || "",
                                        nextDis, limitMin
                                    )
                            }
                        }
                    }
                }
            }
        }
    }
}
