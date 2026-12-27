// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   T A S K S   S E R V I C E                                              │
// │   tasks · due dates and board state                                      │
// │                                                                          │
// │   github.com/andreumassanet/impasto                                      │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

import "../theme"

// Tasks: a line, a state (to do, doing, done) and an optional due day. The
// board lays them out by state and the calendar marks them by day; both read
// the same list. Unlike notes (`NotesService`), tasks have a state and a date.
//
// Stored in `tasks.json` in the state directory, written after a short
// debounce.
Singleton {
    id: root

    readonly property bool ready: true

    // ── STATES ──────────────────────────────────────────────────────────────
    //
    // In board order. A finished task stays on its calendar day, struck
    // through.
    readonly property var states: [
        { id: "todo",  label: "To do", icon: "󰄰" },
        { id: "doing", label: "Doing", icon: "󰪡" },
        { id: "done",  label: "Done",  icon: "󰄲" }
    ]

    function stateEntry(id: string): var {
        return root.states.find(item => item.id === id) ?? root.states[0]
    }

    function stateAfter(id: string): string {
        const at = root.states.findIndex(item => item.id === id)
        return root.states[Math.min(root.states.length - 1, at + 1)].id
    }

    // ── TODAY ───────────────────────────────────────────────────────────────
    //
    // Days are `yyyy-MM-dd` strings, so they compare as text.
    readonly property SystemClock clock: SystemClock {
        precision: SystemClock.Minutes
    }

    function dayKey(date: var): string {
        return Qt.formatDate(date, "yyyy-MM-dd")
    }

    function dateOf(key: string): var {
        const parts = (key ?? "").split("-")
        if (parts.length !== 3)
            return null
        return new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]))
    }

    readonly property string todayKey: root.dayKey(root.clock.date)

    function shifted(days: int): string {
        const date = new Date(root.clock.date)
        date.setDate(date.getDate() + days)
        return root.dayKey(date)
    }

    // ── COLLECTION ──────────────────────────────────────────────────────────
    //
    //   key       unique id, e.g. "task-m2k9x1"
    //   text      the line
    //   body      optional details, or ""
    //   state     one of `states`
    //   due       a day key, or "" for none
    //   rank      order within its column, lowest first
    //   created   ms since epoch
    //   finished  when it reached `done`, or 0
    property var tasks: []

    function normalise(list: var): var {
        const rows = []
        const length = list && typeof list.length === "number" ? list.length : 0
        for (let index = 0; index < length; index++) {
            const kept = list[index]
            if (!kept || !kept.key)
                continue
            const row = Object.assign({
                text: "", body: "", state: "todo", due: "",
                reminderEnabled: false, reminderTime: "", reminderNotified: false,
                rank: index, created: 0, finished: 0
            }, kept)
            if (!root.states.some(item => item.id === row.state))
                row.state = "todo"
            rows.push(row)
        }
        return rows
    }

    function entry(key: string): var {
        return root.tasks.find(task => task.key === key) ?? null
    }

    function byRank(left: var, right: var): int {
        return left.rank !== right.rank ? left.rank - right.rank : left.created - right.created
    }

    // A column of the board, top to bottom.
    function inState(state: string): var {
        return root.tasks.filter(task => task.state === state).sort(root.byRank)
    }

    function countIn(state: string): int {
        return root.tasks.filter(task => task.state === state).length
    }

    readonly property int count: root.tasks.length
    readonly property int pending: root.tasks.filter(task => task.state !== "done").length

    // ── BY DAY ──────────────────────────────────────────────────────────────

    // Due on a day: unfinished first, then in board order.
    function on(day: string): var {
        return root.tasks
            .filter(task => task.due === day)
            .sort((left, right) => {
                const doneLeft = left.state === "done" ? 1 : 0
                const doneRight = right.state === "done" ? 1 : 0
                return doneLeft !== doneRight ? doneLeft - doneRight : root.byRank(left, right)
            })
    }

    function countOn(day: string): int {
        return root.tasks.filter(task => task.due === day).length
    }

    function pendingOn(day: string): int {
        return root.tasks.filter(task => task.due === day && task.state !== "done").length
    }

    function isOverdue(task: var): bool {
        return task && task.due !== "" && task.state !== "done" && task.due < root.todayKey
    }

    readonly property var dated: root.tasks
        .filter(task => task.due !== "")
        .sort((left, right) => left.due < right.due ? -1 : (left.due > right.due ? 1 : root.byRank(left, right)))

    readonly property var overdue: root.dated.filter(task => root.isOverdue(task))

    // Unfinished dated tasks from today on; `next` is shown beside the date
    // on the wide calendar face.
    readonly property var upcoming: root.dated
        .filter(task => task.state !== "done" && task.due >= root.todayKey)

    readonly property var next: root.upcoming[0] ?? null

    // Unfinished tasks: dated ones first by due day (so overdue lead), then
    // undated ones in board order.
    readonly property var queue: root.tasks
        .filter(task => task.state !== "done")
        .sort((left, right) => {
            if (left.due !== "" && right.due !== "")
                return left.due < right.due ? -1 : (left.due > right.due ? 1 : root.byRank(left, right))
            if (left.due !== "")
                return -1
            if (right.due !== "")
                return 1
            return root.byRank(left, right)
        })

    // Overdue, else due today, else the next task, else nothing.
    readonly property string summary: {
        const late = root.overdue.length
        if (late > 0)
            return `${late} overdue`
        const today = root.pendingOn(root.todayKey)
        if (today > 0)
            return `${today} due today`
        if (root.next)
            return `${root.next.text} · ${root.dueLabel(root.next.due)}`
        return root.pending > 0 ? "nothing dated" : "nothing to do"
    }

    // today, tomorrow, yesterday, a weekday within a week, else the date.
    function dueLabel(day: string): string {
        if (!day)
            return ""
        if (day === root.todayKey)
            return "today"
        if (day === root.shifted(1))
            return "tomorrow"
        if (day === root.shifted(-1))
            return "yesterday"
        const date = root.dateOf(day)
        if (!date)
            return day
        const week = root.shifted(6)
        if (day > root.todayKey && day <= week)
            return Qt.formatDate(date, "dddd")
        return Qt.formatDate(date, date.getFullYear() === root.clock.date.getFullYear()
            ? "ddd d MMM" : "d MMM yyyy")
    }

    // ── PARSING DUE DAYS ────────────────────────────────────────────────────
    //
    // Accepted after `@`: today, tomorrow, a weekday (next occurrence, today
    // included), `+3`, `12/9`, `12 sep`, `sep 12` or a day key. Weekday and
    // month names are accepted in English and Spanish.
    readonly property var dayNames: [
        ["mon", "monday", "lun", "lunes"],
        ["tue", "tuesday", "mar", "martes"],
        ["wed", "wednesday", "mie", "mié", "miercoles", "miércoles"],
        ["thu", "thursday", "jue", "jueves"],
        ["fri", "friday", "vie", "viernes"],
        ["sat", "saturday", "sab", "sáb", "sabado", "sábado"],
        ["sun", "sunday", "dom", "domingo"]
    ]

    readonly property var monthNames: [
        ["jan", "january", "ene", "enero"],
        ["feb", "february", "febrero"],
        ["mar", "march", "marzo"],
        ["apr", "april", "abr", "abril"],
        ["may", "mayo"],
        ["jun", "june", "junio"],
        ["jul", "july", "julio"],
        ["aug", "august", "ago", "agosto"],
        ["sep", "sept", "september", "septiembre"],
        ["oct", "october", "octubre"],
        ["nov", "november", "noviembre"],
        ["dec", "december", "dic", "diciembre"]
    ]

    function monthIndex(word: string): int {
        return root.monthNames.findIndex(names => names.indexOf(word) >= 0)
    }

    // Locale-aware numeric date order (`dmy` or `mdy`) based on global language
    // and system locale short date pattern.
    readonly property string dateOrder: {
        if (SettingsService.language === "es")
            return "dmy"
        const fmt = Qt.locale().dateFormat(Locale.ShortFormat).toLowerCase()
        const di = fmt.indexOf("d")
        const mi = fmt.indexOf("m")
        if (di >= 0 && mi >= 0)
            return di < mi ? "dmy" : "mdy"
        return "dmy"
    }

    readonly property string dateFormatHint: root.dateOrder === "mdy" ? "MM/DD/YY" : "DD/MM/YY"

    // Strict date builder: rejects out-of-range days/months/leap-year errors.
    function strictDate(y: int, m1: int, d: int): string {
        if (m1 < 1 || m1 > 12 || d < 1 || d > 31 || y < 1900 || y > 2200)
            return ""
        const date = new Date(y, m1 - 1, d)
        if (date.getFullYear() !== y || date.getMonth() !== m1 - 1 || date.getDate() !== d)
            return ""
        return root.dayKey(date)
    }

    // A day key for what was typed, or "" when it is not a day.
    function parseDue(text: string): string {
        const word = (text ?? "").trim().toLowerCase()
        if (word === "")
            return ""
        const iso = word.match(/^(\d{4})-(\d{1,2})-(\d{1,2})$/)
        if (iso)
            return root.strictDate(Number(iso[1]), Number(iso[2]), Number(iso[3]))
        if (["today", "tod", "hoy"].indexOf(word) >= 0)
            return root.todayKey
        if (["tomorrow", "tom", "tmrw", "mañana", "manana"].indexOf(word) >= 0)
            return root.shifted(1)
        if (["yesterday", "ayer"].indexOf(word) >= 0)
            return root.shifted(-1)
        if (["next week", "nextweek"].indexOf(word) >= 0)
            return root.shifted(7)
        const plus = word.match(/^\+(\d{1,3})$/)
        if (plus)
            return root.shifted(Number(plus[1]))

        // A weekday: the next one, today included.
        const weekday = root.dayNames.findIndex(names => names.indexOf(word) >= 0)
        if (weekday >= 0) {
            const now = (root.clock.date.getDay() + 6) % 7
            return root.shifted((weekday - now + 7) % 7)
        }

        const year = root.clock.date.getFullYear()
        const build = (day, month1, yearGiven) => {
            let y = yearGiven ?? year
            const key = root.strictDate(y, month1, day)
            if (key === "")
                return ""
            // A day and a month with no year is the next one of those.
            if (yearGiven === undefined && key < root.todayKey)
                return root.strictDate(y + 1, month1, day)
            return key
        }

        const slash = word.match(/^(\d{1,2})[\/\.-](\d{1,2})(?:[\/\.-](\d{2,4}))?$/)
        if (slash) {
            const a = Number(slash[1])
            const b = Number(slash[2])
            let y = undefined
            if (slash[3] !== undefined) {
                if (slash[3].length === 2)
                    y = 2000 + Number(slash[3])
                else if (slash[3].length === 4)
                    y = Number(slash[3])
                else
                    return ""
            }
            return root.dateOrder === "mdy" ? build(b, a, y) : build(a, b, y)
        }

        const parts = word.split(/\s+/)
        if (parts.length === 2 || parts.length === 3) {
            const y = parts.length === 3 ? Number(parts[2]) : undefined
            if (parts.length === 3 && (!Number.isFinite(y) || y < 1900))
                return ""
            const a = Number(parts[0])
            const b = Number(parts[1])
            if (Number.isFinite(a) && root.monthIndex(parts[1]) >= 0)
                return build(a, root.monthIndex(parts[1]) + 1, y)
            if (Number.isFinite(b) && root.monthIndex(parts[0]) >= 0)
                return build(b, root.monthIndex(parts[0]) + 1, y)
        }
        return ""
    }

    // Inspect an input line for an active `@date` token (trailing or inline).
    // `committed` becomes true once whitespace is typed after the token.
    // Returns token bounds, parsed `due` day key, validity, committed, and cleaned text.
    function analyzeInput(line: string): var {
        const raw = line ?? ""
        const at = raw.lastIndexOf("@")
        if (at < 0 || (at > 0 && !/\s/.test(raw[at - 1]))) {
            return {
                hasAt: false, atIndex: -1, tokenEnd: -1, rawToken: "",
                valid: false, committed: false, due: "", cleanedText: raw.trim()
            }
        }
        const afterAt = raw.slice(at + 1)

        // Check two-word date phrases followed by whitespace (e.g. `@next week `, `@16 sep `)
        const twoMatch = afterAt.match(/^(\S+\s+\S+)(?=\s|$)/)
        if (twoMatch) {
            const phrase = twoMatch[1]
            const twoDue = root.parseDue(phrase)
            if (twoDue !== "") {
                const tokenEnd = at + 1 + phrase.length
                const committed = tokenEnd < raw.length && /\s/.test(raw[tokenEnd])
                const cleaned = (raw.slice(0, at) + raw.slice(tokenEnd)).replace(/\s{2,}/g, " ").trim()
                return {
                    hasAt: true, atIndex: at, tokenEnd: tokenEnd,
                    rawToken: phrase, valid: true, committed: committed,
                    due: twoDue, cleanedText: cleaned
                }
            }
        }

        // Standard single-token date (e.g. `@tomorrow `, `@16/11/26 `, `@fri `, `@+3 `)
        const ws = afterAt.search(/\s/)
        const tokenEnd = ws < 0 ? raw.length : at + 1 + ws
        const word = raw.slice(at + 1, tokenEnd)
        const committed = tokenEnd < raw.length && /\s/.test(raw[tokenEnd]) && word !== ""
        const due = word !== "" ? root.parseDue(word) : ""
        const cleaned = due !== ""
            ? (raw.slice(0, at) + raw.slice(tokenEnd)).replace(/\s{2,}/g, " ").trim()
            : raw.trim()
        return {
            hasAt: true, atIndex: at, tokenEnd: tokenEnd,
            rawToken: word, valid: due !== "", committed: committed,
            due: due, cleanedText: cleaned
        }
    }

    // "Pay rent @fri" → text and due day. An `@` that does not parse as a
    // day stays in the text.
    function split(line: string): var {
        const info = root.analyzeInput(line)
        return { text: info.cleanedText, due: info.due }
    }

    // ── WRITING ─────────────────────────────────────────────────────────────

    signal added(string key)

    function newKey(): string {
        const stamp = Date.now().toString(36)
        let key = `task-${stamp}`
        for (let n = 2; root.entry(key); n++)
            key = `task-${stamp}-${n}`
        return key
    }

    function write(next: var): void {
        root.tasks = next
        root.saver.restart()
    }

    function lastRank(state: string): int {
        const column = root.inState(state)
        return column.length === 0 ? 0 : column[column.length - 1].rank + 1
    }

    function add(text: string, due = "", state = "todo", body = ""): string {
        const line = (text ?? "").trim()
        const key = root.newKey()
        root.write(root.tasks.concat([{
            key: key,
            text: line,
            body: body ?? "",
            state: root.states.some(item => item.id === state) ? state : "todo",
            due: due ?? "",
            reminderEnabled: false,
            reminderTime: "",
            reminderNotified: false,
            rank: root.lastRank(state),
            created: Date.now(),
            finished: 0
        }]))
        root.added(key)
        return key
    }

    function addReminder(text: string, date: string, time: string): string {
        const line = (text ?? "").trim()
        const dueDay = (date ?? "").trim() || root.todayKey
        const remTime = (time ?? "").trim() || "09:00"
        const key = root.newKey()
        root.write(root.tasks.concat([{
            key: key,
            text: line,
            body: "",
            state: "todo",
            due: dueDay,
            reminderEnabled: true,
            reminderTime: remTime,
            reminderNotified: false,
            rank: root.lastRank("todo"),
            created: Date.now(),
            finished: 0
        }]))
        root.added(key)
        return key
    }

    function setReminder(key: string, enabled: bool, dueDate: string, timeStr: string): void {
        const due = (dueDate ?? "").trim() || root.todayKey
        const t = (timeStr ?? "").trim() || "09:00"
        root.update(key, {
            reminderEnabled: enabled,
            due: enabled ? due : dueDate,
            reminderTime: t,
            reminderNotified: false
        })
    }

    readonly property bool hasPendingReminder: {
        const list = root.tasks || []
        for (let i = 0; i < list.length; i++) {
            const t = list[i]
            if (t && t.reminderEnabled && t.state !== "done" && !t.reminderNotified)
                return true
        }
        return false
    }

    // 15-second timed reminder scheduler — sleeps completely when no reminders are armed!
    readonly property Timer reminderTimer: Timer {
        interval: 15000
        repeat: true
        running: root.hasPendingReminder
        onTriggered: {
            const now = new Date()
            const today = root.dayKey(now)
            const hh = String(now.getHours()).padStart(2, "0")
            const mm = String(now.getMinutes()).padStart(2, "0")
            const nowHHMM = `${hh}:${mm}`
            let dirty = false
            const next = root.tasks.map(task => {
                if (!task.reminderEnabled || task.state === "done" || task.reminderNotified)
                    return task
                const tDay = task.due || today
                const tTime = task.reminderTime || "09:00"
                if (tDay < today || (tDay === today && tTime <= nowHHMM)) {
                    dirty = true
                    Quickshell.execDetached([
                        "notify-send", "-a", "Atrium Notes", "-i", "appointment-soon",
                        "Reminder", task.text || "Task reminder"
                    ])
                    Quickshell.execDetached([
                        "pw-play", "/usr/share/sounds/freedesktop/stereo/message-new-instant.oga"
                    ])
                    return Object.assign({}, task, { reminderNotified: true })
                }
                return task
            })
            if (dirty)
                root.write(next)
        }
    }

    // A blank task opened for editing; discarded if left empty (`leave`).
    function create(fromBoard = false): string {
        const key = root.add("", "", "todo", "")
        root.opened = key
        root.direct = !fromBoard
        return key
    }

    function isEmpty(task: var): bool {
        return !task || (task.text ?? "").trim() === ""
    }

    function update(key: string, changes: var): void {
        root.write(root.tasks.map(task =>
            task.key === key ? Object.assign({}, task, changes) : task))
    }

    // To the bottom of the column; `finished` is set only for done.
    function setState(key: string, state: string): void {
        const task = root.entry(key)
        if (!task || !root.states.some(item => item.id === state) || task.state === state)
            return
        root.update(key, {
            state: state,
            rank: root.lastRank(state),
            finished: state === "done" ? Date.now() : 0
        })
    }

    // Re-ranks the whole column around the dropped task.
    function place(key: string, state: string, index: int): void {
        const task = root.entry(key)
        if (!task || !root.states.some(item => item.id === state))
            return
        const column = root.inState(state).filter(other => other.key !== key)
        const at = Math.max(0, Math.min(column.length, index))
        column.splice(at, 0, task)
        const ranks = {}
        column.forEach((other, position) => { ranks[other.key] = position })
        root.write(root.tasks.map(other => {
            if (ranks[other.key] === undefined)
                return other
            const next = Object.assign({}, other, { rank: ranks[other.key] })
            if (other.key === key && other.state !== state) {
                next.state = state
                next.finished = state === "done" ? Date.now() : 0
            }
            return next
        }))
    }

    function setDue(key: string, due: string): void {
        root.update(key, { due: due ?? "" })
    }

    // Done, or back to the first column.
    function toggle(key: string): void {
        const task = root.entry(key)
        if (!task)
            return
        root.setState(key, task.state === "done" ? "todo" : "done")
    }

    function remove(key: string): void {
        if (!root.entry(key))
            return
        root.write(root.tasks.filter(task => task.key !== key))
        if (root.opened === key)
            root.opened = ""
    }

    // ── PANEL ───────────────────────────────────────────────────────────────
    //
    // Declared so the lanes lay out at the island's final size.
    readonly property int panelWidth: 760
    readonly property int panelHeight: 520

    property string opened: ""

    // Opened from outside the board (the calendar): Escape then closes the
    // island instead of showing the board.
    property bool direct: false

    function open(key: string, fromBoard = false): void {
        root.opened = root.entry(key) ? key : ""
        root.direct = !fromBoard
    }

    // Back to the board, discarding a task that never got a line.
    function leave(): void {
        const task = root.entry(root.opened)
        root.opened = ""
        root.direct = false
        if (task && root.isEmpty(task))
            root.remove(task.key)
    }

    // ── STORAGE ─────────────────────────────────────────────────────────────

    readonly property Timer saver: Timer {
        interval: 120
        onTriggered: {
            state.tasks = root.tasks
            root.file.writeAdapter()
        }
    }

    readonly property FileView file: FileView {
        path: `${SettingsService.stateDirectory}/tasks.json`

        onLoaded: root.tasks = root.normalise(state.tasks)
        onLoadFailed: error => {
            if (error === FileViewError.FileNotFound)
                writeAdapter()
        }

        JsonAdapter {
            id: state

            property var tasks: []
        }
    }
}
