// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   U P D A T E S   S E C T I O N                                          │
// │   system software, desktop shell and package updates                     │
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

    // ── 2-STEP ARCH NEWS & ATOMIC UPGRADE REVIEW STATE ──────────────────────
    property bool reviewOpen: false
    property var newsData: ({ items: [], has_intervention: false })
    property bool fetchingNews: false

    readonly property Process newsReader: Process {
        command: [Quickshell.shellPath("scripts/arch_news.py")]
        stdout: StdioCollector {
            onStreamFinished: {
                root.fetchingNews = false
                if (!text || text.trim() === "") return
                try {
                    root.newsData = JSON.parse(text)
                } catch (e) {
                    console.warn("Arch News parse error:", e)
                }
            }
        }
    }

    function openReview(): void {
        root.reviewOpen = true
        root.fetchingNews = true
        root.newsReader.running = true
    }

    function executeAtomicUpgrade(): void {
        root.reviewOpen = false
        const proc = Qt.createQmlObject('import Quickshell.Io; Process {}', root)
        proc.command = ["kitty", "--class", "impasto-update", "--title", "Atrium OS Atomic Upgrade", "atomic-upgrade"]
        proc.exited.connect(() => {
            proc.destroy()
            UpdatesService.refresh()
        })
        proc.running = true
    }

    function describe(text: string): var {
        const found = /^(v[^-]+)(?:-(\d+)-g([0-9a-f]+))?(-dirty)?$/.exec(text)
        if (!found)
            return { name: text, note: [] }
        const bits = []
        if (found[2])
            bits.push(`+${found[2]} · ${found[3]}`)
        if (found[4])
            bits.push(Tr.t("edited"))
        return { name: found[1], note: bits }
    }

    readonly property var release: {
        const found = root.describe(VersionService.version)
        return { name: found.name || "—",
                 note: [VersionService.branch].concat(found.note)
                     .filter(bit => bit !== "").join(" · ") }
    }

    readonly property string destination: {
        const found = root.describe(VersionService.target)
        const bits = [found.name].concat(found.note)
        if (VersionService.checkoutBranch !== "" && VersionService.branch !== ""
                && VersionService.checkoutBranch !== VersionService.branch)
            bits.push(VersionService.checkoutBranch)
        return bits.filter(bit => bit !== "").join(" · ")
    }

    readonly property bool checkout: VersionService.repo !== ""
        && !(VersionService.answered && !VersionService.available)

    readonly property string waiting: {
        if (!root.checkout)
            return ""
        if (VersionService.answered && VersionService.upstream === "")
            return Tr.t("No remote to compare with")
        if (VersionService.checking)
            return Tr.t("Checking…")
        if (VersionService.checkedAt <= 0)
            return Tr.t("Not checked yet")
        if (VersionService.offline)
            return Tr.t("The remote did not answer")
        if (VersionService.behind === 0)
            return `${Tr.t("Up to date")} · ${Tr.t("checked at")} `
                + Qt.formatTime(new Date(VersionService.checkedAt),
                                SettingsService.clockFormat)
        return `${VersionService.behind} `
            + Tr.t(VersionService.behind === 1 ? "commit waiting" : "commits waiting")
    }

    readonly property string changes: {
        const bits = []
        const edited = VersionService.edited.length
        const deleted = VersionService.deleted.length
        if (edited > 0)
            bits.push(`${edited} ${Tr.t(edited === 1 ? "file edited" : "files edited")}`)
        if (deleted > 0)
            bits.push(`${deleted} ${Tr.t(deleted === 1 ? "file deleted" : "files deleted")}`)
        return bits.length > 0 ? bits.join(" · ") : Tr.t("Every file as installed")
    }

    readonly property int shownEdits: 6
    property bool everyEdit: false

    readonly property var folders: {
        const by = {}
        for (const path of VersionService.deleted) {
            const cut = path.lastIndexOf("/")
            const folder = cut < 0 ? "" : path.slice(0, cut)
            if (!by[folder])
                by[folder] = []
            by[folder].push(path)
        }
        return Object.keys(by).sort().map(folder => ({ folder: folder, paths: by[folder] }))
    }

    Component.onCompleted: {
        VersionService.checkStale()
        VersionService.listFiles()
        UpdatesService.refresh()
    }

    // ── 1b. ONE-CLICK APP & AI RUNTIMES ─────────────────────────────────────
    SettingGroup {
        title: Tr.t("App & AI Runtimes")
        note: Tr.t("Update Proton-CachyOS, Wine Staging, Waydroid, VibeDarling, and PrismML llama.cpp (Ternary Bonsai fork) in one click.")

        SettingRow {
            label: Tr.t("Unified Runtime Updater")
            reading: Tr.t("Proton · Wine · Waydroid · Darling · PrismML llama.cpp")

            PillButton {
                text: Tr.t("Update All Runtimes")
                icon: "󰑐"
                active: true
                implicitHeight: 30
                onClicked: Quickshell.execDetached(["kitty", "--title", "Atrium Runtime Updater", "-e", "sh", "-c", "~/.local/bin/anid-apps runtime-update --target all; echo; echo 'Done — press Enter'; read _"])
            }
        }
    }

    // ── 1. SYSTEM PACKAGE UPDATES ───────────────────────────────────────────
    SettingGroup {
        title: Tr.t("System Packages")
        note: Tr.t("Arch/Cachy repositories, AUR, and https://anid.sadaani.com/update.")

        SettingRow {
            label: Tr.t("Atrium OS Update Channel")
            reading: UpdatesService.checking ? `${UpdatesService.anidosUrl} · ${Tr.t("Checking…")}`
                : UpdatesService.anidosAvailable
                ? `${UpdatesService.anidosUrl} · ${Tr.t("Update")} ${UpdatesService.anidosVersion || Tr.t("available")}`
                : UpdatesService.anidosReachable
                ? `${UpdatesService.anidosUrl} · ${Tr.t("Connected (up to date)")}`
                : `${UpdatesService.anidosUrl} · ${Tr.t("Configured (standby / offline)")}`
        }

        SettingRow {
            label: Tr.t("Customization Protection")
            reading: Tr.t("Pacman & updater guard active — preserves Atrium OS shell, dock, theme, boot & apps across updates")
        }

        SettingRow {
            label: Tr.t("Pending updates")
            reading: UpdatesService.checking ? Tr.t("Checking for updates…")
                   : UpdatesService.count > 0 ? `${UpdatesService.count} ${Tr.t("packages waiting")}`
                   : Tr.t("System is up to date")

            RowLayout {
                spacing: 8

                PillButton {
                    text: UpdatesService.checking ? Tr.t("Checking…") : Tr.t("Check")
                    icon: "󰑐"
                    enabled: !UpdatesService.checking
                    implicitWidth: 96
                    implicitHeight: 30
                    onClicked: UpdatesService.refresh()
                }

                PillButton {
                    visible: UpdatesService.count > 0 || true
                    text: root.reviewOpen ? Tr.t("Reviewing…") : Tr.t("Review & Update")
                    icon: "󰚰"
                    active: true
                    implicitWidth: 140
                    implicitHeight: 30
                    onClicked: root.openReview()
                }
            }
        }

        // ── 2-STEP ARCH NEWS CONFIRMATION CARD ──────────────────────────────
        Rectangle {
            visible: root.reviewOpen
            Layout.fillWidth: true
            implicitHeight: reviewLayout.implicitHeight + 28
            radius: Theme.radiusMedium
            color: root.newsData.has_intervention ? Qt.rgba(0.2, 0.08, 0.08, 0.95) : Qt.rgba(0.08, 0.12, 0.1, 0.95)
            border.color: root.newsData.has_intervention ? Theme.red : Theme.accent
            border.width: 1.5
            clip: true

            ColumnLayout {
                id: reviewLayout
                anchors.fill: parent
                anchors.margins: 14
                spacing: 12

                // Header
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Text {
                        text: root.newsData.has_intervention ? "⚠" : "󰚰"
                        font.family: Theme.fontFamily
                        font.pixelSize: 18
                        color: root.newsData.has_intervention ? Theme.red : Theme.accent
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        Text {
                            text: Tr.t("Step 1 of 2: Arch Linux News & Update Advisory")
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: Theme.text
                        }

                        Text {
                            text: root.fetchingNews ? Tr.t("Fetching official Arch Linux RSS feed…")
                                : root.newsData.has_intervention
                                ? Tr.t("Manual intervention or breaking changes reported in recent news! Read below before updating.")
                                : Tr.t("No breaking changes reported. Safe to proceed with atomic Btrfs-snapshot upgrade.")
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            color: root.newsData.has_intervention ? Theme.red : Theme.muted
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                        }
                    }

                    Rectangle {
                        Layout.preferredHeight: 22
                        implicitWidth: statusBadgeText.implicitWidth + 14
                        radius: 11
                        color: root.newsData.has_intervention ? Qt.rgba(1, 0.3, 0.3, 0.3) : Qt.alpha(Theme.accent, 0.25)
                        border.color: root.newsData.has_intervention ? Theme.red : Theme.accent
                        border.width: 1

                        Text {
                            id: statusBadgeText
                            anchors.centerIn: parent
                            text: root.newsData.has_intervention ? "Advisory Alert" : "Clean to Update"
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: root.newsData.has_intervention ? Theme.red : Theme.accent
                        }
                    }
                }

                // News Feed Items
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Repeater {
                        model: root.newsData.items ? root.newsData.items.slice(0, 3) : []

                        delegate: Rectangle {
                            id: newsItemRect
                            required property var modelData

                            Layout.fillWidth: true
                            implicitHeight: newsItemContent.implicitHeight + 12
                            radius: Theme.radiusSmall
                            color: newsItemRect.modelData.critical ? Qt.rgba(1, 0.2, 0.2, 0.15) : Qt.rgba(1, 1, 1, 0.04)
                            border.color: newsItemRect.modelData.critical ? Theme.red : Theme.border
                            border.width: 1

                            ColumnLayout {
                                id: newsItemContent
                                anchors.fill: parent
                                anchors.margins: 8
                                spacing: 3

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Text {
                                        visible: newsItemRect.modelData.critical
                                        text: "⚠ MANUAL ACTION"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 9
                                        font.weight: Font.Bold
                                        color: Theme.red
                                    }

                                    Text {
                                        text: newsItemRect.modelData.date
                                        font.family: Theme.fontMono
                                        font.pixelSize: 10
                                        color: Theme.muted
                                    }

                                    Text {
                                        text: newsItemRect.modelData.title
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        font.weight: Font.Medium
                                        color: Theme.text
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                    }
                                }

                                Text {
                                    text: newsItemRect.modelData.summary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    color: Theme.muted
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }

                // Confirmation Buttons (Step 2)
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 4
                    spacing: 12

                    Text {
                        text: "Pre-upgrade Snapper snapshot will be created automatically."
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        color: Theme.muted
                        Layout.fillWidth: true
                    }

                    PillButton {
                        text: Tr.t("Cancel")
                        implicitWidth: 84
                        implicitHeight: 32
                        onClicked: root.reviewOpen = false
                    }

                    PillButton {
                        text: Tr.t("Confirm & Atomic Upgrade")
                        icon: "󰄬"
                        active: true
                        implicitWidth: 200
                        implicitHeight: 32
                        onClicked: root.executeAtomicUpgrade()
                    }
                }
            }
        }
    }

    // ── 2. DESKTOP ENVIRONMENT / IMPASTO UPDATES ────────────────────────────
    SettingGroup {
        title: Tr.t("Desktop Shell & System Config")
        note: Tr.t("Atrium OS desktop environment, quickshell widgets and configurations.")
        hint: Tr.t("Update pulls the checkout and reapplies the installer in a terminal.")

        SettingRow {
            label: Tr.t("Desktop version")
            reading: root.waiting
            alarm: VersionService.offline
            locked: !root.checkout
            reason: Tr.t("No checkout to update from")

            PillButton {
                text: VersionService.checking ? Tr.t("Checking…") : Tr.t("Check")
                icon: "󰑐"
                enabled: !VersionService.checking
                implicitWidth: 100
                implicitHeight: 30
                onClicked: VersionService.check()
            }
        }

        SettingRow {
            visible: VersionService.behind > 0
            label: Tr.t("Desktop Shell Update")
            reading: VersionService.ahead > 0
                ? `${Tr.t("To")} ${root.destination} (Atrium OS safe merge)`
                : `${Tr.t("To")} ${root.destination}`
            locked: false

            PillButton {
                text: Tr.t("Update")
                icon: "󰚰"
                active: true
                implicitWidth: 100
                implicitHeight: 30
                onClicked: VersionService.update()
            }
        }

        // Commit Log Block
        SettingBlock {
            visible: VersionService.commits.length > 0

            Text {
                text: Tr.t("WHAT IS WAITING")
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeLabel
                font.weight: Font.DemiBold
                font.letterSpacing: 0.6
                color: Theme.textMuted
            }

            Repeater {
                model: VersionService.commits

                RowLayout {
                    id: entry
                    required property var modelData

                    Layout.fillWidth: true
                    spacing: 10

                    Text {
                        text: entry.modelData.hash
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.accent
                    }

                    Text {
                        Layout.fillWidth: true
                        text: entry.modelData.subject
                        elide: Text.ElideRight
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.text
                    }
                }
            }

            Text {
                visible: VersionService.behind > VersionService.commits.length
                text: `+${VersionService.behind - VersionService.commits.length} ` + Tr.t("more")
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.textMuted
            }
        }
    }

    // ── 3. CHANGED FILES & OVERRIDES ────────────────────────────────────────
    SettingGroup {
        title: Tr.t("Changed files")
        note: Tr.t("Local modifications and file differences.")
        hint: Tr.t("Updates leave local modifications preserved. You can reset or restore individual files here.")

        SettingRow {
            label: Tr.t("Changed files")
            reading: root.changes
            locked: !root.checkout
            reason: Tr.t("No checkout to restore from")

            PillButton {
                visible: VersionService.deleted.length > 1
                text: Tr.t("Restore all")
                icon: "󰑓"
                enabled: !VersionService.changing
                implicitWidth: 112
                implicitHeight: 30
                onClicked: VersionService.changeFiles("restore", VersionService.deleted)
            }
        }

        SettingBlock {
            visible: root.folders.length > 0

            Text {
                text: Tr.t("DELETED")
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeLabel
                font.weight: Font.DemiBold
                font.letterSpacing: 0.6
                color: Theme.textMuted
            }

            Repeater {
                model: ScriptModel {
                    values: root.folders
                    objectProp: "folder"
                }

                RowLayout {
                    id: folder
                    required property var modelData

                    Layout.fillWidth: true
                    spacing: 10

                    Text {
                        Layout.fillWidth: true
                        text: folder.modelData.paths.length === 1
                            ? `~/${folder.modelData.paths[0]}` : `~/${folder.modelData.folder}/`
                        elide: Text.ElideMiddle
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.text
                    }

                    Text {
                        visible: folder.modelData.paths.length > 1
                        text: `${folder.modelData.paths.length} ${Tr.t("files")}`
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.textMuted
                    }

                    PillButton {
                        text: Tr.t("Restore")
                        enabled: !VersionService.changing
                        implicitHeight: 26
                        onClicked: VersionService.changeFiles("restore", folder.modelData.paths)
                    }
                }
            }
        }

        SettingBlock {
            visible: VersionService.edited.length > 0

            Text {
                text: Tr.t("EDITED")
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeLabel
                font.weight: Font.DemiBold
                font.letterSpacing: 0.6
                color: Theme.textMuted
            }

            Repeater {
                model: ScriptModel {
                    values: root.everyEdit ? VersionService.edited
                        : VersionService.edited.slice(0, root.shownEdits)
                    objectProp: "path"
                }

                RowLayout {
                    id: file
                    required property var modelData

                    Layout.fillWidth: true
                    spacing: 10

                    Text {
                        Layout.fillWidth: true
                        text: `~/${file.modelData.path}`
                        elide: Text.ElideMiddle
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.text
                    }

                    Text {
                        visible: file.modelData.waiting
                        text: Tr.t("newer version waiting")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.accent
                    }

                    PillButton {
                        visible: file.modelData.waiting
                        text: Tr.t("Keep mine")
                        enabled: !VersionService.changing
                        implicitHeight: 26
                        onClicked: VersionService.changeFiles("keep", [file.modelData.path])
                    }

                    PillButton {
                        text: file.modelData.waiting ? Tr.t("Use the new one") : Tr.t("Reset")
                        active: file.modelData.waiting
                        enabled: !VersionService.changing
                        implicitHeight: 26
                        onClicked: VersionService.changeFiles("reset", [file.modelData.path])
                    }
                }
            }

            Text {
                visible: VersionService.edited.length > root.shownEdits
                text: root.everyEdit ? Tr.t("Show fewer")
                    : `${Tr.t("Show all")} ${VersionService.edited.length}`
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeSmall
                color: more.containsMouse ? Theme.accent : Theme.textMuted

                MouseArea {
                    id: more
                    anchors.fill: parent
                    anchors.margins: -4
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.everyEdit = !root.everyEdit
                }
            }
        }
    }
}
