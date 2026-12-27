pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets

import "../components"
import "../components/ui"
import "../services"
import "../theme"

AppWindowFrame {
    id: root

    title: "Store"
    implicitWidth: 980
    implicitHeight: 660

    component StorePill: Rectangle {
        id: spRoot
        property string text: ""
        property string icon: ""
        property bool active: false
        property bool enabled: true
        property bool subtle: false
        property int horizontalPadding: 13
        signal clicked()

        implicitHeight: 30
        implicitWidth: spRow.implicitWidth + spRoot.horizontalPadding * 2
        radius: 15
        opacity: spRoot.enabled ? 1 : 0.42
        color: spRoot.active
            ? (spMouse.containsMouse ? Theme.accentHover : Theme.accent)
            : (spMouse.containsMouse
                ? Theme.cardElevatedIn(QsWindow.window)
                : (spRoot.subtle ? Qt.alpha(Theme.text, 0.06) : Theme.cardIn(QsWindow.window)))
        border.width: spRoot.active ? 0 : 1
        border.color: Theme.cardBorderIn(QsWindow.window)

        Behavior on color { ColorAnimation { duration: 130 } }

        RowLayout {
            id: spRow
            anchors.centerIn: parent
            spacing: 6

            Text {
                visible: spRoot.icon !== ""
                text: spRoot.icon
                font.family: Theme.fontMono
                font.pixelSize: 12
                color: spRoot.active ? Theme.accentText : Theme.accent
            }
            Text {
                visible: spRoot.text !== ""
                text: spRoot.text
                font.family: Theme.fontFamily
                font.pixelSize: 11
                font.weight: spRoot.active ? Font.Bold : Font.Medium
                color: spRoot.active ? Theme.accentText : Theme.text
            }
        }

        MouseArea {
            id: spMouse
            anchors.fill: parent
            hoverEnabled: true
            enabled: spRoot.enabled
            cursorShape: Qt.PointingHandCursor
            onClicked: spRoot.clicked()
        }
    }

    // Apple App Store-style GET/OPEN/Remove pill <-> Animated Circular Progress Ring + ■ Stop button
    component StoreActionControl: Item {
        id: actRoot
        property string pkg: ""
        property bool installed: false
        property string idleText: "GET"
        property string installedText: "OPEN"
        property bool darkSurface: false
        property bool compact: false
        property int pillHeight: 28
        signal triggered()

        readonly property var tx: {
            void ShellyService.activeTransactions
            return ShellyService.txForPkg(actRoot.pkg)
        }
        readonly property bool inProgress: actRoot.tx !== null
        readonly property int progressPct: actRoot.tx ? Number(actRoot.tx.progress) : -1
        property real spinPhase: 0

        readonly property real stableWidth: Math.max(compact ? 64 : 80, actLbl.implicitWidth + 24)
        implicitWidth: stableWidth
        implicitHeight: Math.max(actRoot.pillHeight, compact ? 30 : 34)
        Layout.preferredWidth: implicitWidth
        Layout.preferredHeight: implicitHeight

        // Idle Pill State (borderless)
        Rectangle {
            visible: !actRoot.inProgress
            anchors.fill: parent
            radius: height / 2
            color: {
                if (actRoot.darkSurface) {
                    return actRoot.installed
                        ? (idleMouse.containsMouse ? Qt.alpha("#ffffff", 0.30) : Qt.alpha("#ffffff", 0.22))
                        : (idleMouse.containsMouse ? Qt.alpha("#ffffff", 0.90) : "#ffffff")
                }
                if (actRoot.installedText === "Remove" && actRoot.installed) {
                    return idleMouse.containsMouse ? Qt.alpha(Theme.red, 0.22) : Qt.alpha(Theme.text, 0.08)
                }
                if (actRoot.installed) {
                    return idleMouse.containsMouse ? Qt.alpha(Theme.green, 0.24) : Qt.alpha(Theme.green, 0.14)
                }
                return idleMouse.containsMouse ? Qt.alpha(Theme.accent, 0.28) : Qt.alpha(Theme.accent, 0.16)
            }
            Behavior on color { ColorAnimation { duration: 120 } }

            Text {
                id: actLbl
                anchors.centerIn: parent
                text: actRoot.installed ? actRoot.installedText : actRoot.idleText
                font.family: Theme.fontFamily
                font.pixelSize: actRoot.compact ? 10 : 11
                font.weight: Font.Bold
                color: {
                    if (actRoot.darkSurface)
                        return actRoot.installed ? "#ffffff" : "#0f172a"
                    if (actRoot.installedText === "Remove" && actRoot.installed)
                        return idleMouse.containsMouse ? Theme.red : Theme.text
                    if (actRoot.installed)
                        return Theme.green
                    return Theme.accent
                }
            }

            MouseArea {
                id: idleMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: actRoot.triggered()
            }
        }

        // Smooth GPU-composited Progress Ring + Centered Stop Square (zero 60Hz Canvas repaint!)
        Item {
            visible: actRoot.inProgress
            anchors.fill: parent
            scale: stopMouse.containsMouse ? 1.07 : 1.0
            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

            Item {
                anchors.centerIn: parent
                width: Math.min(parent.width, parent.height) - 2
                height: width

                // Track ring
                Rectangle {
                    anchors.fill: parent
                    radius: width / 2
                    color: "transparent"
                    border.width: 2.5
                    border.color: actRoot.darkSurface ? Qt.alpha("#ffffff", 0.24) : Qt.alpha(Theme.accent, 0.22)
                }

                // Smooth GPU-rotated spinner arc
                Rectangle {
                    anchors.fill: parent
                    radius: width / 2
                    color: "transparent"
                    border.width: 2.5
                    border.color: "transparent"
                    clip: true

                    Rectangle {
                        width: parent.width
                        height: parent.height / 2
                        anchors.top: parent.top
                        color: "transparent"
                        clip: true
                        Rectangle {
                            width: parent.width
                            height: parent.width
                            radius: width / 2
                            color: "transparent"
                            border.width: 2.5
                            border.color: actRoot.darkSurface ? "#ffffff" : Theme.accent
                        }
                    }

                    RotationAnimator on rotation {
                        from: 0
                        to: 360
                        duration: 900
                        loops: Animation.Infinite
                        running: actRoot.inProgress
                    }
                }
            }

            // Centered ■ cancel square
            Rectangle {
                anchors.centerIn: parent
                width: actRoot.compact ? 8 : 9
                height: actRoot.compact ? 8 : 9
                radius: 2
                color: actRoot.darkSurface ? "#ffffff" : Theme.accent
            }

            MouseArea {
                id: stopMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (actRoot.tx && actRoot.tx.id)
                        ShellyService.cancelTransaction(actRoot.tx.id)
                }
            }
        }
    }

    Timer {
        id: deferredInstalledTimer
        interval: 900
        repeat: false
        onTriggered: {
            if (root.shown && ShellyService.installedApps.length === 0)
                ShellyService.loadInstalled()
        }
    }

    onShownChanged: {
        if (shown) {
            if (ShellyService.activeSection === "home" && ShellyService.categories.length === 0)
                ShellyService.loadHome()
            else if (ShellyService.activeSection === "flatpak" && ShellyService.flatpakResults.length === 0)
                ShellyService.loadFlatpak("", "all")
            else if (ShellyService.activeSection === "installed")
                ShellyService.loadInstalled()
            deferredInstalledTimer.restart()
        } else {
            deferredInstalledTimer.stop()
        }
    }

    contentComponent: Component {
        Item {
            id: page
            anchors.fill: parent
            focus: true

            property string zoomScreenshotUrl: ""
            property string zoomScreenshotCaption: ""
            readonly property bool narrow: page.width < 760
            property bool sidebarDrawerOpen: false

            onNarrowChanged: {
                if (!narrow)
                    sidebarDrawerOpen = false
            }

            // ── LEFT SIDEBAR (DOCKED OR DRAWER ON NARROW) ───────────────────
            Rectangle {
                id: sidePane
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: page.narrow
                    ? Math.min(264, Math.max(210, page.width * 0.80))
                    : Math.min(238, Math.max(194, root.width * 0.24))
                visible: !page.narrow || page.sidebarDrawerOpen
                z: page.narrow ? 25 : 2
                color: page.narrow
                    ? (Theme.isDark ? Qt.rgba(0.08, 0.09, 0.13, 0.94) : Qt.rgba(0.96, 0.97, 0.99, 0.95))
                    : Theme.sidebarIn(QsWindow.window)

                Rectangle {
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.right: parent.right
                    width: 1
                    color: Theme.cardBorderIn(QsWindow.window)
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 10

                        // Brand Header
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            Rectangle {
                                width: 38
                                height: 38
                                radius: 11
                                gradient: Gradient {
                                    GradientStop { position: 0.0; color: Theme.accent }
                                    GradientStop { position: 1.0; color: Qt.darker(Theme.accent, 1.35) }
                                }

                                Text {
                                    anchors.centerIn: parent
                                    text: "󰏖"
                                    font.family: Theme.fontMono
                                    font.pixelSize: 20
                                    color: Theme.accentText
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 1
                                Text {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: "Atrium Store"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 17
                                    font.weight: Font.Bold
                                    color: Theme.text
                                }
                                Text {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: "Arch · AUR · Flathub"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    color: Theme.textMuted
                                }
                            }
                        }

                        // Sidebar Quick Search Input (translucent frosted fill)
                        Rectangle {
                            Layout.fillWidth: true
                            height: 36
                            radius: 12
                            color: searchBox.activeFocus ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                            border.width: 1
                            border.color: searchBox.activeFocus ? Theme.accent : Theme.cardBorderIn(QsWindow.window)
                            Behavior on color { ColorAnimation { duration: 120 } }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 8
                                spacing: 6

                                Text {
                                    text: "󰍉"
                                    font.family: Theme.fontMono
                                    font.pixelSize: 14
                                    color: Theme.textMuted
                                }

                                TextInput {
                                    id: searchBox
                                    Layout.fillWidth: true
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: Theme.text
                                    clip: true
                                    onAccepted: {
                                        if (ShellyService.activeSection === "flatpak")
                                            ShellyService.loadFlatpak(text, ShellyService.flatpakCategory)
                                        else
                                            ShellyService.runSearch(text)
                                        page.sidebarDrawerOpen = false
                                    }

                                    Text {
                                        anchors.fill: parent
                                        visible: !searchBox.text && !searchBox.activeFocus
                                        text: ShellyService.activeSection === "flatpak"
                                            ? "Search Flathub apps…"
                                            : "Search Arch, AUR & Flathub…"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        color: Theme.textMuted
                                    }
                                }

                                Text {
                                    visible: searchBox.text !== ""
                                    text: "󰅖"
                                    font.family: Theme.fontMono
                                    font.pixelSize: 12
                                    color: Theme.textMuted
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            searchBox.text = ""
                                            if (ShellyService.activeSection === "flatpak") {
                                                ShellyService.loadFlatpak("", ShellyService.flatpakCategory)
                                            } else {
                                                ShellyService.searchQuery = ""
                                                ShellyService.activeSection = "home"
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Text {
                            text: "STORE SECTIONS"
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: Theme.textMuted
                            Layout.topMargin: 4
                        }

                        // 4 Primary Store Sections
                        Repeater {
                            model: [
                                {
                                    id: "home",
                                    label: "Linux Packages",
                                    sub: "Curated Official GUI Store",
                                    icon: "󰀻"
                                },
                                {
                                    id: "search",
                                    label: "Search (Linux & AUR)",
                                    sub: "Instant lookup · Sorted",
                                    icon: "󰍉"
                                },
                                {
                                    id: "flatpak",
                                    label: "Flatpak Store (Flathub)",
                                    sub: ShellyService.flatpakCatalogTotal > 0
                                        ? `${ShellyService.flatpakCatalogTotal} Flathub apps`
                                        : "Sandboxed Flathub Store",
                                    icon: "󰏖"
                                },
                                {
                                    id: "installed",
                                    label: "Installed & Updates",
                                    sub: `${ShellyService.installedApps.length} apps · ${ShellyService.updates.length} updates`,
                                    icon: "󰇚"
                                }
                            ]

                            Rectangle {
                                id: secCard
                                required property var modelData
                                Layout.fillWidth: true
                                height: 48
                                radius: 13
                                readonly property bool active: ShellyService.activeSection === secCard.modelData.id
                                color: active ? Theme.accent : (secHover.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : "transparent")

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    spacing: 10

                                    Text {
                                        text: secCard.modelData.icon
                                        font.family: Theme.fontMono
                                        font.pixelSize: 17
                                        color: secCard.active ? Theme.accentText : Theme.accent
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 1
                                        Text {
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            text: secCard.modelData.label
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 12
                                            font.weight: Font.Bold
                                            color: secCard.active ? Theme.accentText : Theme.text
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            text: secCard.modelData.sub
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 10
                                            color: secCard.active ? Qt.alpha(Theme.accentText, 0.82) : Theme.textMuted
                                        }
                                    }
                                }

                                MouseArea {
                                    id: secHover
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        ShellyService.activeSection = secCard.modelData.id
                                        page.sidebarDrawerOpen = false
                                        if (secCard.modelData.id === "search" && ShellyService.searchResults.length === 0) {
                                            ShellyService.runSearch("")
                                        } else if (secCard.modelData.id === "flatpak" && ShellyService.flatpakResults.length === 0) {
                                            ShellyService.loadFlatpak("", "all")
                                        } else if (secCard.modelData.id === "installed") {
                                            ShellyService.loadInstalled()
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            height: 1
                            color: Theme.cardBorderIn(QsWindow.window)
                        }

                        Text {
                            text: "CATEGORIES (OFFICIAL LINUX)"
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: Theme.textMuted
                        }

                        ListView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            spacing: 4
                            model: [{ id: "all", title: "All Featured Categories", icon: "󰕰" }].concat(ShellyService.categories)

                            delegate: Rectangle {
                                id: catItem
                                required property var modelData
                                width: ListView.view.width
                                height: 32
                                radius: 9
                                readonly property bool selected: ShellyService.activeSection === "home"
                                    && ShellyService.selectedCategoryFilter === catItem.modelData.id
                                color: selected ? Qt.alpha(Theme.accent, 0.16) : "transparent"

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 8

                                    Text {
                                        text: catItem.modelData.icon || "󰏖"
                                        font.family: Theme.fontMono
                                        font.pixelSize: 13
                                        color: catItem.selected ? Theme.accent : Theme.textMuted
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: catItem.modelData.title
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        font.weight: catItem.selected ? Font.Bold : Font.Medium
                                        color: catItem.selected ? Theme.accent : Theme.text
                                        elide: Text.ElideRight
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        ShellyService.activeSection = "home"
                                        ShellyService.selectedCategoryFilter = catItem.modelData.id
                                        page.sidebarDrawerOpen = false
                                    }
                                }
                            }
                        }
                    }
                }

                // Scrim behind floating narrow drawer
                Rectangle {
                    visible: page.narrow && page.sidebarDrawerOpen
                    anchors.fill: parent
                    color: Qt.rgba(0, 0, 0, 0.32)
                    z: 24
                    MouseArea {
                        anchors.fill: parent
                        onClicked: page.sidebarDrawerOpen = false
                    }
                }

                // ── RIGHT MAIN STORE STAGE ──────────────────────────────────
                ColumnLayout {
                    id: stageCol
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.right: parent.right
                    anchors.left: page.narrow ? parent.left : sidePane.right
                    spacing: 0

                    AnidCompactBar {
                        visible: page.narrow
                        leading: RowLayout {
                            spacing: 6
                            StorePill {
                                icon: "󰍜"
                                text: "Atrium Store"
                                subtle: !page.sidebarDrawerOpen
                                active: page.sidebarDrawerOpen
                                onClicked: page.sidebarDrawerOpen = !page.sidebarDrawerOpen
                            }
                        }
                        RowLayout {
                            spacing: 6
                            Rectangle {
                                Layout.preferredWidth: Math.min(200, Math.max(110, stageCol.width * 0.36))
                                height: 30
                                radius: 15
                                color: narrowSearchIn.activeFocus ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                                border.width: 1
                                border.color: narrowSearchIn.activeFocus ? Theme.accent : Theme.cardBorderIn(QsWindow.window)
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 8
                                    spacing: 5
                                    Text { text: "󰍉"; font.family: Theme.fontMono; font.pixelSize: 12; color: Theme.textMuted }
                                    TextInput {
                                        id: narrowSearchIn
                                        Layout.fillWidth: true
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        color: Theme.text
                                        clip: true
                                        onAccepted: {
                                            if (ShellyService.activeSection === "flatpak")
                                                ShellyService.loadFlatpak(text, ShellyService.flatpakCategory)
                                            else
                                                ShellyService.runSearch(text)
                                        }
                                        Text {
                                            anchors.fill: parent
                                            visible: !narrowSearchIn.text && !narrowSearchIn.activeFocus
                                            text: ShellyService.activeSection === "flatpak" ? "Flathub…" : "Search…"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            color: Theme.textMuted
                                            elide: Text.ElideRight
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        // ═════════════════════════════════════════════════════
                        // SECTION 1: HOME (OFFICIAL LINUX STORE)
                        // ═════════════════════════════════════════════════════
                        Flickable {
                            id: homeFlick
                            anchors.fill: parent
                            anchors.margins: page.narrow ? 14 : 20
                            visible: ShellyService.activeSection === "home"
                            contentWidth: width
                            contentHeight: homeCol.implicitHeight + 24
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            ColumnLayout {
                                id: homeCol
                                width: homeFlick.width
                                spacing: 24

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 2
                                    Text {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        text: "Discover Official Linux Apps"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 22
                                        font.weight: Font.Bold
                                        color: Theme.text
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        text: `Curated official repository applications · ${ShellyService.totalCurated} recommended packages`
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        color: Theme.textMuted
                                    }
                                }

                                GridLayout {
                                    Layout.fillWidth: true
                                    visible: ShellyService.selectedCategoryFilter === "all"
                                    columns: homeFlick.width >= 660 ? 2 : 1
                                    rowSpacing: 14
                                    columnSpacing: 14

                                    Repeater {
                                        model: ShellyService.banners

                                        Rectangle {
                                            id: bannerCard
                                            required property var modelData
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            implicitHeight: Math.max(148, bannerRow.implicitHeight + 32)
                                            radius: 20
                                            clip: true
                                            gradient: Gradient {
                                                orientation: Gradient.Horizontal
                                                GradientStop { position: 0.0; color: bannerCard.modelData.gradientStart }
                                                GradientStop { position: 1.0; color: bannerCard.modelData.gradientEnd }
                                            }

                                            RowLayout {
                                                id: bannerRow
                                                anchors.fill: parent
                                                anchors.margins: homeFlick.width < 460 ? 14 : 18
                                                spacing: homeFlick.width < 460 ? 12 : 16

                                                Rectangle {
                                                    width: homeFlick.width < 460 ? 56 : 70
                                                    height: width
                                                    radius: homeFlick.width < 460 ? 14 : 18
                                                    color: Qt.alpha("#ffffff", 0.16)

                                                    Image {
                                                        anchors.fill: parent
                                                        anchors.margins: 10
                                                        source: bannerCard.modelData.icon
                                                        fillMode: Image.PreserveAspectFit
                                                        sourceSize.width: 128
                                                        sourceSize.height: 128
                                                        asynchronous: true
                                                    }
                                                }

                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    Layout.minimumWidth: 0
                                                    spacing: 4

                                                    Text {
                                                        Layout.fillWidth: true
                                                        elide: Text.ElideRight
                                                        text: bannerCard.modelData.tag
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 10
                                                        font.weight: Font.Bold
                                                        color: "#93c5fd"
                                                    }

                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: bannerCard.modelData.title
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 18
                                                        font.weight: Font.Bold
                                                        color: "#ffffff"
                                                        elide: Text.ElideRight
                                                    }

                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: bannerCard.modelData.subtitle
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 11
                                                        color: Qt.alpha("#ffffff", 0.85)
                                                        wrapMode: Text.WordWrap
                                                        maximumLineCount: 2
                                                        elide: Text.ElideRight
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.topMargin: 4
                                                        spacing: 10

                                                        StoreActionControl {
                                                            pkg: bannerCard.modelData.pkg
                                                            installed: !!bannerCard.modelData.installed
                                                            idleText: "GET"
                                                            installedText: "OPEN"
                                                            darkSurface: true
                                                            onTriggered: {
                                                                if (bannerCard.modelData.installed)
                                                                    ShellyService.launchPackage(bannerCard.modelData.pkg, bannerCard.modelData.source || "standard")
                                                                else
                                                                    ShellyService.installPackage(bannerCard.modelData.pkg, "standard")
                                                            }
                                                        }

                                                        Text {
                                                            Layout.fillWidth: true
                                                            elide: Text.ElideRight
                                                            text: `↓ ${bannerCard.modelData.downloadsHuman} downloads`
                                                            font.family: Theme.fontMono
                                                            font.pixelSize: 10
                                                            color: Qt.alpha("#ffffff", 0.78)
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                Repeater {
                                    model: ShellyService.visibleCategories

                                    ColumnLayout {
                                        id: catSection
                                        required property var modelData
                                        Layout.fillWidth: true
                                        spacing: 12

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8

                                            Text {
                                                text: catSection.modelData.icon || "󰏖"
                                                font.family: Theme.fontMono
                                                font.pixelSize: 17
                                                color: Theme.accent
                                            }

                                            Text {
                                                text: catSection.modelData.title
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 17
                                                font.weight: Font.Bold
                                                color: Theme.text
                                            }

                                            Rectangle {
                                                height: 20
                                                radius: 10
                                                implicitWidth: cBadge.implicitWidth + 12
                                                color: Theme.cardIn(QsWindow.window)
                                                border.width: 1
                                                border.color: Theme.cardBorderIn(QsWindow.window)
                                                Text {
                                                    id: cBadge
                                                    anchors.centerIn: parent
                                                    text: `${(catSection.modelData.apps || []).length} apps`
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 10
                                                    color: Theme.textMuted
                                                }
                                            }

                                            Item { Layout.fillWidth: true }
                                        }

                                        GridLayout {
                                            Layout.fillWidth: true
                                            columns: homeFlick.width >= 820 ? 3 : (homeFlick.width >= 500 ? 2 : 1)
                                            rowSpacing: 10
                                            columnSpacing: 10

                                            Repeater {
                                                model: catSection.modelData.apps || []

                                                Rectangle {
                                                    id: appStoreCard
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    Layout.minimumWidth: 0
                                                    height: 82
                                                    radius: 15
                                                    clip: true
                                                    color: cardMouse.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                                                    border.width: 1
                                                    border.color: Theme.cardBorderIn(QsWindow.window)
                                                    Behavior on color { ColorAnimation { duration: 120 } }

                                                    MouseArea {
                                                        id: cardMouse
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                    }

                                                    RowLayout {
                                                        anchors.fill: parent
                                                        anchors.margins: 12
                                                        spacing: 12

                                                        Rectangle {
                                                            width: 50
                                                            height: 50
                                                            radius: 13
                                                            color: Qt.alpha(Theme.text, 0.05)

                                                            Image {
                                                                anchors.fill: parent
                                                                anchors.margins: 6
                                                                source: appStoreCard.modelData.icon
                                                                fillMode: Image.PreserveAspectFit
                                                                sourceSize.width: 100
                                                                sourceSize.height: 100
                                                                asynchronous: true
                                                            }
                                                        }

                                                        ColumnLayout {
                                                            Layout.fillWidth: true
                                                            Layout.minimumWidth: 0
                                                            spacing: 2

                                                            Text {
                                                                Layout.fillWidth: true
                                                                text: appStoreCard.modelData.title
                                                                font.family: Theme.fontFamily
                                                                font.pixelSize: 13
                                                                font.weight: Font.Bold
                                                                color: Theme.text
                                                                elide: Text.ElideRight
                                                            }

                                                            Text {
                                                                Layout.fillWidth: true
                                                                text: appStoreCard.modelData.description
                                                                font.family: Theme.fontFamily
                                                                font.pixelSize: 10
                                                                color: Theme.textMuted
                                                                elide: Text.ElideRight
                                                            }

                                                            Text {
                                                                Layout.fillWidth: true
                                                                elide: Text.ElideRight
                                                                text: `↓ ${appStoreCard.modelData.downloadsHuman}`
                                                                font.family: Theme.fontMono
                                                                font.pixelSize: 10
                                                                font.weight: Font.Bold
                                                                color: Theme.accent
                                                            }
                                                        }

                                                        StoreActionControl {
                                                            pkg: appStoreCard.modelData.pkg
                                                            installed: !!appStoreCard.modelData.installed
                                                            idleText: "GET"
                                                            installedText: "OPEN"
                                                            compact: true
                                                            onTriggered: {
                                                                if (appStoreCard.modelData.installed)
                                                                    ShellyService.launchPackage(appStoreCard.modelData.pkg, appStoreCard.modelData.source || "standard")
                                                                else
                                                                    ShellyService.installPackage(appStoreCard.modelData.pkg, "standard")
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

                        // ═════════════════════════════════════════════════════
                        // SECTION 2: SEARCH (LINUX & AUR)
                        // ═════════════════════════════════════════════════════
                        ColumnLayout {
                            id: searchCol
                            anchors.fill: parent
                            anchors.margins: page.narrow ? 14 : 20
                            visible: ShellyService.activeSection === "search"
                            spacing: 14

                            Flow {
                                Layout.fillWidth: true
                                spacing: 10

                                ColumnLayout {
                                    width: Math.min(searchCol.width, Math.max(200, searchCol.width >= 560 ? searchCol.width * 0.52 : searchCol.width))
                                    spacing: 2
                                    Text {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        text: ShellyService.searchQuery !== ""
                                            ? `Search Results for “${ShellyService.searchQuery}”`
                                            : "Unified Search (Linux & AUR)"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 20
                                        font.weight: Font.Bold
                                        color: Theme.text
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        text: ShellyService.searching
                                            ? "Searching repositories & AUR in parallel…"
                                            : `${ShellyService.filteredSearchResults.length} packages · Instant local icons`
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        color: Theme.textMuted
                                    }
                                }

                                Row {
                                    spacing: 6
                                    Repeater {
                                        model: [
                                            { id: "all", label: "All" },
                                            { id: "official", label: "Official" },
                                            { id: "aur", label: "AUR" },
                                            { id: "themes", label: "Themes & Icons" }
                                        ]

                                        Rectangle {
                                            id: sfChip
                                            required property var modelData
                                            height: 30
                                            radius: 15
                                            implicitWidth: sfTxt.implicitWidth + 20
                                            readonly property bool active: ShellyService.searchFilter === sfChip.modelData.id
                                            color: active ? Theme.accent : Theme.cardIn(QsWindow.window)
                                            border.width: active ? 0 : 1
                                            border.color: Theme.cardBorderIn(QsWindow.window)
                                            Behavior on color { ColorAnimation { duration: 120 } }

                                            Text {
                                                id: sfTxt
                                                anchors.centerIn: parent
                                                text: sfChip.modelData.label
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 11
                                                font.weight: sfChip.active ? Font.Bold : Font.Medium
                                                color: sfChip.active ? Theme.accentText : Theme.text
                                            }

                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: ShellyService.searchFilter = sfChip.modelData.id
                                            }
                                        }
                                    }
                                }
                            }

                            ListView {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                spacing: 10
                                model: ShellyService.filteredSearchResults

                                delegate: Rectangle {
                                    id: sResultCard
                                    required property var modelData
                                    width: ListView.view.width
                                    height: 76
                                    radius: 15
                                    clip: true
                                    color: srHover.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                                    border.width: 1
                                    border.color: Theme.cardBorderIn(QsWindow.window)
                                    Behavior on color { ColorAnimation { duration: 120 } }

                                    MouseArea {
                                        id: srHover
                                        anchors.fill: parent
                                        hoverEnabled: true
                                    }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.margins: 12
                                        spacing: 12

                                        Rectangle {
                                            width: 48
                                            height: 48
                                            radius: 13
                                            color: Qt.alpha(Theme.text, 0.05)

                                            Image {
                                                id: pkgImg
                                                anchors.fill: parent
                                                anchors.margins: 6
                                                source: sResultCard.modelData.icon || ""
                                                fillMode: Image.PreserveAspectFit
                                                sourceSize.width: 96
                                                sourceSize.height: 96
                                                asynchronous: true
                                                visible: status === Image.Ready && sResultCard.modelData.icon !== ""
                                            }

                                            Text {
                                                anchors.centerIn: parent
                                                visible: !pkgImg.visible
                                                text: sResultCard.modelData.isTheme ? "󰏘" : "󰏖"
                                                font.family: Theme.fontMono
                                                font.pixelSize: 20
                                                color: Theme.accent
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            spacing: 3

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 7

                                                Text {
                                                    text: sResultCard.modelData.title
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 14
                                                    font.weight: Font.Bold
                                                    color: Theme.text
                                                    elide: Text.ElideRight
                                                }

                                                // Subtle muted badge (no bright yellow/amber pill, no border)
                                                Rectangle {
                                                    height: 18
                                                    radius: 9
                                                    implicitWidth: repoBadgeTxt.implicitWidth + 12
                                                    color: Qt.alpha(Theme.text, 0.08)

                                                    Text {
                                                        id: repoBadgeTxt
                                                        anchors.centerIn: parent
                                                        text: sResultCard.modelData.official
                                                            ? `Official · ${sResultCard.modelData.repo}`
                                                            : "AUR"
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 10
                                                        font.weight: Font.Medium
                                                        color: Theme.textMuted
                                                    }
                                                }

                                                Text {
                                                    Layout.fillWidth: true
                                                    elide: Text.ElideRight
                                                    text: `${sResultCard.modelData.pkg} · v${sResultCard.modelData.version}`
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 10
                                                    color: Theme.textMuted
                                                }
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                text: sResultCard.modelData.description || "Linux package"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                color: Theme.textMuted
                                                elide: Text.ElideRight
                                            }
                                        }

                                        ColumnLayout {
                                            visible: searchCol.width >= 560
                                            Layout.preferredWidth: 78
                                            spacing: 1
                                            Text {
                                                Layout.alignment: Qt.AlignRight
                                                text: `↓ ${sResultCard.modelData.downloadsHuman}`
                                                font.family: Theme.fontMono
                                                font.pixelSize: 12
                                                font.weight: Font.Bold
                                                color: Theme.text
                                            }
                                            Text {
                                                Layout.alignment: Qt.AlignRight
                                                text: "downloads"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 10
                                                color: Theme.textMuted
                                            }
                                        }

                                        StorePill {
                                            visible: !!sResultCard.modelData.installed && ShellyService.txForPkg(sResultCard.modelData.pkg) === null
                                            subtle: true
                                            implicitHeight: 28
                                            text: "Open"
                                            onClicked: ShellyService.launchPackage(
                                                sResultCard.modelData.pkg,
                                                sResultCard.modelData.official ? "standard" : "aur"
                                            )
                                        }

                                        StoreActionControl {
                                            pkg: sResultCard.modelData.pkg
                                            installed: !!sResultCard.modelData.installed
                                            idleText: "Get"
                                            installedText: "Remove"
                                            onTriggered: {
                                                const src = sResultCard.modelData.official ? "standard" : "aur"
                                                if (sResultCard.modelData.installed)
                                                    ShellyService.removePackage(sResultCard.modelData.pkg, src, "system")
                                                else
                                                    ShellyService.installPackage(sResultCard.modelData.pkg, src)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ═════════════════════════════════════════════════════
                        // SECTION 3: FLATPAK STORE (FLATHUB APPSTREAM)
                        // ═════════════════════════════════════════════════════
                        ColumnLayout {
                            id: fpListCol
                            anchors.fill: parent
                            anchors.margins: page.narrow ? 14 : 20
                            visible: ShellyService.activeSection === "flatpak" && ShellyService.selectedFlatpakCard === null
                            spacing: 14

                            Flow {
                                Layout.fillWidth: true
                                spacing: 10

                                ColumnLayout {
                                    width: Math.min(fpListCol.width, Math.max(200, fpListCol.width >= 520 ? fpListCol.width - 210 : fpListCol.width))
                                    spacing: 2
                                    Text {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        text: "Flatpak Store · Flathub"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 20
                                        font.weight: Font.Bold
                                        color: Theme.text
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        text: ShellyService.loadingFlatpak
                                            ? "Loading Flathub AppStream catalog…"
                                            : `${ShellyService.flatpakResults.length} shown · ${ShellyService.flatpakCatalogTotal} apps indexed · Click any app for screenshots & details`
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        color: Theme.textMuted
                                    }
                                }

                                StorePill {
                                    implicitHeight: 30
                                    active: ShellyService.flatpakUserScope
                                    text: ShellyService.flatpakUserScope ? "Scope: User (Fast)" : "Scope: System (Admin)"
                                    onClicked: ShellyService.flatpakUserScope = !ShellyService.flatpakUserScope
                                }
                            }

                            // Inline Flathub search bar + category filter row
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                Rectangle {
                                    Layout.preferredWidth: Math.min(280, Math.max(140, fpListCol.width * 0.36))
                                    height: 34
                                    radius: 10
                                    color: fpSearchIn.activeFocus ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                                    border.width: 1
                                    border.color: fpSearchIn.activeFocus ? Theme.accent : Theme.cardBorderIn(QsWindow.window)
                                    Behavior on color { ColorAnimation { duration: 120 } }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 8
                                        spacing: 6
                                        Text { text: "󰍉"; font.family: Theme.fontMono; font.pixelSize: 13; color: Theme.textMuted }
                                        TextInput {
                                            id: fpSearchIn
                                            Layout.fillWidth: true
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 12
                                            color: Theme.text
                                            clip: true
                                            text: ShellyService.flatpakQuery
                                            onAccepted: ShellyService.loadFlatpak(text, ShellyService.flatpakCategory)

                                            Text {
                                                anchors.fill: parent
                                                visible: !fpSearchIn.text && !fpSearchIn.activeFocus
                                                text: "Search Flathub (e.g. Obsidian, Spotify)…"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 11
                                                color: Theme.textMuted
                                                elide: Text.ElideRight
                                            }
                                        }
                                        Text {
                                            visible: fpSearchIn.text !== ""
                                            text: "󰅖"
                                            font.family: Theme.fontMono
                                            font.pixelSize: 11
                                            color: Theme.textMuted
                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    fpSearchIn.text = ""
                                                    ShellyService.loadFlatpak("", ShellyService.flatpakCategory)
                                                }
                                            }
                                        }
                                    }
                                }

                                Flickable {
                                    Layout.fillWidth: true
                                    height: 32
                                    contentWidth: fpCatRow.implicitWidth
                                    clip: true

                                    RowLayout {
                                        id: fpCatRow
                                        spacing: 6

                                        Repeater {
                                            model: [
                                                { id: "all", label: "All" },
                                                { id: "AudioVideo", label: "Audio & Video" },
                                                { id: "Development", label: "Developer" },
                                                { id: "Game", label: "Games" },
                                                { id: "Graphics", label: "Graphics" },
                                                { id: "Network", label: "Internet" },
                                                { id: "Office", label: "Office" },
                                                { id: "Utility", label: "Utilities" }
                                            ]
                                            delegate: StorePill {
                                                required property var modelData
                                                implicitHeight: 30
                                                text: modelData.label
                                                active: ShellyService.flatpakCategory === modelData.id
                                                onClicked: ShellyService.loadFlatpak(fpSearchIn.text, modelData.id)
                                            }
                                        }
                                    }
                                }
                            }

                            // Responsive Borderless Flatpak Store Grid
                            GridView {
                                id: fpGrid
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                cellWidth: width >= 540 ? Math.floor(width / 2) : width
                                cellHeight: 92
                                model: ShellyService.flatpakResults

                                delegate: Item {
                                    id: fpCell
                                    required property var modelData
                                    width: GridView.view.cellWidth - (GridView.view.width >= 540 ? 10 : 0)
                                    height: 82

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: 15
                                        clip: true
                                        color: fpHover.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                                        border.width: 1
                                        border.color: Theme.cardBorderIn(QsWindow.window)
                                        Behavior on color { ColorAnimation { duration: 120 } }

                                        MouseArea {
                                            id: fpHover
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: ShellyService.inspectFlatpak(fpCell.modelData)
                                        }

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: 12
                                            spacing: 12

                                            Rectangle {
                                                width: 48
                                                height: 48
                                                radius: 13
                                                color: Qt.alpha(Theme.text, 0.05)

                                                Image {
                                                    id: fpImg
                                                    anchors.fill: parent
                                                    anchors.margins: 6
                                                    source: fpCell.modelData.icon || ""
                                                    fillMode: Image.PreserveAspectFit
                                                    sourceSize.width: 96
                                                    sourceSize.height: 96
                                                    asynchronous: true
                                                    visible: status === Image.Ready && fpCell.modelData.icon !== ""
                                                }
                                                Text {
                                                    anchors.centerIn: parent
                                                    visible: !fpImg.visible
                                                    text: "󰏖"
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 21
                                                    color: Theme.accent
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                spacing: 2

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 6
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: fpCell.modelData.title || fpCell.modelData.id
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 13
                                                        font.weight: Font.Bold
                                                        color: Theme.text
                                                        elide: Text.ElideRight
                                                    }
                                                    Rectangle {
                                                        height: 18
                                                        radius: 9
                                                        Layout.maximumWidth: 132
                                                        implicitWidth: fpTagTxt.implicitWidth + 10
                                                        color: Qt.alpha(Theme.text, 0.08)
                                                        Text {
                                                            id: fpTagTxt
                                                            anchors.centerIn: parent
                                                            width: Math.min(implicitWidth, 122)
                                                            elide: Text.ElideRight
                                                            horizontalAlignment: Text.AlignHCenter
                                                            text: fpCell.modelData.installed
                                                                ? "Installed"
                                                                : (fpCell.modelData.developer || "Flathub")
                                                            font.family: Theme.fontMono
                                                            font.pixelSize: 9
                                                            color: fpCell.modelData.installed ? Theme.green : Theme.textMuted
                                                        }
                                                    }
                                                }

                                                Text {
                                                    Layout.fillWidth: true
                                                    text: fpCell.modelData.summary || fpCell.modelData.id
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 11
                                                    color: Theme.textMuted
                                                    elide: Text.ElideRight
                                                }

                                                Text {
                                                    Layout.fillWidth: true
                                                    text: fpCell.modelData.id
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 9
                                                    color: Qt.alpha(Theme.textMuted, 0.72)
                                                    elide: Text.ElideRight
                                                }
                                            }

                                            StoreActionControl {
                                                pkg: fpCell.modelData.id
                                                installed: !!fpCell.modelData.installed
                                                idleText: "GET"
                                                installedText: "Remove"
                                                compact: true
                                                onTriggered: {
                                                    if (fpCell.modelData.installed)
                                                        ShellyService.removePackage(fpCell.modelData.id, "flatpak", fpCell.modelData.installLevel || "user")
                                                    else
                                                        ShellyService.installPackage(fpCell.modelData.id, "flatpak")
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ═════════════════════════════════════════════════════
                        // SECTION 3B: DEDICATED FLATPAK APP PAGE (SCREENSHOTS + METADATA)
                        // ═════════════════════════════════════════════════════
                        Flickable {
                            id: fpDetailFlick
                            anchors.fill: parent
                            anchors.margins: page.narrow ? 14 : 20
                            visible: ShellyService.activeSection === "flatpak" && ShellyService.selectedFlatpakCard !== null
                            contentWidth: width
                            contentHeight: fpDetailCol.implicitHeight + 28
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            readonly property var card: ShellyService.selectedFlatpakCard || ({})
                            readonly property var meta: ShellyService.selectedFlatpakMeta || ({})
                            readonly property var screenshots: (meta && meta.screenshots) ? meta.screenshots : []
                            readonly property string resolvedDev: (meta && meta.developer) ? meta.developer : (card.developer || "Flathub Contributor")
                            readonly property string resolvedLicense: (meta && meta.license) ? meta.license : (card.license || "Open Source")

                            ColumnLayout {
                                id: fpDetailCol
                                width: fpDetailFlick.width
                                spacing: 18

                                // Back button + scope row
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10

                                    StorePill {
                                        icon: "󰁍"
                                        text: "Back to Flathub"
                                        onClicked: ShellyService.closeFlatpakDetail()
                                    }

                                    Item { Layout.fillWidth: true }

                                    StorePill {
                                        visible: !!(fpDetailFlick.meta && fpDetailFlick.meta.homepage)
                                        icon: "󰖟"
                                        text: "Website"
                                        subtle: true
                                        onClicked: Quickshell.execDetached(["xdg-open", fpDetailFlick.meta.homepage])
                                    }

                                    StorePill {
                                        active: ShellyService.flatpakUserScope
                                        text: ShellyService.flatpakUserScope ? "Scope: User" : "Scope: System"
                                        onClicked: ShellyService.flatpakUserScope = !ShellyService.flatpakUserScope
                                    }
                                }

                                // Hero Header Card (translucent frosted fill)
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: heroInner.implicitHeight + 36
                                    radius: 20
                                    color: Theme.cardIn(QsWindow.window)
                                    border.width: 1
                                    border.color: Theme.cardBorderIn(QsWindow.window)

                                    Flow {
                                        id: heroInner
                                        anchors.fill: parent
                                        anchors.margins: 18
                                        spacing: 18

                                        Rectangle {
                                            width: 80
                                            height: 80
                                            radius: 19
                                            color: Qt.alpha(Theme.text, 0.05)

                                            Image {
                                                id: detailHeroImg
                                                anchors.fill: parent
                                                anchors.margins: 10
                                                source: fpDetailFlick.card.icon || ""
                                                fillMode: Image.PreserveAspectFit
                                                sourceSize.width: 144
                                                sourceSize.height: 144
                                                visible: status === Image.Ready && (fpDetailFlick.card.icon || "") !== ""
                                            }
                                            Text {
                                                anchors.centerIn: parent
                                                visible: !detailHeroImg.visible
                                                text: "󰏖"
                                                font.family: Theme.fontMono
                                                font.pixelSize: 32
                                                color: Theme.accent
                                            }
                                        }

                                        ColumnLayout {
                                            width: Math.max(220, heroInner.width - 104)
                                            spacing: 5

                                            Text {
                                                Layout.fillWidth: true
                                                wrapMode: Text.WordWrap
                                                text: fpDetailFlick.card.title || fpDetailFlick.card.id || ""
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 23
                                                font.weight: Font.Bold
                                                color: Theme.text
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                elide: Text.ElideRight
                                                text: `${fpDetailFlick.resolvedDev} · ${fpDetailFlick.card.id || ""}`
                                                font.family: Theme.fontMono
                                                font.pixelSize: 11
                                                color: Theme.accent
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                wrapMode: Text.WordWrap
                                                text: fpDetailFlick.card.summary || ""
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 13
                                                color: Theme.textMuted
                                            }

                                            RowLayout {
                                                Layout.topMargin: 6
                                                spacing: 10

                                                StoreActionControl {
                                                    pkg: fpDetailFlick.card.id || ""
                                                    installed: !!fpDetailFlick.card.installed
                                                    idleText: "GET"
                                                    installedText: "Remove"
                                                    pillHeight: 32
                                                    onTriggered: {
                                                        const c = fpDetailFlick.card
                                                        if (!c || !c.id) return
                                                        if (c.installed)
                                                            ShellyService.removePackage(c.id, "flatpak", c.installLevel || "user")
                                                        else
                                                            ShellyService.installPackage(c.id, "flatpak")
                                                    }
                                                }

                                                StorePill {
                                                    visible: !!fpDetailFlick.card.installed
                                                    active: true
                                                    icon: "󰐊"
                                                    text: "Open App"
                                                    onClicked: Quickshell.execDetached(["flatpak", "run", fpDetailFlick.card.id])
                                                }

                                                Rectangle {
                                                    visible: !!(fpDetailFlick.meta && fpDetailFlick.meta.verified)
                                                    height: 24
                                                    radius: 12
                                                    implicitWidth: verTxt.implicitWidth + 14
                                                    color: Qt.alpha(Theme.green, 0.14)
                                                    Text {
                                                        id: verTxt
                                                        anchors.centerIn: parent
                                                        text: "✓ Verified Publisher"
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 10
                                                        font.weight: Font.Bold
                                                        color: Theme.green
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Metadata Info Bento Row
                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: fpDetailCol.width >= 600 ? 3 : 1
                                    rowSpacing: 10
                                    columnSpacing: 10

                                    Repeater {
                                        model: [
                                            {
                                                k: "DOWNLOAD SIZE",
                                                v: ShellyService.loadingFlatpakMeta ? "Checking…" : ((fpDetailFlick.meta && fpDetailFlick.meta.downloadSizeHuman) || "—")
                                            },
                                            {
                                                k: "INSTALLED SIZE",
                                                v: ShellyService.loadingFlatpakMeta ? "Checking…" : ((fpDetailFlick.meta && fpDetailFlick.meta.installedSizeHuman) || "—")
                                            },
                                            {
                                                k: "LICENSE",
                                                v: fpDetailFlick.resolvedLicense || "Open Source"
                                            }
                                        ]

                                        Rectangle {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            height: 58
                                            radius: 14
                                            color: Theme.cardIn(QsWindow.window)
                                            border.width: 1
                                            border.color: Theme.cardBorderIn(QsWindow.window)

                                            ColumnLayout {
                                                anchors.fill: parent
                                                anchors.margins: 12
                                                spacing: 2
                                                Text {
                                                    text: modelData.k
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 9
                                                    font.weight: Font.Bold
                                                    color: Theme.textMuted
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    elide: Text.ElideRight
                                                    text: modelData.v
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 13
                                                    font.weight: Font.Bold
                                                    color: Theme.text
                                                }
                                            }
                                        }
                                    }
                                }

                                // Preview Screenshots Gallery
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    visible: ShellyService.loadingFlatpakMeta || fpDetailFlick.screenshots.length > 0
                                    spacing: 10

                                    Text {
                                        text: fpDetailFlick.screenshots.length > 0
                                            ? `PREVIEW PHOTOS (${fpDetailFlick.screenshots.length})`
                                            : "PREVIEW PHOTOS · LOADING…"
                                        font.family: Theme.fontMono
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                        color: Theme.textMuted
                                    }

                                    Flickable {
                                        Layout.fillWidth: true
                                        height: 224
                                        contentWidth: shotsRow.implicitWidth
                                        clip: true
                                        visible: fpDetailFlick.screenshots.length > 0

                                        Row {
                                            id: shotsRow
                                            spacing: 12

                                            Repeater {
                                                model: fpDetailFlick.screenshots

                                                Rectangle {
                                                    id: shotCard
                                                    required property var modelData
                                                    width: shotImg.status === Image.Ready && shotImg.implicitHeight > 0
                                                        ? Math.min(440, Math.max(220, Math.round(210 * (shotImg.implicitWidth / shotImg.implicitHeight))))
                                                        : 336
                                                    height: 210
                                                    radius: 15
                                                    clip: true
                                                    color: Theme.cardIn(QsWindow.window)
                                                    border.width: 1
                                                    border.color: Theme.cardBorderIn(QsWindow.window)

                                                    Image {
                                                        id: shotImg
                                                        anchors.fill: parent
                                                        source: shotCard.modelData.thumb || shotCard.modelData.url || ""
                                                        sourceSize.width: 720
                                                        sourceSize.height: 450
                                                        cache: false
                                                        fillMode: Image.PreserveAspectCrop
                                                        asynchronous: true
                                                    }

                                                    Text {
                                                        anchors.centerIn: parent
                                                        visible: shotImg.status === Image.Loading
                                                        text: "Loading preview…"
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 11
                                                        color: Theme.textMuted
                                                    }

                                                    Rectangle {
                                                        anchors.left: parent.left
                                                        anchors.right: parent.right
                                                        anchors.bottom: parent.bottom
                                                        height: capTxt.implicitHeight + 14
                                                        visible: (shotCard.modelData.caption || "") !== ""
                                                        color: Qt.rgba(0.04, 0.05, 0.08, 0.72)

                                                        Text {
                                                            id: capTxt
                                                            anchors.fill: parent
                                                            anchors.margins: 7
                                                            text: shotCard.modelData.caption || ""
                                                            font.family: Theme.fontFamily
                                                            font.pixelSize: 10
                                                            color: "#f8fafc"
                                                            elide: Text.ElideRight
                                                        }
                                                    }

                                                    MouseArea {
                                                        anchors.fill: parent
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: {
                                                            page.zoomScreenshotUrl = shotCard.modelData.url || shotCard.modelData.thumb || ""
                                                            page.zoomScreenshotCaption = shotCard.modelData.caption || ""
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Full App Description
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: descCol.implicitHeight + 28
                                    radius: 16
                                    color: Theme.cardIn(QsWindow.window)
                                    border.width: 1
                                    border.color: Theme.cardBorderIn(QsWindow.window)

                                    ColumnLayout {
                                        id: descCol
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 8

                                        Text {
                                            text: "ABOUT THIS APPLICATION"
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            font.weight: Font.Bold
                                            color: Theme.textMuted
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            wrapMode: Text.WordWrap
                                            lineHeight: 1.35
                                            text: (fpDetailFlick.meta && fpDetailFlick.meta.description)
                                                ? fpDetailFlick.meta.description
                                                : (fpDetailFlick.card.summary || "No additional description provided.")
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 13
                                            color: Theme.text
                                        }
                                    }
                                }

                                // Sandbox Permissions (translucent frosted chips)
                                Rectangle {
                                    Layout.fillWidth: true
                                    visible: !!(fpDetailFlick.meta && fpDetailFlick.meta.permissions && fpDetailFlick.meta.permissions.length > 0)
                                    implicitHeight: permCol.implicitHeight + 28
                                    radius: 16
                                    color: Theme.cardIn(QsWindow.window)
                                    border.width: 1
                                    border.color: Theme.cardBorderIn(QsWindow.window)

                                    ColumnLayout {
                                        id: permCol
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 10

                                        Text {
                                            text: "SANDBOX PERMISSIONS"
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            font.weight: Font.Bold
                                            color: Theme.textMuted
                                        }

                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 6
                                            Repeater {
                                                model: (fpDetailFlick.meta && fpDetailFlick.meta.permissions) ? fpDetailFlick.meta.permissions : []
                                                delegate: Rectangle {
                                                    required property string modelData
                                                    radius: 9
                                                    color: Theme.cardElevatedIn(QsWindow.window)
                                                    border.width: 1
                                                    border.color: Theme.cardBorderIn(QsWindow.window)
                                                    implicitWidth: permChipTxt.implicitWidth + 14
                                                    implicitHeight: 24
                                                    Text {
                                                        id: permChipTxt
                                                        anchors.centerIn: parent
                                                        text: modelData
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 10
                                                        color: Theme.text
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ═════════════════════════════════════════════════════
                        // SECTION 4: INSTALLED APPS, UPDATES & INDEX STATUS
                        // ═════════════════════════════════════════════════════
                        ColumnLayout {
                            id: instCol
                            anchors.fill: parent
                            anchors.margins: page.narrow ? 14 : 20
                            visible: ShellyService.activeSection === "installed"
                            spacing: 14

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: healthWrap.implicitHeight + 28
                                radius: 16
                                color: Theme.cardIn(QsWindow.window)
                                border.width: 1
                                border.color: Theme.cardBorderIn(QsWindow.window)

                                Flow {
                                    id: healthWrap
                                    anchors.fill: parent
                                    anchors.margins: 14
                                    spacing: 12

                                    RowLayout {
                                        width: Math.min(healthWrap.width, Math.max(200, healthWrap.width >= 520 ? healthWrap.width - 270 : healthWrap.width))
                                        spacing: 12

                                        Rectangle {
                                            width: 40
                                            height: 40
                                            radius: 11
                                            color: Qt.alpha(Theme.accent, 0.14)
                                            Text {
                                                anchors.centerIn: parent
                                                text: "󰏘"
                                                font.family: Theme.fontMono
                                                font.pixelSize: 18
                                                color: Theme.accent
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            spacing: 2
                                            Text {
                                                Layout.fillWidth: true
                                                elide: Text.ElideRight
                                                text: "System Packages, Flatpaks & Icon Cache"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 14
                                                font.weight: Font.Bold
                                                color: Theme.text
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                wrapMode: Text.WordWrap
                                                text: `Theme: ${ShellyService.activeTheme} · ${ShellyService.iconIndexCount} cached icons · ${ShellyService.flatpakInstalledCount} Flatpaks · Pure Rust`
                                                font.family: Theme.fontMono
                                                font.pixelSize: 10
                                                color: Theme.textMuted
                                            }
                                        }
                                    }

                                    Row {
                                        spacing: 8
                                        StorePill {
                                            icon: "󰇚"
                                            active: ShellyService.updates.length > 0
                                            text: `Upgrade (${ShellyService.updates.length})`
                                            implicitHeight: 30
                                            onClicked: ShellyService.upgradeAll()
                                        }
                                        StorePill {
                                            icon: "󰑐"
                                            subtle: true
                                            text: ShellyService.rebuildingIndex ? "Indexing…" : "Rebuild Cache"
                                            implicitHeight: 30
                                            onClicked: ShellyService.rebuildLocalIndex()
                                        }
                                    }
                                }
                            }

                            // Pending Updates Chips Row (borderless)
                            Rectangle {
                                visible: (ShellyService.updates || []).length > 0
                                Layout.fillWidth: true
                                implicitHeight: 44
                                radius: 12
                                color: Qt.alpha(Theme.accent, 0.09)

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    spacing: 8
                                    Text {
                                        text: "AVAILABLE UPDATES:"
                                        font.family: Theme.fontMono
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                        color: Theme.accent
                                    }
                                    Flickable {
                                        Layout.fillWidth: true
                                        height: 28
                                        contentWidth: updRow.implicitWidth
                                        clip: true
                                        RowLayout {
                                            id: updRow
                                            spacing: 6
                                            Repeater {
                                                model: ShellyService.updates || []
                                                delegate: Rectangle {
                                                    required property var modelData
                                                    radius: 8
                                                    color: Theme.cardElevatedIn(QsWindow.window)
                                                    border.width: 1
                                                    border.color: Theme.cardBorderIn(QsWindow.window)
                                                    implicitWidth: updTxt.implicitWidth + 14
                                                    implicitHeight: 24
                                                    Text {
                                                        id: updTxt
                                                        anchors.centerIn: parent
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 10
                                                        color: Theme.text
                                                        text: `${modelData.title || modelData.pkg} ${modelData.oldVersion} → ${modelData.newVersion}`
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Live Search + Filter Pills for ALL installed packages
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 34
                                    radius: 10
                                    color: instSearchIn.activeFocus ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                                    border.width: 1
                                    border.color: instSearchIn.activeFocus ? Theme.accent : Theme.cardBorderIn(QsWindow.window)

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 8
                                        spacing: 6

                                        Text {
                                            text: "󰍉"
                                            font.family: Theme.fontMono
                                            font.pixelSize: 13
                                            color: Theme.textMuted
                                        }

                                        TextInput {
                                            id: instSearchIn
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            verticalAlignment: TextInput.AlignVCenter
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 13
                                            color: Theme.text
                                            clip: true
                                            text: ShellyService.installedQuery
                                            onTextChanged: ShellyService.installedQuery = text

                                            Text {
                                                anchors.fill: parent
                                                verticalAlignment: Text.AlignVCenter
                                                visible: !instSearchIn.text && !instSearchIn.activeFocus
                                                text: `Search all ${ShellyService.installedTotalCount || ShellyService.installedApps.length} installed packages…`
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                color: Theme.textMuted
                                            }
                                        }

                                        Text {
                                            visible: instSearchIn.text !== ""
                                            text: "󰅖"
                                            font.family: Theme.fontMono
                                            font.pixelSize: 12
                                            color: Theme.textMuted
                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: { instSearchIn.text = ""; ShellyService.installedQuery = "" }
                                            }
                                        }
                                    }
                                }

                                Repeater {
                                    model: [
                                        { id: "app", label: `Apps (${ShellyService.installedAppCount})` },
                                        { id: "explicit", label: `Explicit (${ShellyService.installedExplicitCount})` },
                                        { id: "all", label: `All (${ShellyService.installedTotalCount || ShellyService.installedApps.length})` },
                                        { id: "aur", label: "AUR" },
                                        { id: "flatpak", label: `Flatpak (${ShellyService.flatpakInstalledCount})` }
                                    ]
                                    delegate: StorePill {
                                        required property var modelData
                                        text: modelData.label
                                        active: ShellyService.installedFilter === modelData.id
                                        subtle: ShellyService.installedFilter !== modelData.id
                                        implicitHeight: 30
                                        onClicked: ShellyService.installedFilter = modelData.id
                                    }
                                }
                            }

                            Text {
                                text: `SHOWING ${ShellyService.filteredInstalledApps.length} OF ${ShellyService.installedTotalCount || ShellyService.installedApps.length} INSTALLED PACKAGES`
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                color: Theme.textMuted
                            }

                            GridView {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                cellWidth: width >= 820 ? Math.floor(width / 3) : (width >= 480 ? Math.floor(width / 2) : width)
                                cellHeight: 74
                                model: ShellyService.filteredInstalledApps

                                delegate: Item {
                                    id: instCard
                                    required property var modelData
                                    width: GridView.view.cellWidth - (GridView.view.cellWidth < GridView.view.width ? 10 : 0)
                                    height: 64

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: 14
                                        clip: true
                                        color: instHover.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                                        border.width: 1
                                        border.color: Theme.cardBorderIn(QsWindow.window)
                                        Behavior on color { ColorAnimation { duration: 120 } }

                                        MouseArea {
                                            id: instHover
                                            anchors.fill: parent
                                            hoverEnabled: true
                                        }

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.margins: 10
                                            spacing: 10

                                            Rectangle {
                                                width: 36
                                                height: 36
                                                radius: 10
                                                color: Qt.alpha(Theme.text, 0.05)

                                                Image {
                                                    anchors.fill: parent
                                                    anchors.margins: 6
                                                    source: instCard.modelData.icon || ""
                                                    fillMode: Image.PreserveAspectFit
                                                    sourceSize.width: 64
                                                    sourceSize.height: 64
                                                    cache: false
                                                    asynchronous: true
                                                }
                                            }

                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                spacing: 1
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: instCard.modelData.title
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 12
                                                    font.weight: Font.Bold
                                                    color: Theme.text
                                                    elide: Text.ElideRight
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: instCard.modelData.source === "flatpak"
                                                        ? `Flatpak (${instCard.modelData.installLevel || "user"})`
                                                        : instCard.modelData.pkg
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 10
                                                    color: instCard.modelData.source === "flatpak" ? Theme.accent : Theme.textMuted
                                                    elide: Text.ElideRight
                                                }
                                            }

                                            StorePill {
                                                visible: ShellyService.txForPkg(instCard.modelData.pkg) === null
                                                subtle: true
                                                implicitHeight: 26
                                                horizontalPadding: 10
                                                text: "Open"
                                                onClicked: ShellyService.launchPackage(
                                                    instCard.modelData.pkg,
                                                    instCard.modelData.source || "standard"
                                                )
                                            }

                                            StoreActionControl {
                                                pkg: instCard.modelData.pkg
                                                installed: true
                                                idleText: "GET"
                                                installedText: "Remove"
                                                compact: true
                                                onTriggered: ShellyService.removePackage(
                                                    instCard.modelData.pkg,
                                                    instCard.modelData.source || "standard",
                                                    instCard.modelData.installLevel || "system"
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ── Preview Photo Fullscreen Lightbox ─────────────────
                        Rectangle {
                            visible: page.zoomScreenshotUrl !== ""
                            anchors.fill: parent
                            color: Qt.rgba(0.02, 0.03, 0.05, 0.86)
                            z: 28

                            MouseArea {
                                anchors.fill: parent
                                onClicked: page.zoomScreenshotUrl = ""
                            }

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 28
                                spacing: 12

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text {
                                        Layout.fillWidth: true
                                        text: page.zoomScreenshotCaption || "App Preview"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 13
                                        font.weight: Font.DemiBold
                                        color: "#f8fafc"
                                        elide: Text.ElideRight
                                    }
                                    StorePill {
                                        text: "Close"
                                        onClicked: page.zoomScreenshotUrl = ""
                                    }
                                }

                                Image {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    source: page.zoomScreenshotUrl
                                    sourceSize.width: 1600
                                    sourceSize.height: 1200
                                    cache: false
                                    fillMode: Image.PreserveAspectFit
                                    asynchronous: true
                                }
                            }
                        }

                        // Toast Notification Banner (borderless)
                        Rectangle {
                            anchors.bottom: parent.bottom
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottomMargin: 14
                            visible: ShellyService.statusToast !== ""
                            height: 34
                            radius: 17
                            color: Qt.alpha("#0b0d14", 0.92)
                            implicitWidth: shToastTxt.implicitWidth + 28
                            z: 30

                            Text {
                                id: shToastTxt
                                anchors.centerIn: parent
                                text: ShellyService.statusToast
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                color: "#ffffff"
                            }
                        }
                    }

                    // ── PERSISTENT BOTTOM IN-BACKEND TRANSACTION BAR (ZERO TERMINALS) ──
                    Rectangle {
                        id: txBar
                        visible: (ShellyService.activeTransactions || []).length > 0
                        Layout.fillWidth: true
                        readonly property var headTx: ShellyService.displayTx
                        implicitHeight: txBarCol.implicitHeight + 16
                        color: Theme.sidebarIn(QsWindow.window)

                        Rectangle {
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            height: 1
                            color: Theme.cardBorderIn(QsWindow.window)
                        }

                        ColumnLayout {
                            id: txBarCol
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 8

                            // Collapsible live backend stdout/stderr log drawer
                            Rectangle {
                                visible: !!txBar.headTx.expanded
                                Layout.fillWidth: true
                                Layout.preferredHeight: 150
                                radius: 10
                                color: Theme.cardIn(QsWindow.window)
                                border.width: 1
                                border.color: Theme.cardBorderIn(QsWindow.window)

                                ScrollView {
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    clip: true
                                    TextArea {
                                        id: txLogArea
                                        readOnly: true
                                        selectByMouse: true
                                        wrapMode: TextEdit.WrapAnywhere
                                        text: ShellyService.logsForTx(txBar.headTx.id || "", ShellyService.logVersion).join("\n")
                                        color: Theme.textMuted
                                        font.family: Theme.fontMono
                                        font.pixelSize: 10
                                        background: Item {}
                                        onTextChanged: cursorPosition = text.length
                                    }
                                }
                            }

                            // Safe non-cascade removal warning banner (reverse dependencies detected)
                            Rectangle {
                                visible: Array.isArray(txBar.headTx.blockedBy) && txBar.headTx.blockedBy.length > 0
                                Layout.fillWidth: true
                                implicitHeight: depRow.implicitHeight + 16
                                radius: 10
                                color: Qt.alpha(Theme.red, 0.12)
                                border.width: 1
                                border.color: Qt.alpha(Theme.red, 0.35)

                                RowLayout {
                                    id: depRow
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    spacing: 10

                                    Text {
                                        text: "󰀪"
                                        font.family: Theme.fontMono
                                        font.pixelSize: 15
                                        color: Theme.red
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        wrapMode: Text.WordWrap
                                        text: `Blocked: ${(txBar.headTx.blockedBy || []).join(", ")} depend on ${txBar.headTx.pkg || "this package"}.`
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        color: Theme.text
                                    }

                                    StorePill {
                                        active: true
                                        implicitHeight: 26
                                        text: "Remove with Dependents"
                                        onClicked: {
                                            const pkg = txBar.headTx.pkg || ""
                                            const src = txBar.headTx.source || "standard"
                                            const id = txBar.headTx.id || ""
                                            if (id) ShellyService.dismissTransaction(id)
                                            if (pkg) ShellyService.removePackageCascade(pkg, src)
                                        }
                                    }
                                }
                            }

                            RowLayout {
                                id: txRow
                                Layout.fillWidth: true
                                spacing: 12
                                readonly property var tx: txBar.headTx

                                Rectangle {
                                    width: 10; height: 10; radius: 5
                                    color: txRow.tx.done
                                        ? (txRow.tx.ok ? Theme.green : Theme.red)
                                        : Theme.accent
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 4

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text {
                                            text: txRow.tx.label || "Transaction"
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 12
                                            font.weight: Font.Bold
                                            color: Theme.text
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            text: "· " + (txRow.tx.stage || "")
                                            font.family: Theme.fontMono
                                            font.pixelSize: 11
                                            color: txRow.tx.done && !txRow.tx.ok ? Theme.red : Theme.accent
                                        }
                                        Text {
                                            visible: (ShellyService.txQueue || []).length > 0
                                            text: `+${ShellyService.txQueue.length} queued`
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            color: Theme.textMuted
                                        }
                                    }

                                    // Linear progress track
                                    Rectangle {
                                        id: txTrack
                                        Layout.fillWidth: true
                                        height: 5
                                        radius: 2
                                        color: Qt.alpha(Theme.text, 0.12)
                                        clip: true

                                        Rectangle {
                                            height: txTrack.height
                                            radius: 2
                                            readonly property int pct: Number(txRow.tx.progress)
                                            width: pct >= 0
                                                ? Math.max(8, txTrack.width * Math.min(100, pct) / 100.0)
                                                : txTrack.width * 0.35
                                            x: pct >= 0 ? 0 : indetX
                                            property real indetX: 0
                                            color: txRow.tx.done
                                                ? (txRow.tx.ok ? Theme.green : Theme.red)
                                                : Theme.accent

                                            SequentialAnimation on indetX {
                                                running: Number(txRow.tx.progress) < 0 && !txRow.tx.done
                                                loops: Animation.Infinite
                                                NumberAnimation { from: -60; to: txTrack.width; duration: 1100; easing.type: Easing.InOutQuad }
                                                NumberAnimation { from: -60; to: -60; duration: 80 }
                                            }
                                        }
                                    }
                                }

                                StorePill {
                                    visible: !txRow.tx.done
                                    subtle: true
                                    implicitHeight: 28
                                    text: "Cancel"
                                    onClicked: {
                                        if (txRow.tx.id) ShellyService.cancelTransaction(txRow.tx.id)
                                    }
                                }

                                StorePill {
                                    subtle: true
                                    implicitHeight: 28
                                    text: txRow.tx.expanded ? "Hide Logs" : "Logs"
                                    onClicked: {
                                        if (txRow.tx.id) ShellyService.toggleTxExpanded(txRow.tx.id)
                                    }
                                }

                                StorePill {
                                    visible: !!txRow.tx.done
                                    subtle: true
                                    implicitHeight: 28
                                    text: "Dismiss"
                                    onClicked: {
                                        if (txRow.tx.id) ShellyService.dismissTransaction(txRow.tx.id)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
}
