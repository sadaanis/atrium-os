// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   N E T W O R K   S E C T I O N                                          │
// │   wi-fi, in-range networks, saved profiles, and built-in advanced editor │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell

import "../theme"
import "../services"
import "../components"

SettingsSection {
    id: root

    property string tab: ""
    property string currentView: "list" // "list" | "details"
    property var activeInspectNetwork: null

    // In-place joining state
    property string joiningSsid: ""
    property string enteredPassword: ""
    property bool showPassword: false

    // Built-in Editor state
    property bool editorAutoConnect: true
    property string editorPsk: ""
    property bool editorShowPsk: false
    property string editorIpv4Method: "auto" // "auto" | "manual"
    property string editorIpAddress: ""
    property string editorSubnet: "24"
    property string editorGateway: ""
    property string editorDns: ""
    property string editorIpv6Method: "auto" // "auto" | "disabled"
    property string saveStatus: ""

    // Filtered lists
    readonly property string activeSsid: NetworkService.wifiConnected ? NetworkService.connectionName : ""

    // 1. In-range saved networks (excluding active)
    readonly property var savedInRangeList: {
        const list = NetworkService.savedNetworks || []
        return list.filter(item => item.type === "wifi" && item.in_range && item.name !== root.activeSsid)
    }

    // 2. In-range unsaved available networks (excluding active and saved)
    readonly property var availableUnsavedList: {
        const list = NetworkService.networks || []
        return list.filter(item => !item.saved && !item.known && item.ssid !== root.activeSsid)
    }

    // 3. Out-of-range saved networks
    readonly property var savedOutOfRangeList: {
        const list = NetworkService.savedNetworks || []
        return list.filter(item => item.type === "wifi" && !item.in_range && item.name !== root.activeSsid)
    }

    readonly property var details: NetworkService.technicalDetails || ({})
    readonly property var profile: NetworkService.inspectProfile || ({})

    Component.onCompleted: {
        NetworkService.refresh()
        NetworkService.scan(false)
        NetworkService.fetchDetails()
    }

    function openDetails(networkData): void {
        root.activeInspectNetwork = networkData
        const name = networkData.name || networkData.ssid || ""
        NetworkService.fetchDetails(name)
        NetworkService.fetchProfile(name)

        // Initialize editor state from profile/networkData
        root.saveStatus = ""
        root.editorAutoConnect = networkData.autoconnect ?? true
        root.editorPsk = ""
        root.editorShowPsk = false
        root.editorIpv4Method = "auto"
        root.editorIpAddress = ""
        root.editorSubnet = "24"
        root.editorGateway = ""
        root.editorDns = ""
        root.editorIpv6Method = "auto"

        root.currentView = "details"
    }

    function openEthernetDetails(): void {
        const devName = NetworkService.wiredDevice ? NetworkService.wiredDevice.name : "eth0"
        root.activeInspectNetwork = {
            name: "Ethernet (" + devName + ")",
            ssid: devName,
            type: "ethernet",
            active: NetworkService.wiredConnected
        }
        NetworkService.fetchDetails(devName)
        NetworkService.fetchProfile(devName)
        root.saveStatus = ""
        root.currentView = "details"
    }

    // Watch profile load and populate editor fields
    Connections {
        target: NetworkService
        function onInspectProfileChanged() {
            if (root.currentView !== "details" || !NetworkService.inspectProfile) return
            const prof = NetworkService.inspectProfile
            root.editorAutoConnect = prof.autoconnect ?? true
            root.editorPsk = prof.psk || ""
            root.editorIpv4Method = prof.ipv4_method || "auto"
            const fullIp = prof.ipv4_addresses || ""
            if (fullIp.indexOf("/") !== -1) {
                const parts = fullIp.split("/")
                root.editorIpAddress = parts[0]
                root.editorSubnet = parts[1]
            } else {
                root.editorIpAddress = fullIp
                root.editorSubnet = "24"
            }
            root.editorGateway = prof.ipv4_gateway || ""
            root.editorDns = prof.ipv4_dns || ""
            root.editorIpv6Method = prof.ipv6_method || "auto"
        }
    }

    // ═════════════════════════════════════════════════════════════════════════
    // VIEW 1: NETWORKS MAIN LIST
    // ═════════════════════════════════════════════════════════════════════════

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 20
        visible: root.currentView === "list"

        // ── 1. WI-FI HARDWARE & SCANNING ─────────────────────────────────────

        SettingGroup {
            title: Tr.t("Wi-Fi")
            note: Tr.t("Control the Wi-Fi radio and scan for nearby networks.")

            SettingRow {
                label: Tr.t("Wi-Fi Radio")
                reading: NetworkService.wifiEnabled ? Tr.t("Enabled") : Tr.t("Disabled")

                ToggleSwitch {
                    checked: NetworkService.wifiEnabled
                    onToggled: NetworkService.toggleWifi()
                }
            }

            SettingRow {
                label: Tr.t("Airplane Mode")
                reading: ControlsService.airborne ? Tr.t("Radios Off") : Tr.t("Disabled")

                ToggleSwitch {
                    checked: ControlsService.airborne
                    onToggled: ControlsService.toggleAirplane()
                }
            }

            SettingRow {
                visible: NetworkService.wifiEnabled
                label: Tr.t("Wireless Scan")
                reading: NetworkService.scanning ? Tr.t("Sweeping channels for networks…") : `${NetworkService.networks.length} ${Tr.t("networks found in range")}`

                PillButton {
                    text: NetworkService.scanning ? Tr.t("Scanning…") : Tr.t("Rescan")
                    icon: "󰑐"
                    implicitWidth: 96
                    implicitHeight: 30
                    enabled: !NetworkService.scanning
                    onClicked: NetworkService.scan(true)
                }
            }
        }

        // ── 2. CURRENT ACTIVE WI-FI CONNECTION ───────────────────────────────

        SettingGroup {
            visible: NetworkService.wifiEnabled && NetworkService.wifiConnected
            title: Tr.t("Connected Network")
            note: Tr.t("Currently active Wi-Fi connection carrying traffic.")

            Item {
                Layout.fillWidth: true
                implicitHeight: 60

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 12

                    Text {
                        Layout.preferredWidth: 22
                        Layout.alignment: Qt.AlignVCenter
                        horizontalAlignment: Text.AlignHCenter
                        text: NetworkService.strengthIcon(Math.round(NetworkService.strength * 100))
                        font.family: Theme.fontMono
                        font.pixelSize: 20
                        color: Theme.accent
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 2

                        Text {
                            Layout.fillWidth: true
                            text: NetworkService.connectionName
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeMedium
                            font.weight: Font.DemiBold
                            color: Theme.text
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            text: {
                                const ip = (root.details && root.details.ip4_addr) ? root.details.ip4_addr : ""
                                const band = (root.details && root.details.band) ? root.details.band : ""
                                const rate = (root.details && root.details.rate) ? root.details.rate : ""
                                const parts = [`${Math.round(NetworkService.strength * 100)}% signal`]
                                if (band) parts.push(band)
                                if (rate) parts.push(rate)
                                if (ip) parts.push(`IP: ${ip}`)
                                return parts.join(" · ")
                            }
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.textMuted
                            elide: Text.ElideRight
                        }
                    }

                    // Uniform Action Column: 116px action, 32px settings, 32px delete spacer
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
                                icon: "󰤮"
                                onClicked: NetworkService.disconnect(NetworkService.connectionName)
                            }
                        }

                        IconButton {
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 28
                            Layout.alignment: Qt.AlignVCenter
                            icon: "󰒓"
                            iconSize: 14
                            onClicked: root.openDetails({
                                name: NetworkService.connectionName,
                                ssid: NetworkService.connectionName,
                                active: true,
                                in_range: true,
                                signal: Math.round(NetworkService.strength * 100)
                            })
                        }

                        Item {
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 28
                            Layout.alignment: Qt.AlignVCenter

                            IconButton {
                                anchors.fill: parent
                                icon: "󰩹"
                                iconSize: 14
                                iconColor: Theme.red
                                onClicked: NetworkService.forget(NetworkService.connectionName)
                            }
                        }
                    }
                }
            }
        }

        // ── 3. AVAILABLE NETWORKS (SAVED IN-RANGE ON TOP, THEN AVAILABLE UNSAVED)

        SettingGroup {
            visible: NetworkService.wifiEnabled
            title: Tr.t("Available Networks")
            note: Tr.t("Nearby wireless networks in range. Saved networks are prioritized at top.")

            Item {
                visible: root.savedInRangeList.length === 0 && root.availableUnsavedList.length === 0
                Layout.fillWidth: true
                implicitHeight: 48

                Text {
                    anchors.centerIn: parent
                    text: NetworkService.scanning ? Tr.t("Scanning for wireless networks…") : Tr.t("No wireless networks in range")
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.textMuted
                }
            }

            // A) Saved Networks IN RANGE (at the top of Available Networks)
            Repeater {
                model: root.savedInRangeList

                Item {
                    id: inRangeSavedRow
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
                            Layout.preferredWidth: 22
                            Layout.alignment: Qt.AlignVCenter
                            horizontalAlignment: Text.AlignHCenter
                            text: NetworkService.strengthIcon(inRangeSavedRow.modelData.signal)
                            font.family: Theme.fontMono
                            font.pixelSize: 17
                            color: Theme.accent
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 2

                            Text {
                                Layout.fillWidth: true
                                text: inRangeSavedRow.modelData.name
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeMedium
                                font.weight: Font.Medium
                                color: Theme.text
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                text: `${Tr.t("Saved · In range")} (${inRangeSavedRow.modelData.signal}%) · ${inRangeSavedRow.modelData.security || "WPA2"}`
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.accent
                                elide: Text.ElideRight
                            }
                        }

                        // Uniform Action Column: Slot 1 (80px), Slot 2 (32px), Slot 3 (32px)
                        RowLayout {
                            Layout.preferredWidth: 160
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 8

                            Item {
                                Layout.preferredWidth: 80
                                Layout.preferredHeight: 28
                                Layout.alignment: Qt.AlignVCenter

                                PillButton {
                                    anchors.fill: parent
                                    text: Tr.t("Connect")
                                    onClicked: NetworkService.connect(inRangeSavedRow.modelData.name)
                                }
                            }

                            IconButton {
                                Layout.preferredWidth: 32
                                Layout.preferredHeight: 28
                                Layout.alignment: Qt.AlignVCenter
                                icon: "󰒓"
                                iconSize: 14
                                onClicked: root.openDetails(inRangeSavedRow.modelData)
                            }

                            Item {
                                Layout.preferredWidth: 32
                                Layout.preferredHeight: 28
                                Layout.alignment: Qt.AlignVCenter

                                IconButton {
                                    anchors.fill: parent
                                    icon: "󰩹"
                                    iconSize: 14
                                    iconColor: Theme.red
                                    onClicked: NetworkService.forget(inRangeSavedRow.modelData.name)
                                }
                            }
                        }
                    }
                }
            }

            // B) Available Unsaved Networks IN RANGE (below in-range saved)
            Repeater {
                model: root.availableUnsavedList

                Item {
                    id: availRow
                    required property var modelData

                    readonly property bool isJoining: root.joiningSsid === availRow.modelData.ssid
                    readonly property bool hasError: isJoining && NetworkService.lastError !== ""

                    Layout.fillWidth: true
                    implicitHeight: isJoining ? (hasError ? 120 : 96) : 52

                    Behavior on implicitHeight {
                        NumberAnimation { duration: Theme.durationFast }
                    }

                    SettingDivider {}

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        spacing: 6

                        // Main Network Row
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 52
                            spacing: 12

                            Text {
                                Layout.preferredWidth: 22
                                Layout.alignment: Qt.AlignVCenter
                                horizontalAlignment: Text.AlignHCenter
                                text: NetworkService.strengthIcon(availRow.modelData.signal ?? 50)
                                font.family: Theme.fontMono
                                font.pixelSize: 17
                                color: Theme.text
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 2

                                Text {
                                    Layout.fillWidth: true
                                    text: availRow.modelData.ssid
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeMedium
                                    color: Theme.text
                                    elide: Text.ElideRight
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: {
                                        const sec = availRow.modelData.security || (availRow.modelData.secure ? "WPA2" : "Open")
                                        const band = availRow.modelData.band || ""
                                        const sig = `${availRow.modelData.signal || 0}%`
                                        return band ? `${sec} · ${band} (${sig})` : `${sec} (${sig})`
                                    }
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.textMuted
                                    elide: Text.ElideRight
                                }
                            }

                            // Uniform Action Column: Slot 1 (80px), Slot 2 (32px), Slot 3 (32px)
                            RowLayout {
                                Layout.preferredWidth: 160
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 8

                                Item {
                                    Layout.preferredWidth: 80
                                    Layout.preferredHeight: 28
                                    Layout.alignment: Qt.AlignVCenter

                                    PillButton {
                                        anchors.fill: parent
                                        text: availRow.isJoining ? Tr.t("Cancel") : Tr.t("Join")
                                        onClicked: {
                                            if (availRow.isJoining) {
                                                root.joiningSsid = ""
                                                root.enteredPassword = ""
                                                NetworkService.lastError = ""
                                            } else if (!availRow.modelData.secure) {
                                                NetworkService.connect(availRow.modelData.ssid)
                                            } else {
                                                root.joiningSsid = availRow.modelData.ssid
                                                root.enteredPassword = ""
                                                root.showPassword = false
                                                NetworkService.lastError = ""
                                            }
                                        }
                                    }
                                }

                                IconButton {
                                    Layout.preferredWidth: 32
                                    Layout.preferredHeight: 28
                                    Layout.alignment: Qt.AlignVCenter
                                    icon: "󰒓"
                                    iconSize: 14
                                    onClicked: root.openDetails(availRow.modelData)
                                }

                                // Placeholder spacer for slot 3 so alignment matches perfectly
                                Item {
                                    Layout.preferredWidth: 32
                                    Layout.preferredHeight: 28
                                }
                            }
                        }

                        // Password Input Row
                        RowLayout {
                            visible: availRow.isJoining
                            Layout.fillWidth: true
                            Layout.preferredHeight: 34
                            Layout.bottomMargin: 4
                            spacing: 8

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 34
                                radius: Theme.radiusSmall
                                color: Theme.surfaceHoverIn(QsWindow.window)
                                border.color: availRow.hasError ? Theme.red : Theme.accent
                                border.width: 1

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 8
                                    spacing: 8

                                    Text {
                                        text: "󰌾"
                                        font.family: Theme.fontMono
                                        font.pixelSize: 13
                                        color: Theme.textMuted
                                        Layout.alignment: Qt.AlignVCenter
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true

                                        TextInput {
                                            id: passInput
                                            anchors.fill: parent
                                            verticalAlignment: TextInput.AlignVCenter
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fontSizeSmall
                                            color: Theme.text
                                            echoMode: root.showPassword ? TextInput.Normal : TextInput.Password
                                            selectByMouse: true
                                            focus: availRow.isJoining
                                            onTextChanged: root.enteredPassword = text
                                            onAccepted: NetworkService.connect(availRow.modelData.ssid, root.enteredPassword)
                                        }

                                        Text {
                                            anchors.fill: parent
                                            verticalAlignment: Text.AlignVCenter
                                            visible: passInput.text === ""
                                            text: Tr.t("Enter Wi-Fi password…")
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fontSizeSmall
                                            color: Theme.textMuted
                                        }
                                    }

                                    Text {
                                        text: root.showPassword ? "󰈈" : "󰈉"
                                        font.family: Theme.fontMono
                                        font.pixelSize: 14
                                        color: eyeMouse.containsMouse ? Theme.accent : Theme.textMuted
                                        Layout.alignment: Qt.AlignVCenter

                                        MouseArea {
                                            id: eyeMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.showPassword = !root.showPassword
                                        }
                                    }
                                }
                            }

                            PillButton {
                                text: Tr.t("Connect")
                                active: true
                                implicitWidth: 80
                                implicitHeight: 34
                                enabled: root.enteredPassword.length > 0
                                onClicked: NetworkService.connect(availRow.modelData.ssid, root.enteredPassword)
                            }

                            PillButton {
                                text: Tr.t("Cancel")
                                implicitWidth: 70
                                implicitHeight: 34
                                onClicked: {
                                    root.joiningSsid = ""
                                    root.enteredPassword = ""
                                    NetworkService.lastError = ""
                                }
                            }
                        }

                        // Error banner
                        RowLayout {
                            visible: availRow.hasError
                            Layout.fillWidth: true
                            Layout.bottomMargin: 6
                            spacing: 6

                            Text {
                                text: "󰅖"
                                font.family: Theme.fontMono
                                font.pixelSize: 12
                                color: Theme.red
                                Layout.alignment: Qt.AlignVCenter
                            }

                            Text {
                                Layout.fillWidth: true
                                text: NetworkService.lastError
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.red
                                wrapMode: Text.Wrap
                                Layout.alignment: Qt.AlignVCenter
                            }
                        }
                    }
                }
            }
        }

        // ── 4. SAVED NETWORKS (OUT OF RANGE ONLY) ────────────────────────────

        SettingGroup {
            visible: NetworkService.wifiEnabled && root.savedOutOfRangeList.length > 0
            title: Tr.t("Saved Networks (Out of Range)")
            note: Tr.t("Previously saved Wi-Fi network profiles currently not detected in range.")

            Repeater {
                model: root.savedOutOfRangeList

                Item {
                    id: outOfRangeRow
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
                            Layout.preferredWidth: 22
                            Layout.alignment: Qt.AlignVCenter
                            horizontalAlignment: Text.AlignHCenter
                            text: "󰌾"
                            font.family: Theme.fontMono
                            font.pixelSize: 17
                            color: Theme.textMuted
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 2

                            Text {
                                Layout.fillWidth: true
                                text: outOfRangeRow.modelData.name
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeMedium
                                color: Theme.text
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                text: Tr.t("Out of range · Saved")
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.textMuted
                                elide: Text.ElideRight
                            }
                        }

                        // Uniform Action Column: Slot 1 (80px), Slot 2 (32px), Slot 3 (32px)
                        RowLayout {
                            Layout.preferredWidth: 160
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 8

                            Item {
                                Layout.preferredWidth: 80
                                Layout.preferredHeight: 28
                                Layout.alignment: Qt.AlignVCenter

                                Rectangle {
                                    anchors.fill: parent
                                    radius: Theme.radiusPill
                                    color: Theme.surfaceHoverIn(QsWindow.window)
                                    border.color: Theme.borderIn(QsWindow.window)
                                    border.width: 1

                                    Text {
                                        anchors.centerIn: parent
                                        text: Tr.t("Offline")
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.textMuted
                                    }
                                }
                            }

                            IconButton {
                                Layout.preferredWidth: 32
                                Layout.preferredHeight: 28
                                Layout.alignment: Qt.AlignVCenter
                                icon: "󰒓"
                                iconSize: 14
                                onClicked: root.openDetails(outOfRangeRow.modelData)
                            }

                            Item {
                                Layout.preferredWidth: 32
                                Layout.preferredHeight: 28
                                Layout.alignment: Qt.AlignVCenter

                                IconButton {
                                    anchors.fill: parent
                                    icon: "󰩹"
                                    iconSize: 14
                                    iconColor: Theme.red
                                    onClicked: NetworkService.forget(outOfRangeRow.modelData.name)
                                }
                            }
                        }
                    }
                }
            }
        }

        // ── 5. ETHERNET ──────────────────────────────────────────────────────

        SettingGroup {
            title: Tr.t("Ethernet")
            note: Tr.t("Wired network configuration and cable status.")

            SettingRow {
                label: Tr.t("Wired Adapter")
                reading: {
                    if (NetworkService.wiredConnected)
                        return Tr.t("Connected")
                    if (NetworkService.wiredDevice !== null)
                        return Tr.t("Cable disconnected")
                    return Tr.t("No ethernet hardware detected")
                }

                PillButton {
                    visible: NetworkService.wiredDevice !== null
                    text: Tr.t("Ethernet Settings")
                    icon: "󰒓"
                    implicitWidth: 140
                    implicitHeight: 30
                    onClicked: root.openEthernetDetails()
                }
            }

            SettingRow {
                label: Tr.t("System Connections")
                reading: Tr.t("Open NetworkManager GUI for all adapters, bridges, and VLANs")

                PillButton {
                    text: Tr.t("Connection Editor…")
                    icon: "󰒓"
                    implicitWidth: 150
                    implicitHeight: 30
                    onClicked: NetworkService.openEditor()
                }
            }
        }
    }

    // ═════════════════════════════════════════════════════════════════════════
    // VIEW 2: DEDICATED NETWORK DETAILS & ADVANCED EDITOR SUB-PAGE
    // ═════════════════════════════════════════════════════════════════════════

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 20
        visible: root.currentView === "details"

        // Navigation Bar: Back Button & Network Identity
        Item {
            Layout.fillWidth: true
            implicitHeight: 46

            RowLayout {
                anchors.fill: parent
                spacing: 12

                PillButton {
                    text: Tr.t("Back to Networks")
                    icon: "󰅁"
                    implicitWidth: 150
                    implicitHeight: 34
                    onClicked: {
                        root.currentView = "list"
                        root.saveStatus = ""
                    }
                }

                Item { Layout.fillWidth: true }

                // Connect / Disconnect shortcut if applicable
                PillButton {
                    visible: root.activeInspectNetwork && root.activeInspectNetwork.type !== "ethernet" && !root.activeInspectNetwork.active && root.activeInspectNetwork.in_range
                    text: Tr.t("Connect to Network")
                    icon: "󰤨"
                    active: true
                    implicitWidth: 160
                    implicitHeight: 34
                    onClicked: NetworkService.connect(root.activeInspectNetwork.name || root.activeInspectNetwork.ssid)
                }

                PillButton {
                    visible: root.activeInspectNetwork && root.activeInspectNetwork.active
                    text: Tr.t("Disconnect")
                    icon: "󰤮"
                    implicitWidth: 132
                    implicitHeight: 34
                    onClicked: NetworkService.disconnect(root.activeInspectNetwork.name || root.activeInspectNetwork.ssid)
                }
            }
        }

        // Section A: Network Specifications
        SettingGroup {
            title: `${root.activeInspectNetwork ? (root.activeInspectNetwork.name || root.activeInspectNetwork.ssid) : Tr.t("Network")} · ${Tr.t("Specifications")}`
            note: Tr.t("Hardware connection identifiers, wireless signal link, and assigned IP leases.")

            SettingRow {
                label: Tr.t("Adapter & Chipset")
                reading: `${root.details.product || root.details.vendor || "Network Interface"} (${root.details.device || "wlan0"}) · Driver: ${root.details.driver || "kernel"}`
            }

            SettingRow {
                label: Tr.t("Hardware MAC Address")
                reading: root.details.hwaddr || "Unknown"
            }

            SettingRow {
                visible: root.details.type === "wifi" || (root.activeInspectNetwork && root.activeInspectNetwork.type !== "ethernet")
                label: Tr.t("Access Point BSSID")
                reading: root.details.bssid || (root.activeInspectNetwork ? root.activeInspectNetwork.bssid : "N/A") || "N/A"
            }

            SettingRow {
                visible: root.details.type === "wifi" || (root.activeInspectNetwork && root.activeInspectNetwork.type !== "ethernet")
                label: Tr.t("Signal Quality")
                reading: `${(root.activeInspectNetwork && root.activeInspectNetwork.signal) || root.details.signal || 0}%`
            }

            SettingRow {
                visible: root.details.type === "wifi" || (root.activeInspectNetwork && root.activeInspectNetwork.type !== "ethernet")
                label: Tr.t("Frequency, Band & Channel")
                reading: {
                    const freq = root.details.frequency || (root.activeInspectNetwork ? root.activeInspectNetwork.frequency : "")
                    const band = root.details.band || (root.activeInspectNetwork ? root.activeInspectNetwork.band : "Wi-Fi")
                    const chan = root.details.channel || (root.activeInspectNetwork ? root.activeInspectNetwork.channel : "?")
                    return freq ? `${freq} (${band}, Channel ${chan})` : `${band}`
                }
            }

            SettingRow {
                visible: root.details.type === "wifi" || (root.activeInspectNetwork && root.activeInspectNetwork.type !== "ethernet")
                label: Tr.t("Negotiated Bitrate")
                reading: root.details.rate || (root.activeInspectNetwork ? root.activeInspectNetwork.rate : "N/A") || "N/A"
            }

            SettingRow {
                label: Tr.t("Security Protocol")
                reading: root.details.security || (root.activeInspectNetwork ? root.activeInspectNetwork.security : "WPA2-Personal") || "WPA2-Personal"
            }

            SettingRow {
                label: Tr.t("IPv4 Address & Subnet")
                reading: root.details.ip4_addr ? `${root.details.ip4_addr}  [Mask: ${root.details.ip4_subnet || "/24"}]` : Tr.t("Dynamic / Not assigned")
            }

            SettingRow {
                label: Tr.t("Default Gateway")
                reading: root.details.gateway || Tr.t("None")
            }

            SettingRow {
                label: Tr.t("DNS Nameservers")
                reading: root.details.dns || Tr.t("Automatic")
            }

            SettingRow {
                visible: root.details.ip6 !== undefined && root.details.ip6 !== ""
                label: Tr.t("IPv6 Address")
                reading: root.details.ip6 || ""
            }
        }

        // Section B: Built-in Advanced Network Editor
        SettingGroup {
            title: Tr.t("Built-In Advanced Network Editor")
            note: Tr.t("Modify credentials, IP addressing, DNS overrides, and autoconnect parameters.")

            SettingRow {
                label: Tr.t("Auto-Connect")
                reading: Tr.t("Automatically connect to this network when detected")

                ToggleSwitch {
                    checked: root.editorAutoConnect
                    onToggled: root.editorAutoConnect = checked
                }
            }

            // Wi-Fi Password editor
            SettingRow {
                visible: root.activeInspectNetwork && root.activeInspectNetwork.type !== "ethernet"
                label: Tr.t("Network Security Key")
                reading: Tr.t("Saved Wi-Fi password for authentication")

                Rectangle {
                    implicitWidth: 240
                    implicitHeight: 32
                    radius: Theme.radiusSmall
                    color: Theme.surfaceHoverIn(QsWindow.window)
                    border.color: Theme.borderIn(QsWindow.window)
                    border.width: 1

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: 6

                        TextInput {
                            id: pskInput
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            verticalAlignment: TextInput.AlignVCenter
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.text
                            echoMode: root.editorShowPsk ? TextInput.Normal : TextInput.Password
                            text: root.editorPsk
                            selectByMouse: true
                            onTextChanged: root.editorPsk = text
                        }

                        Text {
                            text: root.editorShowPsk ? "󰈈" : "󰈉"
                            font.family: Theme.fontMono
                            font.pixelSize: 14
                            color: eyeMouseEdit.containsMouse ? Theme.accent : Theme.textMuted
                            Layout.alignment: Qt.AlignVCenter

                            MouseArea {
                                id: eyeMouseEdit
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.editorShowPsk = !root.editorShowPsk
                            }
                        }
                    }
                }
            }

            // IPv4 Method selector
            SettingRow {
                label: Tr.t("IPv4 Method")
                reading: root.editorIpv4Method === "auto" ? Tr.t("Automatic (DHCP)") : Tr.t("Manual (Static IP)")

                RowLayout {
                    spacing: 6

                    PillButton {
                        text: Tr.t("Automatic (DHCP)")
                        active: root.editorIpv4Method === "auto"
                        implicitWidth: 130
                        implicitHeight: 28
                        onClicked: root.editorIpv4Method = "auto"
                    }

                    PillButton {
                        text: Tr.t("Manual (Static)")
                        active: root.editorIpv4Method === "manual"
                        implicitWidth: 120
                        implicitHeight: 28
                        onClicked: root.editorIpv4Method = "manual"
                    }
                }
            }

            // Static IP Address
            SettingRow {
                visible: root.editorIpv4Method === "manual"
                label: Tr.t("Static IP Address")
                reading: Tr.t("e.g. 192.168.1.150")

                Rectangle {
                    implicitWidth: 200
                    implicitHeight: 32
                    radius: Theme.radiusSmall
                    color: Theme.surfaceHoverIn(QsWindow.window)
                    border.color: Theme.borderIn(QsWindow.window)
                    border.width: 1

                    TextInput {
                        anchors.fill: parent
                        anchors.margins: 6
                        verticalAlignment: TextInput.AlignVCenter
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.text
                        text: root.editorIpAddress
                        selectByMouse: true
                        onTextChanged: root.editorIpAddress = text
                    }
                }
            }

            // Subnet Prefix
            SettingRow {
                visible: root.editorIpv4Method === "manual"
                label: Tr.t("Subnet Prefix / Mask")
                reading: Tr.t("CIDR prefix (e.g. 24 for 255.255.255.0)")

                Rectangle {
                    implicitWidth: 120
                    implicitHeight: 32
                    radius: Theme.radiusSmall
                    color: Theme.surfaceHoverIn(QsWindow.window)
                    border.color: Theme.borderIn(QsWindow.window)
                    border.width: 1

                    TextInput {
                        anchors.fill: parent
                        anchors.margins: 6
                        verticalAlignment: TextInput.AlignVCenter
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.text
                        text: root.editorSubnet
                        selectByMouse: true
                        onTextChanged: root.editorSubnet = text
                    }
                }
            }

            // Default Gateway
            SettingRow {
                visible: root.editorIpv4Method === "manual"
                label: Tr.t("Default Gateway")
                reading: Tr.t("Router IP (e.g. 192.168.1.1)")

                Rectangle {
                    implicitWidth: 200
                    implicitHeight: 32
                    radius: Theme.radiusSmall
                    color: Theme.surfaceHoverIn(QsWindow.window)
                    border.color: Theme.borderIn(QsWindow.window)
                    border.width: 1

                    TextInput {
                        anchors.fill: parent
                        anchors.margins: 6
                        verticalAlignment: TextInput.AlignVCenter
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.text
                        text: root.editorGateway
                        selectByMouse: true
                        onTextChanged: root.editorGateway = text
                    }
                }
            }

            // DNS Servers
            SettingRow {
                label: Tr.t("DNS Nameservers")
                reading: root.editorIpv4Method === "auto" ? Tr.t("Comma-separated (leave empty for DHCP default)") : Tr.t("Comma-separated IP addresses")

                Rectangle {
                    implicitWidth: 240
                    implicitHeight: 32
                    radius: Theme.radiusSmall
                    color: Theme.surfaceHoverIn(QsWindow.window)
                    border.color: Theme.borderIn(QsWindow.window)
                    border.width: 1

                    TextInput {
                        anchors.fill: parent
                        anchors.margins: 6
                        verticalAlignment: TextInput.AlignVCenter
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.text
                        text: root.editorDns
                        selectByMouse: true
                        onTextChanged: root.editorDns = text
                    }
                }
            }

            // IPv6 Method
            SettingRow {
                label: Tr.t("IPv6 Method")
                reading: root.editorIpv6Method === "auto" ? Tr.t("Automatic (SLAAC / DHCPv6)") : Tr.t("Disabled")

                RowLayout {
                    spacing: 6

                    PillButton {
                        text: Tr.t("Automatic")
                        active: root.editorIpv6Method === "auto"
                        implicitWidth: 100
                        implicitHeight: 28
                        onClicked: root.editorIpv6Method = "auto"
                    }

                    PillButton {
                        text: Tr.t("Disabled")
                        active: root.editorIpv6Method === "disabled"
                        implicitWidth: 90
                        implicitHeight: 28
                        onClicked: root.editorIpv6Method = "disabled"
                    }
                }
            }

            // Save Action Row
            SettingRow {
                label: Tr.t("Apply Settings")
                reading: {
                    if (root.saveStatus) return root.saveStatus
                    if (NetworkService.updateStatus) return NetworkService.updateStatus
                    return Tr.t("Write updated configuration directly to NetworkManager")
                }
                alarm: root.saveStatus.indexOf("failed") !== -1 || (NetworkService.updateStatus && NetworkService.updateStatus.indexOf("failed") !== -1)

                PillButton {
                    text: Tr.t("Save & Apply")
                    icon: "󰄬"
                    active: true
                    implicitWidth: 140
                    implicitHeight: 32
                    onClicked: {
                        const targetName = root.activeInspectNetwork.name || root.activeInspectNetwork.ssid
                        let fullIp = ""
                        if (root.editorIpv4Method === "manual" && root.editorIpAddress) {
                            const sub = root.editorSubnet || "24"
                            fullIp = `${root.editorIpAddress}/${sub}`
                        }

                        const cfg = {
                            autoconnect: root.editorAutoConnect,
                            psk: root.editorPsk,
                            ipv4_method: root.editorIpv4Method,
                            ipv4_addresses: fullIp,
                            ipv4_gateway: root.editorGateway,
                            ipv4_dns: root.editorDns,
                            ipv6_method: root.editorIpv6Method
                        }

                        NetworkService.updateProfile(targetName, cfg)
                        root.saveStatus = Tr.t("Changes applied successfully!")
                    }
                }
            }

            // Profile Actions
            SettingRow {
                label: Tr.t("Profile Management")
                reading: Tr.t("Delete this profile or open external advanced GUI")

                RowLayout {
                    spacing: 8

                    PillButton {
                        text: Tr.t("Forget Profile")
                        icon: "󰩹"
                        implicitWidth: 130
                        implicitHeight: 30
                        onClicked: {
                            const targetName = root.activeInspectNetwork.name || root.activeInspectNetwork.ssid
                            NetworkService.forget(targetName)
                            root.currentView = "list"
                        }
                    }

                    PillButton {
                        text: Tr.t("System GUI Editor…")
                        icon: "󰒓"
                        implicitWidth: 160
                        implicitHeight: 30
                        onClicked: NetworkService.openEditor(root.profile.uuid || (root.details ? root.details.uuid : ""))
                    }
                }
            }
        }
    }
}
