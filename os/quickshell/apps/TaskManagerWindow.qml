// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   T A S K   M A N A G E R   W I N D O W                                  │
// │   Super+U Home overview + Processes, Performance, History, Startup, Svc  │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

import "../theme"
import "../services"
import "../components"
import "../components/ui"

AppWindowFrame {
    id: root

    title: "Task Manager"
    implicitWidth: 980
    implicitHeight: 660

    property string activeTab: "home" // home | processes | performance | history | startup | services | details

    function openOnTab(tabId = "home"): void {
        if (tabId)
            root.activeTab = tabId
        root.open()
    }

    contentComponent: Item {
        id: app

        readonly property bool narrow: app.width < 760
        property string procSearch: ""
        property string sortBy: "cpu" // cpu | mem | name | pid
        property int selectedPid: -1
        property string perfSubsystem: "cpu" // cpu | memory | disk | network | gpu
        property string serviceScope: "user" // user | system
        property string serviceSearch: ""
        property string treemapMode: "disk" // disk | ram | cpu
        property string diskPath: Quickshell.env("HOME")
        property var diskTree: null
        property bool diskScanning: false
        property var stagedTrash: []

        function scanDisk(path: string): void {
            if (!path) return
            app.diskPath = path
            app.diskScanning = true
            diskScanProc.command = ["anid-sysd", "disk-treemap", path, "--depth", "2", "--max-children", "30"]
            diskScanProc.running = false
            diskScanProc.running = true
        }

        function toggleStagePath(p: string): void {
            if (!p) return
            const cur = app.stagedTrash.slice()
            const idx = cur.indexOf(p)
            if (idx >= 0) cur.splice(idx, 1)
            else cur.push(p)
            app.stagedTrash = cur
        }

        function commitStagedTrash(): void {
            if (app.stagedTrash.length === 0) return
            diskTrashProc.command = ["anid-sysd", "disk-treemap", "trash"].concat(app.stagedTrash)
            diskTrashProc.running = false
            diskTrashProc.running = true
        }

        readonly property var treemapItems: {
            if (app.treemapMode === "disk") {
                const ch = (app.diskTree && Array.isArray(app.diskTree.children)) ? app.diskTree.children : []
                return ch.map(n => ({
                    name: n.name,
                    value: Number(n.size || 0),
                    path: n.path,
                    isDir: !!n.isDir,
                    regenerable: !!n.regenerable,
                    raw: n
                }))
            }
            const procs = TaskManagerService.processes || []
            const byName = {}
            for (let i = 0; i < procs.length; i++) {
                const p = procs[i]
                const key = p.name || p.comm || `pid ${p.pid}`
                const val = app.treemapMode === "ram" ? Number(p.memBytes || 0) : Number(p.cpu || 0)
                if (val <= 0) continue
                if (!byName[key]) {
                    byName[key] = { name: key, value: 0, pid: p.pid, isDir: false, regenerable: false, raw: p }
                }
                byName[key].value += val
            }
            return Object.values(byName)
        }

        Process {
            id: diskScanProc
            stdout: StdioCollector {
                onStreamFinished: {
                    app.diskScanning = false
                    try {
                        const parsed = JSON.parse((text || "").trim())
                        if (parsed && parsed.ok && parsed.tree)
                            app.diskTree = parsed.tree
                    } catch (_e) {}
                }
            }
        }

        Process {
            id: diskTrashProc
            onExited: {
                app.stagedTrash = []
                app.scanDisk(app.diskPath)
            }
        }

        readonly property var tabs: [
            { id: "home",        icon: "󰋜", label: Tr.t("Home") },
            { id: "processes",   icon: "󰒔", label: Tr.t("Processes") },
            { id: "performance", icon: "󰄨", label: Tr.t("Performance") },
            { id: "treemaps",    icon: "󰋊", label: Tr.t("Treemaps") },
            { id: "history",     icon: "󰔛", label: Tr.t("App History") },
            { id: "startup",     icon: "󰐥", label: Tr.t("Startup Apps") },
            { id: "services",    icon: "󰒓", label: Tr.t("Services") },
            { id: "details",     icon: "󰆍", label: Tr.t("Details") }
        ]

        readonly property var sortedProcesses: {
            const list = (TaskManagerService.processes || []).slice()
            const q = app.procSearch.trim().toLowerCase()
            const filtered = q === "" ? list : list.filter(p =>
                (p.name || "").toLowerCase().includes(q)
                || (p.comm || "").toLowerCase().includes(q)
                || (p.detail || "").toLowerCase().includes(q)
                || (p.exe || "").toLowerCase().includes(q)
                || (p.cmdline || "").toLowerCase().includes(q)
                || String(p.pid).includes(q)
                || (p.user || "").toLowerCase().includes(q)
            )
            return filtered.sort((a, b) => {
                if (app.sortBy === "mem") return (b.memBytes || 0) - (a.memBytes || 0)
                if (app.sortBy === "name") return (a.name || "").localeCompare(b.name || "")
                if (app.sortBy === "pid") return (a.pid || 0) - (b.pid || 0)
                return (b.cpu || 0) - (a.cpu || 0)
            })
        }

        function perfMaximum(id: string): real {
            if (id === "cpu" || id === "memory") return 1
            if (id === "gpu") return 100
            return 0
        }

        function perfAccent(id: string): color {
            switch (id) {
            case "memory": return Theme.blue
            case "disk": return Theme.yellow
            case "network": return Theme.green
            case "gpu": return Theme.red
            default: return Theme.accent
            }
        }

        readonly property var selectedProcess: {
            if (app.selectedPid < 0) return null
            return (TaskManagerService.processes || []).find(p => p.pid === app.selectedPid) ?? null
        }

        readonly property var filteredServices: {
            const list = app.serviceScope === "user"
                ? (TaskManagerService.userServices || [])
                : (TaskManagerService.systemServices || [])
            const q = app.serviceSearch.trim().toLowerCase()
            if (q === "") return list
            return list.filter(s =>
                (s.unit || "").toLowerCase().includes(q)
                || (s.description || "").toLowerCase().includes(q)
            )
        }

        Component.onCompleted: {
            TaskManagerService.subscribe()
            ScreenTimeService.subscribe()
        }
        Component.onDestruction: {
            TaskManagerService.release()
            ScreenTimeService.release()
        }

        RowLayout {
            anchors.fill: parent
            spacing: 0

            // ── LEFT NAVIGATION RAIL ───────────────────────────────────────
            Rectangle {
                visible: !app.narrow
                Layout.preferredWidth: Math.min(204, Math.max(168, root.width * 0.20))
                Layout.fillHeight: true
                color: Theme.sidebarIn(QsWindow.window)

                Rectangle {
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.right: parent.right
                    width: 1
                    color: Theme.cardBorderIn(QsWindow.window)
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 5

                    Repeater {
                        model: app.tabs
                        Rectangle {
                            required property var modelData
                            readonly property bool active: root.activeTab === modelData.id
                            Layout.fillWidth: true
                            height: 36
                            radius: Theme.radiusSmall
                            color: active ? Qt.alpha(Theme.accent, 0.16) : (tabMouse.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : "transparent")
                            Behavior on color { ColorAnimation { duration: Theme.durationFast } }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 10

                                Text {
                                    text: modelData.icon
                                    font.family: Theme.fontMono
                                    font.pixelSize: 14
                                    color: active ? Theme.accent : Theme.textMuted
                                }

                                Text {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: modelData.label
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeSmall
                                    font.weight: active ? Font.DemiBold : Font.Normal
                                    color: Theme.text
                                }
                            }

                            MouseArea {
                                id: tabMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.activeTab = modelData.id
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }

                    // Live Mini Status Card in Rail footer
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 68
                        radius: Theme.radiusMedium
                        color: Theme.cardIn(QsWindow.window)
                        border.width: 1
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 3

                            Text { text: `CPU ${StatsService.cpu.toFixed(0)}% · RAM ${(StatsService.memoryFraction * 100).toFixed(0)}%`; font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.accent }
                            Text { text: `↓ ${StatsService.rate(StatsService.networkDown)}  ↑ ${StatsService.rate(StatsService.networkUp)}`; font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.textMuted }
                            Text { text: `${TaskManagerService.processCount} ${Tr.t("procs")} · ${TaskManagerService.threadCount} thr`; font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.textMuted }
                        }
                    }
                }
            }

            // ── MAIN CONTENT AREA ───────────────────────────────────────────
            ColumnLayout {
                id: mainStage
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                AnidCompactBar {
                    visible: app.narrow
                    leading: Flickable {
                        Layout.fillWidth: true
                        height: 30
                        contentWidth: narrowTabRow.implicitWidth
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        Row {
                            id: narrowTabRow
                            spacing: 6
                            Repeater {
                                model: app.tabs
                                PillButton {
                                    required property var modelData
                                    icon: modelData.icon
                                    text: modelData.label
                                    active: root.activeTab === modelData.id
                                    implicitHeight: 28
                                    onClicked: root.activeTab = modelData.id
                                }
                            }
                        }
                    }
                    Text {
                        text: `${StatsService.cpu.toFixed(0)}%`
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        color: Theme.accent
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.margins: app.narrow ? 12 : 16
                    spacing: 10

                    // Feedback line
                    Text {
                        visible: TaskManagerService.lastError !== "" || TaskManagerService.lastMessage !== ""
                        text: TaskManagerService.lastError || TaskManagerService.lastMessage
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: TaskManagerService.lastError !== "" ? Theme.red : Theme.accent
                    }

                    // ── TAB 1: HOME (Super+U StatsOverviewView + Top Processes) ─
                    ColumnLayout {
                        visible: root.activeTab === "home"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 10

                        StatsOverviewView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                        }

                        // Top 4 active processes strip
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: topProcCol.implicitHeight + 20
                            radius: Theme.radiusLarge
                            color: Theme.cardIn(QsWindow.window)
                            border.width: 1
                            border.color: Theme.cardBorderIn(QsWindow.window)

                            ColumnLayout {
                                id: topProcCol
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 6

                                Text { text: Tr.t("TOP ACTIVE PROCESSES"); font.family: Theme.fontFamily; font.pixelSize: 10; font.weight: Font.DemiBold; font.letterSpacing: 0.7; color: Theme.textMuted }

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: mainStage.width < 660 ? 2 : 4
                                    rowSpacing: 8
                                    columnSpacing: 8
                                    Repeater {
                                        model: (TaskManagerService.processes || []).slice(0, 4)
                                        Rectangle {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            Layout.preferredWidth: 0
                                            Layout.minimumWidth: 0
                                            Layout.preferredHeight: 50
                                            radius: Theme.radiusMedium
                                            color: topProcMouse.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                                            border.width: 1
                                            border.color: Theme.cardBorderIn(QsWindow.window)
                                            clip: true
                                            Behavior on color { ColorAnimation { duration: Theme.durationFast } }
                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.margins: 8
                                            spacing: 2
                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 4
                                                Text {
                                                    Layout.fillWidth: true
                                                    elide: Text.ElideRight
                                                    text: modelData.name
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: Theme.fontSizeSmall
                                                    font.weight: Font.DemiBold
                                                    color: Theme.text
                                                }
                                                Text {
                                                    text: `#${modelData.pid}`
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 9
                                                    color: Theme.textMuted
                                                }
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                elide: Text.ElideRight
                                                text: `${modelData.cpu.toFixed(1)}% · ${StatsService.bytes(modelData.memBytes)}`
                                                font.family: Theme.fontMono
                                                font.pixelSize: 10
                                                color: Theme.accent
                                            }
                                        }
                                        MouseArea {
                                            id: topProcMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                app.selectedPid = modelData.pid
                                                root.activeTab = "processes"
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ── TAB 2 & 7: PROCESSES & DETAILS TABLE ────────────────────
                ColumnLayout {
                    id: procTab
                    visible: root.activeTab === "processes" || root.activeTab === "details"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10
                    readonly property bool compactCols: procTab.width < 640

                    Flow {
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            width: Math.min(280, Math.max(160, procTab.width >= 540 ? procTab.width - 280 : procTab.width))
                            height: 30
                            radius: Theme.radiusSmall
                            color: procFilterInput.activeFocus ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                            border.width: 1
                            border.color: procFilterInput.activeFocus ? Theme.accent : Theme.cardBorderIn(QsWindow.window)
                            TextInput {
                                id: procFilterInput
                                anchors.fill: parent; anchors.margins: 7; verticalAlignment: TextInput.AlignVCenter
                                font.family: Theme.fontFamily; font.pixelSize: Theme.fontSizeSmall; color: Theme.text
                                text: app.procSearch; onTextEdited: app.procSearch = text
                                Text { anchors.verticalCenter: parent.verticalCenter; visible: procFilterInput.text === ""; text: Tr.t("Search name, PID or user…"); font: procFilterInput.font; color: Theme.textMuted }
                            }
                        }

                        SegmentedControl {
                            options: [
                                { id: "cpu",  label: "CPU" },
                                { id: "mem",  label: Tr.t("Memory") },
                                { id: "name", label: Tr.t("Name") },
                                { id: "pid",  label: "PID" }
                            ]
                            current: app.sortBy
                            onSelected: id => app.sortBy = id
                        }
                    }

                    // Table Header
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 12
                        Layout.rightMargin: 12
                        spacing: 8

                        Text { text: Tr.t("Name"); Layout.fillWidth: true; Layout.minimumWidth: 0; font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.DemiBold; color: Theme.textMuted }
                        Text { visible: root.activeTab === "details" && !procTab.compactCols; text: Tr.t("Command"); Layout.preferredWidth: 210; font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.DemiBold; color: Theme.textMuted }
                        Text { visible: !procTab.compactCols; text: Tr.t("Status"); Layout.preferredWidth: 68; horizontalAlignment: Text.AlignLeft; font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.DemiBold; color: Theme.textMuted }
                        Text { text: "PID"; Layout.preferredWidth: 54; horizontalAlignment: Text.AlignRight; font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.DemiBold; color: Theme.textMuted }
                        Text { visible: !procTab.compactCols; text: Tr.t("User"); Layout.preferredWidth: 64; horizontalAlignment: Text.AlignRight; font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.DemiBold; color: Theme.textMuted }
                        Text { text: "CPU"; Layout.preferredWidth: 54; horizontalAlignment: Text.AlignRight; font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.DemiBold; color: Theme.textMuted }
                        Text { text: Tr.t("Mem"); Layout.preferredWidth: procTab.compactCols ? 76 : 104; horizontalAlignment: Text.AlignRight; font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.DemiBold; color: Theme.textMuted }
                        Text { visible: !procTab.compactCols; text: Tr.t("Thr"); Layout.preferredWidth: 36; horizontalAlignment: Text.AlignRight; font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.DemiBold; color: Theme.textMuted }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: Theme.radiusLarge
                        color: Theme.cardIn(QsWindow.window)
                        border.width: 1
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        ListView {
                            anchors.fill: parent
                            anchors.margins: 8
                            clip: true
                            spacing: 2
                            model: app.sortedProcesses

                            delegate: Rectangle {
                                id: pRow
                                required property var modelData
                                readonly property bool sel: app.selectedPid === modelData.pid
                                width: ListView.view.width
                                height: root.activeTab === "details" ? 42 : 38
                                radius: 8
                                color: sel ? Qt.alpha(Theme.accent, 0.18) : (pm.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : "transparent")

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 8
                                    anchors.rightMargin: 8
                                    spacing: 8

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        spacing: 0
                                        Text { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.name; font.family: Theme.fontFamily; font.pixelSize: Theme.fontSizeSmall; font.weight: sel ? Font.DemiBold : Font.Medium; color: Theme.text }
                                        Text { Layout.fillWidth: true; elide: Text.ElideRight; visible: (modelData.detail || "") !== "" && (modelData.detail !== modelData.name); text: modelData.detail || ""; font.family: Theme.fontMono; font.pixelSize: 9; color: Theme.textMuted }
                                    }
                                    Text { visible: root.activeTab === "details" && !procTab.compactCols; Layout.preferredWidth: 210; elide: Text.ElideRight; text: modelData.cmdline || modelData.exe || ""; font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.textMuted }
                                    Text { visible: !procTab.compactCols; Layout.preferredWidth: 68; elide: Text.ElideRight; text: modelData.stateLabel || modelData.state; font.family: Theme.fontFamily; font.pixelSize: 11; color: modelData.state === "R" ? Theme.accent : Theme.textMuted }
                                    Text { Layout.preferredWidth: 54; horizontalAlignment: Text.AlignRight; text: String(modelData.pid); font.family: Theme.fontMono; font.pixelSize: 11; color: Theme.textMuted }
                                    Text { visible: !procTab.compactCols; Layout.preferredWidth: 64; horizontalAlignment: Text.AlignRight; elide: Text.ElideRight; text: modelData.user; font.family: Theme.fontFamily; font.pixelSize: 11; color: Theme.textMuted }
                                    Text { Layout.preferredWidth: 54; horizontalAlignment: Text.AlignRight; text: `${modelData.cpu.toFixed(1)}%`; font.family: Theme.fontMono; font.pixelSize: 11; color: modelData.cpu > 25 ? Theme.red : Theme.text }
                                    Text { Layout.preferredWidth: procTab.compactCols ? 76 : 104; horizontalAlignment: Text.AlignRight; elide: Text.ElideRight; text: procTab.compactCols ? StatsService.bytes(modelData.memBytes) : `${StatsService.bytes(modelData.memBytes)} (${(modelData.memPct || 0).toFixed(1)}%)`; font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.text }
                                    Text { visible: !procTab.compactCols; Layout.preferredWidth: 36; horizontalAlignment: Text.AlignRight; text: String(modelData.threads); font.family: Theme.fontMono; font.pixelSize: 11; color: Theme.textMuted }
                                }

                                MouseArea {
                                    id: pm
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: app.selectedPid = pRow.modelData.pid
                                }
                            }
                        }
                    }

                    // Selected Process Detailed Inspector + Action Bar
                    Rectangle {
                        visible: app.selectedProcess !== null
                        Layout.fillWidth: true
                        implicitHeight: procInspectorCol.implicitHeight + 20
                        radius: Theme.radiusLarge
                        color: Theme.cardIn(QsWindow.window)
                        border.width: 1
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        ColumnLayout {
                            id: procInspectorCol
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 6

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10

                                Text {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: app.selectedProcess
                                        ? `${app.selectedProcess.name} (PID ${app.selectedProcess.pid} · PPID ${app.selectedProcess.ppid}) · ${app.selectedProcess.stateLabel || app.selectedProcess.state} · Nice ${app.selectedProcess.nice} · FDs ${app.selectedProcess.fdCount ?? 0} · CPU Time ${(app.selectedProcess.cpuTimeSec ?? 0).toFixed(1)}s · VMS ${StatsService.bytes(app.selectedProcess.vmsBytes ?? 0)}`
                                        : ""
                                    font.family: Theme.fontMono
                                    font.pixelSize: Theme.fontSizeLabel
                                    color: Theme.text
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                visible: app.selectedProcess && (app.selectedProcess.cmdline || app.selectedProcess.exe || "") !== ""
                                text: app.selectedProcess
                                    ? `${app.selectedProcess.exe ? app.selectedProcess.exe + " — " : ""}${app.selectedProcess.cmdline || ""}`
                                    : ""
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                color: Theme.textMuted
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 8
                                PillButton { text: Tr.t("Low Priority (+10)"); implicitHeight: 26; onClicked: if (app.selectedProcess) TaskManagerService.reniceProcess(app.selectedProcess.pid, 10) }
                                PillButton { text: Tr.t("Normal (0)"); implicitHeight: 26; onClicked: if (app.selectedProcess) TaskManagerService.reniceProcess(app.selectedProcess.pid, 0) }
                                PillButton { text: Tr.t("End Process Tree"); implicitHeight: 26; onClicked: if (app.selectedProcess) TaskManagerService.killProcess(app.selectedProcess.pid, false, true) }
                                PillButton { text: Tr.t("Force Kill"); implicitHeight: 26; onClicked: if (app.selectedProcess) TaskManagerService.killProcess(app.selectedProcess.pid, true, true) }
                                PillButton { text: Tr.t("End Task"); icon: "󰅙"; active: true; implicitHeight: 26; onClicked: if (app.selectedProcess) TaskManagerService.killProcess(app.selectedProcess.pid, false, false) }
                            }
                        }
                    }
                }

                // ── TAB 3: PERFORMANCE (SUBSYSTEM GRAPHS) ───────────────────
                GridLayout {
                    id: perfTab
                    visible: root.activeTab === "performance"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    flow: perfTab.width < 680 ? GridLayout.TopToBottom : GridLayout.LeftToRight
                    rowSpacing: 10
                    columnSpacing: 12

                    // Subsystem picker cards (left column when wide, compact grid above chart when narrow)
                    GridLayout {
                        Layout.preferredWidth: perfTab.width < 680 ? perfTab.width : Math.min(216, Math.max(176, root.width * 0.20))
                        Layout.fillHeight: perfTab.width >= 680
                        columns: perfTab.width < 680 ? (perfTab.width < 460 ? 2 : 3) : 1
                        rowSpacing: 6
                        columnSpacing: 6

                        Repeater {
                            model: [
                                { id: "cpu",     title: Tr.t("CPU"),     sub: `${StatsService.cpu.toFixed(0)}% · ${TaskManagerService.cpuInfo.freqGhz} GHz`, accent: Theme.accent, series: StatsService.cpuHistory },
                                { id: "memory",  title: Tr.t("Memory"),  sub: `${StatsService.bytes(StatsService.memoryUsed)} / ${StatsService.bytes(StatsService.memoryTotal)}`, accent: Theme.blue, series: StatsService.memoryHistory },
                                { id: "disk",    title: Tr.t("Disks"),   sub: TaskManagerService.diskIo.length > 0 ? `${TaskManagerService.diskIo[0].device} · ${TaskManagerService.diskIo[0].activePct}%` : Tr.t("Storage"), accent: Theme.yellow, series: TaskManagerService.diskReadHistory },
                                { id: "network", title: Tr.t("Network"), sub: `↓ ${StatsService.rate(StatsService.networkDown)}`, accent: Theme.green, series: StatsService.downHistory },
                                { id: "gpu",     title: Tr.t("GPU"),     sub: TaskManagerService.gpu.available ? `${TaskManagerService.gpu.util.toFixed(0)}% · ${TaskManagerService.gpu.name}` : Tr.t("Integrated"), accent: Theme.red, series: TaskManagerService.gpuHistory }
                            ]

                            Rectangle {
                                required property var modelData
                                readonly property bool sel: app.perfSubsystem === modelData.id
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                Layout.preferredHeight: perfTab.width < 680 ? 54 : 64
                                radius: Theme.radiusMedium
                                color: sel ? Qt.alpha(modelData.accent, 0.16) : (perfPickMa.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window))
                                border.width: 1
                                border.color: sel ? Qt.alpha(modelData.accent, 0.45) : Theme.cardBorderIn(QsWindow.window)
                                Behavior on color { ColorAnimation { duration: Theme.durationFast } }

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: perfTab.width < 680 ? 8 : 10
                                        spacing: 3
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: modelData.title; font.family: Theme.fontFamily; font.pixelSize: Theme.fontSizeSmall; font.weight: Font.Bold; color: sel ? modelData.accent : Theme.text }
                                            Item { Layout.fillWidth: true }
                                        }
                                        Text { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.sub; font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.textMuted }
                                        Sparkline {
                                            visible: perfTab.width >= 680
                                            Layout.fillWidth: true; Layout.preferredHeight: 14
                                            values: modelData.series; maximum: app.perfMaximum(modelData.id)
                                            stroke: modelData.accent; thickness: 1.5
                                        }
                                    }

                                    MouseArea {
                                        id: perfPickMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: app.perfSubsystem = modelData.id
                                    }
                                }
                            }

                            Item { Layout.fillHeight: perfTab.width >= 680; visible: perfTab.width >= 680 }
                        }

                        // Right Detailed Subsystem View
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.minimumWidth: 0
                            radius: Theme.radiusLarge
                            color: Theme.cardIn(QsWindow.window)
                            border.width: 1
                            border.color: Theme.cardBorderIn(QsWindow.window)

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 18
                            spacing: 14

                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: app.perfSubsystem === "cpu" ? (TaskManagerService.cpuInfo.model || "CPU")
                                        : app.perfSubsystem === "memory" ? Tr.t("Memory & Swap")
                                        : app.perfSubsystem === "disk" ? Tr.t("Disk Drives & I/O")
                                        : app.perfSubsystem === "network" ? Tr.t("Network Interfaces")
                                        : (TaskManagerService.gpu.name || "GPU")
                                    font.family: Theme.fontFamily; font.pixelSize: 20; font.weight: Font.Bold; color: Theme.text
                                }
                                Text {
                                    text: app.perfSubsystem === "cpu" ? `${StatsService.cpu.toFixed(1)}%`
                                        : app.perfSubsystem === "memory" ? `${(StatsService.memoryFraction * 100).toFixed(1)}%`
                                        : app.perfSubsystem === "disk" ? (TaskManagerService.diskIo.length > 0 ? `${TaskManagerService.diskIo[0].activePct.toFixed(0)}% active` : "0%")
                                        : app.perfSubsystem === "network" ? `↓ ${StatsService.rate(StatsService.networkDown)}  ↑ ${StatsService.rate(StatsService.networkUp)}`
                                        : `${TaskManagerService.gpu.util.toFixed(0)}%`
                                    font.family: Theme.fontMono; font.pixelSize: 20; font.weight: Font.Bold; color: app.perfAccent(app.perfSubsystem)
                                }
                            }

                            // Performance telemetry graph
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: perfTab.width < 680 ? 170 : 210
                                radius: Theme.radiusMedium
                                color: Theme.cardElevatedIn(QsWindow.window)
                                border.width: 1
                                border.color: Theme.cardBorderIn(QsWindow.window)
                                clip: true

                                // Horizontal gridlines (25%, 50%, 75%)
                                Repeater {
                                    model: [0.25, 0.5, 0.75]
                                    Rectangle {
                                        required property real modelData
                                        x: 0; width: parent.width
                                        y: Math.round(parent.height * modelData)
                                        height: 1
                                        color: Theme.borderIn(QsWindow.window)
                                        opacity: 0.45
                                    }
                                }

                                // Vertical gridlines
                                Repeater {
                                    model: 5
                                    Rectangle {
                                        required property int index
                                        y: 0; height: parent.height
                                        x: Math.round(parent.width * ((index + 1) / 6))
                                        width: 1
                                        color: Theme.borderIn(QsWindow.window)
                                        opacity: 0.35
                                    }
                                }

                                Sparkline {
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    values: app.perfSubsystem === "cpu" ? StatsService.cpuHistory
                                        : app.perfSubsystem === "memory" ? StatsService.memoryHistory
                                        : app.perfSubsystem === "disk" ? TaskManagerService.diskReadHistory
                                        : app.perfSubsystem === "network" ? StatsService.downHistory
                                        : TaskManagerService.gpuHistory
                                    maximum: app.perfMaximum(app.perfSubsystem)
                                    stroke: app.perfAccent(app.perfSubsystem)
                                    thickness: 2.2
                                }

                                // Secondary series overlay for Disk Writes and Network Uploads
                                Sparkline {
                                    visible: app.perfSubsystem === "disk" || app.perfSubsystem === "network"
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    values: app.perfSubsystem === "disk" ? TaskManagerService.diskWriteHistory : StatsService.upHistory
                                    maximum: 0
                                    stroke: app.perfSubsystem === "disk" ? Theme.red : Theme.blue
                                    thickness: 1.6
                                    showDot: false
                                }

                                Text {
                                    anchors.left: parent.left; anchors.top: parent.top; anchors.margins: 8
                                    text: (app.perfSubsystem === "cpu" || app.perfSubsystem === "memory" || app.perfSubsystem === "gpu")
                                        ? "100%" : Tr.t("Auto scale")
                                    font.family: Theme.fontMono; font.pixelSize: 9; color: Theme.textMuted
                                }

                                Text {
                                    anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 8
                                    visible: app.perfSubsystem === "disk" || app.perfSubsystem === "network"
                                    text: app.perfSubsystem === "disk" ? Tr.t("Read (yellow) · Write (red)") : Tr.t("Download (green) · Upload (blue)")
                                    font.family: Theme.fontMono; font.pixelSize: 9; color: Theme.textMuted
                                }
                            }

                            // Per-core bars when CPU is selected
                            GridLayout {
                                id: coreGrid
                                visible: app.perfSubsystem === "cpu"
                                Layout.fillWidth: true
                                columns: coreGrid.width < 520 ? 4 : Math.min(8, Math.max(1, StatsService.cores.length))
                                rowSpacing: 6
                                columnSpacing: 6

                                Repeater {
                                    model: StatsService.cores
                                    Rectangle {
                                        required property real modelData
                                        required property int index
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        Layout.preferredHeight: 44
                                        radius: Theme.radiusSmall
                                        color: Theme.cardElevatedIn(QsWindow.window)

                                        Rectangle {
                                            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                            height: Math.max(2, parent.height * Math.min(1, modelData / 100))
                                            radius: Theme.radiusSmall
                                            color: Qt.alpha(modelData > 80 ? Theme.red : Theme.accent, 0.35)
                                        }
                                        Text { anchors.centerIn: parent; text: `C${index} ${modelData.toFixed(0)}%`; font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.text }
                                    }
                                }
                            }

                            // Key Facts Grid
                            GridLayout {
                                id: factsGrid
                                Layout.fillWidth: true
                                columns: factsGrid.width < 540 ? 2 : 3
                                rowSpacing: 10
                                columnSpacing: 16

                                Figure {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    label: app.perfSubsystem === "cpu" ? Tr.t("LOGICAL CORES / SPEED")
                                        : app.perfSubsystem === "memory" ? Tr.t("USED / AVAILABLE")
                                        : app.perfSubsystem === "disk" ? Tr.t("PRIMARY DISK R / W")
                                        : app.perfSubsystem === "network" ? Tr.t("ACTIVE INTERFACE")
                                        : Tr.t("GPU MODEL / TEMP")
                                    value: app.perfSubsystem === "cpu" ? `${TaskManagerService.cpuInfo.logicalCores} · ${TaskManagerService.cpuInfo.freqGhz} GHz`
                                        : app.perfSubsystem === "memory" ? `${StatsService.bytes(StatsService.memoryUsed)} / ${StatsService.bytes(TaskManagerService.memory.available)}`
                                        : app.perfSubsystem === "disk" ? (TaskManagerService.diskIo[0] ? `R ${StatsService.rate(TaskManagerService.diskIo[0].readBps)} · W ${StatsService.rate(TaskManagerService.diskIo[0].writeBps)}` : "—")
                                        : app.perfSubsystem === "network" ? (TaskManagerService.netIo[0] ? `${TaskManagerService.netIo[0].iface} (${TaskManagerService.netIo[0].state})` : "—")
                                        : (TaskManagerService.gpu.available ? `${TaskManagerService.gpu.name}${TaskManagerService.gpu.temp > 0 ? " · " + TaskManagerService.gpu.temp + "°C" : ""}` : Tr.t("Integrated"))
                                    note: app.perfSubsystem === "disk" && TaskManagerService.diskIo[0] ? `${TaskManagerService.diskIo[0].device} · ${TaskManagerService.diskIo[0].model || ""}` : ""
                                }

                                Figure {
                                    Layout.fillWidth: true
                                    label: app.perfSubsystem === "cpu" ? Tr.t("LOAD AVG (1m / 5m) · UPTIME")
                                        : app.perfSubsystem === "memory" ? Tr.t("CACHED & BUFFERS")
                                        : app.perfSubsystem === "disk" ? Tr.t("DISK ACTIVE TIME")
                                        : app.perfSubsystem === "network" ? Tr.t("TOTAL RECEIVED / SENT")
                                        : Tr.t("VRAM USED / TOTAL")
                                    value: app.perfSubsystem === "cpu" ? `${StatsService.load[0].toFixed(2)} / ${(StatsService.load[1] || 0).toFixed(2)} · ${StatsService.duration(StatsService.uptime)}`
                                        : app.perfSubsystem === "memory" ? StatsService.bytes((TaskManagerService.memory.cached || 0) + (TaskManagerService.memory.buffers || 0))
                                        : app.perfSubsystem === "disk" ? (TaskManagerService.diskIo[0] ? `${TaskManagerService.diskIo[0].activePct.toFixed(1)}%` : "0%")
                                        : app.perfSubsystem === "network" ? (TaskManagerService.netIo[0] ? `${StatsService.bytes(TaskManagerService.netIo[0].rxTotal || 0)} / ${StatsService.bytes(TaskManagerService.netIo[0].txTotal || 0)}` : "—")
                                        : (TaskManagerService.gpu.vramTotalMb > 0 ? `${TaskManagerService.gpu.vramUsedMb} / ${TaskManagerService.gpu.vramTotalMb} MiB` : Tr.t("Shared System RAM"))
                                    note: ""
                                }

                                Figure {
                                    Layout.fillWidth: true
                                    label: app.perfSubsystem === "memory" ? Tr.t("SWAP USED / TOTAL") : Tr.t("PROCESSES / THREADS")
                                    value: app.perfSubsystem === "memory" ? `${StatsService.bytes(StatsService.swapUsed)} / ${StatsService.bytes(StatsService.swapTotal)}`
                                        : `${TaskManagerService.processCount} / ${TaskManagerService.threadCount}`
                                    note: ""
                                }
                            }

                            Item { Layout.fillHeight: true }
                        }
                    }
                }

                // ── TAB 4: APP HISTORY (from ScreenTimeService) ──────────────
                ColumnLayout {
                    visible: root.activeTab === "history"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: Tr.t("Screen time breakdown across applications")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.textMuted
                        }
                        PillButton {
                            text: Tr.t("Manage Limits")
                            icon: "󰒓"
                            implicitHeight: 28
                            onClicked: Quickshell.execDetached(["qs", "ipc", "call", "settings", "section", "screentime/limits"])
                        }
                    }

                    ScreenTimeChartView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                    }
                }

                // ── TAB 5: STARTUP APPS ──────────────────────────────────────
                ColumnLayout {
                    visible: root.activeTab === "startup"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: `${TaskManagerService.startupApps.length} ${Tr.t("configured startup entries")}`
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.textMuted
                        }
                        PillButton { text: Tr.t("Refresh"); icon: "󰑐"; implicitHeight: 28; onClicked: TaskManagerService.refreshUnits() }
                    }

                    Rectangle {
                        Layout.fillWidth: true; Layout.fillHeight: true; radius: Theme.radiusLarge
                        color: Theme.cardIn(QsWindow.window)
                        border.width: 1
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        ListView {
                            anchors.fill: parent; anchors.margins: 10; clip: true; spacing: 6
                            model: TaskManagerService.startupApps
                            delegate: Rectangle {
                                required property var modelData
                                width: ListView.view.width; height: 52; radius: Theme.radiusMedium
                                color: Theme.cardElevatedIn(QsWindow.window)
                                border.width: 1
                                border.color: Theme.cardBorderIn(QsWindow.window)
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 10
                                    ColumnLayout {
                                        Layout.fillWidth: true; spacing: 1
                                        Text { text: modelData.name; font.family: Theme.fontFamily; font.pixelSize: Theme.fontSizeSmall; font.weight: Font.DemiBold; color: Theme.text }
                                        Text { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.exec || modelData.id; font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.textMuted }
                                    }
                                    ToggleSwitch {
                                        checked: !!modelData.enabled
                                        onToggled: checked => TaskManagerService.toggleStartup(modelData.id, checked)
                                    }
                                }
                            }
                        }
                    }
                }

                // ── TAB 6: SERVICES (SYSTEMD USER & SYSTEM) ─────────────────
                ColumnLayout {
                    id: svcTab
                    visible: root.activeTab === "services"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 10

                    Flow {
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            width: Math.min(240, Math.max(140, svcTab.width >= 480 ? svcTab.width - 230 : svcTab.width))
                            height: 30
                            radius: Theme.radiusSmall
                            color: svcFilter.activeFocus ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                            border.width: 1
                            border.color: svcFilter.activeFocus ? Theme.accent : Theme.cardBorderIn(QsWindow.window)
                            TextInput {
                                id: svcFilter; anchors.fill: parent; anchors.margins: 7; verticalAlignment: TextInput.AlignVCenter; font.family: Theme.fontFamily; font.pixelSize: Theme.fontSizeSmall; color: Theme.text
                                text: app.serviceSearch; onTextEdited: app.serviceSearch = text
                                Text { anchors.verticalCenter: parent.verticalCenter; visible: svcFilter.text === ""; text: Tr.t("Filter services…"); font: svcFilter.font; color: Theme.textMuted }
                            }
                        }

                        SegmentedControl {
                            options: [{ id: "user", label: Tr.t("User") }, { id: "system", label: Tr.t("System") }]
                            current: app.serviceScope
                            onSelected: id => app.serviceScope = id
                        }

                        PillButton { text: Tr.t("Refresh"); icon: "󰑐"; implicitHeight: 28; onClicked: TaskManagerService.refreshUnits() }
                    }

                    Rectangle {
                        Layout.fillWidth: true; Layout.fillHeight: true; radius: Theme.radiusLarge
                        color: Theme.cardIn(QsWindow.window)
                        border.width: 1
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        ListView {
                            anchors.fill: parent; anchors.margins: 10; clip: true; spacing: 4
                            model: app.filteredServices
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool running: modelData.active === "active"
                                width: ListView.view.width; height: 44; radius: Theme.radiusMedium
                                color: Theme.cardElevatedIn(QsWindow.window)
                                border.width: 1
                                border.color: Theme.cardBorderIn(QsWindow.window)
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 8
                                    Rectangle { width: 8; height: 8; radius: 4; color: running ? Theme.green : Theme.textMuted }
                                    ColumnLayout {
                                        Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 0
                                        Text { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.unit; font.family: Theme.fontMono; font.pixelSize: Theme.fontSizeSmall; font.weight: Font.DemiBold; color: Theme.text }
                                        Text { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.description; font.family: Theme.fontFamily; font.pixelSize: 10; color: Theme.textMuted }
                                    }
                                    Text { visible: svcTab.width >= 520; text: `${modelData.active} (${modelData.sub})`; font.family: Theme.fontMono; font.pixelSize: 10; color: running ? Theme.accent : Theme.textMuted }
                                    PillButton {
                                        text: running ? Tr.t("Restart") : Tr.t("Start")
                                        implicitHeight: 24
                                        onClicked: TaskManagerService.serviceAction(modelData.scope, modelData.unit, running ? "restart" : "start")
                                    }
                                    PillButton {
                                        visible: running
                                        text: Tr.t("Stop")
                                        implicitHeight: 24
                                        onClicked: TaskManagerService.serviceAction(modelData.scope, modelData.unit, "stop")
                                    }
                                }
                            }
                        }
                    }
                }

                // ── TREEMAPS TAB (Disk / RAM / CPU) ─────────────────────────
                ColumnLayout {
                    id: treemapsTab
                    anchors.fill: parent
                    visible: root.activeTab === "treemaps"
                    spacing: 10

                    onVisibleChanged: {
                        if (visible && !app.diskTree && !app.diskScanning)
                            app.scanDisk(app.diskPath)
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        SegmentedControl {
                            options: [
                                { id: "disk", label: Tr.t("Disk") },
                                { id: "ram",  label: Tr.t("RAM") },
                                { id: "cpu",  label: Tr.t("CPU") }
                            ]
                            current: app.treemapMode
                            onSelected: id => {
                                app.treemapMode = id
                                if (id === "disk" && !app.diskTree && !app.diskScanning)
                                    app.scanDisk(app.diskPath)
                            }
                        }

                        PillButton {
                            visible: app.treemapMode === "disk"
                            text: Tr.t("Up")
                            icon: "󰁝"
                            implicitHeight: 28
                            minWidth: 64
                            enabled: app.diskPath !== "/" && app.diskPath !== ""
                            onClicked: {
                                const parts = app.diskPath.replace(/\/+$/, "").split("/")
                                parts.pop()
                                app.scanDisk(parts.length <= 1 ? "/" : parts.join("/"))
                            }
                        }

                        PillButton {
                            visible: app.treemapMode === "disk"
                            text: "~"
                            implicitHeight: 28
                            minWidth: 36
                            onClicked: app.scanDisk(Quickshell.env("HOME"))
                        }

                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideMiddle
                            text: app.treemapMode === "disk"
                                ? (app.diskScanning ? `Scanning ${app.diskPath}…` : `${app.diskPath}  ·  Left-click folder to zoom, Right-click to stage for Trash`)
                                : (app.treemapMode === "ram"
                                    ? Tr.t("Live Memory (RSS) Treemap · Click any tile to inspect in Processes")
                                    : Tr.t("Live CPU Usage Treemap · Click any tile to inspect in Processes"))
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                            color: Theme.textMuted
                        }

                        PillButton {
                            visible: app.treemapMode === "disk"
                            text: app.diskScanning ? Tr.t("Scanning…") : Tr.t("Rescan")
                            icon: "󰑐"
                            implicitHeight: 28
                            minWidth: 96
                            onClicked: app.scanDisk(app.diskPath)
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: Theme.radiusLarge
                        color: Theme.cardIn(QsWindow.window)
                        border.width: 1
                        border.color: Theme.cardBorderIn(QsWindow.window)
                        clip: true

                        SquarifiedTreemap {
                            anchors.fill: parent
                            anchors.margins: 8
                            mode: app.treemapMode
                            items: app.treemapItems
                            stagedPaths: app.stagedTrash

                            onItemClicked: entry => {
                                if (app.treemapMode === "disk") {
                                    if (entry.isDir && entry.path)
                                        app.scanDisk(entry.path)
                                    else if (entry.path)
                                        app.toggleStagePath(entry.path)
                                } else if (entry.pid) {
                                    app.selectedPid = entry.pid
                                    app.procSearch = entry.name || ""
                                    root.activeTab = "processes"
                                }
                            }

                            onItemSecondaryClicked: entry => {
                                if (app.treemapMode === "disk" && entry.path)
                                    app.toggleStagePath(entry.path)
                            }
                        }
                    }

                    // Staged Trash Review Bar (Omarchy disktree safety workflow)
                    Rectangle {
                        visible: app.treemapMode === "disk" && app.stagedTrash.length > 0
                        Layout.fillWidth: true
                        implicitHeight: 40
                        radius: Theme.radiusMedium
                        color: Qt.alpha(Theme.red, 0.14)
                        border.width: 1
                        border.color: Qt.alpha(Theme.red, 0.45)

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 10

                            Text {
                                Layout.fillWidth: true
                                text: `${app.stagedTrash.length} item(s) staged for Trash`
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeSmall
                                font.weight: Font.DemiBold
                                color: Theme.text
                            }

                            PillButton {
                                text: Tr.t("Clear")
                                implicitHeight: 26
                                minWidth: 68
                                onClicked: app.stagedTrash = []
                            }

                            PillButton {
                                text: Tr.t("Move to Trash")
                                icon: "󰆴"
                                active: true
                                implicitHeight: 26
                                minWidth: 120
                                onClicked: app.commitStagedTrash()
                            }
                        }
                    }
                }
                }
            }
        }
    }
}
