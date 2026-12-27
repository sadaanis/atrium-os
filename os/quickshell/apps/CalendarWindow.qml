// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   C A L E N D A R   W I N D O W                                          │
// │   full Month / Week / Day / Agenda calendar synced with Island Calendar  │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell

import "../theme"
import "../services"
import "../components"
import "../components/ui"

AppWindowFrame {
    id: root

    title: "Calendar"
    implicitWidth: 960
    implicitHeight: 660

    function openOnDate(dayKey = ""): void {
        if (dayKey)
            CalendarService.selectedDate = dayKey
        root.open()
    }

    contentComponent: Item {
        id: app

        property string viewMode: "month" // "month" | "week" | "day" | "agenda"
        property string searchQuery: ""
        property bool icsDrawerOpen: false
        property bool sourcesDrawerOpen: false
        property bool agendaDrawerOpen: false
        readonly property bool showLeftDocked: root.width >= 940
        readonly property bool showRightDocked: root.width >= 680
        property string icsImportPath: ""
        property string icsSubUrl: ""
        property string icsExportPath: "/tmp/anidos-calendar.ics"

        // Event Editor state
        property string editingId: "" // "" = creating new or idle
        property bool editorOpen: false
        property string draftTitle: ""
        property string draftDate: CalendarService.selectedDate
        property string draftStart: "09:00"
        property string draftEnd: "10:00"
        property bool draftAllDay: false
        property string draftLocation: ""
        property string draftNotes: ""
        property string draftCategory: "Personal"
        property string draftRepeat: "none"
        property int draftReminder: 15

        // Quick task input on selected day
        property string quickTaskText: ""

        readonly property date selDateObj: TasksService.dateOf(CalendarService.selectedDate) || new Date()
        readonly property int shownYear: selDateObj.getFullYear()
        readonly property int shownMonth: selDateObj.getMonth()
        readonly property int daysInMonth: new Date(shownYear, shownMonth + 1, 0).getDate()
        readonly property int daysInPrev: new Date(shownYear, shownMonth, 0).getDate()
        readonly property int leadingBlanks: (new Date(shownYear, shownMonth, 1).getDay() + 6) % 7
        readonly property var weekDaysShort: ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

        readonly property var weekDates: {
            const d = new Date(app.selDateObj)
            const monOffset = (d.getDay() + 6) % 7
            d.setDate(d.getDate() - monOffset)
            const out = []
            for (let i = 0; i < 7; i++) {
                const cur = new Date(d)
                cur.setDate(d.getDate() + i)
                out.push({
                    key: TasksService.dayKey(cur),
                    label: Qt.formatDate(cur, "ddd d"),
                    dayNum: cur.getDate(),
                    isToday: TasksService.dayKey(cur) === TasksService.todayKey
                })
            }
            return out
        }

        function stepPeriod(dir: int): void {
            const d = new Date(app.selDateObj)
            if (app.viewMode === "month")
                d.setMonth(d.getMonth() + dir)
            else if (app.viewMode === "week")
                d.setDate(d.getDate() + dir * 7)
            else
                d.setDate(d.getDate() + dir)
            CalendarService.selectedDate = TasksService.dayKey(d)
        }

        function startNewEvent(dayKey = "", startHour = "09:00"): void {
            app.editingId = ""
            app.draftTitle = ""
            app.draftDate = dayKey || CalendarService.selectedDate || TasksService.todayKey
            app.draftStart = startHour
            const h = Number(startHour.split(":")[0] || 9)
            app.draftEnd = `${String((h + 1) % 24).padStart(2, "0")}:00`
            app.draftAllDay = false
            app.draftLocation = ""
            app.draftNotes = ""
            app.draftCategory = "Personal"
            app.draftRepeat = "none"
            app.draftReminder = 15
            app.editorOpen = true
        }

        function startEditEvent(ev: var): void {
            app.editingId = ev.id
            app.draftTitle = ev.title || ""
            app.draftDate = ev.date || CalendarService.selectedDate
            app.draftStart = ev.startTime || "09:00"
            app.draftEnd = ev.endTime || "10:00"
            app.draftAllDay = !!ev.allDay
            app.draftLocation = ev.location || ""
            app.draftNotes = ev.notes || ""
            app.draftCategory = ev.category || "Personal"
            app.draftRepeat = ev.repeat || "none"
            app.draftReminder = ev.reminderMinutes !== undefined ? Number(ev.reminderMinutes) : 15
            app.editorOpen = true
        }

        function saveDraft(): void {
            const catObj = CalendarService.categories.find(c => c.id === app.draftCategory)
            const payload = {
                title: app.draftTitle.trim() || Tr.t("Untitled Event"),
                date: app.draftDate || CalendarService.selectedDate,
                endDate: app.draftDate || CalendarService.selectedDate,
                startTime: app.draftStart,
                endTime: app.draftEnd,
                allDay: app.draftAllDay,
                location: app.draftLocation.trim(),
                notes: app.draftNotes.trim(),
                category: app.draftCategory,
                colorToken: catObj ? catObj.color : "accent",
                repeat: app.draftRepeat,
                reminderMinutes: app.draftReminder
            }
            if (app.editingId !== "")
                CalendarService.updateEvent(app.editingId, payload)
            else
                CalendarService.addEvent(payload)
            app.editorOpen = false
        }

        function timeToMinutes(hhmm: string): int {
            const parts = (hhmm || "09:00").split(":")
            return (Number(parts[0]) || 0) * 60 + (Number(parts[1]) || 0)
        }

        readonly property var dayAgendaItems: {
            const items = CalendarService.itemsOn(CalendarService.selectedDate)
            const q = app.searchQuery.trim().toLowerCase()
            if (q === "") return items
            return items.filter(it => (it.title || "").toLowerCase().includes(q)
                || (it.location || "").toLowerCase().includes(q))
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 10

            // ── COMPACT TOOLBAR ─────────────────────────────────────────────

            AnidCompactBar {
                leading: [
                    IconButton {
                        visible: !app.showLeftDocked
                        icon: "󰍜"
                        iconSize: 14
                        implicitWidth: 32
                        implicitHeight: 32
                        active: app.sourcesDrawerOpen
                        onClicked: app.sourcesDrawerOpen = !app.sourcesDrawerOpen
                    },
                    RowLayout {
                        spacing: 4
                        IconButton {
                            icon: "󰅁"
                            iconSize: 12
                            implicitWidth: 28
                            implicitHeight: 30
                            onClicked: app.stepPeriod(-1)
                        }

                        PillButton {
                            text: Qt.formatDate(app.selDateObj, root.width < 700 ? "MMM yyyy" : "MMMM yyyy")
                            implicitHeight: 30
                            horizontalPadding: 10
                            onClicked: CalendarService.selectedDate = TasksService.todayKey
                        }

                        IconButton {
                            icon: "󰅂"
                            iconSize: 12
                            implicitWidth: 28
                            implicitHeight: 30
                            onClicked: app.stepPeriod(1)
                        }
                    },
                    SegmentedControl {
                        options: [
                            { id: "month",  label: root.width < 600 ? "Mo" : Tr.t("Month") },
                            { id: "week",   label: root.width < 600 ? "Wk" : Tr.t("Week") },
                            { id: "day",    label: root.width < 600 ? "Dy" : Tr.t("Day") },
                            { id: "agenda", label: root.width < 600 ? "Ag" : Tr.t("Agenda") }
                        ]
                        current: app.viewMode
                        onSelected: id => app.viewMode = id
                    }
                ]

                // Search events/tasks
                Rectangle {
                    width: root.width < 780 ? 118 : 168
                    height: 30
                    clip: true
                    radius: Theme.radiusSmall
                    color: calSearch.activeFocus ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                    border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                    border.color: Theme.cardBorderIn(QsWindow.window)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 6
                        spacing: 5

                        Text { text: "󰍉"; font.family: Theme.fontMono; font.pixelSize: 12; color: calSearch.activeFocus ? Theme.accent : Theme.textMuted }

                        TextInput {
                            id: calSearch
                            Layout.fillWidth: true
                            verticalAlignment: TextInput.AlignVCenter
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            color: Theme.text
                            text: app.searchQuery
                            onTextEdited: app.searchQuery = text
                            Text {
                                width: parent.width
                                elide: Text.ElideRight
                                anchors.verticalCenter: parent.verticalCenter
                                visible: calSearch.text === ""
                                text: Tr.t("Search…")
                                font: calSearch.font
                                color: Theme.textMuted
                            }
                        }
                    }
                }

                IconButton {
                    icon: "󰓦"
                    iconSize: 13
                    implicitWidth: 30
                    implicitHeight: 30
                    active: app.icsDrawerOpen
                    onClicked: app.icsDrawerOpen = !app.icsDrawerOpen
                }

                IconButton {
                    visible: !app.showRightDocked
                    icon: "󱗼"
                    iconSize: 13
                    implicitWidth: 30
                    implicitHeight: 30
                    active: app.agendaDrawerOpen || app.editorOpen
                    onClicked: app.agendaDrawerOpen = !app.agendaDrawerOpen
                }

                PillButton {
                    text: root.width < 620 ? "" : Tr.t("Event")
                    icon: "󰐕"
                    active: true
                    implicitHeight: 30
                    onClicked: {
                        app.startNewEvent(CalendarService.selectedDate)
                        if (!app.showRightDocked)
                            app.agendaDrawerOpen = true
                    }
                }
            }

            // Optional .ics Sync / Import / Export Bar
            Rectangle {
                visible: app.icsDrawerOpen
                Layout.fillWidth: true
                implicitHeight: 48
                radius: Theme.radiusLarge
                color: Theme.cardIn(QsWindow.window)
                border.width: 1
                border.color: Theme.cardBorderIn(QsWindow.window)

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 8

                    Text { text: Tr.t(".ics URL / File:"); font.family: Theme.fontFamily; font.pixelSize: Theme.fontSizeLabel; color: Theme.textMuted }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 28
                        radius: Theme.radiusSmall
                        color: Theme.cardElevatedIn(QsWindow.window)
                        border.width: 1
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        TextInput {
                            id: icsUrlInput
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            verticalAlignment: TextInput.AlignVCenter
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.fontSizeLabel
                            color: Theme.text
                            text: app.icsSubUrl
                            onTextEdited: app.icsSubUrl = text
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: icsUrlInput.text === ""
                                text: Tr.t("https://.../calendar.ics or /path/to/file.ics")
                                font: icsUrlInput.font
                                color: Theme.textMuted
                            }
                        }
                    }

                    PillButton {
                        text: Tr.t("Import / Subscribe")
                        icon: "󰇚"
                        active: true
                        enabled: !CalendarService.syncing && app.icsSubUrl.trim() !== ""
                        onClicked: {
                            const v = app.icsSubUrl.trim()
                            if (v.startsWith("http://") || v.startsWith("https://"))
                                CalendarService.subscribeUrl(v)
                            else
                                CalendarService.importIcsFile(v)
                        }
                    }

                    PillButton {
                        text: Tr.t("Export /tmp/atrium-calendar.ics")
                        icon: "󰈇"
                        onClicked: CalendarService.exportIcs(app.icsExportPath)
                    }
                }
            }

            // Status / Error line
            Text {
                visible: CalendarService.lastError !== "" || CalendarService.lastStatus !== ""
                text: CalendarService.lastError || CalendarService.lastStatus
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeLabel
                color: CalendarService.lastError !== "" ? Theme.red : Theme.accent
            }

            // ── 3-COLUMN BODY ───────────────────────────────────────────────

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 12

                // ── LEFT SIDEBAR: MINI MONTH + CALENDARS (docked >= 940px) ─
                Rectangle {
                    visible: app.showLeftDocked
                    Layout.preferredWidth: 204
                    Layout.fillHeight: true
                    clip: true
                    radius: Theme.radiusLarge
                    color: Theme.sidebarIn(QsWindow.window)
                    border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                    border.color: Theme.cardBorderIn(QsWindow.window)

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 12

                        // Mini Month Grid
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: Qt.formatDate(app.selDateObj, "MMM yyyy")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeSmall
                                    font.weight: Font.DemiBold
                                    color: Theme.text
                                }
                                Item { Layout.fillWidth: true }
                            }

                            GridLayout {
                                Layout.fillWidth: true
                                columns: 7
                                rowSpacing: 2
                                columnSpacing: 2

                                Repeater {
                                    model: ["M", "T", "W", "T", "F", "S", "S"]
                                    Text {
                                        required property string modelData
                                        Layout.fillWidth: true
                                        horizontalAlignment: Text.AlignHCenter
                                        text: modelData
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        color: Theme.textMuted
                                    }
                                }

                                Repeater {
                                    model: 42
                                    Rectangle {
                                        id: miniCell
                                        required property int index
                                        readonly property int off: index - app.leadingBlanks
                                        readonly property bool inM: off >= 0 && off < app.daysInMonth
                                        readonly property int dayNum: inM ? off + 1 : (off < 0 ? app.daysInPrev + off + 1 : off - app.daysInMonth + 1)
                                        readonly property string dKey: inM ? TasksService.dayKey(new Date(app.shownYear, app.shownMonth, dayNum)) : ""
                                        readonly property bool isSel: dKey !== "" && dKey === CalendarService.selectedDate
                                        readonly property bool isTod: dKey !== "" && dKey === TasksService.todayKey

                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 24
                                        radius: 12
                                        color: isSel ? Theme.accent : (isTod ? Qt.alpha(Theme.accent, 0.25) : "transparent")

                                        Text {
                                            anchors.centerIn: parent
                                            text: String(miniCell.dayNum)
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            color: miniCell.isSel ? Theme.accentText : Theme.text
                                            opacity: miniCell.inM ? 1 : 0.35
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            enabled: miniCell.inM
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: CalendarService.selectedDate = miniCell.dKey
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle { Layout.fillWidth: true; height: 1; color: Qt.alpha(Theme.text, 0.08) }

                        // Category Filter List
                        Text {
                            text: Tr.t("CALENDARS & SOURCES")
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.weight: Font.DemiBold
                            font.letterSpacing: 0.7
                            color: Theme.textMuted
                        }

                        Repeater {
                            model: CalendarService.categories.concat([
                                { id: "Tasks",      label: "To-Do Tasks Due", color: "accent" },
                                { id: "Imported",   label: "Imported .ics",   color: "blue" },
                                { id: "Subscribed", label: "Web Feeds",       color: "blue" }
                            ])

                            RowLayout {
                                required property var modelData
                                readonly property bool checked: CalendarService.enabledCategories.indexOf(modelData.id) >= 0

                                Layout.fillWidth: true
                                spacing: 8

                                Rectangle {
                                    width: 14
                                    height: 14
                                    radius: 4
                                    color: checked ? CalendarService.colorFor(modelData.color) : Qt.alpha(CalendarService.colorFor(modelData.color), 0.16)

                                    Text {
                                        anchors.centerIn: parent
                                        visible: checked
                                        text: "✓"
                                        font.pixelSize: 9
                                        font.weight: Font.Bold
                                        color: Theme.accentText
                                    }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: Tr.t(modelData.label)
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.text
                                    opacity: checked ? 1 : 0.55
                                }

                                TapHandler {
                                    onTapped: CalendarService.toggleCategory(modelData.id)
                                }
                            }
                        }

                        Item { Layout.fillHeight: true }
                    }
                }

                // ── CENTER: MONTH / WEEK / DAY / AGENDA CANVAS ──────────────
                Rectangle {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.fillHeight: true
                    radius: Theme.radiusLarge
                    color: Theme.cardIn(QsWindow.window)
                    border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                    border.color: Theme.cardBorderIn(QsWindow.window)
                    clip: true

                    // 1. MONTH VIEW
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 6
                        visible: app.viewMode === "month"

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            Repeater {
                                model: app.weekDaysShort
                                Text {
                                    required property string modelData
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    text: modelData
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeLabel
                                    font.weight: Font.DemiBold
                                    color: Theme.textMuted
                                }
                            }
                        }

                        GridLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            columns: 7
                            rowSpacing: 4
                            columnSpacing: 4

                            Repeater {
                                model: 42
                                Rectangle {
                                    id: mCell
                                    required property int index
                                    readonly property int off: index - app.leadingBlanks
                                    readonly property bool inM: off >= 0 && off < app.daysInMonth
                                    readonly property int dayNum: inM ? off + 1 : (off < 0 ? app.daysInPrev + off + 1 : off - app.daysInMonth + 1)
                                    readonly property string dKey: inM ? TasksService.dayKey(new Date(app.shownYear, app.shownMonth, dayNum)) : ""
                                    readonly property bool isSel: dKey !== "" && dKey === CalendarService.selectedDate
                                    readonly property bool isTod: dKey !== "" && dKey === TasksService.todayKey
                                    readonly property var dayItems: dKey !== "" ? CalendarService.itemsOn(dKey) : []

                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    Layout.fillHeight: true
                                    radius: Theme.radiusSmall
                                    color: isSel ? Qt.alpha(Theme.accent, 0.16) : Theme.cardElevatedIn(QsWindow.window)
                                    opacity: inM ? 1 : 0.4

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 5
                                        spacing: 3

                                        RowLayout {
                                            Layout.fillWidth: true

                                            Rectangle {
                                                width: 22
                                                height: 22
                                                radius: 11
                                                color: mCell.isTod ? Theme.accent : "transparent"

                                                Text {
                                                    anchors.centerIn: parent
                                                    text: String(mCell.dayNum)
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 11
                                                    font.weight: mCell.isTod ? Font.Bold : Font.Normal
                                                    color: mCell.isTod ? Theme.accentText : Theme.text
                                                }
                                            }

                                            Item { Layout.fillWidth: true }

                                            Text {
                                                visible: mCell.dayItems.length > 3
                                                text: `+${mCell.dayItems.length - 3}`
                                                font.family: Theme.fontMono
                                                font.pixelSize: 9
                                                color: Theme.textMuted
                                            }
                                        }

                                        Repeater {
                                            model: mCell.dayItems.slice(0, 3)
                                            Rectangle {
                                                required property var modelData
                                                Layout.fillWidth: true
                                                height: 16
                                                radius: 3
                                                color: Qt.alpha(modelData.color, 0.22)

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 4
                                                    anchors.rightMargin: 4
                                                    spacing: 3

                                                    Rectangle {
                                                        width: 3
                                                        height: 10
                                                        radius: 1.5
                                                        color: modelData.color
                                                    }

                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: (!modelData.allDay && modelData.startTime ? `${modelData.startTime} ` : "") + modelData.title
                                                        elide: Text.ElideRight
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 10
                                                        font.strikeout: modelData.done
                                                        color: Theme.text
                                                    }
                                                }
                                            }
                                        }

                                        Item { Layout.fillHeight: true }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        enabled: mCell.inM
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: CalendarService.selectedDate = mCell.dKey
                                        onDoubleClicked: app.startNewEvent(mCell.dKey)
                                    }
                                }
                            }
                        }
                    }

                    // 2. WEEK & DAY HOURLY TIMELINE VIEW
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 6
                        visible: app.viewMode === "week" || app.viewMode === "day"

                        readonly property var columnsModel: app.viewMode === "week"
                            ? app.weekDates
                            : [{
                                key: CalendarService.selectedDate,
                                label: Qt.formatDate(app.selDateObj, "dddd d MMM"),
                                isToday: CalendarService.selectedDate === TasksService.todayKey
                            }]

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: 50
                            spacing: 6

                            Repeater {
                                model: parent.parent.columnsModel
                                Rectangle {
                                    required property var modelData
                                    readonly property bool sel: modelData.key === CalendarService.selectedDate
                                    Layout.fillWidth: true
                                    height: 30
                                    radius: Theme.radiusSmall
                                    color: sel ? Qt.alpha(Theme.accent, 0.2) : Theme.surfaceHoverIn(QsWindow.window)

                                    Text {
                                        anchors.centerIn: parent
                                        text: modelData.label
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontSizeSmall
                                        font.weight: modelData.isToday || sel ? Font.Bold : Font.Normal
                                        color: modelData.isToday ? Theme.accent : Theme.text
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: CalendarService.selectedDate = modelData.key
                                    }
                                }
                            }
                        }

                        Flickable {
                            id: hourScroll
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            contentWidth: width
                            contentHeight: 24 * 48
                            contentY: 8 * 48 // start scrolled to 08:00

                            Item {
                                width: hourScroll.width
                                height: 24 * 48

                                // Hour lines
                                Repeater {
                                    model: 24
                                    Item {
                                        required property int index
                                        y: index * 48
                                        width: parent.width
                                        height: 48

                                        Text {
                                            x: 4
                                            y: -6
                                            text: `${String(index).padStart(2, "0")}:00`
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            color: Theme.textMuted
                                        }

                                        Rectangle {
                                            x: 50
                                            width: parent.width - 54
                                            height: 1
                                            color: Qt.alpha(Theme.text, 0.08)
                                        }
                                    }
                                }

                                // Day columns with timed event blocks
                                RowLayout {
                                    x: 50
                                    width: parent.width - 54
                                    height: parent.height
                                    spacing: 6

                                    Repeater {
                                        model: app.viewMode === "week"
                                            ? app.weekDates
                                            : [{ key: CalendarService.selectedDate, label: "", isToday: false }]

                                        Item {
                                            id: dayCol
                                            required property var modelData
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true

                                            MouseArea {
                                                anchors.fill: parent
                                                onDoubleClicked: mouse => {
                                                    const hr = Math.max(0, Math.min(23, Math.floor(mouse.y / 48)))
                                                    app.startNewEvent(dayCol.modelData.key, `${String(hr).padStart(2, "0")}:00`)
                                                }
                                            }

                                            Repeater {
                                                model: CalendarService.eventsOn(dayCol.modelData.key).filter(e => !e.allDay)

                                                Rectangle {
                                                    id: evBlock
                                                    required property var modelData
                                                    readonly property int startMin: app.timeToMinutes(modelData.startTime)
                                                    readonly property int endMin: Math.max(startMin + 30, app.timeToMinutes(modelData.endTime))

                                                    x: 2
                                                    width: parent.width - 4
                                                    y: (startMin / 60) * 48
                                                    height: Math.max(22, ((endMin - startMin) / 60) * 48)
                                                    radius: 6
                                                    color: Qt.alpha(CalendarService.colorFor(modelData.colorToken), 0.24)

                                                    Rectangle {
                                                        anchors.left: parent.left
                                                        anchors.top: parent.top
                                                        anchors.bottom: parent.bottom
                                                        width: 3
                                                        radius: 2
                                                        color: CalendarService.colorFor(evBlock.modelData.colorToken)
                                                    }

                                                    Text {
                                                        anchors.fill: parent
                                                        anchors.margins: 4
                                                        anchors.leftMargin: 7
                                                        text: `${evBlock.modelData.startTime} ${evBlock.modelData.title}`
                                                        wrapMode: Text.WordWrap
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 11
                                                        font.weight: Font.DemiBold
                                                        color: Theme.text
                                                    }

                                                    MouseArea {
                                                        anchors.fill: parent
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: app.startEditEvent(evBlock.modelData)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // 3. AGENDA VIEW (Next 30 days)
                    ListView {
                        anchors.fill: parent
                        anchors.margins: 12
                        clip: true
                        spacing: 8
                        visible: app.viewMode === "agenda"
                        model: {
                            const rows = []
                            const q = app.searchQuery.trim().toLowerCase()
                            const startD = TasksService.dateOf(CalendarService.selectedDate) || new Date()
                            for (let i = 0; i < 30; i++) {
                                const cur = new Date(startD)
                                cur.setDate(startD.getDate() + i)
                                const k = TasksService.dayKey(cur)
                                let items = CalendarService.itemsOn(k)
                                if (q !== "")
                                    items = items.filter(it => (it.title || "").toLowerCase().includes(q))
                                if (items.length > 0)
                                    rows.push({ dayKey: k, label: Qt.formatDate(cur, "dddd d MMMM"), items: items })
                            }
                            return rows
                        }

                        delegate: Rectangle {
                            id: agDay
                            required property var modelData
                            width: ListView.view.width
                            implicitHeight: agCol.implicitHeight + 16
                            radius: Theme.radiusMedium
                            color: Theme.surfaceHoverIn(QsWindow.window)

                            ColumnLayout {
                                id: agCol
                                anchors.fill: parent
                                anchors.margins: 8
                                spacing: 6

                                Text {
                                    text: agDay.modelData.label
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeSmall
                                    font.weight: Font.Bold
                                    color: agDay.modelData.dayKey === TasksService.todayKey ? Theme.accent : Theme.text
                                }

                                Repeater {
                                    model: agDay.modelData.items
                                    RowLayout {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        spacing: 8

                                        Rectangle { width: 4; height: 14; radius: 2; color: modelData.color }

                                        Text {
                                            text: modelData.kind === "task"
                                                ? Tr.t("Task")
                                                : (modelData.allDay ? Tr.t("All day") : `${modelData.startTime}–${modelData.endTime}`)
                                            font.family: Theme.fontMono
                                            font.pixelSize: 11
                                            color: Theme.textMuted
                                            Layout.preferredWidth: 92
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            text: modelData.title
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fontSizeSmall
                                            font.strikeout: modelData.done
                                            color: Theme.text
                                        }

                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    CalendarService.selectedDate = agDay.modelData.dayKey
                                                    if (modelData.kind === "event")
                                                        app.startEditEvent(modelData.raw)
                                                    else
                                                        TasksService.toggle(modelData.id)
                                                }
                                            }

                                        IconButton {
                                            visible: modelData.kind === "task"
                                            icon: "󰆴"
                                            iconSize: 12
                                            implicitWidth: 22
                                            implicitHeight: 22
                                            onClicked: TasksService.remove(modelData.id)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ── RIGHT PANEL: DAY AGENDA + EVENT EDITOR (docked >= 680px)
                Rectangle {
                    visible: app.showRightDocked
                    Layout.preferredWidth: Math.min(276, Math.max(216, root.width * 0.25))
                    Layout.fillHeight: true
                    clip: true
                    radius: Theme.radiusLarge
                    color: Theme.cardIn(QsWindow.window)
                    border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                    border.color: Theme.cardBorderIn(QsWindow.window)

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 10

                        // Header
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                spacing: 1
                                Text {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: app.editorOpen
                                        ? (app.editingId !== "" ? Tr.t("Edit Event") : Tr.t("New Event"))
                                        : Qt.formatDate(app.selDateObj, "dddd d MMMM")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: root.width < 1080 ? Theme.fontSizeSmall : Theme.fontSizeMedium
                                    font.weight: Font.Bold
                                    color: Theme.text
                                }
                                Text {
                                    visible: !app.editorOpen
                                    text: `${app.dayAgendaItems.length} ${Tr.t("items scheduled")}`
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeLabel
                                    color: Theme.textMuted
                                }
                            }

                            PillButton {
                                visible: !app.editorOpen
                                text: Tr.t("+ Event")
                                implicitHeight: 26
                                active: true
                                onClicked: app.startNewEvent(CalendarService.selectedDate)
                            }

                            IconButton {
                                visible: app.editorOpen
                                icon: "󰅖"
                                iconSize: 13
                                implicitWidth: 26
                                implicitHeight: 26
                                onClicked: app.editorOpen = false
                            }
                        }

                        // AGENDA LIST MODE
                        ColumnLayout {
                            visible: !app.editorOpen
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 8

                            // Quick add Task due on selected day
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 30
                                    clip: true
                                    radius: Theme.radiusSmall
                                    color: quickTaskField.activeFocus ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)

                                    TextInput {
                                        id: quickTaskField
                                        anchors.fill: parent
                                        anchors.leftMargin: 8
                                        anchors.rightMargin: 8
                                        clip: true
                                        verticalAlignment: TextInput.AlignVCenter
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.text
                                        text: app.quickTaskText
                                        onTextEdited: app.quickTaskText = text
                                        onAccepted: addDayTask.go()

                                        Text {
                                            width: parent.width
                                            elide: Text.ElideRight
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: quickTaskField.text === ""
                                            text: Tr.t("Add task for day…")
                                            font: quickTaskField.font
                                            color: Theme.textMuted
                                        }
                                    }
                                }

                                PillButton {
                                    id: addDayTask
                                    text: Tr.t("Task")
                                    icon: "󰐕"
                                    implicitHeight: 30
                                    function go(): void {
                                        const t = app.quickTaskText.trim()
                                        if (!t) return
                                        TasksService.add(t, CalendarService.selectedDate, "todo", "")
                                        app.quickTaskText = ""
                                    }
                                    onClicked: go()
                                }
                            }

                            ListView {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                spacing: 6
                                model: app.dayAgendaItems

                                delegate: Rectangle {
                                    id: agItem
                                    required property var modelData
                                    width: ListView.view.width
                                    implicitHeight: agItemCol.implicitHeight + 14
                                    radius: Theme.radiusMedium
                                    color: Theme.surfaceHoverIn(QsWindow.window)

                                    RowLayout {
                                        id: agItemCol
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        spacing: 8

                                        Rectangle {
                                            width: 4
                                            Layout.fillHeight: true
                                            radius: 2
                                            color: modelData.color
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2

                                            Text {
                                                Layout.fillWidth: true
                                                text: modelData.title
                                                wrapMode: Text.WordWrap
                                                font.family: Theme.fontFamily
                                                font.pixelSize: Theme.fontSizeSmall
                                                font.weight: Font.DemiBold
                                                font.strikeout: modelData.done
                                                color: Theme.text
                                            }

                                            Text {
                                                text: modelData.kind === "task"
                                                    ? `${Tr.t("To-Do Task")} · ${TasksService.stateEntry(modelData.raw.state).label}`
                                                    : (modelData.allDay ? Tr.t("All day") : `${modelData.startTime} – ${modelData.endTime}`)
                                                      + (modelData.location ? ` · ${modelData.location}` : "")
                                                font.family: Theme.fontFamily
                                                font.pixelSize: Theme.fontSizeLabel
                                                color: Theme.textMuted
                                            }
                                        }

                                        PillButton {
                                            text: modelData.kind === "task" ? (modelData.done ? Tr.t("Undo") : Tr.t("Done")) : Tr.t("Edit")
                                            implicitHeight: 24
                                            onClicked: {
                                                if (modelData.kind === "task")
                                                    TasksService.toggle(modelData.id)
                                                else
                                                    app.startEditEvent(modelData.raw)
                                            }
                                        }

                                        IconButton {
                                            visible: modelData.kind === "task"
                                            icon: "󰆴"
                                            iconSize: 12
                                            implicitWidth: 24
                                            implicitHeight: 24
                                            onClicked: TasksService.remove(modelData.id)
                                        }
                                    }
                                }
                            }
                        }

                        // EVENT EDITOR MODE
                        Flickable {
                            visible: app.editorOpen
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            contentWidth: width
                            contentHeight: edForm.implicitHeight + 12

                            ColumnLayout {
                                id: edForm
                                width: parent.width
                                spacing: 10

                                // Title
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 34
                                    radius: Theme.radiusSmall
                                    color: Theme.surfaceHoverIn(QsWindow.window)
                                    TextInput {
                                        id: edTitle
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        verticalAlignment: TextInput.AlignVCenter
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.text
                                        text: app.draftTitle
                                        onTextEdited: app.draftTitle = text
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: edTitle.text === ""
                                            text: Tr.t("Event title…")
                                            font: edTitle.font
                                            color: Theme.textMuted
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: Tr.t("All day"); Layout.fillWidth: true; font.family: Theme.fontFamily; font.pixelSize: Theme.fontSizeSmall; color: Theme.text }
                                    ToggleSwitch {
                                        checked: app.draftAllDay
                                        onToggled: checked => app.draftAllDay = checked
                                    }
                                }

                                RowLayout {
                                    visible: !app.draftAllDay
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Rectangle {
                                        Layout.fillWidth: true; Layout.preferredHeight: 30; radius: Theme.radiusSmall; color: Theme.surfaceHoverIn(QsWindow.window)
                                        TextInput {
                                            anchors.fill: parent; anchors.margins: 7; font.family: Theme.fontMono; font.pixelSize: Theme.fontSizeSmall; color: Theme.text
                                            text: app.draftStart; onTextEdited: app.draftStart = text
                                        }
                                    }
                                    Text { text: "→"; color: Theme.textMuted }
                                    Rectangle {
                                        Layout.fillWidth: true; Layout.preferredHeight: 30; radius: Theme.radiusSmall; color: Theme.surfaceHoverIn(QsWindow.window)
                                        TextInput {
                                            anchors.fill: parent; anchors.margins: 7; font.family: Theme.fontMono; font.pixelSize: Theme.fontSizeSmall; color: Theme.text
                                            text: app.draftEnd; onTextEdited: app.draftEnd = text
                                        }
                                    }
                                }

                                // Location
                                Rectangle {
                                    Layout.fillWidth: true; Layout.preferredHeight: 32; radius: Theme.radiusSmall; color: Theme.surfaceHoverIn(QsWindow.window)
                                    TextInput {
                                        id: edLoc; anchors.fill: parent; anchors.margins: 7; font.family: Theme.fontFamily; font.pixelSize: Theme.fontSizeSmall; color: Theme.text
                                        text: app.draftLocation; onTextEdited: app.draftLocation = text
                                        Text { anchors.verticalCenter: parent.verticalCenter; visible: edLoc.text === ""; text: Tr.t("Location / link…"); font: edLoc.font; color: Theme.textMuted }
                                    }
                                }

                                // Category
                                Text { text: Tr.t("Category"); font.family: Theme.fontFamily; font.pixelSize: Theme.fontSizeLabel; color: Theme.textMuted }
                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Repeater {
                                        model: CalendarService.categories
                                        PillButton {
                                            required property var modelData
                                            text: Tr.t(modelData.label)
                                            active: app.draftCategory === modelData.id
                                            implicitHeight: 26
                                            onClicked: app.draftCategory = modelData.id
                                        }
                                    }
                                }

                                // Repeat
                                Text { text: Tr.t("Repeat"); font.family: Theme.fontFamily; font.pixelSize: Theme.fontSizeLabel; color: Theme.textMuted }
                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Repeater {
                                        model: CalendarService.repeats
                                        PillButton {
                                            required property var modelData
                                            text: Tr.t(modelData.label)
                                            active: app.draftRepeat === modelData.id
                                            implicitHeight: 26
                                            onClicked: app.draftRepeat = modelData.id
                                        }
                                    }
                                }

                                // Reminder
                                Text { text: Tr.t("Reminder"); font.family: Theme.fontFamily; font.pixelSize: Theme.fontSizeLabel; color: Theme.textMuted }
                                SegmentedControl {
                                    Layout.fillWidth: true
                                    options: [
                                        { id: "-1", label: Tr.t("Off") },
                                        { id: "0",  label: Tr.t("At time") },
                                        { id: "15", label: "15m" },
                                        { id: "60", label: "1h" }
                                    ]
                                    current: String(app.draftReminder)
                                    onSelected: id => app.draftReminder = Number(id)
                                }

                                // Save / Delete
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    PillButton {
                                        visible: app.editingId !== ""
                                        text: Tr.t("Delete")
                                        icon: "󰆴"
                                        onClicked: {
                                            CalendarService.removeEvent(app.editingId)
                                            app.editorOpen = false
                                        }
                                    }

                                    Item { Layout.fillWidth: true }

                            PillButton {
                                text: Tr.t("Save Event")
                                icon: "󰆓"
                                active: true
                                onClicked: {
                                    app.saveDraft()
                                    app.agendaDrawerOpen = false
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    }

        // Narrow-mode floating Left Sources / Mini-Month Overlay
        Rectangle {
                visible: !app.showLeftDocked && app.sourcesDrawerOpen
                anchors.top: parent.top
                anchors.topMargin: 56
                anchors.left: parent.left
                anchors.leftMargin: 12
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 12
                width: Math.min(250, parent.width - 24)
                z: 20
                radius: Theme.radiusLarge
                color: Theme.isLightIn(QsWindow.window) ? Qt.rgba(0.97, 0.98, 1.0, 0.94) : Qt.rgba(0.10, 0.12, 0.17, 0.94)
                border.width: 1
                border.color: Theme.cardBorderIn(QsWindow.window)

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        Text { text: Tr.t("CALENDARS & SOURCES"); font.family: Theme.fontFamily; font.pixelSize: 10; font.weight: Font.Bold; color: Theme.textMuted }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: "✕"; font.pixelSize: 12; color: Theme.textMuted
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: app.sourcesDrawerOpen = false }
                        }
                    }

                    Repeater {
                        model: CalendarService.categories.concat([
                            { id: "Tasks",      label: "To-Do Tasks Due", color: "accent" },
                            { id: "Imported",   label: "Imported .ics",   color: "blue" },
                            { id: "Subscribed", label: "Web Feeds",       color: "blue" }
                        ])

                        RowLayout {
                            required property var modelData
                            readonly property bool checked: CalendarService.enabledCategories.indexOf(modelData.id) >= 0
                            Layout.fillWidth: true
                            spacing: 8
                            Rectangle {
                                width: 14; height: 14; radius: 4
                                color: checked ? CalendarService.colorFor(modelData.color) : Qt.alpha(CalendarService.colorFor(modelData.color), 0.16)
                                Text { anchors.centerIn: parent; visible: checked; text: "✓"; font.pixelSize: 9; font.weight: Font.Bold; color: Theme.accentText }
                            }
                            Text {
                                Layout.fillWidth: true; text: Tr.t(modelData.label)
                                font.family: Theme.fontFamily; font.pixelSize: Theme.fontSizeSmall; color: Theme.text; opacity: checked ? 1 : 0.55
                            }
                            TapHandler { onTapped: CalendarService.toggleCategory(modelData.id) }
                        }
                    }
                    Item { Layout.fillHeight: true }
                }
            }

            // Narrow-mode floating Right Day Agenda Overlay
            Rectangle {
                visible: !app.showRightDocked && (app.agendaDrawerOpen || app.editorOpen)
                anchors.top: parent.top
                anchors.topMargin: 56
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 12
                width: Math.min(310, parent.width - 24)
                z: 20
                radius: Theme.radiusLarge
                color: Theme.isLightIn(QsWindow.window) ? Qt.rgba(0.97, 0.98, 1.0, 0.95) : Qt.rgba(0.10, 0.12, 0.17, 0.95)
                border.width: 1
                border.color: Theme.cardBorderIn(QsWindow.window)

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: Qt.formatDate(app.selDateObj, "ddd d MMM yyyy")
                            font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.Bold; color: Theme.text
                        }
                        PillButton {
                            text: Tr.t("+ Event"); implicitHeight: 24; active: true
                            onClicked: app.startNewEvent(CalendarService.selectedDate)
                        }
                        Text {
                            text: "✕"; font.pixelSize: 12; color: Theme.textMuted; Layout.leftMargin: 6
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: { app.agendaDrawerOpen = false; app.editorOpen = false }
                            }
                        }
                    }

                    ListView {
                        Layout.fillWidth: true; Layout.fillHeight: true; clip: true; spacing: 6
                        visible: !app.editorOpen
                        model: app.dayAgendaItems
                        delegate: Rectangle {
                            required property var modelData
                            width: ListView.view.width; implicitHeight: 42; radius: Theme.radiusSmall
                            color: Theme.cardIn(QsWindow.window)
                            RowLayout {
                                anchors.fill: parent; anchors.margins: 8; spacing: 8
                                Rectangle { width: 4; Layout.fillHeight: true; radius: 2; color: modelData.color }
                                Text {
                                    Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.title
                                    font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.text
                                }
                            }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: if (modelData.kind === "event") app.startEditEvent(modelData.raw)
                            }
                        }
                    }

                    ColumnLayout {
                        visible: app.editorOpen
                        Layout.fillWidth: true; Layout.fillHeight: true; spacing: 8
                        Rectangle {
                            Layout.fillWidth: true; height: 32; radius: Theme.radiusSmall; color: Theme.cardIn(QsWindow.window)
                            TextInput {
                                anchors.fill: parent; anchors.margins: 7; font.family: Theme.fontFamily; font.pixelSize: 12; color: Theme.text
                                text: app.draftTitle; onTextEdited: app.draftTitle = text
                                Text { anchors.verticalCenter: parent.verticalCenter; visible: parent.text === ""; text: Tr.t("Event title…"); color: Theme.textMuted; font: parent.font }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            Rectangle {
                                Layout.fillWidth: true; height: 30; radius: Theme.radiusSmall; color: Theme.cardIn(QsWindow.window)
                                TextInput { anchors.fill: parent; anchors.margins: 6; font.family: Theme.fontMono; font.pixelSize: 11; color: Theme.text; text: app.draftStart; onTextEdited: app.draftStart = text }
                            }
                            Rectangle {
                                Layout.fillWidth: true; height: 30; radius: Theme.radiusSmall; color: Theme.cardIn(QsWindow.window)
                                TextInput { anchors.fill: parent; anchors.margins: 6; font.family: Theme.fontMono; font.pixelSize: 11; color: Theme.text; text: app.draftEnd; onTextEdited: app.draftEnd = text }
                            }
                        }
                        Item { Layout.fillHeight: true }
                        PillButton {
                            Layout.fillWidth: true; text: Tr.t("Save Event"); icon: "󰆓"; active: true
                            onClicked: { app.saveDraft(); app.agendaDrawerOpen = false }
                        }
                    }
                }
            }
    }
}
