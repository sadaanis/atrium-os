import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets

import "../components"
import "../services"
import "../theme"

AppWindowFrame {
    id: root

    title: {
        switch (AppRunnerService.manager) {
        case "mam": return "Mobile App Manager"
        case "dam": return "Darwin App Manager"
        case "lam": return "Linux App Manager"
        default:    return "Windows App Manager"
        }
    }

    implicitWidth: 560
    implicitHeight: {
        if (AppRunnerService.manager === "wam")
            return AppRunnerService.advancedExpanded ? 660 : 410
        if (AppRunnerService.manager === "dam")
            return 410
        return 350
    }

    Behavior on implicitHeight {
        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
    }

    function openManager(mgr: string, filePath: string): void {
        AppRunnerService.openTarget(mgr, filePath)
        root.open()
    }

    contentComponent: Component {
        Item {
            id: page
            anchors.fill: parent

            readonly property string mgr: AppRunnerService.manager
            readonly property var meta: AppRunnerService.meta

            readonly property color mgrAccent: {
                switch (page.mgr) {
                case "mam": return Theme.indicatorGood
                case "dam": return Theme.indicatorWarn
                case "lam": return Theme.accent
                default:    return Theme.blue
                }
            }

            readonly property string mgrGlyph: {
                switch (page.mgr) {
                case "mam": return "󰀲"
                case "dam": return "󰀵"
                case "lam": return "󰌽"
                default:    return "󰖳"
                }
            }

            readonly property string mgrSubtitle: {
                switch (page.mgr) {
                case "mam": return "Android · Waydroid Container"
                case "dam": return "macOS · VibeDarling Runtime"
                case "lam": return "Linux · Native Package Integrator"
                default:    return "Windows · Shared Wine / Proton Space"
                }
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 22
                spacing: 16

                // ── HEADER CARD ─────────────────────────────────────────────
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 82
                    radius: Theme.radiusMedium
                    color: Theme.cardIn(QsWindow.window)
                    border.width: 1
                    border.color: Theme.cardBorderIn(QsWindow.window)

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 14

                        // App Icon or Platform Badge
                        Rectangle {
                            width: 54
                            height: 54
                            radius: 14
                            color: Qt.alpha(page.mgrAccent, 0.14)
                            border.width: 1
                            border.color: Qt.alpha(page.mgrAccent, 0.35)
                            clip: true

                            Image {
                                anchors.fill: parent
                                anchors.margins: 4
                                visible: !!(page.meta.iconUri || "")
                                source: page.meta.iconUri || ""
                                sourceSize.width: 96
                                sourceSize.height: 96
                                cache: false
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                            }

                            Text {
                                anchors.centerIn: parent
                                visible: !(page.meta.iconUri || "")
                                text: page.mgrGlyph
                                font.family: Theme.fontMono
                                font.pixelSize: 26
                                color: page.mgrAccent
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 3

                            Text {
                                Layout.fillWidth: true
                                text: page.meta.appName || page.meta.name || "Select File"
                                font.family: Theme.fontFamily
                                font.pixelSize: 16
                                font.weight: Font.Bold
                                color: Theme.text
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                text: page.mgrSubtitle
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                color: Theme.textMuted
                                elide: Text.ElideRight
                            }

                            RowLayout {
                                spacing: 6
                                Rectangle {
                                    implicitWidth: fmtTxt.implicitWidth + 14
                                    implicitHeight: 20
                                    radius: 6
                                    color: Qt.alpha(page.mgrAccent, 0.15)
                                    Text {
                                        id: fmtTxt
                                        anchors.centerIn: parent
                                        text: (page.meta.format || page.meta.arch || page.mgr.toUpperCase()).toUpperCase()
                                        font.family: Theme.fontMono
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                        color: page.mgrAccent
                                    }
                                }
                                Text {
                                    text: {
                                        let parts = []
                                        if ((page.meta.sizeBytes || 0) > 0)
                                            parts.push(AppRunnerService.formatBytes(page.meta.sizeBytes))
                                        if (page.meta.version)
                                            parts.push(`v${page.meta.version}`)
                                        if (page.meta.packageId)
                                            parts.push(page.meta.packageId)
                                        if (page.meta.bundleId)
                                            parts.push(page.meta.bundleId)
                                        return parts.join(" · ")
                                    }
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    color: Theme.textMuted
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                            }
                        }
                    }
                }

                // ── MANAGER BODY ────────────────────────────────────────────
                Loader {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    sourceComponent: {
                        if (page.mgr === "mam") return mamBody
                        if (page.mgr === "dam") return damBody
                        if (page.mgr === "lam") return lamBody
                        return wamBody
                    }
                }

                // ── SHARED PROGRESS & STATUS FOOTER ─────────────────────────
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: AppRunnerService.busy || AppRunnerService.statusMessage !== ""
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        visible: AppRunnerService.busy || AppRunnerService.done
                        implicitHeight: 7
                        radius: 4
                        color: Theme.cardElevatedIn(QsWindow.window)
                        clip: true

                        Rectangle {
                            height: parent.height
                            width: parent.width * Math.max(0.04, Math.min(1, AppRunnerService.progressPercent / 100.0))
                            radius: 4
                            color: AppRunnerService.hasError
                                ? Theme.indicatorBad
                                : (AppRunnerService.done ? Theme.indicatorGood : page.mgrAccent)

                            Behavior on width {
                                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        visible: AppRunnerService.statusMessage !== ""
                        text: AppRunnerService.statusMessage
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        color: AppRunnerService.hasError
                            ? Theme.indicatorBad
                            : (AppRunnerService.done ? Theme.indicatorGood : Theme.textMuted)
                        wrapMode: Text.WordWrap
                    }

                    PillButton {
                        visible: AppRunnerService.hasError && AppRunnerService.suggestVm && AppRunnerService.manager === "wam"
                        active: true
                        icon: "󰍹"
                        text: "Run in Windows VM (Tiny11)"
                        implicitHeight: 34
                        onClicked: {
                            AppRunnerService.wamMode = "vm"
                            AppRunnerService.hasError = false
                            AppRunnerService.statusMessage = ""
                            AppRunnerService.launchCurrent()
                        }
                    }
                }
            }

            // ═════════════════════════════════════════════════════════════════
            //  1. WINDOWS APP MANAGER (WAM) VIEW
            // ═════════════════════════════════════════════════════════════════
            Component {
                id: wamBody
                ColumnLayout {
                    spacing: 12

                    Text {
                        Layout.fillWidth: true
                        text: page.meta.reason || "Select how Atrium WAM should execute this Windows file:"
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        color: Theme.textMuted
                        wrapMode: Text.WordWrap
                    }

                    // 5-Way Mode Toggler: Game | App | Installer | CLI Tool | Tiny11 VM (hidden for MSIX packages)
                    Rectangle {
                        Layout.fillWidth: true
                        visible: AppRunnerService.wamMode !== "msix"
                        implicitHeight: 44
                        radius: Theme.radiusSmall
                        color: Theme.cardIn(QsWindow.window)
                        border.width: 1
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 4
                            spacing: 4

                            Repeater {
                                model: [
                                    { id: "game",      label: "Game",      icon: "󰊗" },
                                    { id: "app",       label: "App",       icon: "󰣆" },
                                    { id: "installer", label: "Installer", icon: "󰏖" },
                                    { id: "cli",       label: "CLI",       icon: "󰆍" },
                                    { id: "vm",        label: "VM",        icon: "󰍹" }
                                ]

                                Rectangle {
                                    required property var modelData
                                    readonly property bool selected: AppRunnerService.wamMode === modelData.id

                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: Theme.radiusSmall - 2
                                    color: selected ? Theme.accent : (modeMouse.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : "transparent")

                                    Behavior on color { ColorAnimation { duration: 120 } }

                                    RowLayout {
                                        anchors.centerIn: parent
                                        spacing: 5
                                        Text {
                                            text: modelData.icon
                                            font.family: Theme.fontMono
                                            font.pixelSize: 13
                                            color: selected ? Theme.accentText : Theme.textMuted
                                        }
                                        Text {
                                            text: modelData.label
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            font.weight: selected ? Font.DemiBold : Font.Normal
                                            color: selected ? Theme.accentText : Theme.text
                                        }
                                    }

                                    MouseArea {
                                        id: modeMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            AppRunnerService.wamMode = modelData.id
                                            const runners = page.meta.runners || []
                                            if (modelData.id === "vm") {
                                                AppRunnerService.wamRunner = "vm:tiny11"
                                                AppRunnerService.wamGamescope = false
                                            } else if (modelData.id === "game") {
                                                AppRunnerService.wamSpace = "shared-game"
                                                AppRunnerService.wamGamescope = true
                                                const p = runners.find(r => r.kind === "proton" && r.id.toLowerCase().includes("cachy")) || runners.find(r => r.kind === "proton")
                                                AppRunnerService.wamRunner = p ? p.id : ""
                                            } else {
                                                AppRunnerService.wamSpace = "shared-app"
                                                AppRunnerService.wamGamescope = false
                                                const w = runners.find(r => r.id === "wine-system") || runners.find(r => r.kind === "wine")
                                                AppRunnerService.wamRunner = w ? w.id : ""
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Tiny11 Seamless VM Info / Inline Setup Card
                    Rectangle {
                        id: tiny11Card
                        Layout.fillWidth: true
                        visible: AppRunnerService.wamMode === "vm"
                        implicitHeight: vmCardCol.implicitHeight + 20
                        radius: Theme.radiusSmall
                        color: Qt.alpha(Theme.accent, 0.10)
                        border.width: 1
                        border.color: Qt.alpha(Theme.accent, 0.35)

                        property string tiny11IsoInput: (page.meta.tiny11 && page.meta.tiny11.isoCandidates && page.meta.tiny11.isoCandidates.length > 0)
                            ? page.meta.tiny11.isoCandidates[0].path : ""

                        ColumnLayout {
                            id: vmCardCol
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 8

                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: (page.meta.tiny11 && page.meta.tiny11.ready)
                                        ? ((page.meta.tiny11.snapshotReady) ? "󰍹 Tiny11 Seamless VM Ready (Instant Snapshot ~2s)" : "󰍹 Tiny11 Seamless VM Installed (Ready to Launch)")
                                        : "󰍹 Tiny11 Seamless VM — One-Time ISO Setup"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                    color: Theme.text
                                    Layout.fillWidth: true
                                }
                                PillButton {
                                    visible: page.meta.tiny11 && page.meta.tiny11.running
                                    text: "Save Snapshot"
                                    implicitHeight: 24
                                    onClicked: AppRunnerService.snapshotTiny11()
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                text: (page.meta.tiny11 && page.meta.tiny11.ready)
                                    ? "Runs this Windows app natively inside Tiny11 KVM and projects its window directly onto your Atrium desktop via RemoteApp."
                                    : "Provide a Tiny11 / Windows 11 ISO once to create your lightweight Seamless VM:"
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                color: Theme.textMuted
                                wrapMode: Text.WordWrap
                            }

                            RowLayout {
                                visible: !(page.meta.tiny11 && page.meta.tiny11.ready)
                                Layout.fillWidth: true
                                spacing: 6

                                Rectangle {
                                    Layout.fillWidth: true
                                    height: 30
                                    radius: 8
                                    color: Theme.cardIn(QsWindow.window)
                                    border.width: 1
                                    border.color: Theme.cardBorderIn(QsWindow.window)

                                    TextInput {
                                        id: tiny11IsoField
                                        anchors.fill: parent
                                        anchors.leftMargin: 8
                                        anchors.rightMargin: 8
                                        verticalAlignment: TextInput.AlignVCenter
                                        text: tiny11Card.tiny11IsoInput
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        color: Theme.text
                                        clip: true
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: tiny11IsoField.text === ""
                                            text: "Select Tiny11 Core ISO… (e.g. ~/Downloads/tiny11.iso)"
                                            font: tiny11IsoField.font
                                            color: Theme.textMuted
                                        }
                                    }
                                }

                                PillButton {
                                    text: "Setup Tiny11"
                                    active: true
                                    implicitHeight: 30
                                    enabled: tiny11IsoField.text.trim() !== "" && !AppRunnerService.busy
                                    onClicked: AppRunnerService.setupTiny11(tiny11IsoField.text.trim())
                                }
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        visible: AppRunnerService.wamMode === "installer"
                        text: "Runs installer in shared space & automatically adds newly installed Start Menu shortcuts to the Atrium OS App Launcher."
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        color: Theme.accent
                        wrapMode: Text.WordWrap
                    }

                    // Collapsible Advanced Options Header
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 36
                        radius: Theme.radiusSmall
                        color: advMouse.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                        border.width: 1
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            Text {
                                text: "Advanced Options (Proton / Wine & Tricks)"
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                color: Theme.text
                                Layout.fillWidth: true
                            }
                            Text {
                                text: AppRunnerService.advancedExpanded ? "▾" : "▸"
                                font.family: Theme.fontMono
                                font.pixelSize: 14
                                color: Theme.textMuted
                            }
                        }

                        MouseArea {
                            id: advMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: AppRunnerService.advancedExpanded = !AppRunnerService.advancedExpanded
                        }
                    }

                    // Expanded Advanced Drawer
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        visible: AppRunnerService.advancedExpanded
                        radius: Theme.radiusSmall
                        color: Theme.cardIn(QsWindow.window)
                        border.width: 1
                        border.color: Theme.cardBorderIn(QsWindow.window)
                        clip: true

                        Flickable {
                            anchors.fill: parent
                            anchors.margins: 12
                            contentHeight: advCol.implicitHeight
                            clip: true

                            ColumnLayout {
                                id: advCol
                                width: parent.width
                                spacing: 10

                                Text {
                                    text: "PROTON / WINE VERSION"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    color: Theme.textMuted
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Repeater {
                                        model: page.meta.runners || []
                                        Rectangle {
                                            required property var modelData
                                            readonly property bool active: AppRunnerService.wamRunner === modelData.id
                                            implicitWidth: rLbl.implicitWidth + 20
                                            implicitHeight: 28
                                            radius: 8
                                            color: active ? Qt.alpha(Theme.accent, 0.22) : Theme.cardElevatedIn(QsWindow.window)
                                            border.width: 1
                                            border.color: active ? Theme.accent : Theme.cardBorderIn(QsWindow.window)

                                            Text {
                                                id: rLbl
                                                anchors.centerIn: parent
                                                text: modelData.label
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 11
                                                font.weight: active ? Font.DemiBold : Font.Normal
                                                color: active ? Theme.accent : Theme.text
                                            }
                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: AppRunnerService.wamRunner = modelData.id
                                            }
                                        }
                                    }
                                }

                                Text {
                                    text: "WINETRICKS / PROTONTRICKS PACKAGES"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    color: Theme.textMuted
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Repeater {
                                        model: ["vcrun2022", "dotnet48", "dxvk", "d3dcompiler_47", "d3dx9", "corefonts", "msxml6", "webview2"]
                                        Rectangle {
                                            required property string modelData
                                            readonly property bool checked: AppRunnerService.wamSelectedTricks.indexOf(modelData) >= 0
                                            implicitWidth: tLbl.implicitWidth + 18
                                            implicitHeight: 26
                                            radius: 7
                                            color: checked ? Qt.alpha(Theme.accent, 0.20) : Theme.cardElevatedIn(QsWindow.window)
                                            border.width: 1
                                            border.color: checked ? Theme.accent : Theme.cardBorderIn(QsWindow.window)

                                            Text {
                                                id: tLbl
                                                anchors.centerIn: parent
                                                text: (checked ? "✓ " : "+ ") + modelData
                                                font.family: Theme.fontMono
                                                font.pixelSize: 11
                                                color: checked ? Theme.accent : Theme.textMuted
                                            }
                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: AppRunnerService.toggleTrick(modelData)
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 32
                                        radius: 8
                                        color: Theme.cardElevatedIn(QsWindow.window)
                                        border.width: 1
                                        border.color: Theme.cardBorderIn(QsWindow.window)

                                        TextInput {
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 10
                                            verticalAlignment: TextInput.AlignVCenter
                                            font.family: Theme.fontMono
                                            font.pixelSize: 11
                                            color: Theme.text
                                            text: AppRunnerService.wamCustomVerb
                                            onTextEdited: AppRunnerService.wamCustomVerb = text

                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                visible: parent.text === ""
                                                text: "Custom verbs (e.g. vcrun2019 quartz)…"
                                                font: parent.font
                                                color: Theme.textMuted
                                            }
                                        }
                                    }

                                    Rectangle {
                                        implicitWidth: applyTxt.implicitWidth + 20
                                        implicitHeight: 32
                                        radius: 8
                                        color: AppRunnerService.busy ? Theme.cardElevatedIn(QsWindow.window) : Theme.accent
                                        Text {
                                            id: applyTxt
                                            anchors.centerIn: parent
                                            text: "Apply Winetricks"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                            color: AppRunnerService.busy ? Theme.textMuted : Theme.accentText
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            enabled: !AppRunnerService.busy
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: AppRunnerService.applyWamTricks()
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Item { Layout.fillHeight: !AppRunnerService.advancedExpanded }

                    // Remember Choice + Bottom Action Row
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Item {
                            implicitWidth: rememberRow.implicitWidth
                            implicitHeight: 28

                            RowLayout {
                                id: rememberRow
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 6
                                Rectangle {
                                    width: 16
                                    height: 16
                                    radius: 4
                                    color: AppRunnerService.wamRemember ? Theme.accent : "transparent"
                                    border.width: 1
                                    border.color: AppRunnerService.wamRemember ? Theme.accent : Theme.border
                                    Text {
                                        anchors.centerIn: parent
                                        visible: AppRunnerService.wamRemember
                                        text: "✓"
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                        color: Theme.accentText
                                    }
                                }
                                Text {
                                    text: "Remember choice"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: Theme.textMuted
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: AppRunnerService.wamRemember = !AppRunnerService.wamRemember
                            }
                        }

                        Item { Layout.fillWidth: true }

                        Rectangle {
                            implicitWidth: 84
                            implicitHeight: 36
                            radius: Theme.radiusSmall
                            color: Theme.cardIn(QsWindow.window)
                            border.width: 1
                            border.color: Theme.cardBorderIn(QsWindow.window)
                            Text {
                                anchors.centerIn: parent
                                text: "Cancel"
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                color: Theme.text
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.close()
                            }
                        }

                        Rectangle {
                            implicitWidth: launchLbl.implicitWidth + 32
                            implicitHeight: 36
                            radius: Theme.radiusSmall
                            color: AppRunnerService.busy ? Theme.cardElevatedIn(QsWindow.window) : Theme.accent
                            Text {
                                id: launchLbl
                                anchors.centerIn: parent
                                text: AppRunnerService.wamMode === "msix"
                                    ? "Install & Launch"
                                    : (AppRunnerService.wamMode === "vm"
                                        ? "Launch in Tiny11 VM"
                                        : (AppRunnerService.wamMode === "installer" ? "Run Installer" : "Launch"))
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                color: AppRunnerService.busy ? Theme.textMuted : Theme.accentText
                            }
                            MouseArea {
                                anchors.fill: parent
                                enabled: !AppRunnerService.busy
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    AppRunnerService.launchWam()
                                    if (AppRunnerService.wamMode !== "installer" && AppRunnerService.wamMode !== "vm")
                                        root.close()
                                }
                            }
                        }
                    }
                }
            }

            // ═════════════════════════════════════════════════════════════════
            //  2. MOBILE APP MANAGER (MAM / WAYDROID) VIEW
            // ═════════════════════════════════════════════════════════════════
            Component {
                id: mamBody
                ColumnLayout {
                    spacing: 14

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: mamCardCol.implicitHeight + 24
                        radius: Theme.radiusLarge
                        color: Theme.cardIn(QsWindow.window)
                        border.width: 1
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        ColumnLayout {
                            id: mamCardCol
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 4
                            Text {
                                text: page.meta.waydroidInitialized
                                    ? "Built-in Waydroid OS Runtime · Container ready to install & register in App Launcher."
                                    : "Built-in Waydroid OS Runtime · Initializes automatically on first install & registers in Launcher."
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                color: Theme.text
                                wrapMode: Text.WordWrap
                                Layout.fillWidth: true
                            }
                            Text {
                                visible: (page.meta.obbCount || 0) > 0 || (page.meta.splitApks || 0) > 1
                                text: `Includes ${page.meta.splitApks || 1} APK payload(s) & ${page.meta.obbCount || 0} OBB data archive(s)`
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                color: Theme.textMuted
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Item { Layout.fillWidth: true }

                        Rectangle {
                            implicitWidth: 84
                            implicitHeight: 38
                            radius: 19
                            color: Theme.cardElevatedIn(QsWindow.window)
                            border.width: 1
                            border.color: Theme.cardBorderIn(QsWindow.window)
                            Text {
                                anchors.centerIn: parent
                                text: AppRunnerService.done ? "Done" : "Close"
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                color: Theme.text
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.close()
                            }
                        }

                        Rectangle {
                            visible: AppRunnerService.done && AppRunnerService.installedPackageId !== ""
                            implicitWidth: 118
                            implicitHeight: 38
                            radius: 19
                            color: Theme.indicatorGood
                            Text {
                                anchors.centerIn: parent
                                text: "Open App"
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                color: "#0c0c0c"
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    AppRunnerService.launchMamApp()
                                    root.close()
                                }
                            }
                        }

                        Rectangle {
                            visible: !AppRunnerService.done
                            implicitWidth: dlLbl.implicitWidth + 32
                            implicitHeight: 38
                            radius: 19
                            color: AppRunnerService.busy ? Theme.cardElevatedIn(QsWindow.window) : Theme.accent
                            Text {
                                id: dlLbl
                                anchors.centerIn: parent
                                text: AppRunnerService.busy ? "Installing…" : "Install App"
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                color: AppRunnerService.busy ? Theme.textMuted : Theme.accentText
                            }
                            MouseArea {
                                anchors.fill: parent
                                enabled: !AppRunnerService.busy
                                cursorShape: Qt.PointingHandCursor
                                onClicked: AppRunnerService.installMam()
                            }
                        }
                    }
                }
            }

            // ═════════════════════════════════════════════════════════════════
            //  3. DARWIN APP MANAGER (DAM / VIBEDARLING) VIEW
            // ═════════════════════════════════════════════════════════════════
            Component {
                id: damBody
                ColumnLayout {
                    spacing: 14

                    // Prominent Required Disclaimer Card
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: discRow.implicitHeight + 24
                        radius: Theme.radiusSmall
                        color: Qt.alpha(Theme.indicatorWarn, 0.12)
                        border.width: 1
                        border.color: Qt.alpha(Theme.indicatorWarn, 0.45)

                        RowLayout {
                            id: discRow
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 10

                            Text {
                                text: "󰀦"
                                font.family: Theme.fontMono
                                font.pixelSize: 20
                                color: Theme.indicatorWarn
                                Layout.alignment: Qt.AlignTop
                            }

                            Text {
                                Layout.fillWidth: true
                                text: page.meta.disclaimer || "Disclaimer: Darling / VibeDarling is unstable and best for simple apps and CLI/utility tools."
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                color: Theme.text
                                wrapMode: Text.WordWrap
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        text: page.meta.runtimeInstalled === false
                            ? "Runtime missing: VibeDarling / Darling is not installed yet."
                            : `Shared Darling root active (${page.meta.runtimeName || "vibedarling"}) — zero duplicate container bloat.`
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        color: Theme.textMuted
                        wrapMode: Text.WordWrap
                    }

                    // Architecture compatibility warning (Apple Silicon arm64 vs Intel x86_64)
                    Rectangle {
                        visible: page.meta.compatible === false || page.meta.arch === "arm64"
                        Layout.fillWidth: true
                        implicitHeight: archWarnLbl.implicitHeight + 16
                        radius: Theme.radiusSmall
                        color: Qt.alpha(Theme.red, 0.14)
                        border.width: 1
                        border.color: Qt.alpha(Theme.red, 0.5)
                        Text {
                            id: archWarnLbl
                            anchors.fill: parent
                            anchors.margins: 8
                            wrapMode: Text.WordWrap
                            text: "⚠ Apple Silicon (arm64) only — Darling requires an Intel (x86_64) or Universal macOS build."
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            color: Theme.red
                        }
                    }

                    // Classic macOS Drag-into-Applications Installer Box
                    Rectangle {
                        visible: page.meta.format === "DMG" || page.meta.format === "APP"
                        Layout.fillWidth: true
                        implicitHeight: 94
                        radius: Theme.radiusMedium
                        color: Theme.cardIn(QsWindow.window)
                        border.width: 1
                        border.color: damDrop.containsDrag ? Theme.accent : Theme.cardBorderIn(QsWindow.window)

                        RowLayout {
                            anchors.centerIn: parent
                            spacing: 28

                            // Draggable .app tile
                            Rectangle {
                                id: dragAppCard
                                width: 72; height: 68
                                radius: Theme.radiusSmall
                                color: Theme.cardElevatedIn(QsWindow.window)
                                border.width: 1; border.color: Theme.cardBorderIn(QsWindow.window)
                                ColumnLayout {
                                    anchors.centerIn: parent; spacing: 3
                                    Text { Layout.alignment: Qt.AlignHCenter; text: "󰀵"; font.family: Theme.fontMono; font.pixelSize: 22; color: Theme.accent }
                                    Text { Layout.alignment: Qt.AlignHCenter; Layout.maximumWidth: 64; elide: Text.ElideRight; text: page.meta.appName || "App"; font.pixelSize: 9; color: Theme.text }
                                }
                                Drag.active: damDrag.active
                                Drag.hotSpot.x: width / 2
                                Drag.hotSpot.y: height / 2
                                Drag.keys: ["atrium-dam-app"]
                                MouseArea {
                                    id: damDrag
                                    anchors.fill: parent
                                    drag.target: parent
                                    cursorShape: Qt.OpenHandCursor
                                    onReleased: {
                                        if (dragAppCard.Drag.target) {
                                            AppRunnerService.startStreamAction([`${Quickshell.env("HOME")}/.local/bin/anid-dam`, "--install-app", AppRunnerService.filePath], "Installing to Darling Applications…")
                                        }
                                        dragAppCard.x = 0
                                        dragAppCard.y = 0
                                    }
                                }
                            }

                            Text {
                                text: "→"
                                font.pixelSize: 24
                                color: damDrop.containsDrag ? Theme.accent : Theme.textMuted
                            }

                            // Applications Drop Zone
                            Rectangle {
                                width: 84; height: 68
                                radius: Theme.radiusSmall
                                color: damDrop.containsDrag ? Qt.alpha(Theme.accent, 0.22) : Theme.cardElevatedIn(QsWindow.window)
                                border.width: damDrop.containsDrag ? 2 : 1
                                border.color: damDrop.containsDrag ? Theme.accent : Theme.cardBorderIn(QsWindow.window)
                                DropArea {
                                    id: damDrop
                                    anchors.fill: parent
                                    keys: ["atrium-dam-app"]
                                }
                                ColumnLayout {
                                    anchors.centerIn: parent; spacing: 3
                                    Text { Layout.alignment: Qt.AlignHCenter; text: "󰉋"; font.family: Theme.fontMono; font.pixelSize: 22; color: Theme.text }
                                    Text { Layout.alignment: Qt.AlignHCenter; text: "Applications"; font.pixelSize: 9; color: Theme.textMuted }
                                }
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Rectangle {
                            visible: page.meta.runtimeInstalled === false
                            implicitWidth: setupDamLbl.implicitWidth + 24
                            implicitHeight: 38
                            radius: Theme.radiusSmall
                            color: Theme.cardIn(QsWindow.window)
                            border.width: 1
                            border.color: Theme.indicatorWarn
                            Text {
                                id: setupDamLbl
                                anchors.centerIn: parent
                                text: "Install VibeDarling"
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                color: Theme.indicatorWarn
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: AppRunnerService.setupDamRuntime()
                            }
                        }

                        Item { Layout.fillWidth: true }

                        Rectangle {
                            implicitWidth: 84
                            implicitHeight: 38
                            radius: Theme.radiusSmall
                            color: Theme.cardIn(QsWindow.window)
                            border.width: 1
                            border.color: Theme.cardBorderIn(QsWindow.window)
                            Text {
                                anchors.centerIn: parent
                                text: "Cancel"
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                color: Theme.text
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.close()
                            }
                        }

                        Rectangle {
                            implicitWidth: 112
                            implicitHeight: 38
                            radius: Theme.radiusSmall
                            color: AppRunnerService.busy ? Theme.cardElevatedIn(QsWindow.window) : Theme.accent
                            Text {
                                anchors.centerIn: parent
                                text: AppRunnerService.busy ? "Starting…" : "Run"
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                color: AppRunnerService.busy ? Theme.textMuted : Theme.accentText
                            }
                            MouseArea {
                                anchors.fill: parent
                                enabled: !AppRunnerService.busy
                                cursorShape: Qt.PointingHandCursor
                                onClicked: AppRunnerService.runDam()
                            }
                        }
                    }
                }
            }

            // ═════════════════════════════════════════════════════════════════
            //  4. LINUX APP MANAGER (LAM) VIEW
            // ═════════════════════════════════════════════════════════════════
            Component {
                id: lamBody
                ColumnLayout {
                    spacing: 14

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 62
                        radius: Theme.radiusSmall
                        color: Theme.cardIn(QsWindow.window)
                        border.width: 1
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 4
                            Text {
                                text: page.meta.actionLabel || "Convert & install Linux package natively onto Atrium OS"
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                color: Theme.text
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                            }
                            Text {
                                text: page.meta.format === "AppImage"
                                    ? "Deduplicates binary into ~/.local/share/anid/lam, extracts icon & adds Launcher shortcut."
                                    : "Converts archive into a native Arch .pkg.tar.zst package tracked by pacman & Shelly."
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                color: Theme.textMuted
                                wrapMode: Text.WordWrap
                                Layout.fillWidth: true
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Item { Layout.fillWidth: true }

                        Rectangle {
                            implicitWidth: 84
                            implicitHeight: 38
                            radius: Theme.radiusSmall
                            color: Theme.cardIn(QsWindow.window)
                            border.width: 1
                            border.color: Theme.cardBorderIn(QsWindow.window)
                            Text {
                                anchors.centerIn: parent
                                text: AppRunnerService.done ? "Done" : "Cancel"
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                color: Theme.text
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.close()
                            }
                        }

                        Rectangle {
                            visible: AppRunnerService.done && AppRunnerService.installedExecPath !== ""
                            implicitWidth: 118
                            implicitHeight: 38
                            radius: Theme.radiusSmall
                            color: Theme.indicatorGood
                            Text {
                                anchors.centerIn: parent
                                text: "Launch"
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                color: "#0c0c0c"
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    AppRunnerService.launchLamApp()
                                    root.close()
                                }
                            }
                        }

                        Rectangle {
                            visible: !AppRunnerService.done
                            implicitWidth: lamBtnLbl.implicitWidth + 32
                            implicitHeight: 38
                            radius: Theme.radiusSmall
                            color: AppRunnerService.busy ? Theme.cardElevatedIn(QsWindow.window) : Theme.accent
                            Text {
                                id: lamBtnLbl
                                anchors.centerIn: parent
                                text: AppRunnerService.busy
                                    ? (page.meta.format === "AppImage" ? "Installing…" : "Converting…")
                                    : (page.meta.format === "AppImage" ? "Install AppImage" : (page.meta.actionLabel || "Convert & Install"))
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                color: AppRunnerService.busy ? Theme.textMuted : Theme.accentText
                            }
                            MouseArea {
                                anchors.fill: parent
                                enabled: !AppRunnerService.busy
                                cursorShape: Qt.PointingHandCursor
                                onClicked: AppRunnerService.installLam()
                            }
                        }
                    }
                }
            }
        }
    }
}
