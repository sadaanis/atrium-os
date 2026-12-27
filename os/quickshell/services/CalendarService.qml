// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   C A L E N D A R   S E R V I C E                                        │
// │   events, recurrence, reminders & .ics sync unified with TasksService    │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

import "../theme"

Singleton {
    id: root

    readonly property string icsScript: Quickshell.shellPath("scripts/calendar_ics.py")

    readonly property var categories: [
        { id: "Personal",   label: "Personal",   color: "accent" },
        { id: "Work",       label: "Work",       color: "blue"   },
        { id: "Important",  label: "Important",  color: "red"    },
        { id: "Health",     label: "Health",     color: "green"  },
        { id: "Reminder",   label: "Reminder",   color: "yellow" }
    ]

    readonly property var repeats: [
        { id: "none",    label: "Does not repeat" },
        { id: "daily",   label: "Every day" },
        { id: "weekly",  label: "Every week" },
        { id: "monthly", label: "Every month" },
        { id: "yearly",  label: "Every year" }
    ]

    property var events: []
    property var subscriptions: []
    property var enabledCategories: ["Personal", "Work", "Important", "Health", "Reminder", "Imported", "Subscribed", "Tasks"]
    property bool showTasksOnCalendar: true
    property string selectedDate: TasksService.todayKey
    property string lastStatus: ""
    property string lastError: ""
    property bool syncing: false

    // Prevent double-firing reminders in the same minute
    property var firedReminders: ({})

    function colorFor(token: string): color {
        switch (token) {
        case "blue":   return Theme.blue
        case "red":    return Theme.red
        case "green":  return Theme.green
        case "yellow": return Theme.yellow
        }
        return Theme.accent
    }

    function categoryColor(cat: string): color {
        const found = root.categories.find(c => c.id === cat)
        if (found)
            return root.colorFor(found.color)
        if (cat === "Subscribed" || cat === "Imported")
            return Theme.blue
        return Theme.accent
    }

    function normaliseEvents(list: var): var {
        const rows = []
        const len = list && typeof list.length === "number" ? list.length : 0
        for (let i = 0; i < len; i++) {
            const ev = list[i]
            if (!ev || !ev.id)
                continue
            rows.push(Object.assign({
                title: "",
                date: TasksService.todayKey,
                endDate: ev.date || TasksService.todayKey,
                startTime: "09:00",
                endTime: "10:00",
                allDay: false,
                location: "",
                notes: "",
                category: "Personal",
                colorToken: "accent",
                repeat: "none",
                reminderMinutes: 15,
                source: "local"
            }, ev))
        }
        return rows
    }

    function write(): void {
        root.saver.restart()
    }

    function newId(): string {
        return `ev-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 6)}`
    }

    function addEvent(ev: var): string {
        const id = root.newId()
        const cat = ev.category || "Personal"
        const catObj = root.categories.find(c => c.id === cat)
        const item = {
            id: id,
            title: (ev.title || "").trim() || "Untitled Event",
            date: ev.date || root.selectedDate || TasksService.todayKey,
            endDate: ev.endDate || ev.date || root.selectedDate || TasksService.todayKey,
            startTime: ev.startTime || "09:00",
            endTime: ev.endTime || "10:00",
            allDay: !!ev.allDay,
            location: ev.location || "",
            notes: ev.notes || "",
            category: cat,
            colorToken: ev.colorToken || (catObj ? catObj.color : "accent"),
            repeat: ev.repeat || "none",
            reminderMinutes: ev.reminderMinutes !== undefined ? Number(ev.reminderMinutes) : 15,
            source: ev.source || "local"
        }
        root.events = root.events.concat([item])
        root.write()
        return id
    }

    function updateEvent(id: string, changes: var): void {
        root.events = root.events.map(ev => ev.id === id ? Object.assign({}, ev, changes) : ev)
        root.write()
    }

    function removeEvent(id: string): void {
        root.events = root.events.filter(ev => ev.id !== id)
        root.write()
    }

    function toggleCategory(cat: string): void {
        const cur = root.enabledCategories.slice()
        const idx = cur.indexOf(cat)
        if (idx >= 0)
            cur.splice(idx, 1)
        else
            cur.push(cat)
        root.enabledCategories = cur
        root.write()
    }

    function matchesDay(ev: var, dayKey: string): bool {
        if (!ev || !ev.date || !dayKey)
            return false
        if (root.enabledCategories.indexOf(ev.category) < 0)
            return false
        const start = ev.date
        const end = ev.endDate || start
        if (ev.repeat === "none" || !ev.repeat)
            return dayKey >= start && dayKey <= end

        if (dayKey < start)
            return false
        if (dayKey === start)
            return true
        const dStart = TasksService.dateOf(start)
        const dTarget = TasksService.dateOf(dayKey)
        if (!dStart || !dTarget)
            return false
        if (ev.repeat === "daily")
            return true
        if (ev.repeat === "weekly")
            return dStart.getDay() === dTarget.getDay()
        if (ev.repeat === "monthly")
            return dStart.getDate() === dTarget.getDate()
        if (ev.repeat === "yearly")
            return dStart.getDate() === dTarget.getDate() && dStart.getMonth() === dTarget.getMonth()
        return false
    }

    function eventsOn(dayKey: string): var {
        return root.events
            .filter(ev => root.matchesDay(ev, dayKey))
            .sort((a, b) => {
                if (a.allDay !== b.allDay)
                    return a.allDay ? -1 : 1
                return (a.startTime || "").localeCompare(b.startTime || "")
            })
    }

    function countOn(dayKey: string): int {
        const evCount = root.eventsOn(dayKey).length
        const taskCount = root.showTasksOnCalendar ? TasksService.countOn(dayKey) : 0
        return evCount + taskCount
    }

    function pendingCountOn(dayKey: string): int {
        const evCount = root.eventsOn(dayKey).length
        const taskPending = root.showTasksOnCalendar ? TasksService.pendingOn(dayKey) : 0
        return evCount + taskPending
    }

    // Unified sorted agenda items (calendar events + due tasks) for a day
    function itemsOn(dayKey: string): var {
        const out = []
        for (const ev of root.eventsOn(dayKey)) {
            out.push({
                kind: "event",
                id: ev.id,
                title: ev.title,
                allDay: ev.allDay,
                startTime: ev.startTime,
                endTime: ev.endTime,
                location: ev.location,
                notes: ev.notes,
                category: ev.category,
                color: root.colorFor(ev.colorToken),
                done: false,
                raw: ev
            })
        }
        if (root.showTasksOnCalendar && root.enabledCategories.indexOf("Tasks") >= 0) {
            for (const task of TasksService.on(dayKey)) {
                out.push({
                    kind: "task",
                    id: task.key,
                    title: task.text,
                    allDay: true,
                    startTime: "",
                    endTime: "",
                    location: "",
                    notes: task.body || "",
                    category: "Tasks",
                    color: task.state === "done" ? Theme.textMuted : Theme.accent,
                    done: task.state === "done",
                    raw: task
                })
            }
        }
        return out
    }

    function importIcsFile(path: string): void {
        if (!path || root.syncing)
            return
        root.syncing = true
        root.lastError = ""
        const proc = Qt.createQmlObject('import Quickshell.Io; Process { stdout: StdioCollector {}; stderr: StdioCollector {} }', root)
        proc.command = [root.icsScript, "import", path]
        proc.exited.connect((code) => {
            root.syncing = false
            try {
                const res = JSON.parse(proc.stdout.text || "{}")
                if (code === 0 && res.ok && Array.isArray(res.events)) {
                    const existingIds = new Set(root.events.map(e => e.id))
                    const added = res.events.filter(e => !existingIds.has(e.id))
                    root.events = root.events.concat(root.normaliseEvents(added))
                    root.write()
                    root.lastStatus = `Imported ${added.length} events`
                } else {
                    root.lastError = res.error || "Failed to import .ics file"
                }
            } catch (e) {
                root.lastError = `Import error: ${e}`
            }
            proc.destroy()
        })
        proc.running = true
    }

    function subscribeUrl(url: string): void {
        const clean = (url || "").trim()
        if (!clean || root.syncing)
            return
        root.syncing = true
        root.lastError = ""
        const proc = Qt.createQmlObject('import Quickshell.Io; Process { stdout: StdioCollector {}; stderr: StdioCollector {} }', root)
        proc.command = [root.icsScript, "fetch-url", clean]
        proc.exited.connect((code) => {
            root.syncing = false
            try {
                const res = JSON.parse(proc.stdout.text || "{}")
                if (code === 0 && res.ok && Array.isArray(res.events)) {
                    // Replace old events from the same subscription URL
                    const kept = root.events.filter(e => e.source !== clean)
                    root.events = kept.concat(root.normaliseEvents(res.events))
                    if (root.subscriptions.indexOf(clean) < 0)
                        root.subscriptions = root.subscriptions.concat([clean])
                    root.write()
                    root.lastStatus = `Synced ${res.events.length} events from subscription`
                } else {
                    root.lastError = res.error || "Failed to fetch .ics feed"
                }
            } catch (e) {
                root.lastError = `Subscription error: ${e}`
            }
            proc.destroy()
        })
        proc.running = true
    }

    function exportIcs(outPath: string): void {
        const target = (outPath || "").trim()
        if (!target)
            return
        const proc = Qt.createQmlObject('import Quickshell.Io; Process { stdout: StdioCollector {}; stderr: StdioCollector {} }', root)
        proc.command = [root.icsScript, "export", `${SettingsService.stateDirectory}/calendar.json`, target]
        proc.exited.connect((code) => {
            try {
                const res = JSON.parse(proc.stdout.text || "{}")
                if (code === 0 && res.ok)
                    root.lastStatus = `Exported ${res.exported} events to ${target}`
                else
                    root.lastError = res.error || "Export failed"
            } catch (e) {
                root.lastError = `Export error: ${e}`
            }
            proc.destroy()
        })
        proc.running = true
    }

    // ── REMINDERS ───────────────────────────────────────────────────────────

    readonly property SystemClock clock: SystemClock {
        precision: SystemClock.Minutes
    }

    readonly property Connections reminderTick: Connections {
        target: root.clock
        function onDateChanged(): void {
            const now = root.clock.date
            const dayKey = TasksService.dayKey(now)
            const nowMin = now.getHours() * 60 + now.getMinutes()
            for (const ev of root.eventsOn(dayKey)) {
                if (ev.allDay || ev.reminderMinutes < 0 || !ev.startTime)
                    continue
                const parts = ev.startTime.split(":")
                if (parts.length !== 2)
                    continue
                const startMin = Number(parts[0]) * 60 + Number(parts[1])
                const fireMin = startMin - Number(ev.reminderMinutes || 0)
                const stamp = `${dayKey}:${ev.id}:${fireMin}`
                if (nowMin === fireMin && !root.firedReminders[stamp]) {
                    root.firedReminders[stamp] = true
                    const when = ev.reminderMinutes > 0 ? `in ${ev.reminderMinutes} min` : "now"
                    Quickshell.execDetached([
                        "notify-send", "-a", "Atrium OS Calendar", "-i", "appointment-soon",
                        `${ev.title} (${when})`,
                        ev.location ? `${ev.startTime} · ${ev.location}` : `${ev.startTime}`
                    ])
                }
            }
        }
    }

    // ── STORAGE ─────────────────────────────────────────────────────────────

    readonly property Timer saver: Timer {
        interval: 120
        onTriggered: {
            state.events = root.events
            state.subscriptions = root.subscriptions
            state.enabledCategories = root.enabledCategories
            state.showTasksOnCalendar = root.showTasksOnCalendar
            root.file.writeAdapter()
        }
    }

    readonly property FileView file: FileView {
        path: `${SettingsService.stateDirectory}/calendar.json`

        onLoaded: {
            root.events = root.normaliseEvents(state.events)
            root.subscriptions = Array.isArray(state.subscriptions) ? state.subscriptions : []
            if (Array.isArray(state.enabledCategories) && state.enabledCategories.length > 0)
                root.enabledCategories = state.enabledCategories
            root.showTasksOnCalendar = state.showTasksOnCalendar !== undefined ? !!state.showTasksOnCalendar : true
        }
        onLoadFailed: error => {
            if (error === FileViewError.FileNotFound)
                writeAdapter()
        }

        JsonAdapter {
            id: state

            property var events: []
            property var subscriptions: []
            property var enabledCategories: ["Personal", "Work", "Important", "Health", "Reminder", "Imported", "Subscribed", "Tasks"]
            property bool showTasksOnCalendar: true
        }
    }
}
