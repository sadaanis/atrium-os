// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   B L U E T O O T H   S E C T I O N                                      │
// │   bluetooth adapter, paired headsets, controllers & discovery            │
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

    property string tab: ""

    Component.onCompleted: {
        if (BluetoothService.enabled)
            BluetoothService.setDiscovering(true)
    }
    Component.onDestruction: BluetoothService.setDiscovering(false)

    // ── 1. ADAPTER & DISCOVERY ───────────────────────────────────────────────

    SettingGroup {
        title: Tr.t("Bluetooth Adapter")
        note: Tr.t("Turn Bluetooth on or off, and manage device discovery and pairing.")

        SettingRow {
            label: Tr.t("Bluetooth Radio")
            reading: BluetoothService.enabled ? Tr.t("Enabled") : Tr.t("Disabled")
            alarm: !BluetoothService.enabled && !BluetoothService.adapterPresent

            ToggleSwitch {
                checked: BluetoothService.enabled
                enabled: true
                onToggled: BluetoothService.toggle()
            }
        }

        SettingRow {
            visible: BluetoothService.enabled
            label: Tr.t("Discovery Mode")
            reading: BluetoothService.discovering ? Tr.t("Actively scanning for nearby devices…") : Tr.t("Idle")

            RowLayout {
                spacing: 8

                PillButton {
                    text: BluetoothService.discovering ? Tr.t("Stop Scan") : Tr.t("Scan for Devices")
                    icon: "󰑐"
                    implicitWidth: 140
                    implicitHeight: 30
                    active: BluetoothService.discovering
                    onClicked: BluetoothService.setDiscovering(!BluetoothService.discovering)
                }

                ToggleSwitch {
                    checked: BluetoothService.discovering
                    onToggled: checked => BluetoothService.setDiscovering(checked)
                }
            }
        }
    }

    // ── ACTIVE PAIRING BANNER ────────────────────────────────────────────────

    Rectangle {
        visible: BluetoothService.pairingAddress !== ""
        Layout.fillWidth: true
        implicitHeight: 46
        radius: Theme.radiusMedium
        color: Qt.alpha(Theme.accent, 0.15)
        border.width: 1
        border.color: Qt.alpha(Theme.accent, 0.4)

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            spacing: 12

            Text {
                text: "󰂯"
                font.family: Theme.fontMono
                font.pixelSize: Theme.fontSizeLarge
                color: Theme.accent
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1

                Text {
                    text: Tr.t("Pairing with peripheral…")
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Font.DemiBold
                    color: Theme.text
                }

                Text {
                    text: BluetoothService.pairingAddress
                    font.family: Theme.fontMono
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.accent
                }
            }

            PillButton {
                text: Tr.t("Cancel")
                icon: "󰅖"
                implicitWidth: 84
                implicitHeight: 28
                onClicked: BluetoothService.cancelPairing()
            }
        }
    }

    // ── ERROR BANNER ─────────────────────────────────────────────────────────

    Rectangle {
        visible: BluetoothService.lastError !== ""
        Layout.fillWidth: true
        implicitHeight: 44
        radius: Theme.radiusMedium
        color: Qt.alpha(Theme.red, 0.15)
        border.width: 1
        border.color: Qt.alpha(Theme.red, 0.4)

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            spacing: 10

            Text {
                text: "󰅚"
                font.family: Theme.fontMono
                font.pixelSize: Theme.fontSizeLarge
                color: Theme.red
            }

            Text {
                Layout.fillWidth: true
                text: BluetoothService.lastError
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.text
                elide: Text.ElideRight
            }

            IconButton {
                icon: "󰅖"
                iconSize: 12
                iconColor: Theme.textMuted
                onClicked: BluetoothService.lastError = ""
            }
        }
    }



    // ── 2. CONNECTED DEVICES ─────────────────────────────────────────────────

    SettingGroup {
        title: Tr.t("Connected Devices")
        visible: BluetoothService.enabled && BluetoothService.connectedDevices.length > 0
        note: Tr.t("Wireless peripherals actively communicating with this computer.")

        Repeater {
            model: BluetoothService.connectedDevices

            Item {
                id: devRow
                required property var modelData

                Layout.fillWidth: true
                implicitHeight: 56

                SettingDivider {}

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 12

                    Text {
                        Layout.preferredWidth: 24
                        Layout.alignment: Qt.AlignVCenter
                        horizontalAlignment: Text.AlignHCenter
                        text: BluetoothService.deviceIcon(devRow.modelData)
                        font.family: Theme.fontMono
                        font.pixelSize: 18
                        color: Theme.accent
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 2

                        Text {
                            Layout.fillWidth: true
                            text: devRow.modelData.name || devRow.modelData.deviceName || devRow.modelData.address || Tr.t("Unknown Device")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeMedium
                            font.weight: Font.DemiBold
                            color: Theme.text
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            text: `${Tr.t("Connected")} · ${devRow.modelData.address || ""}`
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.indicatorGood
                            elide: Text.ElideRight
                        }
                    }

                    // Uniform Action Column: Slot 1 (116px), Slot 2 (32px), Slot 3 (32px) = 196px
                    RowLayout {
                        Layout.preferredWidth: 196
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 8

                        Item {
                            Layout.preferredWidth: 116
                            Layout.preferredHeight: 30
                            Layout.alignment: Qt.AlignVCenter

                            PillButton {
                                anchors.fill: parent
                                text: Tr.t("Disconnect")
                                active: true
                                onClicked: BluetoothService.disconnectDevice(devRow.modelData)
                            }
                        }

                        Item {
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 30
                        }

                        Item {
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 30
                            Layout.alignment: Qt.AlignVCenter

                            IconButton {
                                anchors.fill: parent
                                icon: "󰩹"
                                iconSize: 14
                                iconColor: Theme.red
                                onClicked: BluetoothService.forgetDevice(devRow.modelData)
                            }
                        }
                    }
                }
            }
        }
    }

    // ── 3. PAIRED & AVAILABLE DEVICES ────────────────────────────────────────

    SettingGroup {
        title: Tr.t("Paired & Available Devices")
        visible: BluetoothService.enabled
        note: Tr.t("Previously paired accessories and newly discovered Bluetooth peripherals.")

        Repeater {
            model: BluetoothService.devices.filter(d => !d.connected)

            Item {
                id: pairRow
                required property var modelData

                readonly property bool isPairedDevice: pairRow.modelData.paired === true || pairRow.modelData.trusted === true || BluetoothService.isDevicePaired(pairRow.modelData)

                Layout.fillWidth: true
                implicitHeight: 56

                SettingDivider {}

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 12

                    Text {
                        Layout.preferredWidth: 24
                        Layout.alignment: Qt.AlignVCenter
                        horizontalAlignment: Text.AlignHCenter
                        text: BluetoothService.deviceIcon(pairRow.modelData)
                        font.family: Theme.fontMono
                        font.pixelSize: 18
                        color: pairRow.isPairedDevice ? Theme.accent : Theme.textMuted
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 2

                        Text {
                            Layout.fillWidth: true
                            text: pairRow.modelData.name || pairRow.modelData.deviceName || pairRow.modelData.address || Tr.t("Unknown Device")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeMedium
                            color: Theme.text
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            text: pairRow.isPairedDevice ? `${Tr.t("Paired")} · ${pairRow.modelData.address || ""}` : (pairRow.modelData.address || "")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.textMuted
                            elide: Text.ElideRight
                        }
                    }

                    // Uniform Action Column
                    RowLayout {
                        id: pairActionRow
                        Layout.preferredWidth: pairActionRow.isThisPairing ? 190 : 160
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 8

                        readonly property bool isThisPairing: (BluetoothService.pairingAddress !== "" && BluetoothService.pairingAddress.toUpperCase() === (pairRow.modelData.address ?? "").toUpperCase()) || (pairRow.modelData.pairing === true)

                        PillButton {
                            id: actionBtn
                            Layout.preferredWidth: 88
                            Layout.preferredHeight: 30
                            Layout.alignment: Qt.AlignVCenter

                            text: {
                                if (pairActionRow.isThisPairing) return Tr.t("Pairing…")
                                if (pairRow.isPairedDevice) return Tr.t("Connect")
                                return Tr.t("Pair")
                            }
                            enabled: true
                            active: pairActionRow.isThisPairing || pairRow.isPairedDevice

                            onClicked: {
                                if (pairActionRow.isThisPairing) {
                                    BluetoothService.cancelPairing()
                                } else if (pairRow.isPairedDevice) {
                                    BluetoothService.connectDevice(pairRow.modelData)
                                } else {
                                    BluetoothService.pairDevice(pairRow.modelData)
                                }
                            }
                        }

                        PillButton {
                            visible: pairActionRow.isThisPairing
                            Layout.preferredWidth: 84
                            Layout.preferredHeight: 30
                            Layout.alignment: Qt.AlignVCenter
                            text: Tr.t("Cancel")
                            icon: "󰅖"
                            active: true
                            onClicked: BluetoothService.cancelPairing()
                        }

                        Item {
                            visible: !pairActionRow.isThisPairing
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 30
                        }

                        Item {
                            visible: !pairActionRow.isThisPairing
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 30
                            Layout.alignment: Qt.AlignVCenter

                            IconButton {
                                anchors.fill: parent
                                visible: pairRow.isPairedDevice || (!pairRow.modelData.connected && (pairRow.modelData.name || "").length > 0)
                                icon: "󰩹"
                                iconSize: 14
                                iconColor: Theme.red
                                onClicked: BluetoothService.forgetDevice(pairRow.modelData)
                            }
                        }
                    }
                }
            }
        }

        Item {
            visible: BluetoothService.devices.filter(d => !d.connected).length === 0
            Layout.fillWidth: true
            implicitHeight: 44

            Text {
                anchors.centerIn: parent
                text: BluetoothService.discovering ? Tr.t("Searching for nearby devices…") : Tr.t("No other devices found")
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.textMuted
            }
        }
    }

    // ── 4. OTHER DETECTED SIGNALS & BEACONS ───────────────────────────────────

    SettingGroup {
        title: Tr.t("Other Nearby Signals")
        visible: BluetoothService.enabled && BluetoothService.unnamedCount > 0
        note: Tr.t("Unidentified Bluetooth accessories or BLE beacons detected nearby.")

        Repeater {
            model: BluetoothService.unnamedDevices.slice(0, 10)

            Item {
                id: unRow
                required property var modelData

                Layout.fillWidth: true
                implicitHeight: 52

                SettingDivider {}

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 12

                    Text {
                        Layout.preferredWidth: 24
                        Layout.alignment: Qt.AlignVCenter
                        horizontalAlignment: Text.AlignHCenter
                        text: "󰂯"
                        font.family: Theme.fontMono
                        font.pixelSize: 18
                        color: Theme.textMuted
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 2

                        Text {
                            Layout.fillWidth: true
                            text: unRow.modelData.address || Tr.t("Wireless Device")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeMedium
                            color: Theme.text
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            text: Tr.t("Signal beacon · Tap Pair to identify and connect")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.textMuted
                            elide: Text.ElideRight
                        }
                    }

                    RowLayout {
                        id: unActionRow
                        Layout.preferredWidth: unActionRow.isThisPairing ? 190 : 168
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 8

                        readonly property bool isThisPairing: (BluetoothService.pairingAddress !== "" && BluetoothService.pairingAddress.toUpperCase() === (unRow.modelData.address ?? "").toUpperCase()) || (unRow.modelData.pairing === true)

                        PillButton {
                            id: unActionBtn
                            Layout.preferredWidth: 88
                            Layout.preferredHeight: 30
                            Layout.alignment: Qt.AlignVCenter

                            text: unActionRow.isThisPairing ? Tr.t("Pairing…") : Tr.t("Pair")
                            enabled: true
                            active: unActionRow.isThisPairing

                            onClicked: {
                                if (unActionRow.isThisPairing) {
                                    BluetoothService.cancelPairing()
                                } else {
                                    BluetoothService.pairDevice(unRow.modelData)
                                }
                            }
                        }

                        PillButton {
                            visible: unActionRow.isThisPairing
                            Layout.preferredWidth: 84
                            Layout.preferredHeight: 30
                            Layout.alignment: Qt.AlignVCenter
                            text: Tr.t("Cancel")
                            icon: "󰅖"
                            active: true
                            onClicked: BluetoothService.cancelPairing()
                        }

                        Item {
                            visible: !unActionRow.isThisPairing
                            Layout.preferredWidth: 72
                            Layout.preferredHeight: 30
                        }
                    }
                }
            }
        }
    }
}
