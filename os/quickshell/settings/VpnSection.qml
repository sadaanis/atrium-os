// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   V P N   S E C T I O N                                                  │
// │   virtual private networks · wireguard & openvpn management              │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

import "../theme"
import "../services"
import "../components"

SettingsSection {
    id: root

    property string tab: ""
    property string importFilePath: ""

    // ── 1. STATUS & CONTROLS ────────────────────────────────────────────────
    SettingGroup {
        title: Tr.t("VPN Status")
        note: Tr.t("Encrypted tunnels and WireGuard or OpenVPN network connections.")

        Item {
            Layout.fillWidth: true
            implicitHeight: 64

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                spacing: 14

                Text {
                    text: VpnService.hasActive ? "󰞀" : "󰦞"
                    font.family: Theme.fontMono
                    font.pixelSize: 24
                    color: VpnService.hasActive ? Theme.indicatorGood : Theme.textMuted
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        text: VpnService.hasActive
                            ? `${Tr.t("Connected to")} ${VpnService.activeName}`
                            : Tr.t("VPN Disconnected")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeMedium
                        font.weight: Font.DemiBold
                        color: Theme.text
                    }

                    Text {
                        text: VpnService.hasActive
                            ? Tr.t("All internet traffic is securely routed through this tunnel.")
                            : Tr.t("Internet traffic is routed directly through your normal connection.")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.textMuted
                    }
                }

                RowLayout {
                    spacing: 8
                    Layout.alignment: Qt.AlignVCenter

                    PillButton {
                        text: Tr.t("New Connection")
                        onClicked: VpnService.openEditor()
                    }

                    IconButton {
                        icon: "󰑐"
                        iconSize: 15
                        onClicked: VpnService.refresh()
                    }
                }
            }
        }
    }

    // ── 2. IMPORT CONFIGURATION ─────────────────────────────────────────────
    SettingGroup {
        title: Tr.t("Import Configuration")
        note: Tr.t("Add an existing WireGuard (.conf) or OpenVPN (.ovpn) profile.")

        Item {
            Layout.fillWidth: true
            implicitHeight: 56

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                spacing: 12

                Text {
                    text: "󰛔"
                    font.family: Theme.fontMono
                    font.pixelSize: 18
                    color: Theme.accent
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 34
                    radius: Theme.radiusSmall
                    color: Theme.cardElevatedIn(QsWindow.window)
                    border.color: importInput.activeFocus ? Theme.accent : Theme.cardBorderIn(QsWindow.window)
                    border.width: 1

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10

                        TextInput {
                            id: importInput
                            Layout.fillWidth: true
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.fontSizeRegular
                            color: Theme.text
                            selectByMouse: true
                            selectionColor: Theme.accent
                            clip: true

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: importInput.text === ""
                                text: Tr.t("Absolute path to .conf or .ovpn profile...")
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeRegular
                                color: Theme.textMuted
                            }
                        }
                    }
                }

                PillButton {
                    text: Tr.t("Import")
                    enabled: importInput.text.trim() !== ""
                    onClicked: {
                        if (importInput.text.trim() !== "") {
                            VpnService.importConfig(importInput.text.trim())
                            importInput.text = ""
                        }
                    }
                }
            }
        }
    }

    // ── 3. CONFIGURED CONNECTIONS ───────────────────────────────────────────
    SettingGroup {
        title: Tr.t("Configured Connections")
        note: Tr.t("WireGuard and VPN tunnels saved on this computer.")

        // Empty state
        Item {
            visible: VpnService.vpns.length === 0
            Layout.fillWidth: true
            implicitHeight: 90

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 6

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: "󰞀"
                    font.family: Theme.fontMono
                    font.pixelSize: 28
                    color: Theme.textMuted
                    opacity: 0.5
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: Tr.t("No VPN profiles found")
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeMedium
                    font.weight: Font.DemiBold
                    color: Theme.textMuted
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: Tr.t("Click 'New Connection' or import a config file above.")
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.textMuted
                }
            }
        }

        // List of VPNs
        Repeater {
            model: VpnService.vpns

            Item {
                id: vpnRow
                required property var modelData

                Layout.fillWidth: true
                implicitHeight: 56

                SettingDivider {}

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 12

                    Text {
                        Layout.preferredWidth: 24
                        Layout.alignment: Qt.AlignVCenter
                        horizontalAlignment: Text.AlignHCenter
                        text: vpnRow.modelData.type === "wireguard" ? "󰒄" : "󰞀"
                        font.family: Theme.fontMono
                        font.pixelSize: 18
                        color: vpnRow.modelData.active ? Theme.accent : Theme.textMuted
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 2

                        Text {
                            Layout.fillWidth: true
                            text: vpnRow.modelData.name
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeMedium
                            font.weight: Font.DemiBold
                            color: Theme.text
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            text: vpnRow.modelData.active
                                ? `${Tr.t("Connected")} · ${vpnRow.modelData.type.toUpperCase()}`
                                : `${Tr.t("Disconnected")} · ${vpnRow.modelData.type.toUpperCase()}`
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            color: vpnRow.modelData.active ? Theme.indicatorGood : Theme.textMuted
                            elide: Text.ElideRight
                        }
                    }

                    RowLayout {
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 8

                        PillButton {
                            implicitWidth: 116
                            text: vpnRow.modelData.active ? Tr.t("Disconnect") : Tr.t("Connect")
                            onClicked: {
                                if (vpnRow.modelData.active) {
                                    VpnService.disconnectVpn(vpnRow.modelData.name)
                                } else {
                                    VpnService.connectVpn(vpnRow.modelData.name)
                                }
                            }
                        }

                        IconButton {
                            icon: "󰆴"
                            iconSize: 15
                            iconColor: Theme.red
                            onClicked: VpnService.deleteVpn(vpnRow.modelData.name)
                        }
                    }
                }
            }
        }
    }

    // ── 4. ADVANCED MANAGEMENT ──────────────────────────────────────────────
    SettingGroup {
        title: Tr.t("Advanced")
        note: Tr.t("System network connection editor for certificates, routes and DNS overrides.")

        SettingRow {
            label: Tr.t("Connection Editor")
            reading: Tr.t("Open NetworkManager GUI")

            PillButton {
                text: Tr.t("Open Editor")
                onClicked: VpnService.openEditor()
            }
        }
    }
}
