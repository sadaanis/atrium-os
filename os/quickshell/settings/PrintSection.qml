pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell

import "../theme"
import "../services"
import "../components"
import "../components/ui"

// Printers & Scanners: on-demand CUPS daemon, IPP Everywhere / AirPrint + USB
// discovery, configured printer controls, default options, test page, and job queue.
SettingsSection {
    id: root

    property string tab: ""
    property string manualName: ""
    property string manualUri: ""
    property string expandedPrinter: ""

    Component.onCompleted: {
        PrintService.refresh()
        if ((PrintService.discovered || []).length === 0 && !PrintService.discovering)
            PrintService.discoverPrinters()
    }

    onVisibleChanged: {
        if (visible) {
            PrintService.refresh()
            if ((PrintService.discovered || []).length === 0 && !PrintService.discovering)
                PrintService.discoverPrinters()
        }
    }

    Timer {
        interval: 4000
        running: root.visible && PrintService.cupsRunning && (PrintService.jobs || []).length > 0
        repeat: true
        onTriggered: PrintService.refresh()
    }

    // ── CUPS SERVICE CONTROL ────────────────────────────────────────────────

    AnidCard {
        RowLayout {
            Layout.fillWidth: true
            spacing: 14

            Rectangle {
                Layout.preferredWidth: 42
                Layout.preferredHeight: 42
                radius: 12
                color: PrintService.cupsRunning ? Qt.alpha(Theme.green, 0.16) : Qt.alpha(Theme.text, 0.08)

                Text {
                    anchors.centerIn: parent
                    text: "󰐪"
                    font.family: Theme.fontMono
                    font.pixelSize: 20
                    color: PrintService.cupsRunning ? Theme.green : Theme.textMuted
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 3

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Text {
                        text: Tr.t("On-Demand CUPS Print Service")
                        font.family: Theme.fontFamily
                        font.pixelSize: 14
                        font.weight: Font.Bold
                        color: Theme.text
                    }

                    AnidBadge {
                        text: PrintService.cupsRunning ? Tr.t("Active") : Tr.t("Off · 0 MB idle RAM")
                        tone: PrintService.cupsRunning ? "good" : "muted"
                    }
                }

                Text {
                    Layout.fillWidth: true
                    text: PrintService.cupsRunning
                        ? Tr.t("CUPS & mDNS discovery ready for USB, IPP Everywhere and AirPrint printers.")
                        : Tr.t("Turn on CUPS only when you need to discover devices or send a print job.")
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    color: Theme.textMuted
                    wrapMode: Text.WordWrap
                }
            }

            ToggleSwitch {
                checked: PrintService.cupsRunning
                onToggled: checked => PrintService.setDaemonEnabled(checked)
            }
        }
    }

    // Status or error banner
    AnidCard {
        visible: PrintService.lastError !== "" || PrintService.statusNotice !== ""
        customColor: PrintService.lastError !== "" ? Qt.alpha(Theme.red, 0.15) : Qt.alpha(Theme.accent, 0.14)
        padding: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            Text {
                text: PrintService.lastError !== "" ? "󰀨" : "󰄬"
                font.family: Theme.fontMono
                font.pixelSize: 15
                color: PrintService.lastError !== "" ? Theme.red : Theme.accent
            }

            Text {
                Layout.fillWidth: true
                text: PrintService.lastError !== "" ? PrintService.lastError : PrintService.statusNotice
                font.family: Theme.fontFamily
                font.pixelSize: 12
                color: Theme.text
                wrapMode: Text.WordWrap
            }

            PillButton {
                text: Tr.t("Dismiss")
                implicitHeight: 24
                onClicked: PrintService.clearMessages()
            }
        }
    }

    // ── CONFIGURED PRINTERS ─────────────────────────────────────────────────

    AnidCard {
        visible: PrintService.cupsRunning

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Text {
                    text: Tr.t("Printers")
                    font.family: Theme.fontFamily
                    font.pixelSize: 15
                    font.weight: Font.Bold
                    color: Theme.text
                }
                Text {
                    text: (PrintService.printers || []).length > 0
                        ? `${PrintService.printers.length} configured · ${PrintService.defaultPrinter ? ("Default: " + PrintService.defaultPrinter) : "No default set"}`
                        : Tr.t("No printers configured yet — scan below to add a network or USB printer.")
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    color: Theme.textMuted
                }
            }

            PillButton {
                icon: "󰑐"
                text: Tr.t("Refresh")
                implicitHeight: 28
                enabled: !PrintService.busy
                onClicked: PrintService.refresh()
            }

            PillButton {
                icon: "󰍉"
                active: true
                text: PrintService.discovering ? Tr.t("Scanning…") : Tr.t("Scan Printers")
                implicitHeight: 28
                enabled: !PrintService.discovering && !PrintService.busy
                onClicked: PrintService.discoverPrinters()
            }
        }

        Repeater {
            model: PrintService.printers || []

            delegate: Rectangle {
                id: prCard
                required property var modelData
                readonly property bool isExpanded: root.expandedPrinter === modelData.name

                Layout.fillWidth: true
                implicitHeight: prCol.implicitHeight + 24
                radius: 13
                color: Theme.cardIn(QsWindow.window)
                border.width: 1
                border.color: Theme.cardBorderIn(QsWindow.window)

                ColumnLayout {
                    id: prCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 12
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        Rectangle {
                            width: 38
                            height: 38
                            radius: 10
                            color: prCard.modelData.enabled ? Qt.alpha(Theme.accent, 0.16) : Qt.alpha(Theme.yellow, 0.16)

                            Text {
                                anchors.centerIn: parent
                                text: "󰐪"
                                font.family: Theme.fontMono
                                font.pixelSize: 18
                                color: prCard.modelData.enabled ? Theme.accent : Theme.yellow
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 2

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 7

                                Text {
                                    text: prCard.modelData.name
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    font.weight: Font.Bold
                                    color: Theme.text
                                    elide: Text.ElideRight
                                }

                                AnidBadge {
                                    visible: !!prCard.modelData.isDefault
                                    text: Tr.t("Default")
                                    tone: "accent"
                                }

                                AnidBadge {
                                    text: prCard.modelData.state === "printing" ? Tr.t("Printing")
                                        : (prCard.modelData.enabled ? Tr.t("Idle") : Tr.t("Paused"))
                                    tone: prCard.modelData.state === "printing" ? "accent"
                                        : (prCard.modelData.enabled ? "good" : "warn")
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                text: prCard.modelData.uri || ""
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                color: Theme.textMuted
                                elide: Text.ElideRight
                            }
                        }

                        PillButton {
                            text: Tr.t("Test Page")
                            icon: "󰙨"
                            implicitHeight: 28
                            enabled: !PrintService.busy
                            onClicked: PrintService.printTestPage(prCard.modelData.name)
                        }

                        PillButton {
                            text: prCard.isExpanded ? Tr.t("Less") : Tr.t("Options")
                            implicitHeight: 28
                            active: prCard.isExpanded
                            onClicked: root.expandedPrinter = prCard.isExpanded ? "" : prCard.modelData.name
                        }
                    }

                    // Per-Printer Defaults & Controls
                    ColumnLayout {
                        visible: prCard.isExpanded
                        Layout.fillWidth: true
                        spacing: 10

                        Flow {
                            Layout.fillWidth: true
                            spacing: 8

                            PillButton {
                                visible: !prCard.modelData.isDefault
                                icon: "󰓎"
                                text: Tr.t("Set as Default")
                                implicitHeight: 28
                                onClicked: PrintService.setDefaultPrinter(prCard.modelData.name)
                            }

                            PillButton {
                                icon: prCard.modelData.enabled ? "󰏤" : "󰐊"
                                text: prCard.modelData.enabled ? Tr.t("Pause Queue") : Tr.t("Resume Queue")
                                implicitHeight: 28
                                onClicked: PrintService.togglePausePrinter(prCard.modelData)
                            }

                            PillButton {
                                icon: "󰩺"
                                text: Tr.t("Remove Printer")
                                implicitHeight: 28
                                onClicked: PrintService.removePrinter(prCard.modelData.name)
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10
                            Text {
                                text: Tr.t("Paper Size")
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                color: Theme.text
                                Layout.preferredWidth: 110
                            }
                            SegmentedControl {
                                current: prCard.modelData.media || "A4"
                                options: [
                                    { id: "A4", label: "A4" },
                                    { id: "Letter", label: "Letter" },
                                    { id: "Legal", label: "Legal" }
                                ]
                                onSelected: id => PrintService.setOptions(
                                    prCard.modelData.name, id, "", "")
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10
                            Text {
                                text: Tr.t("Duplex")
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                color: Theme.text
                                Layout.preferredWidth: 110
                            }
                            SegmentedControl {
                                current: prCard.modelData.sides || "one-sided"
                                options: [
                                    { id: "one-sided", label: Tr.t("One-sided") },
                                    { id: "two-sided-long-edge", label: Tr.t("Long-edge") },
                                    { id: "two-sided-short-edge", label: Tr.t("Short-edge") }
                                ]
                                onSelected: id => PrintService.setOptions(
                                    prCard.modelData.name, "", id, "")
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10
                            Text {
                                text: Tr.t("Color Mode")
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                color: Theme.text
                                Layout.preferredWidth: 110
                            }
                            SegmentedControl {
                                current: prCard.modelData.colorMode || "auto"
                                options: [
                                    { id: "auto", label: Tr.t("Auto") },
                                    { id: "color", label: Tr.t("Color") },
                                    { id: "monochrome", label: Tr.t("Mono") }
                                ]
                                onSelected: id => PrintService.setOptions(
                                    prCard.modelData.name, "", "", id)
                            }
                        }
                    }
                }
            }
        }
    }

    // ── DISCOVERED NETWORK & USB PRINTERS ───────────────────────────────────

    AnidCard {
        visible: PrintService.cupsRunning

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Text {
                    text: Tr.t("Discovered Network & USB Printers")
                    font.family: Theme.fontFamily
                    font.pixelSize: 15
                    font.weight: Font.Bold
                    color: Theme.text
                }
                Text {
                    text: PrintService.discovering
                        ? Tr.t("Probing mDNS / AirPrint (ippfind) and USB devices…")
                        : Tr.t("1-click driverless IPP Everywhere setup — zero vendor drivers needed.")
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    color: Theme.textMuted
                }
            }
        }

        Repeater {
            model: PrintService.discovered || []

            delegate: Rectangle {
                id: discRow
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: 58
                radius: 13
                color: Theme.cardIn(QsWindow.window)
                border.width: 1
                border.color: Theme.cardBorderIn(QsWindow.window)

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 12

                    Text {
                        text: discRow.modelData.uri && discRow.modelData.uri.startsWith("usb://") ? "󰕓" : "󰛳"
                        font.family: Theme.fontMono
                        font.pixelSize: 18
                        color: Theme.accent
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 2

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            Text {
                                text: discRow.modelData.name || "Printer"
                                font.family: Theme.fontFamily
                                font.pixelSize: 13
                                font.weight: Font.Bold
                                color: Theme.text
                                elide: Text.ElideRight
                            }
                            AnidBadge {
                                text: discRow.modelData.kind || "IPP"
                                tone: discRow.modelData.driverless ? "accent" : "muted"
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            text: discRow.modelData.uri || ""
                            font.family: Theme.fontMono
                            font.pixelSize: 10
                            color: Theme.textMuted
                            elide: Text.ElideRight
                        }
                    }

                    PillButton {
                        icon: discRow.modelData.alreadyAdded ? "✓" : "󰐕"
                        text: discRow.modelData.alreadyAdded ? Tr.t("Added") : Tr.t("Add Printer")
                        active: !discRow.modelData.alreadyAdded
                        enabled: !discRow.modelData.alreadyAdded && !PrintService.busy
                        implicitHeight: 28
                        onClicked: PrintService.addPrinter(
                            discRow.modelData.suggestedQueue || discRow.modelData.name,
                            discRow.modelData.uri
                        )
                    }
                }
            }
        }

        AnidCollapsibleAdvanced {
            title: Tr.t("Add Printer Manually by IP / URI")
            summary: "ipp://host/ipp/print"

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Rectangle {
                    Layout.preferredWidth: 180
                    height: 34
                    radius: 10
                    color: Theme.cardElevatedIn(QsWindow.window)
                    border.width: 1
                    border.color: Theme.cardBorderIn(QsWindow.window)
                    TextInput {
                        id: manualNameIn
                        anchors.fill: parent
                        anchors.margins: 8
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        color: Theme.text
                        text: root.manualName
                        onTextChanged: root.manualName = text
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: parent.text === ""
                            text: Tr.t("Name (e.g. OfficePrinter)")
                            font: parent.font
                            color: Theme.textMuted
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 34
                    radius: 10
                    color: Theme.cardElevatedIn(QsWindow.window)
                    border.width: 1
                    border.color: Theme.cardBorderIn(QsWindow.window)
                    TextInput {
                        id: manualUriIn
                        anchors.fill: parent
                        anchors.margins: 8
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                        color: Theme.text
                        text: root.manualUri
                        onTextChanged: root.manualUri = text
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: parent.text === ""
                            text: "ipp://192.168.1.50/ipp/print"
                            font: parent.font
                            color: Theme.textMuted
                        }
                    }
                }

                PillButton {
                    active: true
                    text: Tr.t("Add")
                    implicitHeight: 32
                    enabled: root.manualUri.trim() !== "" && !PrintService.busy
                    onClicked: PrintService.addPrinter(root.manualName.trim(), root.manualUri.trim())
                }
            }
        }
    }

    // ── LIVE PRINT QUEUE & SCANNERS ─────────────────────────────────────────

    AnidCard {
        visible: PrintService.cupsRunning

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Text {
                    text: Tr.t("Active Print Queue")
                    font.family: Theme.fontFamily
                    font.pixelSize: 15
                    font.weight: Font.Bold
                    color: Theme.text
                }
                Text {
                    text: (PrintService.jobs || []).length > 0
                        ? `${PrintService.jobs.length} active job(s)`
                        : Tr.t("No active or pending print jobs.")
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    color: Theme.textMuted
                }
            }

            PillButton {
                visible: (PrintService.jobs || []).length > 0
                text: Tr.t("Cancel All")
                icon: "󰅖"
                implicitHeight: 28
                onClicked: PrintService.cancelAllJobs("")
            }
        }

        Repeater {
            model: PrintService.jobs || []

            delegate: Rectangle {
                id: jobRow
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: 46
                radius: 11
                color: Theme.cardIn(QsWindow.window)
                border.width: 1
                border.color: Theme.cardBorderIn(QsWindow.window)

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 10

                    Text {
                        text: jobRow.modelData.id || ""
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        color: Theme.accent
                    }
                    Text {
                        Layout.fillWidth: true
                        text: `${jobRow.modelData.user || "user"} · ${Math.round((jobRow.modelData.sizeBytes || 0) / 1024)} KB · ${jobRow.modelData.submitted || ""}`
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        color: Theme.textMuted
                        elide: Text.ElideRight
                    }
                    PillButton {
                        text: Tr.t("Cancel")
                        implicitHeight: 26
                        onClicked: PrintService.cancelJob(jobRow.modelData.id)
                    }
                }
            }
        }
    }
}
