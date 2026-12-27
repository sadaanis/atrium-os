// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   A T R I U M   S T O R E   ( I S L A N D )                              │
// │   Super+I embedded app store inside Dynamic Island · native Rust backend │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets

import "../../theme"
import "../../services"
import "../../components"

Item {
    id: root

    signal closed()

    implicitWidth: 860
    implicitHeight: 580

    property string tab: "search" // "search" | "featured" | "flatpak" | "installed"
    property string query: ""

    Timer {
        id: searchDebounce
        interval: 260
        repeat: false
        onTriggered: {
            const q = searchIn.text.trim()
            root.query = q
            if (root.tab === "flatpak") {
                ShellyService.loadFlatpak(q, "all")
            } else if (root.tab !== "installed") {
                if (q !== "") root.tab = "search"
                ShellyService.runSearch(q)
            }
        }
    }

    Component.onCompleted: {
        if (PackagesService.view === "updates") {
            root.tab = "installed"
            PackagesService.view = "find"
        }
        if (ShellyService.categories.length === 0)
            ShellyService.loadHome()
        if (ShellyService.searchResults.length === 0)
            ShellyService.runSearch("")
        ShellyService.loadInstalled()
        searchIn.forceActiveFocus()
    }

    Keys.onEscapePressed: root.closed()

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 2
        spacing: 10

        // ── HEADER + SEARCH + POP-OUT ───────────────────────────────────────
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            Text {
                text: "󰏖"
                font.family: Theme.fontMono
                font.pixelSize: 18
                color: Theme.accent
            }

            Text {
                text: "Atrium Store"
                font.family: Theme.fontFamily
                font.pixelSize: 15
                font.weight: Font.Bold
                color: Theme.textIn(QsWindow.window)
            }

            // Instant search box
            Rectangle {
                Layout.fillWidth: true
                height: 34
                radius: 11
                color: searchIn.activeFocus ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                border.width: 1
                border.color: searchIn.activeFocus ? Theme.accent : Theme.cardBorderIn(QsWindow.window)

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 8
                    spacing: 6

                    Text {
                        text: "󰍉"
                        font.family: Theme.fontMono
                        font.pixelSize: 13
                        color: Theme.textMutedIn(QsWindow.window)
                    }

                    TextInput {
                        id: searchIn
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        verticalAlignment: TextInput.AlignVCenter
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        color: Theme.textIn(QsWindow.window)
                        clip: true
                        onTextChanged: {
                            root.query = text.trim()
                            if (root.tab === "installed") {
                                ShellyService.installedQuery = root.query
                            } else {
                                searchDebounce.restart()
                            }
                        }
                        onAccepted: {
                            searchDebounce.stop()
                            root.query = text.trim()
                            if (root.tab === "installed") {
                                ShellyService.installedQuery = root.query
                            } else if (root.tab === "flatpak") {
                                ShellyService.loadFlatpak(root.query, "all")
                            } else {
                                root.tab = "search"
                                ShellyService.runSearch(root.query)
                            }
                        }

                        Text {
                            anchors.fill: parent
                            verticalAlignment: Text.AlignVCenter
                            visible: !searchIn.text && !searchIn.activeFocus
                            text: root.tab === "installed" ? "Filter all installed packages…" : "Search Arch, AUR & Flathub packages…"
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            color: Theme.textMutedIn(QsWindow.window)
                        }
                    }

                    Text {
                        visible: searchIn.text !== ""
                        text: "󰅖"
                        font.family: Theme.fontMono
                        font.pixelSize: 12
                        color: Theme.textMutedIn(QsWindow.window)
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                searchDebounce.stop()
                                searchIn.text = ""
                                root.query = ""
                                if (root.tab === "flatpak")
                                    ShellyService.loadFlatpak("", "all")
                                else
                                    ShellyService.runSearch("")
                            }
                        }
                    }
                }
            }

            // Pop-out to full Atrium Store window at exact current query & tab
            PillButton {
                text: "Full Store"
                icon: "󰏌"
                implicitHeight: 32
                onClicked: {
                    const sec = root.tab === "featured" ? "home" : root.tab
                    const q = searchIn.text.trim()
                    root.closed()
                    Quickshell.execDetached(["qs", "ipc", "call", "shelly", "openAt", sec, q])
                }
            }
        }

        // ── SECTION TABS + UPDATE ALL ───────────────────────────────────────
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                model: [
                    { id: "search",    label: "Search & AUR" },
                    { id: "featured",  label: "Featured" },
                    { id: "flatpak",   label: "Flathub" },
                    { id: "installed", label: `Installed (${ShellyService.installedApps.length}) · ${ShellyService.updates.length} upd` }
                ]

                delegate: PillButton {
                    id: tabBtn
                    required property var modelData
                    text: tabBtn.modelData.label
                    active: root.tab === tabBtn.modelData.id
                    implicitHeight: 28
                    onClicked: {
                        root.tab = tabBtn.modelData.id
                        if (root.tab === "flatpak" && ShellyService.flatpakResults.length === 0)
                            ShellyService.loadFlatpak(root.query, "all")
                        else if (root.tab === "installed")
                            ShellyService.loadInstalled()
                    }
                }
            }

            Item { Layout.fillWidth: true }

            PillButton {
                visible: ShellyService.updates.length > 0
                active: true
                text: `Update All (${ShellyService.updates.length})`
                icon: "󰚰"
                implicitHeight: 28
                onClicked: ShellyService.upgradeAll()
            }
        }

        // ── PACKAGE LIST (VIRTUALIZED 60HZ LISTVIEW) ────────────────────────
        ListView {
            id: pkgList
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 6
            cacheBuffer: 420
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
            model: {
                if (root.tab === "flatpak") return ShellyService.flatpakResults || []
                if (root.tab === "installed") {
                    const q = (root.query || "").toLowerCase()
                    const all = ShellyService.installedApps || []
                    if (q === "") return all.filter(i => !i.category || i.category === "app")
                    return all.filter(i =>
                        String(i.title || "").toLowerCase().includes(q)
                        || String(i.pkg || "").toLowerCase().includes(q)
                        || String(i.description || "").toLowerCase().includes(q)
                    )
                }
                if (root.tab === "featured") {
                    const out = []
                    for (const c of (ShellyService.categories || [])) {
                        for (const a of (c.apps || [])) out.push(a)
                    }
                    return out
                }
                return ShellyService.searchResults || []
            }

            Text {
                anchors.centerIn: parent
                visible: pkgList.count === 0
                text: (ShellyService.searching || ShellyService.loadingInstalled || ShellyService.loadingFlatpak)
                    ? "Loading packages…"
                    : (root.query !== "" ? `No packages matching "${root.query}"` : "No packages to display")
                font.family: Theme.fontFamily
                font.pixelSize: 13
                color: Theme.textMutedIn(QsWindow.window)
            }

            delegate: Rectangle {
                id: rowCard
                required property var modelData
                width: ListView.view.width
                height: 54
                radius: 12
                color: rowHover.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                border.width: 1
                border.color: Theme.cardBorderIn(QsWindow.window)

                readonly property string pkgId: rowCard.modelData.pkg || rowCard.modelData.id || ""
                readonly property string srcKind: {
                    if (root.tab === "flatpak" || rowCard.modelData.source === "flatpak") return "flatpak"
                    if (rowCard.modelData.source === "aur" || rowCard.modelData.official === false) return "aur"
                    return "standard"
                }
                readonly property var activeTx: {
                    void ShellyService.activeTransactions
                    return ShellyService.txForPkg(rowCard.pkgId)
                }

                MouseArea {
                    id: rowHover
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.NoButton
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 10

                    Item {
                        Layout.preferredWidth: 32
                        Layout.preferredHeight: 32

                        Image {
                            id: pkgIcon
                            anchors.fill: parent
                            source: rowCard.modelData.icon || ""
                            sourceSize.width: 64; sourceSize.height: 64
                            cache: true
                            asynchronous: true
                            fillMode: Image.PreserveAspectFit
                            visible: status === Image.Ready
                        }

                        Text {
                            anchors.centerIn: parent
                            visible: !pkgIcon.visible
                            text: "󰏖"
                            font.family: Theme.fontMono
                            font.pixelSize: 20
                            color: Theme.accent
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 1

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            Text {
                                Layout.fillWidth: true
                                text: rowCard.modelData.title || rowCard.pkgId
                                font.family: Theme.fontFamily
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                color: Theme.textIn(QsWindow.window)
                                elide: Text.ElideRight
                            }
                            Rectangle {
                                height: 17; radius: 8
                                implicitWidth: badgeTxt.implicitWidth + 10
                                color: Qt.alpha(Theme.accent, 0.16)
                                Text {
                                    id: badgeTxt
                                    anchors.centerIn: parent
                                    text: rowCard.srcKind === "flatpak" ? "Flathub" : (rowCard.srcKind === "aur" ? "AUR" : (rowCard.modelData.repo || "Official"))
                                    font.family: Theme.fontMono
                                    font.pixelSize: 9
                                    color: Theme.accent
                                }
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            text: rowCard.modelData.description || rowCard.modelData.summary || rowCard.pkgId
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            color: Theme.textMutedIn(QsWindow.window)
                            elide: Text.ElideRight
                        }
                    }

                    PillButton {
                        visible: !!rowCard.modelData.installed && rowCard.activeTx === null
                        text: "Open"
                        implicitHeight: 28
                        onClicked: {
                            ShellyService.launchPackage(rowCard.pkgId, rowCard.srcKind)
                            root.closed()
                        }
                    }

                    // Smooth GPU-composited Progress Ring + Stop square when active
                    Item {
                        visible: rowCard.activeTx !== null
                        width: 30; height: 30
                        Layout.preferredWidth: 30
                        Layout.preferredHeight: 30

                        Rectangle {
                            anchors.fill: parent
                            radius: width / 2
                            color: "transparent"
                            border.width: 2.5
                            border.color: Qt.alpha(Theme.accent, 0.22)
                        }

                        Item {
                            anchors.fill: parent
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
                                    border.color: Theme.accent
                                }
                            }
                            RotationAnimator on rotation {
                                from: 0; to: 360; duration: 900
                                loops: Animation.Infinite
                                running: rowCard.activeTx !== null
                            }
                        }

                        Rectangle {
                            anchors.centerIn: parent
                            width: 8; height: 8; radius: 2
                            color: Theme.accent
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (rowCard.activeTx && rowCard.activeTx.id)
                                    ShellyService.cancelTransaction(rowCard.activeTx.id)
                            }
                        }
                    }

                    PillButton {
                        visible: rowCard.activeTx === null
                        text: rowCard.modelData.installed ? "Remove" : "Get"
                        active: !rowCard.modelData.installed
                        implicitHeight: 28
                        onClicked: {
                            if (rowCard.modelData.installed) {
                                ShellyService.removePackage(rowCard.pkgId, rowCard.srcKind, rowCard.modelData.installLevel || "user")
                            } else {
                                ShellyService.installPackage(rowCard.pkgId, rowCard.srcKind, rowCard.modelData.installLevel || "")
                            }
                        }
                    }
                }
            }
        }

        // ── COMPACT LIVE TRANSACTION STATUS BAR ─────────────────────────────
        Rectangle {
            id: islandTxBar
            visible: (ShellyService.activeTransactions || []).length > 0
            Layout.fillWidth: true
            height: 38
            radius: 10
            color: Theme.cardElevatedIn(QsWindow.window)
            border.width: 1
            border.color: Theme.cardBorderIn(QsWindow.window)

            readonly property var tx: ShellyService.displayTx

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                spacing: 8

                Rectangle {
                    width: 8; height: 8; radius: 4
                    color: islandTxBar.tx.done ? (islandTxBar.tx.ok ? Theme.green : Theme.red) : Theme.accent
                }

                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: `${islandTxBar.tx.label || ""} · ${islandTxBar.tx.stage || ""}`
                    font.family: Theme.fontMono
                    font.pixelSize: 11
                    color: islandTxBar.tx.done && !islandTxBar.tx.ok ? Theme.red : Theme.textIn(QsWindow.window)
                }

                PillButton {
                    visible: Array.isArray(islandTxBar.tx.blockedBy) && islandTxBar.tx.blockedBy.length > 0
                    active: true
                    text: "Remove w/ Deps"
                    implicitHeight: 24
                    onClicked: {
                        const pkg = islandTxBar.tx.pkg || ""
                        const src = islandTxBar.tx.source || "standard"
                        const id = islandTxBar.tx.id || ""
                        if (id) ShellyService.dismissTransaction(id)
                        if (pkg) ShellyService.removePackageCascade(pkg, src)
                    }
                }

                PillButton {
                    visible: !islandTxBar.tx.done
                    text: "Cancel"
                    implicitHeight: 24
                    onClicked: ShellyService.cancelTransaction(islandTxBar.tx.id)
                }

                PillButton {
                    visible: !!islandTxBar.tx.done
                    text: "Dismiss"
                    implicitHeight: 24
                    onClicked: ShellyService.dismissTransaction(islandTxBar.tx.id)
                }
            }
        }
    }
}
