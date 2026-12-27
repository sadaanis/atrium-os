// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   I S L A N D   C A R O U S E L                                          │
// │   5-page multi-tasking swipe drawer for Dynamic Island                   │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell

import "../../theme"
import "../../services"
import "../../components"

Item {
    id: root

    implicitWidth: 640
    implicitHeight: 400

    property int currentPage: 0

    readonly property var pages: [
        { id: "home",  label: "Home / AI",   icon: "󰣇" },
        { id: "vpn",   label: "Stealth VPN", icon: "󰞀" },
        { id: "notes", label: "Notepad",     icon: "󰈙" },
        { id: "stats", label: "Vitals",      icon: "󰄬" },
        { id: "apps",  label: "Utilities",   icon: "󰀻" }
    ]

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        // ── TOP TAB / PAGE SELECTOR ─────────────────────────────────────────
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 32
            spacing: 6

            Repeater {
                model: root.pages

                delegate: Rectangle {
                    id: tabBtn
                    required property var modelData
                    required property int index

                    readonly property bool isSelected: root.currentPage === index

                    Layout.fillWidth: true
                    Layout.preferredHeight: 30
                    radius: 15
                    color: isSelected ? Qt.alpha(Theme.accent, 0.22) : (tabMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(1, 1, 1, 0.03))
                    border.color: isSelected ? Theme.accent : Theme.borderIn(QsWindow.window)
                    border.width: 1

                    Behavior on color { ColorAnimation { duration: Theme.durationFast } }
                    Behavior on border.color { ColorAnimation { duration: Theme.durationFast } }

                    RowLayout {
                        anchors.centerIn: parent
                        spacing: 6

                        Text {
                            text: tabBtn.modelData.icon
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            color: tabBtn.isSelected ? Theme.accent : Theme.muted
                        }

                        Text {
                            text: tabBtn.modelData.label
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            font.weight: tabBtn.isSelected ? Font.DemiBold : Font.Normal
                            color: tabBtn.isSelected ? Theme.textIn(QsWindow.window) : Theme.muted
                        }
                    }

                    MouseArea {
                        id: tabMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.currentPage = tabBtn.index
                    }
                }
            }
        }

        // ── SWIPEABLE PAGE CONTAINER (LAZY LOADED) ──────────────────────────
        SwipeView {
            id: swipeView
            Layout.fillWidth: true
            Layout.fillHeight: true
            currentIndex: root.currentPage
            onCurrentIndexChanged: root.currentPage = currentIndex
            clip: true

            // PAGE 1: HOME / AI CO-PILOT
            Item {
                Loader {
                    anchors.fill: parent
                    active: swipeView.currentIndex === 0 || Math.abs(swipeView.currentIndex - 0) <= 1
                    sourceComponent: homeComponent
                }
            }

            // PAGE 2: STEALTH VPN & NETWORK
            Item {
                Loader {
                    anchors.fill: parent
                    active: swipeView.currentIndex === 1 || Math.abs(swipeView.currentIndex - 1) <= 1
                    sourceComponent: vpnComponent
                }
            }

            // PAGE 3: NOTEPAD / NOTES
            Item {
                Loader {
                    anchors.fill: parent
                    active: swipeView.currentIndex === 2 || Math.abs(swipeView.currentIndex - 2) <= 1
                    sourceComponent: notesComponent
                }
            }

            // PAGE 4: SCREEN TIME & VITALS
            Item {
                Loader {
                    anchors.fill: parent
                    active: swipeView.currentIndex === 3 || Math.abs(swipeView.currentIndex - 3) <= 1
                    sourceComponent: vitalsComponent
                }
            }

            // PAGE 5: APPS & UTILITIES
            Item {
                Loader {
                    anchors.fill: parent
                    active: swipeView.currentIndex === 4 || Math.abs(swipeView.currentIndex - 4) <= 1
                    sourceComponent: appsComponent
                }
            }
        }
    }

    // ── PAGE COMPONENTS ─────────────────────────────────────────────────────

    // Page 1: Home & Anid AI
    Component {
        id: homeComponent
        Rectangle {
            radius: Theme.radiusMedium
            color: Qt.rgba(0.08, 0.09, 0.12, 0.6)
            border.color: Theme.borderIn(QsWindow.window)
            border.width: 1

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    // AI Hologram Orb
                    Rectangle {
                        Layout.preferredWidth: 44
                        Layout.preferredHeight: 44
                        radius: 22
                        color: Qt.alpha(Theme.accent, 0.2)
                        border.color: Theme.accent
                        border.width: 1.5

                        Text {
                            anchors.centerIn: parent
                            text: "󰣇"
                            font.family: Theme.fontFamily
                            font.pixelSize: 22
                            color: Theme.accent
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        Text {
                            text: "Atrium AI"
                            font.family: Theme.fontFamily
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            color: Theme.textIn(QsWindow.window)
                        }

                        Text {
                            text: "Offline Multimodal AI • Voice, Vision, MCP Ready"
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            color: Theme.muted
                        }
                    }

                    PillButton {
                        text: "Wake Atrium"
                        icon: "󰍬"
                        active: true
                        onClicked: {
                            const p = Qt.createQmlObject('import Quickshell.Io; Process {}', root)
                            p.command = ["notify-send", "Atrium AI", "Listening for prompt…", "-i", "audio-input-microphone"]
                            p.exited.connect(() => p.destroy())
                            p.running = true
                        }
                    }
                }

                // AI Status & Mode Cards
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 52
                        radius: Theme.radiusSmall
                        color: Qt.rgba(1, 1, 1, 0.04)
                        border.color: Theme.borderIn(QsWindow.window)
                        border.width: 1

                        RowLayout {
                            anchors.centerIn: parent
                            spacing: 8
                            Text { text: "󰕾"; font.pixelSize: 15; color: Theme.accent }
                            Text { text: "WebRTC Echo Cancel Active"; font.pixelSize: 11; color: Theme.textIn(QsWindow.window) }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 52
                        radius: Theme.radiusSmall
                        color: Qt.rgba(1, 1, 1, 0.04)
                        border.color: Theme.borderIn(QsWindow.window)
                        border.width: 1

                        RowLayout {
                            anchors.centerIn: parent
                            spacing: 8
                            Text { text: "󰄀"; font.pixelSize: 15; color: "#a6e3a1" }
                            Text { text: "Dual-Seat Atrium Sandboxed"; font.pixelSize: 11; color: Theme.textIn(QsWindow.window) }
                        }
                    }
                }

                // Weather and Quick Status
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: Theme.radiusSmall
                    color: Qt.rgba(1, 1, 1, 0.02)
                    border.color: Theme.borderIn(QsWindow.window)
                    border.width: 1

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 16

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4

                            Text {
                                text: `${WeatherService.temperature || "--"}° ${WeatherService.description || "Clear"}`
                                font.family: Theme.fontFamily
                                font.pixelSize: 18
                                font.weight: Font.DemiBold
                                color: Theme.textIn(QsWindow.window)
                            }

                            Text {
                                text: WeatherService.location || "System Ready"
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                color: Theme.muted
                            }
                        }

                        Text {
                            text: `${StatsService.cpuPercent || 0}% CPU • ${StatsService.memoryPercent || 0}% RAM`
                            font.family: Theme.fontFamilyMono
                            font.pixelSize: 12
                            color: Theme.accent
                        }
                    }
                }
            }
        }
    }

    // Page 2: Stealth VPN
    Component {
        id: vpnComponent
        Rectangle {
            radius: Theme.radiusMedium
            color: Qt.rgba(0.08, 0.09, 0.12, 0.6)
            border.color: Theme.borderIn(QsWindow.window)
            border.width: 1

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    Rectangle {
                        Layout.preferredWidth: 38
                        Layout.preferredHeight: 38
                        radius: 19
                        color: VpnService.hasActive ? Qt.alpha(Theme.accent, 0.25) : Qt.rgba(1, 1, 1, 0.06)
                        border.color: VpnService.hasActive ? Theme.accent : Theme.borderIn(QsWindow.window)
                        border.width: 1

                        Text {
                            anchors.centerIn: parent
                            text: "󰞀"
                            font.family: Theme.fontFamily
                            font.pixelSize: 18
                            color: VpnService.hasActive ? Theme.accent : Theme.muted
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        Text {
                            text: "Stealth DPI-Bypass VPN"
                            font.family: Theme.fontFamily
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            color: Theme.textIn(QsWindow.window)
                        }

                        Text {
                            text: VpnService.hasActive ? `Connected: ${VpnService.activeName}` : "Disconnected • Sing-box & Tor Snowflake Ready"
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            color: VpnService.hasActive ? Theme.accent : Theme.muted
                        }
                    }

                    PillButton {
                        text: VpnService.hasActive ? "Disconnect" : "Quick Connect"
                        icon: VpnService.hasActive ? "󰅙" : "󰄬"
                        active: VpnService.hasActive
                        onClicked: {
                            if (VpnService.hasActive)
                                VpnService.disconnectVpn(VpnService.activeName)
                            else if (VpnService.vpns.length > 0)
                                VpnService.connectVpn(VpnService.vpns[0].name)
                        }
                    }
                }

                // VPN Nodes / Connections List
                ListView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    model: VpnService.vpns
                    spacing: 6

                    delegate: Rectangle {
                        id: vpnRow
                        required property var modelData

                        width: ListView.view.width
                        height: 40
                        radius: Theme.radiusSmall
                        color: vpnRow.modelData.active ? Qt.alpha(Theme.accent, 0.18) : Qt.rgba(1, 1, 1, 0.04)
                        border.color: vpnRow.modelData.active ? Theme.accent : Theme.borderIn(QsWindow.window)
                        border.width: 1

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 10

                            Text {
                                text: vpnRow.modelData.type === "wireguard" ? "󰒄" : "󰞀"
                                font.pixelSize: 14
                                color: vpnRow.modelData.active ? Theme.accent : Theme.muted
                            }

                            Text {
                                text: vpnRow.modelData.name
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                color: Theme.textIn(QsWindow.window)
                                Layout.fillWidth: true
                            }

                            Text {
                                text: vpnRow.modelData.active ? "Connected" : "Connect"
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                color: vpnRow.modelData.active ? Theme.accent : Theme.muted
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (vpnRow.modelData.active)
                                    VpnService.disconnectVpn(vpnRow.modelData.name)
                                else
                                    VpnService.connectVpn(vpnRow.modelData.name)
                            }
                        }
                    }
                }
            }
        }
    }

    // Page 3: Notepad / Notes
    Component {
        id: notesComponent
        Rectangle {
            radius: Theme.radiusMedium
            color: Qt.rgba(0.08, 0.09, 0.12, 0.6)
            border.color: Theme.borderIn(QsWindow.window)
            border.width: 1

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Text {
                        text: "󰈙 Quick Notepad"
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        color: Theme.textIn(QsWindow.window)
                        Layout.fillWidth: true
                    }

                    PillButton {
                        text: "Add Note"
                        icon: "󰐕"
                        onClicked: {
                            if (noteInput.text.trim()) {
                                NotesService.add(noteInput.text.trim())
                                noteInput.text = ""
                            }
                        }
                    }
                }

                Flickable {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: noteInput.paintedWidth
                    contentHeight: noteInput.paintedHeight

                    TextEdit {
                        id: noteInput
                        width: parent.width
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        color: Theme.textIn(QsWindow.window)
                        wrapMode: TextEdit.Wrap

                        Text {
                            anchors.fill: parent
                            visible: !noteInput.text
                            text: "Type note here… Automatically saved to Atrium Notes."
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            color: Theme.muted
                        }
                    }
                }
            }
        }
    }

    // Page 4: Vitals & Screen Time
    Component {
        id: vitalsComponent
        Rectangle {
            radius: Theme.radiusMedium
            color: Qt.rgba(0.08, 0.09, 0.12, 0.6)
            border.color: Theme.borderIn(QsWindow.window)
            border.width: 1

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 10

                Text {
                    text: "󰄬 System Vitals & Screen Time"
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    color: Theme.textIn(QsWindow.window)
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    StatCard {
                        Layout.fillWidth: true
                        title: "CPU Usage"
                        reading: `${StatsService.cpuPercent || 0}%`
                        icon: "󰍛"
                    }

                    StatCard {
                        Layout.fillWidth: true
                        title: "Memory"
                        reading: `${StatsService.memoryPercent || 0}%`
                        icon: "󰘚"
                    }

                    StatCard {
                        Layout.fillWidth: true
                        title: "Disk Free"
                        reading: `${StatsService.diskFree || "--"}`
                        icon: "󰋊"
                    }
                }

                Text {
                    text: "Today's Active Applications"
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    font.weight: Font.Medium
                    color: Theme.muted
                }

                ListView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    model: ScreenTimeService.todayApps ? ScreenTimeService.todayApps.slice(0, 4) : []
                    spacing: 4

                    delegate: RowLayout {
                        required property var modelData
                        width: ListView.view.width
                        spacing: 8

                        Text {
                            text: modelData.name || "App"
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            color: Theme.textIn(QsWindow.window)
                            Layout.preferredWidth: 120
                            elide: Text.ElideRight
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            height: 6
                            radius: 3
                            color: Qt.rgba(1, 1, 1, 0.06)

                            Rectangle {
                                width: Math.max(8, parent.width * (modelData.ratio || 0.1))
                                height: parent.height
                                radius: 3
                                color: Theme.accent
                            }
                        }

                        Text {
                            text: modelData.time || "0m"
                            font.family: Theme.fontFamilyMono
                            font.pixelSize: 11
                            color: Theme.muted
                        }
                    }
                }
            }
        }
    }

    // Page 5: First-Party Apps & Utilities
    Component {
        id: appsComponent
        Rectangle {
            radius: Theme.radiusMedium
            color: Qt.rgba(0.08, 0.09, 0.12, 0.6)
            border.color: Theme.borderIn(QsWindow.window)
            border.width: 1

            GridLayout {
                anchors.fill: parent
                anchors.margins: 14
                columns: 4
                rowSpacing: 10
                columnSpacing: 10

                Repeater {
                    model: [
                        { name: "Camera",          icon: "󰄀", cmd: ["anidos-app", "camera"] },
                        { name: "Photos",          icon: "󰉏", cmd: ["anidos-app", "photos"] },
                        { name: "Calculator",      icon: "󰪚", cmd: ["anidos-app", "calculator"] },
                        { name: "Weather",         icon: "󰖕", cmd: ["anidos-app", "weather"] },
                        { name: "Clock & Timers",  icon: "󰥔", cmd: ["anidos-app", "clock"] },
                        { name: "Store",           icon: "󰐱", cmd: ["anidos-app", "shelly"] },
                        { name: "Assistant",       icon: "󰚩", cmd: ["anidos-app", "assistant"] },
                        { name: "App Manager",     icon: "󰣆", cmd: ["anidos-app", "appmanager"] }
                    ]

                    delegate: Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: Theme.radiusSmall
                        color: utilMouse.containsMouse ? Qt.alpha(Theme.accent, 0.22) : Qt.rgba(1, 1, 1, 0.05)
                        border.color: utilMouse.containsMouse ? Theme.accent : Theme.borderIn(QsWindow.window)
                        border.width: 1

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 6

                            Text {
                                text: modelData.icon
                                font.family: Theme.fontFamily
                                font.pixelSize: 24
                                color: utilMouse.containsMouse ? Theme.accent : Theme.textIn(QsWindow.window)
                                Layout.alignment: Qt.AlignHCenter
                            }

                            Text {
                                text: modelData.name
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.Medium
                                color: Theme.textIn(QsWindow.window)
                                Layout.alignment: Qt.AlignHCenter
                            }
                        }

                        MouseArea {
                            id: utilMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                const p = Qt.createQmlObject('import Quickshell.Io; Process {}', root)
                                p.command = modelData.cmd
                                p.exited.connect(() => p.destroy())
                                p.running = true
                            }
                        }
                    }
                }
            }
        }
    }
}
