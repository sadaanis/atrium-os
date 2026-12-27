// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   M A C H I N E S   P A N E L                                            │
// │   virtual machines · the ones there are, and the catalogue               │
// │                                                                          │
// │   github.com/andreumassanet/impasto                                      │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell

import "../../theme"
import "../../services"
import "../../components"

// Two views behind one switch. Machines: a row each, its mark, its
// resources and its state, with the answers that state allows, and one
// opened out below it for its numbers, snapshots and removal. New: the
// catalogue, a system on the left and on the right its versions, editions
// and what the machine gets, then the fetch, whose progress takes the top of
// Machines until it is done.
ColumnLayout {
    id: root

    signal closed()

    property string view: VmService.machines.length === 0 && VmService.fetching === null
        ? "new" : "machines"

    spacing: 14

    Component.onCompleted: VmService.subscribe()
    Component.onDestruction: VmService.release()

    onViewChanged: {
        if (root.view === "new")
            VmService.loadCatalog()
        else if (root.view === "iso")
            VmService.scanIsos()
    }

    readonly property int rowHeight: 76

    function gigabytes(bytes: real): string {
        return `${Math.round(bytes / 1073741824)} GB`
    }

    function cores(count: string): string {
        const number = parseInt(count) || 0
        return number === 0 ? "" : `${number} ${Tr.t(number === 1 ? "core" : "cores")}`
    }

    // A round answer: its glyph, lit under the pointer.
    component Round: Rectangle {
        id: round

        property string glyph: ""
        property bool primary: false
        property bool danger: false
        property bool live: true
        signal pressed()

        implicitWidth: 34
        implicitHeight: 34
        radius: width / 2
        opacity: round.live ? 1 : 0.35
        color: round.primary ? Theme.accent
            : press.containsMouse && round.live ? Theme.islandSurfaceHover : Theme.island

        Behavior on color { ColorAnimation { duration: Theme.durationFast } }

        Text {
            anchors.centerIn: parent
            text: round.glyph
            font.family: Theme.fontMono
            font.pixelSize: 15
            color: round.primary ? Theme.accentText : round.danger ? Theme.indicatorBad : Theme.textIn(QsWindow.window)
        }

        MouseArea {
            id: press

            anchors.fill: parent
            enabled: round.live
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: round.pressed()
        }
    }

    // A system's mark on a square of the island's black.
    component Mark: Rectangle {
        id: markBox

        property string system: ""
        property int size: 52

        implicitWidth: markBox.size
        implicitHeight: markBox.size
        radius: Math.round(markBox.size * 0.28)
        color: Theme.island

        Text {
            anchors.centerIn: parent
            text: VmService.mark(markBox.system)
            font.family: Theme.fontMono
            font.pixelSize: Math.round(markBox.size * 0.5)
            color: Theme.textIn(QsWindow.window)
        }
    }

    // A chip that is picked or not.
    component Chip: Rectangle {
        id: chip

        property string label: ""
        property bool picked: false
        property int rightPadding: 12
        signal pressed()

        implicitWidth: chipText.implicitWidth + 12 + chip.rightPadding
        implicitHeight: 28
        radius: height / 2
        color: chip.picked ? Theme.accent : chipPress.containsMouse ? Theme.islandSurfaceHover : Theme.island

        Text {
            id: chipText

            x: 12
            anchors.verticalCenter: parent.verticalCenter
            text: chip.label
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSizeSmall
            font.weight: Font.DemiBold
            color: chip.picked ? Theme.accentText : Theme.textIn(QsWindow.window)
        }

        MouseArea {
            id: chipPress

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: chip.pressed()
        }
    }

    // A number nudged within limits.
    component Nudge: RowLayout {
        id: nudge

        property string glyph: ""
        property string label: ""
        property int value: 1
        property int from: 1
        property int to: 8
        property int step: 1
        property string unit: ""
        signal changed(int value)

        spacing: 10

        Text {
            text: nudge.glyph
            font.family: Theme.fontMono
            font.pixelSize: 14
            color: Theme.textMutedIn(QsWindow.window)
        }

        Text {
            Layout.fillWidth: true
            text: nudge.label
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.textIn(QsWindow.window)
        }

        Round {
            implicitWidth: 26
            implicitHeight: 26
            glyph: "󰍴"
            live: nudge.value > nudge.from
            onPressed: nudge.changed(Math.max(nudge.from, nudge.value - nudge.step))
        }

        Text {
            Layout.preferredWidth: 52
            horizontalAlignment: Text.AlignHCenter
            text: `${nudge.value}${nudge.unit}`
            font.family: Theme.fontMono
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.textIn(QsWindow.window)
        }

        Round {
            implicitWidth: 26
            implicitHeight: 26
            glyph: "󰐕"
            live: nudge.value < nudge.to
            onPressed: nudge.changed(Math.min(nudge.to, nudge.value + nudge.step))
        }
    }

    component VmResourceNudges: ColumnLayout {
        id: specs

        property int cores: 2
        property int memory: 4
        property int disk: 32
        signal setCores(int value)
        signal setMemory(int value)
        signal setDisk(int value)

        spacing: 10

        Nudge {
            Layout.fillWidth: true
            glyph: "󰘚"
            label: Tr.t("Cores")
            value: specs.cores
            to: VmService.hostCores
            onChanged: value => specs.setCores(value)
        }

        Nudge {
            Layout.fillWidth: true
            glyph: "󰍛"
            label: Tr.t("Memory")
            value: specs.memory
            to: Math.max(1, Math.floor(VmService.hostMemory / 1073741824) - 2)
            unit: " GB"
            onChanged: value => specs.setMemory(value)
        }

        Nudge {
            Layout.fillWidth: true
            glyph: "󰋊"
            label: Tr.t("Disk")
            value: specs.disk
            from: 8
            to: 512
            step: 8
            unit: " GB"
            onChanged: value => specs.setDisk(value)
        }
    }

    // ── HEAD ────────────────────────────────────────────────────────────────

    RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: 44
        spacing: 12

        // What is running and what it takes, where New has its field.
        Text {
            visible: root.view === "machines"
            text: "󰍹"
            font.family: Theme.fontMono
            font.pixelSize: 17
            color: Theme.accent
        }

        Text {
            Layout.fillWidth: true
            visible: root.view === "machines"
            elide: Text.ElideRight
            text: VmService.running.length === 0 ? Tr.t("None running")
                : `${VmService.running.length} ${Tr.t("running")} · `
                  + `${VmService.coresInUse} / ${VmService.hostCores} ${Tr.t("cores")} · `
                  + `${VmService.memoryInUse} / ${Math.round(VmService.hostMemory / 1073741824)} GB`
            font.family: Theme.fontFamily
            font.pixelSize: 16
            color: VmService.running.length === 0 ? Theme.textMutedIn(QsWindow.window) : Theme.textIn(QsWindow.window)
        }

        Text {
            visible: root.view === "new"
            text: "󰍉"
            font.family: Theme.fontMono
            font.pixelSize: 17
            color: Theme.accent
        }

        TextInput {
            id: search

            Layout.fillWidth: true
            visible: root.view === "new"
            font.family: Theme.fontFamily
            font.pixelSize: 16
            color: Theme.textIn(QsWindow.window)
            clip: true
            selectByMouse: true
            selectionColor: Theme.accent
            selectedTextColor: Theme.accentText
            onTextEdited: catalogList.currentIndex = 0

            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: search.text === ""
                text: Tr.t("Find a system…")
                color: Theme.textMutedIn(QsWindow.window)
                font: search.font
            }
        }

        Text {
            visible: root.view === "iso"
            text: "󰗮"
            font.family: Theme.fontMono
            font.pixelSize: 17
            color: Theme.accent
        }

        Text {
            Layout.fillWidth: true
            visible: root.view === "iso"
            elide: Text.ElideRight
            text: Tr.t("Install a virtual machine from a local ISO image")
            font.family: Theme.fontFamily
            font.pixelSize: 15
            color: Theme.textIn(QsWindow.window)
        }

        SegmentedControl {
            Layout.alignment: Qt.AlignVCenter
            current: root.view
            options: [
                { id: "machines", label: VmService.machines.length > 0
                    ? `${Tr.t("Machines")} · ${VmService.machines.length}` : Tr.t("Machines") },
                { id: "new", label: Tr.t("New") },
                { id: "iso", label: Tr.t("From ISO") }
            ]
            onSelected: id => {
                root.view = id
                if (id === "new") {
                    VmService.loadCatalog()
                    search.forceActiveFocus()
                } else if (id === "iso") {
                    VmService.scanIsos()
                }
            }
        }
    }

    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 1
        color: Theme.borderIn(QsWindow.window)
    }

    // ── MACHINES ────────────────────────────────────────────────────────────

    Item {
        Layout.fillWidth: true
        Layout.fillHeight: true
        visible: root.view === "machines"

        Text {
            anchors.centerIn: parent
            visible: VmService.loaded && !VmService.ready
            width: parent.width * 0.7
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: Tr.t("Machines need quickemu, which ./setup packages installs.")
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSizeRegular
            color: Theme.textMutedIn(QsWindow.window)
        }

        Text {
            anchors.centerIn: parent
            visible: VmService.ready && VmService.machines.length === 0 && VmService.fetching === null
            text: Tr.t("No machines yet. Pick a system in New.")
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSizeRegular
            color: Theme.textMutedIn(QsWindow.window)
        }

        ListView {
            id: machineList

            anchors.fill: parent
            visible: VmService.ready
            clip: true
            spacing: 8
            boundsBehavior: Flickable.StopAtBounds

            // The one opened out, by name.
            property string open: ""

            header: Item {
                width: machineList.width
                height: VmService.fetching !== null ? root.rowHeight + 8 : 0
                visible: VmService.fetching !== null

                Rectangle {
                    width: parent.width
                    height: root.rowHeight
                    radius: 20
                    color: Theme.islandSurface

                    Mark {
                        x: 12
                        anchors.verticalCenter: parent.verticalCenter
                        system: VmService.fetching?.os ?? ""
                    }

                    Column {
                        x: 78
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 78 - 60
                        spacing: 6

                        Text {
                            text: VmService.fetching?.title ?? ""
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeMedium
                            font.weight: Font.Bold
                            color: Theme.textIn(QsWindow.window)
                        }

                        Rectangle {
                            width: parent.width
                            height: 6
                            radius: 3
                            color: Theme.island

                            Rectangle {
                                width: parent.width * (VmService.fetching?.progress ?? 0)
                                height: parent.height
                                radius: 3
                                color: Theme.accent

                                Behavior on width { NumberAnimation { duration: Theme.durationMedium } }
                            }
                        }

                        Text {
                            text: `${VmService.fetching?.stage || Tr.t("Downloading")} · ${Math.round((VmService.fetching?.progress ?? 0) * 100)}%`
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.textMutedIn(QsWindow.window)
                        }
                    }

                    Round {
                        anchors.right: parent.right
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        glyph: "󰅖"
                        onPressed: VmService.cancelCreate()
                    }
                }
            }

            // By name, so a row outlives the list being read again every few
            // seconds, and keeps what was asked of it.
            model: ScriptModel {
                values: VmService.machines
                objectProp: "name"
            }

            delegate: Rectangle {
                id: machine

                required property var modelData

                readonly property bool on: machine.modelData.running
                readonly property bool paused: machine.modelData.paused
                readonly property bool opened: machineList.open === machine.modelData.name
                readonly property bool busy: VmService.busy === machine.modelData.name
                // Asked to shut down and not gone yet: the next press ends it.
                property bool asked: false

                width: machineList.width
                height: root.rowHeight + (machine.opened && !machine.on ? details.implicitHeight + 14 : 0)
                radius: 20
                color: machine.on ? Theme.islandSurfaceHover : Theme.islandSurface
                clip: true

                Behavior on height { NumberAnimation { duration: Theme.durationMedium; easing.type: Theme.easing } }

                onOnChanged: if (!machine.on) machine.asked = false

                Item {
                    width: parent.width
                    height: root.rowHeight

                    Mark {
                        x: 12
                        anchors.verticalCenter: parent.verticalCenter
                        system: machine.modelData.os
                    }

                    Column {
                        x: 78
                        anchors.verticalCenter: parent.verticalCenter
                        width: 260
                        spacing: 3

                        Text {
                            width: parent.width
                            elide: Text.ElideRight
                            text: machine.modelData.title
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeMedium
                            font.weight: Font.Bold
                            color: Theme.textIn(QsWindow.window)
                        }

                        Text {
                            text: [root.cores(machine.modelData.cores),
                                   machine.modelData.ram ? machine.modelData.ram.replace("G", " GB") : "",
                                   machine.modelData.disk ? `${machine.modelData.disk.replace("G", " GB")} ${Tr.t("disk")}`
                                       : root.gigabytes(machine.modelData.used)]
                                .filter(part => part !== "").join(" · ")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.textMutedIn(QsWindow.window)
                        }
                    }

                    Row {
                        x: 360
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 7

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 8
                            height: 8
                            radius: 4
                            color: !machine.on ? Theme.indicatorDimIn(QsWindow.window)
                                : machine.paused ? Theme.indicatorWarn : Theme.indicatorGood
                        }

                        Text {
                            text: !machine.on ? (machine.modelData.snapshots.length > 0
                                    ? `${Tr.t("Off")} · ${machine.modelData.snapshots.length} ${Tr.t(machine.modelData.snapshots.length === 1 ? "snapshot" : "snapshots")}` : Tr.t("Off"))
                                : machine.paused ? Tr.t("Paused")
                                : machine.asked ? Tr.t("Shutting down")
                                : `${Tr.t("Running")} · ${VmService.uptime(machine.modelData.started)}`
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.fontSizeSmall
                            color: machine.on ? Theme.textIn(QsWindow.window) : Theme.textMutedIn(QsWindow.window)
                        }
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8

                        Round {
                            visible: machine.on
                            glyph: "󰍹"
                            live: !machine.busy
                            onPressed: VmService.open(machine.modelData.name)
                        }

                        Round {
                            visible: machine.on
                            glyph: machine.paused ? "󰐊" : "󰏤"
                            live: !machine.busy
                            onPressed: machine.paused ? VmService.resume(machine.modelData.name)
                                                      : VmService.pause(machine.modelData.name)
                        }

                        // Shut down as a power button does; pressed again, end it.
                        Round {
                            visible: machine.on
                            glyph: machine.asked ? "󰚦" : "󰐥"
                            danger: true
                            live: !machine.busy
                            onPressed: {
                                if (machine.asked) {
                                    VmService.kill(machine.modelData.name)
                                } else {
                                    machine.asked = true
                                    VmService.stop(machine.modelData.name)
                                }
                            }
                        }

                        Round {
                            visible: !machine.on
                            glyph: machine.opened ? "󰅃" : "󰇘"
                            onPressed: machineList.open = machine.opened ? "" : machine.modelData.name
                        }

                        Round {
                            visible: !machine.on
                            glyph: "󰐊"
                            primary: true
                            live: !machine.busy
                            onPressed: VmService.start(machine.modelData.name)
                        }
                    }
                }

                // ── OPENED OUT ──────────────────────────────────────────────

                ColumnLayout {
                    id: details

                    x: 78
                    y: root.rowHeight
                    width: parent.width - 78 - 16
                    visible: machine.opened && !machine.on
                    spacing: 10

                    Nudge {
                        Layout.fillWidth: true
                        glyph: "󰘚"
                        label: Tr.t("Cores")
                        value: parseInt(machine.modelData.cores) || 2
                        to: VmService.hostCores
                        onChanged: value => VmService.setCores(machine.modelData.name, value)
                    }

                    Nudge {
                        Layout.fillWidth: true
                        glyph: "󰍛"
                        label: Tr.t("Memory")
                        value: parseInt(machine.modelData.ram) || 4
                        to: Math.max(1, Math.floor(VmService.hostMemory / 1073741824) - 2)
                        unit: " GB"
                        onChanged: value => VmService.setMemory(machine.modelData.name, value)
                    }

                    // Snapshots: one to take now, and each kept to go back to.
                    // The disk is made on the first boot, so not before.
                    Flow {
                        Layout.fillWidth: true
                        visible: machine.modelData.booted
                        spacing: 6

                        Chip {
                            label: `󰄄  ${Tr.t("Take a snapshot")}`
                            onPressed: VmService.snapshot(machine.modelData.name, "create",
                                Qt.formatDateTime(new Date(), "yyyy-MM-dd_HH.mm"))
                        }

                        // Restoring takes the disk back, so it arms on the first
                        // press; the cross removes the snapshot.
                        Repeater {
                            model: machine.modelData.snapshots

                            Chip {
                                id: kept

                                required property var modelData
                                property bool armed: false

                                label: kept.armed ? Tr.t("Restore %1?").replace("%1", kept.modelData.tag)
                                    : `󰑐  ${kept.modelData.tag}`
                                picked: kept.armed
                                rightPadding: 26
                                onPressed: {
                                    if (kept.armed)
                                        VmService.snapshot(machine.modelData.name, "apply", kept.modelData.tag)
                                    kept.armed = !kept.armed
                                }

                                Text {
                                    anchors.right: parent.right
                                    anchors.rightMargin: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "󰅖"
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                    color: kept.armed ? Theme.accentText : Theme.textMutedIn(QsWindow.window)

                                    MouseArea {
                                        anchors.fill: parent
                                        anchors.margins: -6
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: VmService.snapshot(machine.modelData.name, "delete", kept.modelData.tag)
                                    }
                                }
                            }
                        }
                    }

                    // Removal arms on the first press.
                    RowLayout {
                        Layout.fillWidth: true

                        Item { Layout.fillWidth: true }

                        PillButton {
                            id: removal

                            property bool armed: false

                            text: removal.armed ? Tr.t("Delete it and its disk") : Tr.t("Delete")
                            icon: "󰆴"
                            active: removal.armed
                            implicitHeight: 30
                            onClicked: {
                                if (removal.armed)
                                    VmService.remove(machine.modelData.name)
                                removal.armed = !removal.armed
                            }
                        }
                    }
                }
            }
        }
    }

    // ── NEW ─────────────────────────────────────────────────────────────────

    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        visible: root.view === "new"
        spacing: 16

        readonly property var systems: VmService.catalog.filter(system =>
            search.text === "" || system.name.toLowerCase().includes(search.text.toLowerCase()))

        ListView {
            id: catalogList

            Layout.preferredWidth: 280
            Layout.fillHeight: true
            clip: true
            spacing: 2
            boundsBehavior: Flickable.StopAtBounds
            model: parent.systems
            currentIndex: 0

            Text {
                anchors.centerIn: parent
                visible: VmService.catalogLoading
                text: Tr.t("Reading the catalogue…")
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeRegular
                color: Theme.textMutedIn(QsWindow.window)
            }

            delegate: Rectangle {
                id: system

                required property var modelData
                required property int index

                readonly property bool current: ListView.isCurrentItem

                width: catalogList.width
                height: 44
                radius: 14
                color: system.current ? Theme.islandSurfaceHover : systemPress.containsMouse ? Theme.islandSurface : Qt.alpha(Theme.islandSurface, 0)
                border.width: system.current ? 1 : 0
                border.color: Theme.accent

                Text {
                    x: 12
                    width: 24
                    anchors.verticalCenter: parent.verticalCenter
                    horizontalAlignment: Text.AlignHCenter
                    text: VmService.mark(system.modelData.os)
                    font.family: Theme.fontMono
                    font.pixelSize: 18
                    color: Theme.textIn(QsWindow.window)
                }

                Column {
                    x: 46
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 56

                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        text: system.modelData.name
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeRegular
                        font.weight: Font.DemiBold
                        color: Theme.textIn(QsWindow.window)
                    }

                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        text: system.modelData.releases.slice().reverse().slice(0, 3)
                            .map(entry => entry.release).join(" · ")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.textMutedIn(QsWindow.window)
                    }
                }

                MouseArea {
                    id: systemPress

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: catalogList.currentIndex = system.index
                }
            }
        }

        // The one chosen.
        Rectangle {
            id: chosen

            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 22
            color: Theme.islandSurface
            visible: chosen.system !== null

            readonly property var system: catalogList.model[catalogList.currentIndex] ?? null
            readonly property var releases: chosen.system ? chosen.system.releases.slice().reverse() : []
            property int releaseIndex: 0
            readonly property var release: chosen.releases[chosen.releaseIndex] ?? null
            readonly property var editions: chosen.release?.editions ?? []
            property string edition: ""

            onSystemChanged: {
                chosen.releaseIndex = 0
                chosen.edition = ""
            }
            onReleaseChanged: {
                const editions = chosen.release?.editions ?? []
                if (editions.indexOf(chosen.edition) < 0)
                    chosen.edition = editions[0] ?? ""
            }

            property int cores: Math.min(4, Math.max(1, Math.floor(VmService.hostCores / 2)))
            property int memory: Math.min(8, Math.max(2, Math.floor(VmService.hostMemory / 1073741824 / 2)))
            property int disk: chosen.system?.os === "windows" ? 64 : 32

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 18
                spacing: 12

                RowLayout {
                    spacing: 14

                    Mark {
                        system: chosen.system?.os ?? ""
                        size: 56
                    }

                    Column {
                        spacing: 2

                        Text {
                            text: chosen.system?.name ?? ""
                            font.family: Theme.fontFamily
                            font.pixelSize: 20
                            font.weight: Font.Bold
                            color: Theme.textIn(QsWindow.window)
                        }

                        Text {
                            text: [chosen.release?.release ?? "", chosen.edition].filter(part => part !== "").join(" · ")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.textMutedIn(QsWindow.window)
                        }
                    }
                }

                Text {
                    text: Tr.t("Version")
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.textMutedIn(QsWindow.window)
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 6

                    Repeater {
                        model: chosen.releases.slice(0, 8)

                        Chip {
                            required property var modelData
                            required property int index

                            label: modelData.release
                            picked: chosen.releaseIndex === index
                            onPressed: chosen.releaseIndex = index
                        }
                    }
                }

                Text {
                    visible: chosen.editions.length > 0
                    text: Tr.t("Edition")
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.textMutedIn(QsWindow.window)
                }

                // Editions can be many (Windows has a language each), so they
                // scroll in a band of their own.
                Flickable {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(editionFlow.implicitHeight, 64)
                    visible: chosen.editions.length > 0
                    contentHeight: editionFlow.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    Flow {
                        id: editionFlow

                        width: parent.width
                        spacing: 6

                        Repeater {
                            model: chosen.editions

                            Chip {
                                required property string modelData

                                label: modelData
                                picked: chosen.edition === modelData
                                onPressed: chosen.edition = modelData
                            }
                        }
                    }
                }

                Item { Layout.fillHeight: true }

                VmResourceNudges {
                    Layout.fillWidth: true
                    cores: chosen.cores
                    memory: chosen.memory
                    disk: chosen.disk
                    onSetCores: value => chosen.cores = value
                    onSetMemory: value => chosen.memory = value
                    onSetDisk: value => chosen.disk = value
                }

                RowLayout {
                    Layout.fillWidth: true

                    Text {
                        Layout.fillWidth: true
                        text: VmService.error
                        elide: Text.ElideRight
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.indicatorBad
                    }

                    PillButton {
                        text: Tr.t("Download and create")
                        icon: "󰇚"
                        active: true
                        enabled: VmService.ready && VmService.fetching === null && chosen.release !== null
                        implicitHeight: 34
                        onClicked: {
                            VmService.create(chosen.system, chosen.release.release, chosen.edition,
                                             chosen.cores, chosen.memory, chosen.disk)
                            root.view = "machines"
                        }
                    }
                }
            }
        }
    }

    // ── FROM ISO ────────────────────────────────────────────────────────────

    RowLayout {
        id: isoPane

        Layout.fillWidth: true
        Layout.fillHeight: true
        visible: root.view === "iso"
        spacing: 16

        property string isoPath: ""
        property bool browseMode: false
        property string guestOs: "linux"
        property string bootMode: "efi"
        property int cores: Math.min(4, Math.max(1, Math.floor(VmService.hostCores / 2)))
        property int memory: Math.min(8, Math.max(2, Math.floor(VmService.hostMemory / 1073741824 / 2)))
        property int disk: 32

        function selectIso(path: string): void {
            isoPane.isoPath = path
            if (isoPathInput.text !== path)
                isoPathInput.text = path
            const fname = path.split("/").pop() || ""
            if (isoNameField.text.trim() === "" || isoNameField.autoFilled) {
                isoNameField.text = fname.replace(/\.(iso|img)$/i, "")
                isoNameField.autoFilled = true
            }
            const lower = path.toLowerCase()
            if (lower.includes("win") || lower.includes("tiny11") || lower.includes("tiny10"))
                isoPane.guestOs = "windows"
            else if (lower.includes("mac") || lower.includes("osx"))
                isoPane.guestOs = "macos"
            else if (lower.includes("bsd"))
                isoPane.guestOs = "freebsd"
            else
                isoPane.guestOs = "linux"
        }

        Connections {
            target: VmService
            function onIsoPicked(path: string): void { isoPane.selectIso(path) }
        }

        // Left column: discovered local ISOs + embedded in-panel folder browser
        ColumnLayout {
            Layout.preferredWidth: 300
            Layout.fillHeight: true
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                Text {
                    Layout.fillWidth: true
                    text: isoPane.browseMode ? Tr.t("Browse Folders") : Tr.t("Local ISO images")
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Font.DemiBold
                    color: Theme.textIn(QsWindow.window)
                }
                PillButton {
                    text: isoPane.browseMode ? Tr.t("Detected") : Tr.t("Browse")
                    icon: isoPane.browseMode ? "󰗮" : "󰝰"
                    active: isoPane.browseMode
                    implicitHeight: 26
                    onClicked: {
                        isoPane.browseMode = !isoPane.browseMode
                        if (isoPane.browseMode)
                            VmService.listDir(VmService.browseDir !== "" ? VmService.browseDir : "~")
                        else
                            VmService.scanIsos()
                    }
                }
                PillButton {
                    visible: !isoPane.browseMode
                    icon: "󰑐"
                    text: ""
                    implicitWidth: 26
                    implicitHeight: 26
                    onClicked: VmService.scanIsos()
                }
            }

            // Quick-jump bar in Browse mode
            RowLayout {
                visible: isoPane.browseMode
                Layout.fillWidth: true
                spacing: 4

                PillButton {
                    visible: VmService.browseParent !== ""
                    icon: "󰁍"
                    text: ".."
                    implicitHeight: 24
                    onClicked: VmService.listDir(VmService.browseParent)
                }
                PillButton {
                    text: "Home"
                    implicitHeight: 24
                    onClicked: VmService.listDir("~")
                }
                PillButton {
                    text: "Downloads"
                    implicitHeight: 24
                    onClicked: VmService.listDir("~/Downloads")
                }
                PillButton {
                    text: "Media"
                    implicitHeight: 24
                    onClicked: VmService.listDir("/run/media")
                }
            }

            // Discovered ISOs list
            ListView {
                id: isoList
                visible: !isoPane.browseMode
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 4
                boundsBehavior: Flickable.StopAtBounds
                model: VmService.localIsos

                Text {
                    anchors.centerIn: parent
                    width: parent.width * 0.85
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    visible: VmService.localIsos.length === 0
                    text: VmService.scanningIsos ? Tr.t("Scanning folders for ISOs…") : Tr.t("No ISOs found automatically. Click Browse to pick from any folder, or paste a path below.")
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.textMutedIn(QsWindow.window)
                }

                delegate: Rectangle {
                    id: isoRow
                    required property var modelData
                    readonly property bool selected: isoPane.isoPath === isoRow.modelData.path
                    width: isoList.width
                    height: 52
                    radius: 12
                    color: isoRow.selected ? Qt.alpha(Theme.accent, 0.22) : isoRowHover.containsMouse ? Theme.islandSurfaceHover : Theme.island
                    border.width: isoRow.selected ? 1 : 0
                    border.color: Qt.alpha(Theme.accent, 0.55)

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 8

                        Text {
                            text: "󰗮"
                            font.family: Theme.fontMono
                            font.pixelSize: 16
                            color: isoRow.selected ? Theme.accent : Theme.textMutedIn(QsWindow.window)
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            Text {
                                Layout.fillWidth: true
                                elide: Text.ElideMiddle
                                text: isoRow.modelData.name
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeSmall
                                font.weight: isoRow.selected ? Font.Bold : Font.Medium
                                color: Theme.textIn(QsWindow.window)
                            }
                            Text {
                                Layout.fillWidth: true
                                elide: Text.ElideMiddle
                                text: `${(isoRow.modelData.size / 1073741824).toFixed(2)} GB · ${(isoRow.modelData.dir || "").replace(Quickshell.env("HOME"), "~")}`
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                color: Theme.textMutedIn(QsWindow.window)
                            }
                        }
                    }

                    MouseArea {
                        id: isoRowHover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: isoPane.selectIso(isoRow.modelData.path)
                    }
                }
            }

            // Embedded In-Panel Folder Browser
            ListView {
                id: browseList
                visible: isoPane.browseMode
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 4
                boundsBehavior: Flickable.StopAtBounds
                model: VmService.browseEntries

                Text {
                    anchors.centerIn: parent
                    width: parent.width * 0.85
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    visible: VmService.browseEntries.length === 0
                    text: VmService.browsingDir ? Tr.t("Loading folder…") : Tr.t("No subfolders or ISO images here.")
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.textMutedIn(QsWindow.window)
                }

                delegate: Rectangle {
                    id: browseRow
                    required property var modelData
                    readonly property bool selected: !browseRow.modelData.isDir && isoPane.isoPath === browseRow.modelData.path
                    width: browseList.width
                    height: 38
                    radius: 10
                    color: browseRow.selected ? Qt.alpha(Theme.accent, 0.22) : bRowHover.containsMouse ? Theme.islandSurfaceHover : Theme.island

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 8
                        Text {
                            text: browseRow.modelData.isDir ? "󰉋" : "󰗮"
                            font.family: Theme.fontMono
                            font.pixelSize: 14
                            color: browseRow.modelData.isDir ? Theme.accent : (browseRow.selected ? Theme.accent : Theme.textMutedIn(QsWindow.window))
                        }
                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideMiddle
                            text: browseRow.modelData.name
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.textIn(QsWindow.window)
                        }
                        Text {
                            visible: !browseRow.modelData.isDir
                            text: `${(browseRow.modelData.size / 1073741824).toFixed(1)}G`
                            font.family: Theme.fontMono
                            font.pixelSize: 10
                            color: Theme.textMutedIn(QsWindow.window)
                        }
                    }

                    MouseArea {
                        id: bRowHover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (browseRow.modelData.isDir)
                                VmService.listDir(browseRow.modelData.path)
                            else
                                isoPane.selectIso(browseRow.modelData.path)
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                height: 34
                radius: 10
                color: Theme.islandSurface
                border.width: isoPathInput.activeFocus ? 1 : 0
                border.color: Theme.accent

                TextInput {
                    id: isoPathInput
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    verticalAlignment: TextInput.AlignVCenter
                    font.family: Theme.fontMono
                    font.pixelSize: 11
                    color: Theme.textIn(QsWindow.window)
                    clip: true
                    selectByMouse: true
                    onTextEdited: isoPane.isoPath = text

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: isoPathInput.text === ""
                        text: Tr.t("/path/to/image.iso")
                        font: isoPathInput.font
                        color: Theme.textMutedIn(QsWindow.window)
                    }
                }
            }
        }

        // Right column: VM name, OS, Firmware, Resources, Create & Boot
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 22
            color: Theme.islandSurface

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 18
                spacing: 10

                RowLayout {
                    spacing: 12
                    Mark { system: isoPane.guestOs; size: 48 }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        Text {
                            text: Tr.t("Machine name")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.textMutedIn(QsWindow.window)
                        }
                        Rectangle {
                            Layout.fillWidth: true
                            height: 32
                            radius: 9
                            color: Theme.island
                            TextInput {
                                id: isoNameField
                                property bool autoFilled: false
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                verticalAlignment: TextInput.AlignVCenter
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeRegular
                                color: Theme.textIn(QsWindow.window)
                                clip: true
                                selectByMouse: true
                                onTextEdited: autoFilled = false
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: isoNameField.text === ""
                                    text: Tr.t("e.g. Atrium OS Test")
                                    font: isoNameField.font
                                    color: Theme.textMutedIn(QsWindow.window)
                                }
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Text {
                        text: Tr.t("Guest OS")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.textMutedIn(QsWindow.window)
                    }
                    Item { Layout.fillWidth: true }
                    Repeater {
                        model: [
                            { id: "linux", label: "Linux" },
                            { id: "windows", label: "Windows" },
                            { id: "macos", label: "macOS" },
                            { id: "freebsd", label: "BSD" }
                        ]
                        Chip {
                            required property var modelData
                            label: modelData.label
                            picked: isoPane.guestOs === modelData.id
                            onPressed: isoPane.guestOs = modelData.id
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Text {
                        text: Tr.t("Firmware")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.textMutedIn(QsWindow.window)
                    }
                    Item { Layout.fillWidth: true }
                    Chip {
                        label: "UEFI"
                        picked: isoPane.bootMode === "efi"
                        onPressed: isoPane.bootMode = "efi"
                    }
                    Chip {
                        label: "Legacy BIOS"
                        picked: isoPane.bootMode === "legacy"
                        onPressed: isoPane.bootMode = "legacy"
                    }
                }

                Item { Layout.fillHeight: true }

                VmResourceNudges {
                    Layout.fillWidth: true
                    cores: isoPane.cores
                    memory: isoPane.memory
                    disk: isoPane.disk
                    onSetCores: value => isoPane.cores = value
                    onSetMemory: value => isoPane.memory = value
                    onSetDisk: value => isoPane.disk = value
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Text {
                        Layout.fillWidth: true
                        text: VmService.error
                        elide: Text.ElideRight
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.indicatorBad
                    }

                    PillButton {
                        text: Tr.t("Create")
                        icon: "󰐕"
                        enabled: VmService.isoReady && VmService.fetching === null && isoPane.isoPath.trim() !== ""
                        implicitHeight: 34
                        onClicked: {
                            VmService.createFromIso(isoPane.isoPath, isoNameField.text, isoPane.guestOs,
                                                    isoPane.cores, isoPane.memory, isoPane.disk,
                                                    isoPane.bootMode, false)
                            root.view = "machines"
                        }
                    }

                    PillButton {
                        text: Tr.t("Create & Boot")
                        icon: "󰐊"
                        active: true
                        enabled: VmService.isoReady && VmService.fetching === null && isoPane.isoPath.trim() !== ""
                        implicitHeight: 34
                        onClicked: {
                            VmService.createFromIso(isoPane.isoPath, isoNameField.text, isoPane.guestOs,
                                                    isoPane.cores, isoPane.memory, isoPane.disk,
                                                    isoPane.bootMode, true)
                            root.view = "machines"
                        }
                    }
                }
            }
        }
    }

    // ── FOOT ────────────────────────────────────────────────────────────────

    Text {
        Layout.fillWidth: true
        text: root.view === "new" ? Tr.t("Systems from quickget")
            : root.view === "iso" ? Tr.t("Creates a quickemu config and qcow2 disk wired to your ISO")
            : VmService.error !== "" ? VmService.error : Tr.t("Close a machine's window and it keeps running")
        elide: Text.ElideRight
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSizeSmall
        color: VmService.error !== "" && root.view !== "new" ? Theme.indicatorBad : Theme.textMutedIn(QsWindow.window)
    }
}
