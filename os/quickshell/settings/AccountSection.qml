// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   A C C O U N T   S E C T I O N                                          │
// │   user profile, avatar, full name and face unlock enrollment             │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Layouts
import QtQuick.Dialogs
import Quickshell

import "../theme"
import "../services"
import "../components"

SettingsSection {
    id: root

    property string tab: ""

    signal goTo(string section, string tab)

    SettingGroup {
        title: Tr.t("User Profile")
        note: Tr.t("Your account identity across Atrium OS, the top bar, lock screen and login manager.")
        hint: Tr.t("Click the picture or drop an image file to update your avatar.")

        Item {
            Layout.fillWidth: true
            implicitHeight: 76

            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: Theme.radiusMedium
                color: Theme.islandSurfaceHover
                border.color: Theme.accent
                border.width: 1
                visible: drop.containsDrag
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 14
                spacing: 16

                Item {
                    Layout.preferredWidth: 52
                    Layout.preferredHeight: 52
                    Layout.alignment: Qt.AlignVCenter

                    Avatar {
                        anchors.fill: parent
                        source: AccountService.avatar
                        initials: AccountService.initials
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: Theme.scrim
                        opacity: faceMouse.containsMouse ? 1 : 0

                        Behavior on opacity {
                            NumberAnimation { duration: Theme.durationFast }
                        }

                        Text {
                            anchors.centerIn: parent
                            text: "󰄄"
                            font.family: Theme.fontMono
                            font.pixelSize: 18
                            color: Theme.scrimText
                        }
                    }

                    MouseArea {
                        id: faceMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: picker.open()
                    }
                }

                SettingLabel {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    label: Tr.t("Profile Picture")
                    reading: {
                        if (AccountService.busy === "picture")
                            return Tr.t("Saving avatar…")
                        if (AccountService.avatar === "")
                            return Tr.t("Click to upload, or drop an image")
                        return Tr.t("Active avatar")
                    }
                }

                PillButton {
                    Layout.alignment: Qt.AlignVCenter
                    text: Tr.t("Clear")
                    icon: "󰜉"
                    implicitWidth: 88
                    implicitHeight: 30
                    visible: SettingsService.userAvatar !== ""
                        || (AccountService.shared && AccountService.systemAvatar !== "")
                    enabled: AccountService.busy === ""
                    onClicked: AccountService.clearPicture()
                }
            }

            DropArea {
                id: drop
                anchors.fill: parent
                onDropped: event => {
                    if (event.urls.length === 0)
                        return
                    const url = String(event.urls[0])
                    AccountService.setPicture(url.startsWith("file://") ? url.slice(7) : url)
                }
            }
        }

        SettingField {
            label: Tr.t("Display Name")
            placeholder: AccountService.user
            value: AccountService.busy === "name" || AccountService.namePause.running
                ? AccountService.pendingName
                : SettingsService.userName !== "" || !AccountService.accounts
                ? SettingsService.userName : AccountService.fullName
            onEdited: text => AccountService.setName(text)
        }

        SettingRow {
            label: Tr.t("Username (System Login)")
            reading: AccountService.user
        }
    }

    SettingGroup {
        title: Tr.t("Authentication & Security")

        SettingRow {
            label: Tr.t("Face Unlock (Howdy)")
            reading: FaceService.available ? (FaceService.enrolled ? Tr.t("Enrolled & Ready") : Tr.t("No face enrolled")) : Tr.t("No IR camera detected")
        }

        SettingRow {
            label: Tr.t("Lock Screen Configuration")
            reading: Tr.t("Customize lock clocks, idle suspension, and wallpaper blur")

            PillButton {
                text: Tr.t("Configure")
                icon: "󰌾"
                implicitWidth: 104
                implicitHeight: 30
                onClicked: root.goTo("users", "lock")
            }
        }
    }

    FileDialog {
        id: picker
        title: Tr.t("Choose Profile Picture")
        nameFilters: ["Images (*.png *.jpg *.jpeg *.webp *.bmp)"]
        onAccepted: {
            const url = String(picker.selectedFile)
            AccountService.setPicture(url.startsWith("file://") ? url.slice(7) : url)
        }
    }
}
