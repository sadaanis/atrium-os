import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets

import "../components"
import "../components/ui"
import "../services"
import "../theme"

AppWindowFrame {
    id: root

    title: "App Manager"
    implicitWidth: 940
    implicitHeight: 640

    onVisibleChanged: {
        if (visible)
            AppRegistryService.refresh()
    }

    contentComponent: Component {
        Item {
            id: page
            anchors.fill: parent

            function mgrColor(mgr: string): color {
                switch (mgr) {
                case "wam": return Theme.blue
                case "mam": return Theme.indicatorGood
                case "dam": return Theme.indicatorWarn
                case "lam": return Theme.accent
                default:    return Theme.textMuted
                }
            }

            function mgrLabel(mgr: string): string {
                switch (mgr) {
                case "wam": return "WAM"
                case "mam": return "MAM"
                case "dam": return "DAM"
                case "lam": return "LAM"
                default:    return mgr.toUpperCase()
                }
            }

            function mgrGlyph(mgr: string): string {
                switch (mgr) {
                case "wam": return "󰖳"
                case "mam": return "󰀲"
                case "dam": return "󰀵"
                case "lam": return "󰌽"
                default:    return "󰀻"
                }
            }

            function resolvedIcon(app: var): string {
                if (!app) return ""
                if (app.iconUri && app.iconUri !== "") return app.iconUri
                if (app.icon && app.icon !== "" && app.icon !== "applications-system") {
                    const p = Theme.appIcon(app.icon)
                    if (p && p !== "") return p
                }
                return ""
            }

            readonly property bool narrow: page.width < 760
            property bool sidebarDrawerOpen: false
            onNarrowChanged: { if (!narrow) sidebarDrawerOpen = false }

            RowLayout {
                anchors.fill: parent
                spacing: 0

                // ── LEFT SIDEBAR ─────────────────────────────────────────────
                Rectangle {
                    visible: !page.narrow || page.sidebarDrawerOpen
                    Layout.fillHeight: true
                    Layout.preferredWidth: page.narrow ? page.width : Math.min(224, Math.max(182, page.width * 0.21))
                    color: Theme.sidebarIn(QsWindow.window)

                    Rectangle {
                        visible: !page.narrow
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.right: parent.right
                        width: 1
                        color: Theme.cardBorderIn(QsWindow.window)
                    }

                    Flickable {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        anchors.topMargin: 18
                        anchors.bottomMargin: 14
                        clip: true
                        contentWidth: width
                        contentHeight: sidebarCol.implicitHeight

                        ColumnLayout {
                            id: sidebarCol
                            width: parent.width
                            spacing: 12

                            RowLayout {
                                Layout.fillWidth: true
                                visible: page.narrow
                                PillButton {
                                    text: "Done"
                                    icon: "󰁍"
                                    implicitHeight: 28
                                    onClicked: page.sidebarDrawerOpen = false
                                }
                                Item { Layout.fillWidth: true }
                            }

                            Text {
                                text: "PLATFORMS"
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: Theme.textMuted
                                Layout.leftMargin: 6
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4

                                Repeater {
                                    model: [
                                        { id: "all", label: "All Managed Apps", glyph: "󰀻", countKey: "total" },
                                        { id: "wam", label: "Windows (WAM)",    glyph: "󰖳", countKey: "wam" },
                                        { id: "mam", label: "Android (MAM)",    glyph: "󰀲", countKey: "mam" },
                                        { id: "dam", label: "macOS (DAM)",      glyph: "󰀵", countKey: "dam" },
                                        { id: "lam", label: "Linux (LAM)",      glyph: "󰌽", countKey: "lam" }
                                    ]

                                    Rectangle {
                                        required property var modelData
                                        readonly property bool active: AppRegistryService.activePage === "apps" && AppRegistryService.activeFilter === modelData.id
                                        readonly property int countVal: modelData.countKey === "total"
                                            ? (AppRegistryService.stats.totalApps || 0)
                                            : ((AppRegistryService.stats.counts || ({}))[modelData.countKey] || 0)

                                        Layout.fillWidth: true
                                        implicitHeight: 38
                                        radius: Theme.radiusSmall
                                        color: active
                                            ? Qt.alpha(modelData.id === "all" ? Theme.accent : page.mgrColor(modelData.id), 0.16)
                                            : (fltMouse.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : "transparent")

                                        Behavior on color { ColorAnimation { duration: Theme.durationFast } }

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 10
                                            spacing: 10

                                            Text {
                                                text: modelData.glyph
                                                font.family: Theme.fontMono
                                                font.pixelSize: 15
                                                color: active
                                                    ? (modelData.id === "all" ? Theme.accent : page.mgrColor(modelData.id))
                                                    : Theme.textMuted
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                text: modelData.label
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                font.weight: active ? Font.DemiBold : Font.Normal
                                                color: Theme.text
                                                elide: Text.ElideRight
                                            }

                                            Rectangle {
                                                implicitWidth: Math.max(22, cntTxt.implicitWidth + 10)
                                                implicitHeight: 20
                                                radius: 10
                                                color: active ? Qt.alpha(Theme.text, 0.12) : Theme.cardIn(QsWindow.window)
                                                Text {
                                                    id: cntTxt
                                                    anchors.centerIn: parent
                                                    text: `${countVal}`
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 10
                                                    font.weight: Font.Bold
                                                    color: active ? Theme.text : Theme.textMuted
                                                }
                                            }
                                        }

                                        MouseArea {
                                            id: fltMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                AppRegistryService.activePage = "apps"
                                                AppRegistryService.activeFilter = modelData.id
                                                page.sidebarDrawerOpen = false
                                            }
                                        }
                                    }
                                }
                            }

                            Text {
                                text: "COMPATIBILITY RUNNERS"
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: Theme.textMuted
                                Layout.leftMargin: 6
                                Layout.topMargin: 4
                            }

                            Rectangle {
                                readonly property bool active: AppRegistryService.activePage === "runners"
                                Layout.fillWidth: true
                                implicitHeight: 40
                                radius: Theme.radiusSmall
                                color: active
                                    ? Qt.alpha(Theme.blue, 0.16)
                                    : (runNavMouse.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : "transparent")

                                Behavior on color { ColorAnimation { duration: Theme.durationFast } }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 10
                                    Text {
                                        text: "󰓗"
                                        font.family: Theme.fontMono
                                        font.pixelSize: 15
                                        color: active ? Theme.blue : Theme.textMuted
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: "Runtimes & Updates"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        font.weight: active ? Font.DemiBold : Font.Normal
                                        color: Theme.text
                                        elide: Text.ElideRight
                                    }
                                    Rectangle {
                                        implicitWidth: Math.max(22, rCntTxt.implicitWidth + 10)
                                        implicitHeight: 20
                                        radius: 10
                                        color: active ? Qt.alpha(Theme.text, 0.12) : Theme.cardIn(QsWindow.window)
                                        Text {
                                            id: rCntTxt
                                            anchors.centerIn: parent
                                            text: `${(AppRegistryService.runners || []).length}`
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            font.weight: Font.Bold
                                            color: active ? Theme.text : Theme.textMuted
                                        }
                                    }
                                }
                                MouseArea {
                                    id: runNavMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        AppRegistryService.closeEdit()
                                        AppRegistryService.activePage = "runners"
                                        AppRegistryService.loadRunners(false)
                                        page.sidebarDrawerOpen = false
                                    }
                                }
                            }

                            // Shared Storage Summary Card
                            AnidCard {
                                elevated: true
                                padding: 12
                                innerSpacing: 7

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text {
                                        text: "SHARED RUNTIME DATA"
                                        font.family: Theme.fontMono
                                        font.pixelSize: 9
                                        font.weight: Font.Bold
                                        color: Theme.textMuted
                                    }
                                    Item { Layout.fillWidth: true }
                                    Text {
                                        text: AppRegistryService.formatBytes(AppRegistryService.totalStorageBytes())
                                        font.family: Theme.fontMono
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                        color: Theme.text
                                    }
                                }

                                Repeater {
                                    model: [
                                        { id: "wam", label: "Windows Space" },
                                        { id: "mam", label: "Waydroid Data" },
                                        { id: "dam", label: "Darling Root" },
                                        { id: "lam", label: "Linux / AppImage" }
                                    ]
                                    RowLayout {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        Text {
                                            Layout.fillWidth: true
                                            text: modelData.label
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            color: Theme.textMuted
                                        }
                                        Text {
                                            text: AppRegistryService.formatBytes((AppRegistryService.stats.bytes || ({}))[modelData.id] || 0)
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            color: Theme.text
                                        }
                                    }
                                }
                            }

                            AnidCollapsibleAdvanced {
                                title: "Maintenance"
                                icon: "󰒓"
                                padding: 10
                                expanded: false

                                Repeater {
                                    model: [
                                        { action: "sync-wam",      label: "Sync Windows Shortcuts", glyph: "󰑓" },
                                        { action: "reclaim-wam",   label: "Reclaim Wine Memory",    glyph: "󰍛" },
                                        { action: "reclaim-mam",   label: "Stop Waydroid Session",  glyph: "󰀲" },
                                        { action: "clear-shaders", label: "Clear Shader Cache",     glyph: "󰃢" }
                                    ]
                                    Rectangle {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        implicitHeight: 32
                                        radius: Theme.radiusSmall
                                        color: mMouse.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                                        border.width: 1
                                        border.color: Theme.cardBorderIn(QsWindow.window)

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 10
                                            spacing: 8
                                            Text {
                                                text: modelData.glyph
                                                font.family: Theme.fontMono
                                                font.pixelSize: 13
                                                color: Theme.textMuted
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                text: modelData.label
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 11
                                                color: Theme.text
                                                elide: Text.ElideRight
                                            }
                                        }
                                        MouseArea {
                                            id: mMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: AppRegistryService.runMaintenance(modelData.action, `${modelData.label}…`)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ── MAIN CONTENT AREA ────────────────────────────────────────
                Item {
                    visible: !(page.narrow && (page.sidebarDrawerOpen || AppRegistryService.selectedApp !== null))
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 0
                        spacing: 0

                        // Top Header Bar
                        AnidCompactBar {
                            implicitHeight: 54
                            leading: RowLayout {
                                spacing: 10
                                PillButton {
                                    visible: page.narrow
                                    text: "Platforms"
                                    icon: "󰍜"
                                    implicitHeight: 28
                                    onClicked: page.sidebarDrawerOpen = true
                                }
                                ColumnLayout {
                                    spacing: 1
                                    Text {
                                        text: AppRegistryService.activePage === "apps"
                                            ? "App Library"
                                            : "Runtimes & Updates"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 15
                                        font.weight: Font.DemiBold
                                        color: Theme.text
                                    }
                                    Text {
                                        text: AppRegistryService.activePage === "apps"
                                            ? `${AppRegistryService.filteredApps.length} installed across Windows, Android, macOS & Linux`
                                            : "Manage compatibility engines & one-click updates"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        color: Theme.textMuted
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                            RowLayout {
                                spacing: 6
                                PillButton {
                                    visible: AppRegistryService.activePage === "apps"
                                    text: page.narrow ? "" : "Refresh"
                                    icon: AppRegistryService.loading ? "󰔟" : "󰑐"
                                    implicitHeight: 28
                                    onClicked: AppRegistryService.refresh()
                                }
                                PillButton {
                                    visible: AppRegistryService.activePage === "apps"
                                    text: "Install"
                                    icon: "󰐕"
                                    active: true
                                    implicitHeight: 28
                                    onClicked: AppRegistryService.openInstallPicker()
                                }
                                PillButton {
                                    visible: AppRegistryService.activePage === "runners"
                                   text: "Update All Runtimes"
                                   icon: "󰑐"
                                   active: true
                                   implicitHeight: 30
                                   onClicked: Quickshell.execDetached(["kitty", "--title", "Atrium Runtime Updater", "-e", "sh", "-c", "~/.local/bin/anid-apps runtime-update --target all; echo; echo 'Done — press Enter'; read _"])
                               }

                                PillButton {
                                    visible: AppRegistryService.activePage === "runners"
                                    text: AppRegistryService.runnersLoading ? "Fetching…" : "Refresh Catalog"
                                    icon: AppRegistryService.runnersLoading ? "󰔟" : "󰑐"
                                    implicitHeight: 28
                                    onClicked: AppRegistryService.loadRunners(true)
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.margins: page.narrow ? 12 : 16
                            spacing: 10

                        // Top Search Bar
                        RowLayout {
                            Layout.fillWidth: true
                            visible: AppRegistryService.activePage === "apps"
                            spacing: 10

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 36
                                radius: Theme.radiusMedium
                                color: searchInput.activeFocus ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                                border.width: 1
                                border.color: searchInput.activeFocus ? Theme.accent : Theme.cardBorderIn(QsWindow.window)

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 14
                                    anchors.rightMargin: 12
                                    spacing: 8

                                    Text {
                                        text: "󰍉"
                                        font.family: Theme.fontMono
                                        font.pixelSize: 15
                                        color: searchInput.activeFocus ? Theme.accent : Theme.textMuted
                                    }

                                    TextInput {
                                        id: searchInput
                                        Layout.fillWidth: true
                                        text: AppRegistryService.searchQuery
                                        onTextChanged: AppRegistryService.searchQuery = text
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 13
                                        color: Theme.text
                                        selectByMouse: true
                                        clip: true

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: parent.text === ""
                                            text: "Search installed apps across Windows, Android, macOS, Linux…"
                                            font: parent.font
                                            color: Theme.textMuted
                                        }
                                    }

                                    Text {
                                        visible: searchInput.text !== ""
                                        text: "󰅖"
                                        font.family: Theme.fontMono
                                        font.pixelSize: 13
                                        color: Theme.textMuted
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: searchInput.text = ""
                                        }
                                    }
                                }
                            }
                        }

                        // Status Banner
                        Rectangle {
                            Layout.fillWidth: true
                            visible: AppRegistryService.statusMessage !== ""
                            implicitHeight: 36
                            radius: Theme.radiusMedium
                            color: AppRegistryService.statusError
                                ? Qt.alpha(Theme.indicatorBad, 0.16)
                                : Qt.alpha(Theme.indicatorGood, 0.16)

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 12
                                Text {
                                    Layout.fillWidth: true
                                    text: AppRegistryService.statusMessage
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: AppRegistryService.statusError ? Theme.indicatorBad : Theme.indicatorGood
                                    elide: Text.ElideRight
                                }
                                Text {
                                    text: "󰅖"
                                    font.family: Theme.fontMono
                                    font.pixelSize: 12
                                    color: Theme.textMuted
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: AppRegistryService.statusMessage = ""
                                    }
                                }
                            }
                        }

                        // Apps Responsive Card Grid (balanced 1/2/3 columns — no stretched empty bars)
                        GridView {
                            id: appsList
                            visible: AppRegistryService.activePage === "apps"
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true

                            readonly property int cols: width >= 1120 ? 3 : (width >= 600 ? 2 : 1)
                            readonly property real gap: 12
                            cellWidth: Math.floor((width + gap) / cols)
                            cellHeight: 132

                            model: AppRegistryService.filteredApps

                            delegate: Item {
                                required property var modelData
                                readonly property var app: modelData
                                readonly property color badgeColor: page.mgrColor(app.manager)
                                readonly property string iconSrc: page.resolvedIcon(app)
                                readonly property bool isEditingThis: AppRegistryService.selectedApp && AppRegistryService.selectedApp.id === app.id && AppRegistryService.selectedApp.manager === app.manager
                                readonly property bool isInstallerRule: (app.subKind || "") === "rule"

                                width: appsList.cellWidth
                                height: appsList.cellHeight

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.rightMargin: appsList.gap
                                    anchors.bottomMargin: appsList.gap
                                    radius: Theme.radiusLarge
                                    color: isEditingThis
                                        ? Qt.alpha(badgeColor, 0.14)
                                        : (cardMouse.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window))
                                    border.width: 1
                                    border.color: isEditingThis
                                        ? Qt.alpha(badgeColor, 0.5)
                                        : (cardMouse.containsMouse ? Qt.alpha(Theme.text, 0.16) : Theme.cardBorderIn(QsWindow.window))

                                    Behavior on color { ColorAnimation { duration: Theme.durationFast } }
                                    Behavior on border.color { ColorAnimation { duration: Theme.durationFast } }

                                    MouseArea {
                                        id: cardMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        acceptedButtons: Qt.NoButton
                                    }

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 10

                                        // Top row: Icon + Name + Platform pill
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 12

                                            Item {
                                                Layout.preferredWidth: 42
                                                Layout.preferredHeight: 42

                                                Rectangle {
                                                    anchors.fill: parent
                                                    visible: iconSrc === ""
                                                    radius: 10
                                                    color: Qt.alpha(badgeColor, 0.14)
                                                }

                                                Image {
                                                    anchors.fill: parent
                                                    anchors.margins: 2
                                                    visible: iconSrc !== ""
                                                    source: iconSrc
                                                    sourceSize.width: 84
                                                    sourceSize.height: 84
                                                    cache: false
                                                    fillMode: Image.PreserveAspectFit
                                                    smooth: true
                                                }

                                                Text {
                                                    anchors.centerIn: parent
                                                    visible: iconSrc === ""
                                                    text: page.mgrGlyph(app.manager)
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 20
                                                    color: badgeColor
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                spacing: 3

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 6

                                                    Text {
                                                        Layout.fillWidth: true
                                                        Layout.minimumWidth: 0
                                                        text: app.name || "Unknown App"
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 14
                                                        font.weight: Font.DemiBold
                                                        color: Theme.text
                                                        elide: Text.ElideRight
                                                    }

                                                    Rectangle {
                                                        implicitWidth: mgrTxt.implicitWidth + 10
                                                        implicitHeight: 18
                                                        radius: 9
                                                        color: Qt.alpha(badgeColor, 0.14)
                                                        Text {
                                                            id: mgrTxt
                                                            anchors.centerIn: parent
                                                            text: isInstallerRule ? "PROFILE" : page.mgrLabel(app.manager)
                                                            font.family: Theme.fontMono
                                                            font.pixelSize: 9
                                                            font.weight: Font.Bold
                                                            color: badgeColor
                                                        }
                                                    }
                                                }

                                                Text {
                                                    Layout.fillWidth: true
                                                    text: app.comment || app.targetPath || app.packageId || ""
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 11
                                                    color: Theme.textMuted
                                                    elide: Text.ElideRight
                                                }
                                            }
                                        }

                                        // Bottom footer: Metadata left + crisp actions right
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 6

                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: {
                                                    const parts = []
                                                    if (app.format) parts.push(app.format)
                                                    if ((app.sizeBytes || 0) > 0) parts.push(AppRegistryService.formatBytes(app.sizeBytes))
                                                    return parts.join(" · ")
                                                }
                                                font.family: Theme.fontMono
                                                font.pixelSize: 10
                                                color: Theme.textMuted
                                                elide: Text.ElideRight
                                            }

                                            Rectangle {
                                                implicitWidth: 74
                                                implicitHeight: 28
                                                radius: 14
                                                color: launchMa.containsMouse ? Theme.accentHover : Qt.alpha(Theme.accent, 0.16)
                                                Behavior on color { ColorAnimation { duration: Theme.durationFast } }
                                                RowLayout {
                                                    anchors.centerIn: parent
                                                    spacing: 4
                                                    Text { text: "󰐊"; font.family: Theme.fontMono; font.pixelSize: 11; color: launchMa.containsMouse ? Theme.accentText : Theme.accent }
                                                    Text { text: isInstallerRule ? "Run" : "Launch"; font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.DemiBold; color: launchMa.containsMouse ? Theme.accentText : Theme.accent }
                                                }
                                                MouseArea {
                                                    id: launchMa
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: AppRegistryService.launchApp(app)
                                                }
                                            }

                                            Rectangle {
                                                implicitWidth: 28
                                                implicitHeight: 28
                                                radius: 14
                                                color: editMa.containsMouse ? Theme.surfaceHoverIn(QsWindow.window) : "transparent"
                                                Behavior on color { ColorAnimation { duration: Theme.durationFast } }
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: "󰏫"
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 13
                                                    color: editMa.containsMouse ? Theme.text : Theme.textMuted
                                                }
                                                MouseArea {
                                                    id: editMa
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: AppRegistryService.openEdit(app)
                                                }
                                            }

                                            Rectangle {
                                                implicitWidth: 28
                                                implicitHeight: 28
                                                radius: 14
                                                color: delMa.containsMouse ? Qt.alpha(Theme.indicatorBad, 0.16) : "transparent"
                                                Behavior on color { ColorAnimation { duration: Theme.durationFast } }
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: "󰩹"
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 13
                                                    color: delMa.containsMouse ? Theme.indicatorBad : Theme.textMuted
                                                }
                                                MouseArea {
                                                    id: delMa
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: AppRegistryService.promptDelete(app)
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Empty State
                            Column {
                                anchors.centerIn: parent
                                visible: AppRegistryService.filteredApps.length === 0 && !AppRegistryService.loading
                                spacing: 8
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: "󰀻"
                                    font.family: Theme.fontMono
                                    font.pixelSize: 34
                                    color: Theme.textMuted
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: AppRegistryService.searchQuery !== "" ? "No apps match your search." : "No apps installed in this category yet."
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    color: Theme.textMuted
                                }
                            }
                        }

                        // ── WINE & PROTON RUNNERS PAGE (PROTONPLUS-STYLE) ───────
                        ColumnLayout {
                            id: runnersPage
                            visible: AppRegistryService.activePage === "runners"
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 12

                            readonly property var activeSourceObj: {
                                const srcs = AppRegistryService.runnerSources || []
                                for (const s of srcs) {
                                    if (s.sourceId === AppRegistryService.selectedRunnerSource)
                                        return s
                                }
                                return srcs.length > 0 ? srcs[0] : null
                            }

                            readonly property var visibleReleases: {
                                const src = runnersPage.activeSourceObj
                                if (!src || !src.releases) return []
                                const v3Only = AppRegistryService.runnerV3Only
                                if (!v3Only) return src.releases
                                return src.releases.filter(r => r.isV3)
                            }

                            Text {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: "Manage UMU/Steam Proton (CachyOS x86-64-v3, GE-Proton) & Custom Wine Builds"
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.textMuted
                            }

                            // Active Download Progress Card
                            Rectangle {
                                Layout.fillWidth: true
                                visible: AppRegistryService.runnerDownloading
                                implicitHeight: 60
                                radius: Theme.radiusLarge
                                color: Qt.alpha(Theme.blue, 0.14)

                                ColumnLayout {
                                    anchors.fill: parent; anchors.margins: 12; spacing: 6
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text {
                                            Layout.fillWidth: true
                                            text: AppRegistryService.downloadMessage || `Installing ${AppRegistryService.downloadingRunnerName}…`
                                            font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.text; elide: Text.ElideRight
                                        }
                                        Text {
                                            text: `${AppRegistryService.downloadPercent}%`
                                            font.family: Theme.fontMono; font.pixelSize: 11; font.weight: Font.Bold; color: Theme.blue
                                        }
                                    }
                                    Rectangle {
                                        Layout.fillWidth: true; implicitHeight: 6; radius: 3; color: Theme.cardElevatedIn(QsWindow.window)
                                        Rectangle {
                                            height: parent.height
                                            width: parent.width * Math.max(0.03, Math.min(1, AppRegistryService.downloadPercent / 100.0))
                                            radius: 3; color: Theme.blue
                                            Behavior on width { NumberAnimation { duration: 160 } }
                                        }
                                    }
                                }
                            }

                            // Installed Runners Strip
                            Text {
                                text: "INSTALLED RUNNERS"
                                font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.Bold; color: Theme.textMuted
                            }

                            ListView {
                                Layout.fillWidth: true
                                implicitHeight: Math.min(182, Math.max(62, (AppRegistryService.installedRunners || []).length * 58))
                                spacing: 6
                                clip: true
                                model: AppRegistryService.installedRunners || []

                                delegate: Rectangle {
                                    required property var modelData
                                    width: parent ? parent.width : 500
                                    height: 52
                                    radius: Theme.radiusMedium
                                    color: (modelData.isDefaultGame || modelData.isDefaultApp) ? Qt.alpha(Theme.blue, 0.13) : Theme.cardIn(QsWindow.window)
                                    border.width: 1
                                    border.color: (modelData.isDefaultGame || modelData.isDefaultApp) ? Qt.alpha(Theme.blue, 0.40) : Theme.cardBorderIn(QsWindow.window)

                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 10

                                        Rectangle {
                                            width: 30; height: 30; radius: 8
                                            color: Qt.alpha(modelData.kind === "proton" ? Theme.blue : Theme.accent, 0.15)
                                            Text {
                                                anchors.centerIn: parent
                                                text: modelData.kind === "proton" ? "󰓗" : "󰖳"
                                                font.family: Theme.fontMono; font.pixelSize: 14
                                                color: modelData.kind === "proton" ? Theme.blue : Theme.accent
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true; spacing: 2
                                            RowLayout {
                                                spacing: 6
                                                Text {
                                                    text: modelData.name || modelData.id
                                                    font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.text
                                                    elide: Text.ElideRight; Layout.maximumWidth: 270
                                                }
                                                Rectangle {
                                                    visible: modelData.archTag === "x86_64_v3" || modelData.archTag === "wow64"
                                                    implicitWidth: tagTxt.implicitWidth + 10; implicitHeight: 16; radius: 4
                                                    color: Qt.alpha(Theme.blue, 0.2)
                                                    Text { id: tagTxt; anchors.centerIn: parent; text: modelData.archTag; font.family: Theme.fontMono; font.pixelSize: 9; font.weight: Font.Bold; color: Theme.blue }
                                                }
                                                Text {
                                                    visible: (modelData.sizeBytes || 0) > 0
                                                    text: AppRegistryService.formatBytes(modelData.sizeBytes)
                                                    font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.textMuted
                                                }
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                text: modelData.path || ""
                                                font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.textMuted; elide: Text.ElideMiddle
                                            }
                                        }

                                        // Default Game / Default App toggles
                                        Rectangle {
                                            implicitWidth: dgTxt.implicitWidth + 14; implicitHeight: 26; radius: 13
                                            color: modelData.isDefaultGame ? Theme.blue : Theme.cardElevatedIn(QsWindow.window)
                                            border.width: modelData.isDefaultGame ? 0 : 1
                                            border.color: Theme.cardBorderIn(QsWindow.window)
                                            Text {
                                                id: dgTxt; anchors.centerIn: parent
                                                text: modelData.isDefaultGame ? "✓ Game Default" : "Set Game Default"
                                                font.family: Theme.fontFamily; font.pixelSize: 10; font.weight: Font.DemiBold
                                                color: modelData.isDefaultGame ? "#ffffff" : Theme.text
                                            }
                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                onClicked: AppRegistryService.setDefaultRunner("game", modelData.isDefaultGame ? "" : modelData.id)
                                            }
                                        }

                                        Rectangle {
                                            implicitWidth: daTxt.implicitWidth + 14; implicitHeight: 26; radius: 13
                                            color: modelData.isDefaultApp ? Theme.accent : Theme.cardElevatedIn(QsWindow.window)
                                            border.width: modelData.isDefaultApp ? 0 : 1
                                            border.color: Theme.cardBorderIn(QsWindow.window)
                                            Text {
                                                id: daTxt; anchors.centerIn: parent
                                                text: modelData.isDefaultApp ? "✓ App Default" : "Set App Default"
                                                font.family: Theme.fontFamily; font.pixelSize: 10; font.weight: Font.DemiBold
                                                color: modelData.isDefaultApp ? Theme.accentText : Theme.text
                                            }
                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                onClicked: AppRegistryService.setDefaultRunner("app", modelData.isDefaultApp ? "" : modelData.id)
                                            }
                                        }

                                        Rectangle {
                                            visible: !!modelData.removable
                                            implicitWidth: 28; implicitHeight: 26; radius: 13
                                            color: rDelMa.containsMouse ? Qt.alpha(Theme.indicatorBad, 0.18) : "transparent"
                                            Text {
                                                anchors.centerIn: parent; text: "󰩹"; font.family: Theme.fontMono; font.pixelSize: 13
                                                color: rDelMa.containsMouse ? Theme.indicatorBad : Theme.textMuted
                                            }
                                            MouseArea {
                                                id: rDelMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                onClicked: AppRegistryService.deleteRunner(modelData.id)
                                            }
                                        }
                                    }
                                }
                            }

                            // Source Tabs + v3 Filter
                            Flow {
                                Layout.fillWidth: true
                                spacing: 6

                                Repeater {
                                    model: [
                                        { id: "proton-cachyos", label: "Proton-CachyOS (v3)" },
                                        { id: "ge-proton",      label: "GE-Proton" },
                                        { id: "kron4ek-wine",   label: "Kron4ek Wine" },
                                        { id: "wine-ge",        label: "Wine-GE" }
                                    ]
                                    Rectangle {
                                        required property var modelData
                                        readonly property bool sel: AppRegistryService.selectedRunnerSource === modelData.id
                                        implicitWidth: srcTabTxt.implicitWidth + 20
                                        implicitHeight: 32
                                        radius: 16
                                        color: sel ? Theme.blue : (srcMa.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window))
                                        border.width: sel ? 0 : 1
                                        border.color: Theme.cardBorderIn(QsWindow.window)
                                        Text {
                                            id: srcTabTxt; anchors.centerIn: parent
                                            text: modelData.label
                                            font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: sel ? Font.DemiBold : Font.Normal
                                            color: sel ? "#ffffff" : Theme.text
                                        }
                                        MouseArea {
                                            id: srcMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: AppRegistryService.selectedRunnerSource = modelData.id
                                        }
                                    }
                                }

                                Rectangle {
                                    visible: AppRegistryService.selectedRunnerSource === "proton-cachyos"
                                    implicitWidth: v3Txt.implicitWidth + 18
                                    implicitHeight: 32
                                    radius: 16
                                    color: AppRegistryService.runnerV3Only ? Qt.alpha(Theme.accent, 0.2) : Theme.cardIn(QsWindow.window)
                                    border.width: 1
                                    border.color: AppRegistryService.runnerV3Only ? Qt.alpha(Theme.accent, 0.45) : Theme.cardBorderIn(QsWindow.window)
                                    Text {
                                        id: v3Txt; anchors.centerIn: parent
                                        text: AppRegistryService.runnerV3Only ? "✓ x86-64-v3 Only" : "x86-64-v3 Only"
                                        font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.Bold
                                        color: AppRegistryService.runnerV3Only ? Theme.accent : Theme.textMuted
                                    }
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: AppRegistryService.runnerV3Only = !AppRegistryService.runnerV3Only
                                    }
                                }
                            }

                            // Downloadable Releases List
                            ListView {
                                id: relList
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 6
                                clip: true
                                model: runnersPage.visibleReleases

                                delegate: Rectangle {
                                    required property var modelData
                                    width: relList.width
                                    height: 56
                                    radius: Theme.radiusMedium
                                    color: relMa.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : (modelData.isV3 ? Qt.tint(Theme.cardIn(QsWindow.window), Qt.alpha(Theme.blue, 0.08)) : Theme.cardIn(QsWindow.window))
                                    border.width: 1
                                    border.color: Theme.cardBorderIn(QsWindow.window)

                                    MouseArea {
                                        id: relMa; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton
                                    }

                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 14; spacing: 10

                                        ColumnLayout {
                                            Layout.fillWidth: true; spacing: 2
                                            RowLayout {
                                                spacing: 8
                                                Text {
                                                    text: modelData.name || modelData.tag
                                                    font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.text
                                                    elide: Text.ElideRight; Layout.maximumWidth: 340
                                                }
                                                Rectangle {
                                                    implicitWidth: vLbl.implicitWidth + 10; implicitHeight: 17; radius: 4
                                                    color: modelData.isV3 ? Qt.alpha(Theme.blue, 0.2) : Qt.alpha(Theme.textMuted, 0.14)
                                                    Text {
                                                        id: vLbl; anchors.centerIn: parent
                                                        text: modelData.variant || modelData.archTag
                                                        font.family: Theme.fontMono; font.pixelSize: 9; font.weight: Font.Bold
                                                        color: modelData.isV3 ? Theme.blue : Theme.textMuted
                                                    }
                                                }
                                            }
                                            Text {
                                                text: `${modelData.tag} · ${modelData.published || "Release"} · ${AppRegistryService.formatBytes(modelData.sizeBytes || 0)}`
                                                font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.textMuted
                                            }
                                        }

                                        Item { Layout.fillWidth: true }

                                        Rectangle {
                                            implicitWidth: modelData.installed ? 86 : 96
                                            implicitHeight: 30
                                            radius: 15
                                            color: modelData.installed
                                                ? Qt.alpha(Theme.indicatorGood, 0.16)
                                                : (AppRegistryService.runnerDownloading ? Theme.cardElevatedIn(QsWindow.window) : Theme.accent)

                                            RowLayout {
                                                anchors.centerIn: parent; spacing: 5
                                                Text {
                                                    text: modelData.installed ? "󰄬" : "󰇚"
                                                    font.family: Theme.fontMono; font.pixelSize: 12
                                                    color: modelData.installed ? Theme.indicatorGood : Theme.accentText
                                                }
                                                Text {
                                                    text: modelData.installed ? "Installed" : "Download"
                                                    font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.DemiBold
                                                    color: modelData.installed ? Theme.indicatorGood : Theme.accentText
                                                }
                                            }

                                            MouseArea {
                                                anchors.fill: parent
                                                enabled: !modelData.installed && !AppRegistryService.runnerDownloading
                                                cursorShape: (!modelData.installed && !AppRegistryService.runnerDownloading) ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                onClicked: AppRegistryService.installRunner(modelData)
                                            }
                                        }
                                    }
                                }

                                Text {
                                    anchors.centerIn: parent
                                    visible: runnersPage.visibleReleases.length === 0
                                    text: AppRegistryService.runnersLoading
                                        ? "Loading release catalog from GitHub…"
                                        : ((runnersPage.activeSourceObj && runnersPage.activeSourceObj.error) ? `Catalog fetch failed: ${runnersPage.activeSourceObj.error}` : "No matching builds found.")
                                    font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.textMuted
                                }
                            }
                        }
                        }
                    }

                    // ── DELETE CONFIRMATION OVERLAY ──────────────────────────
                    Rectangle {
                        anchors.fill: parent
                        visible: AppRegistryService.deleteCandidate !== null
                        color: Qt.rgba(0, 0, 0, 0.55)
                        z: 20

                        MouseArea {
                            anchors.fill: parent
                            onClicked: AppRegistryService.cancelDelete()
                        }

                        Rectangle {
                            anchors.centerIn: parent
                            width: Math.min(420, parent.width - 32)
                            implicitHeight: delCol.implicitHeight + 36
                            radius: Theme.radiusLarge
                            color: Theme.isDark ? Qt.rgba(0.11, 0.12, 0.16, 0.94) : Qt.rgba(0.97, 0.98, 1.0, 0.95)
                            border.width: 1
                            border.color: Theme.cardBorderIn(QsWindow.window)

                            MouseArea { anchors.fill: parent }

                            ColumnLayout {
                                id: delCol
                                anchors.fill: parent
                                anchors.margins: 18
                                spacing: 12

                                RowLayout {
                                    spacing: 10
                                    Text {
                                        text: "󰀨"
                                        font.family: Theme.fontMono
                                        font.pixelSize: 22
                                        color: Theme.indicatorBad
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: AppRegistryService.deleteCandidate ? `Remove "${AppRegistryService.deleteCandidate.name}"?` : ""
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 15
                                        font.weight: Font.Bold
                                        color: Theme.text
                                        elide: Text.ElideRight
                                    }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: "This removes the app shortcut from App Launcher. Shared system prefixes (shared-app / shared-game) remain intact for other apps."
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: Theme.textMuted
                                    wrapMode: Text.WordWrap
                                }

                                Item {
                                    Layout.fillWidth: true
                                    implicitHeight: 24
                                    RowLayout {
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 8
                                        Rectangle {
                                            width: 18
                                            height: 18
                                            radius: 5
                                            color: AppRegistryService.deleteRemoveFiles ? Theme.accent : Theme.cardElevatedIn(QsWindow.window)
                                            border.width: AppRegistryService.deleteRemoveFiles ? 0 : 1
                                            border.color: Theme.cardBorderIn(QsWindow.window)
                                            Text {
                                                anchors.centerIn: parent
                                                visible: AppRegistryService.deleteRemoveFiles
                                                text: "󰄬"
                                                font.family: Theme.fontMono
                                                font.pixelSize: 11
                                                color: Theme.accentText
                                            }
                                        }
                                        Text {
                                            text: "Also delete installed app files & OBB data"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 12
                                            color: Theme.text
                                        }
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: AppRegistryService.deleteRemoveFiles = !AppRegistryService.deleteRemoveFiles
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10
                                    Item { Layout.fillWidth: true }

                                    Rectangle {
                                        implicitWidth: 84
                                        implicitHeight: 34
                                        radius: 17
                                        color: Theme.cardElevatedIn(QsWindow.window)
                                        border.width: 1
                                        border.color: Theme.cardBorderIn(QsWindow.window)
                                        Text { anchors.centerIn: parent; text: "Cancel"; font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.text }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: AppRegistryService.cancelDelete()
                                        }
                                    }

                                    Rectangle {
                                        implicitWidth: 108
                                        implicitHeight: 34
                                        radius: 17
                                        color: Theme.indicatorBad
                                        Text { anchors.centerIn: parent; text: "Delete App"; font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.DemiBold; color: "#ffffff" }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: AppRegistryService.confirmDelete()
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ── SLIDE-IN EDIT INSPECTOR DRAWER ───────────────────────────
                Rectangle {
                    id: editDrawer
                    Layout.fillHeight: true
                    Layout.preferredWidth: AppRegistryService.selectedApp
                        ? (page.narrow ? page.width : Math.min(350, page.width * 0.36))
                        : 0
                    clip: true
                    color: Theme.sidebarIn(QsWindow.window)

                    Rectangle {
                        visible: AppRegistryService.selectedApp !== null && !page.narrow
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.left: parent.left
                        width: 1
                        color: Theme.cardBorderIn(QsWindow.window)
                    }

                    Behavior on Layout.preferredWidth {
                        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                    }

                    property string draftName: ""
                    property string draftComment: ""
                    property string draftIcon: ""
                    property string draftCats: ""
                    property string draftExec: ""
                    property bool customExecEdited: false

                    property string draftWamMode: "app"
                    property string draftWamSpace: "shared-app"
                    property string draftWamRunner: ""
                    property bool draftGamescope: false
                    property string draftTricks: ""

                    Connections {
                        target: AppRegistryService
                        function onSelectedAppChanged(): void {
                            const s = AppRegistryService.selectedApp
                            if (!s) return
                            editDrawer.draftName = s.name || ""
                            editDrawer.draftComment = s.comment || ""
                            editDrawer.draftIcon = s.icon || ""
                            editDrawer.draftCats = s.categories || "Utility;Application;"
                            editDrawer.draftExec = s.exec || ""
                            editDrawer.customExecEdited = false
                            editDrawer.draftWamMode = s.wamMode || "app"
                            editDrawer.draftWamSpace = s.wamSpace || s.space || "shared-app"
                            editDrawer.draftWamRunner = s.wamRunner || ""
                            editDrawer.draftGamescope = !!s.wamGamescope
                            editDrawer.draftTricks = (s.wamTricks || []).join(", ")
                        }
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 18
                        spacing: 12
                        visible: AppRegistryService.selectedApp !== null

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                Layout.fillWidth: true
                                text: "Edit App Properties"
                                font.family: Theme.fontFamily
                                font.pixelSize: 16
                                font.weight: Font.Bold
                                color: Theme.text
                            }
                            Text {
                                text: "󰅖"
                                font.family: Theme.fontMono
                                font.pixelSize: 15
                                color: Theme.textMuted
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: AppRegistryService.closeEdit()
                                }
                            }
                        }

                        Flickable {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            contentHeight: formCol.implicitHeight
                            clip: true

                            ColumnLayout {
                                id: formCol
                                width: parent.width
                                spacing: 10

                                Text { text: "Display Name"; font.family: Theme.fontFamily; font.pixelSize: 11; color: Theme.textMuted }
                                Rectangle {
                                    Layout.fillWidth: true; implicitHeight: 34; radius: Theme.radiusSmall
                                    color: Theme.cardElevatedIn(QsWindow.window)
                                    border.width: 1; border.color: Theme.cardBorderIn(QsWindow.window)
                                    TextInput {
                                        anchors.fill: parent; anchors.margins: 8
                                        text: editDrawer.draftName; onTextChanged: editDrawer.draftName = text
                                        font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.text; clip: true; selectByMouse: true
                                    }
                                }

                                Text { text: "Description"; font.family: Theme.fontFamily; font.pixelSize: 11; color: Theme.textMuted }
                                Rectangle {
                                    Layout.fillWidth: true; implicitHeight: 34; radius: Theme.radiusSmall
                                    color: Theme.cardElevatedIn(QsWindow.window)
                                    border.width: 1; border.color: Theme.cardBorderIn(QsWindow.window)
                                    TextInput {
                                        anchors.fill: parent; anchors.margins: 8
                                        text: editDrawer.draftComment; onTextChanged: editDrawer.draftComment = text
                                        font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.text; clip: true; selectByMouse: true
                                    }
                                }

                                Text { text: "Icon (Path or Theme Name)"; font.family: Theme.fontFamily; font.pixelSize: 11; color: Theme.textMuted }
                                Rectangle {
                                    Layout.fillWidth: true; implicitHeight: 34; radius: Theme.radiusSmall
                                    color: Theme.cardElevatedIn(QsWindow.window)
                                    border.width: 1; border.color: Theme.cardBorderIn(QsWindow.window)
                                    TextInput {
                                        anchors.fill: parent; anchors.margins: 8
                                        text: editDrawer.draftIcon; onTextChanged: editDrawer.draftIcon = text
                                        font.family: Theme.fontMono; font.pixelSize: 11; color: Theme.text; clip: true; selectByMouse: true
                                    }
                                }

                                // WAM Runtime Controls
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    visible: AppRegistryService.selectedApp && AppRegistryService.selectedApp.manager === "wam"
                                    spacing: 8
                                    Layout.topMargin: 4

                                    Text {
                                        text: "WINDOWS RUNTIME (WAM)"
                                        font.family: Theme.fontMono; font.pixelSize: 10; font.weight: Font.Bold; color: Theme.blue
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 4
                                        Repeater {
                                            model: ["game", "app", "installer", "cli"]
                                            Rectangle {
                                                required property string modelData
                                                readonly property bool sel: editDrawer.draftWamMode === modelData
                                                Layout.fillWidth: true; implicitHeight: 28; radius: 8
                                                color: sel ? Theme.accent : Theme.cardElevatedIn(QsWindow.window)
                                                border.width: sel ? 0 : 1; border.color: Theme.cardBorderIn(QsWindow.window)
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: modelData.toUpperCase()
                                                    font.family: Theme.fontMono; font.pixelSize: 10; font.weight: sel ? Font.Bold : Font.Normal
                                                    color: sel ? Theme.accentText : Theme.text
                                                }
                                                MouseArea {
                                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                    onClicked: {
                                                        editDrawer.draftWamMode = modelData
                                                        editDrawer.draftWamSpace = modelData === "game" ? "shared-game" : "shared-app"
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    Text { text: "Proton / Wine Runner"; font.family: Theme.fontFamily; font.pixelSize: 11; color: Theme.textMuted }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 4
                                        Repeater {
                                            model: [{ id: "", label: "Auto (Mode Default)" }].concat(AppRegistryService.runners || [])
                                            Rectangle {
                                                required property var modelData
                                                readonly property bool sel: editDrawer.draftWamRunner === (modelData.id || "")
                                                Layout.fillWidth: true; implicitHeight: 28; radius: 8
                                                color: sel ? Qt.alpha(Theme.blue, 0.18) : Theme.cardElevatedIn(QsWindow.window)
                                                border.width: sel ? 0 : 1; border.color: Theme.cardBorderIn(QsWindow.window)
                                                Text {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    anchors.left: parent.left; anchors.leftMargin: 10; anchors.right: parent.right; anchors.rightMargin: 10
                                                    text: modelData.label || modelData.id
                                                    font.family: Theme.fontFamily; font.pixelSize: 11; color: sel ? Theme.blue : Theme.text; elide: Text.ElideRight
                                                }
                                                MouseArea {
                                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                    onClicked: editDrawer.draftWamRunner = modelData.id || ""
                                                }
                                            }
                                        }
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                        visible: editDrawer.draftWamMode === "game"
                                        implicitHeight: 24
                                        RowLayout {
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 8
                                            Rectangle {
                                                width: 16; height: 16; radius: 4
                                                color: editDrawer.draftGamescope ? Theme.accent : Theme.cardElevatedIn(QsWindow.window)
                                                border.width: editDrawer.draftGamescope ? 0 : 1; border.color: Theme.cardBorderIn(QsWindow.window)
                                                Text { anchors.centerIn: parent; visible: editDrawer.draftGamescope; text: "󰄬"; font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.accentText }
                                            }
                                            Text { text: "Use Gamescope Fullscreen"; font.family: Theme.fontFamily; font.pixelSize: 11; color: Theme.text }
                                        }
                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: editDrawer.draftGamescope = !editDrawer.draftGamescope
                                        }
                                    }
                                }

                                AnidCollapsibleAdvanced {
                                    title: "Advanced Paths & Arguments"
                                    icon: "󰒓"
                                    padding: 10
                                    expanded: false

                                    Text { text: "Categories"; font.family: Theme.fontFamily; font.pixelSize: 11; color: Theme.textMuted }
                                    Rectangle {
                                        Layout.fillWidth: true; implicitHeight: 34; radius: Theme.radiusSmall
                                        color: Theme.cardElevatedIn(QsWindow.window)
                                        border.width: 1; border.color: Theme.cardBorderIn(QsWindow.window)
                                        TextInput {
                                            anchors.fill: parent; anchors.margins: 8
                                            text: editDrawer.draftCats; onTextChanged: editDrawer.draftCats = text
                                            font.family: Theme.fontMono; font.pixelSize: 11; color: Theme.text; clip: true; selectByMouse: true
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        visible: AppRegistryService.selectedApp && AppRegistryService.selectedApp.manager === "wam"
                                        spacing: 8

                                        Text { text: "Shared Wine/Proton Space"; font.family: Theme.fontFamily; font.pixelSize: 11; color: Theme.textMuted }
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            Repeater {
                                                model: ["shared-app", "shared-game"]
                                                Rectangle {
                                                    required property string modelData
                                                    readonly property bool sel: editDrawer.draftWamSpace === modelData
                                                    Layout.fillWidth: true; implicitHeight: 28; radius: 8
                                                    color: sel ? Qt.alpha(Theme.blue, 0.2) : Theme.cardElevatedIn(QsWindow.window)
                                                    border.width: sel ? 0 : 1; border.color: Theme.cardBorderIn(QsWindow.window)
                                                    Text {
                                                        anchors.centerIn: parent; text: modelData
                                                        font.family: Theme.fontMono; font.pixelSize: 10
                                                        color: sel ? Theme.blue : Theme.text
                                                    }
                                                    MouseArea {
                                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                        onClicked: editDrawer.draftWamSpace = modelData
                                                    }
                                                }
                                            }
                                        }

                                        Text { text: "Winetricks Verbs (comma separated)"; font.family: Theme.fontFamily; font.pixelSize: 11; color: Theme.textMuted }
                                        Rectangle {
                                            Layout.fillWidth: true; implicitHeight: 34; radius: Theme.radiusSmall
                                            color: Theme.cardElevatedIn(QsWindow.window)
                                            border.width: 1; border.color: Theme.cardBorderIn(QsWindow.window)
                                            TextInput {
                                                anchors.fill: parent; anchors.margins: 8
                                                text: editDrawer.draftTricks; onTextChanged: editDrawer.draftTricks = text
                                                font.family: Theme.fontMono; font.pixelSize: 11; color: Theme.text; clip: true; selectByMouse: true
                                            }
                                        }
                                    }

                                    Text { text: "Launch Command (Exec)"; font.family: Theme.fontFamily; font.pixelSize: 11; color: Theme.textMuted }
                                    Rectangle {
                                        Layout.fillWidth: true; implicitHeight: 46; radius: Theme.radiusSmall
                                        color: Theme.cardElevatedIn(QsWindow.window)
                                        border.width: 1; border.color: Theme.cardBorderIn(QsWindow.window)
                                        TextInput {
                                            anchors.fill: parent; anchors.margins: 8
                                            text: editDrawer.draftExec
                                            onTextEdited: {
                                                editDrawer.draftExec = text
                                                editDrawer.customExecEdited = true
                                            }
                                            font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.text; clip: true; selectByMouse: true
                                        }
                                    }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Rectangle {
                                Layout.fillWidth: true; implicitHeight: 36; radius: 18
                                color: Theme.cardElevatedIn(QsWindow.window)
                                border.width: 1; border.color: Theme.cardBorderIn(QsWindow.window)
                                Text { anchors.centerIn: parent; text: "Cancel"; font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.text }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: AppRegistryService.closeEdit()
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true; implicitHeight: 36; radius: 18
                                color: AppRegistryService.busy ? Theme.cardElevatedIn(QsWindow.window) : Theme.accent
                                Text { anchors.centerIn: parent; text: "Save Changes"; font.family: Theme.fontFamily; font.pixelSize: 12; font.weight: Font.DemiBold; color: Theme.accentText }
                                MouseArea {
                                    anchors.fill: parent
                                    enabled: !AppRegistryService.busy
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        const cur = AppRegistryService.selectedApp
                                        if (!cur) return
                                        AppRegistryService.saveEdit({
                                            id: cur.id,
                                            manager: cur.manager,
                                            name: editDrawer.draftName,
                                            comment: editDrawer.draftComment,
                                            icon: editDrawer.draftIcon,
                                            categories: editDrawer.draftCats,
                                            exec: editDrawer.draftExec,
                                            customExecEdited: editDrawer.customExecEdited,
                                            wamMode: editDrawer.draftWamMode,
                                            wamSpace: editDrawer.draftWamSpace,
                                            wamRunner: editDrawer.draftWamRunner,
                                            wamGamescope: editDrawer.draftGamescope,
                                            wamTricks: editDrawer.draftTricks,
                                            targetPath: cur.targetPath || ""
                                        })
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
