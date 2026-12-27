// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   C O M M A N D S                                                        │
// │   the shell over ipc · what the impasto command calls                    │
// │                                                                          │
// │   github.com/andreumassanet/impasto                                      │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

import "./services"

// One IPC target per noun, reached as `qs ipc call <target> <verb> <args>`
// and, more kindly, as `impasto <target> <verb> <args>`. Every answer is a
// line of JSON: `{"ok": true, ...}` or `{"error": "..."}`, so a script or an
// assistant can read what happened and go on. Arguments arrive as strings;
// an optional one arrives empty.
Scope {
    id: root

    // The live bar's island, for the panels.
    property var island: null
    property var settingsWindow: null
    property var quickLookOverlay: null
    property var notesTasksWindow: null
    property var calendarWindow: null
    property var taskManagerWindow: null
    property var cameraWindow: null
    property var photosWindow: null
    property var calculatorWindow: null
    property var weatherWindow: null
    property var clockWindow: null
    property var shellyWindow: null
    property var appRunnerWindow: null
    property var appManagerWindow: null
    property var hermesWindow: null
    property var firstBootWindow: null

    function ok(extra: var): string {
        return JSON.stringify(Object.assign({ ok: true }, extra ?? ({})))
    }

    function fail(message: string): string {
        return JSON.stringify({ error: message })
    }

    // "on", "off" or "toggle" against the current state; null if none.
    function switched(word: string, now: bool): var {
        const said = (word || "toggle").toLowerCase()
        if (["on", "true", "yes", "1"].indexOf(said) >= 0)
            return true
        if (["off", "false", "no", "0"].indexOf(said) >= 0)
            return false
        return said === "toggle" ? !now : null
    }

    // Helpers live here, not in a handler: every function of a handler is a
    // command, and a command takes only plain arguments.
    function noteRow(note: var): var {
        return { key: note.key, title: NotesService.titleOf(note), text: note.text,
                 tint: note.tint, archived: note.archived,
                 edited: new Date(note.edited).toISOString() }
    }

    function taskRow(task: var): var {
        return { key: task.key, text: task.text, notes: task.body, state: task.state,
                 due: task.due, overdue: TasksService.isOverdue(task) }
    }

    // A date as the board reads one: today, tomorrow, fri, 12 oct, +3,
    // 2026-10-12. Empty clears it; null is not a date.
    function day(when: string): var {
        if (!when)
            return ""
        const parsed = TasksService.parseDue(when)
        return parsed !== "" ? parsed : null
    }

    function machineDo(verb: string, name: string): string {
        if (!VmService.find(name))
            return root.fail(`no machine ${name}`)
        if (!VmService.act(verb, name))
            return root.fail(`busy with ${VmService.busy}, try again when it is done`)
        return root.ok({ name: name, asked: verb })
    }

    // ── STATUS ──────────────────────────────────────────────────────────────

    IpcHandler {
        target: "status"

        function get(): string {
            return root.ok({
                timer: TimerService.running
                    ? { label: TimerService.label, left: TimerService.display, paused: TimerService.paused }
                    : null,
                media: MediaService.available
                    ? { title: MediaService.title, artist: MediaService.artist, playing: MediaService.playing }
                    : null,
                notes: NotesService.count,
                tasks: { todo: TasksService.countIn("todo"), doing: TasksService.countIn("doing"),
                         done: TasksService.countIn("done") },
                machines: VmService.running.map(machine => machine.name),
                palette: ThemeService.activeId,
                wallpaper: WallpaperService.chosen,
                layout: CompositorService.windowLayout,
                game: SettingsService.gameMode,
                focus: SettingsService.doNotDisturb,
                nightLight: SunsetService.on,
                volume: AudioService.volume,
                muted: AudioService.muted,
                brightness: BrightnessService.percent
            })
        }
    }

    // ── TIMER ───────────────────────────────────────────────────────────────

    IpcHandler {
        target: "timer"

        function start(duration: string, label: string): string {
            const milliseconds = TimerService.parse(duration)
            if (!(milliseconds > 0))
                return root.fail(`not a duration: "${duration}" (try 25m, 1h30m, 90s or 10:00)`)
            TimerService.start(milliseconds, label)
            return root.ok({ left: TimerService.display, label: TimerService.label })
        }

        function pause(): string {
            if (!TimerService.running)
                return root.fail("no timer is running")
            TimerService.pause()
            return root.ok({ left: TimerService.display })
        }

        function resume(): string {
            if (!TimerService.running)
                return root.fail("no timer is running")
            TimerService.resume()
            return root.ok({ left: TimerService.display })
        }

        function cancel(): string {
            if (!TimerService.running)
                return root.fail("no timer is running")
            TimerService.cancel()
            return root.ok()
        }

        function get(): string {
            return root.ok({ running: TimerService.running, paused: TimerService.paused,
                             label: TimerService.label, left: TimerService.display })
        }
    }

    // ── NOTES ───────────────────────────────────────────────────────────────

    IpcHandler {
        target: "note"

        function add(text: string, title: string, tint: string): string {
            if (!text && !title)
                return root.fail("a note needs some text")
            const tints = ["yellow", "pink", "blue", "green", "orange", "purple"]
            const key = NotesService.add(title || "", text || "", tints.indexOf(tint) >= 0 ? tint : "yellow")
            return root.ok({ key: key })
        }

        function list(): string {
            return root.ok({ notes: NotesService.live.map(note => root.noteRow(note)) })
        }

        function get(key: string): string {
            const note = NotesService.entry(key)
            return note ? root.ok({ note: root.noteRow(note) }) : root.fail(`no note ${key}`)
        }

        function append(key: string, text: string): string {
            const note = NotesService.entry(key)
            if (!note)
                return root.fail(`no note ${key}`)
            NotesService.update(key, { text: note.text ? `${note.text}\n${text}` : text })
            return root.ok({ key: key })
        }

        function archive(key: string): string {
            if (!NotesService.entry(key))
                return root.fail(`no note ${key}`)
            NotesService.archive(key, true)
            return root.ok({ key: key })
        }

        function remove(key: string): string {
            if (!NotesService.entry(key))
                return root.fail(`no note ${key}`)
            NotesService.remove(key)
            return root.ok({ key: key })
        }
    }

    // ── TASKS ───────────────────────────────────────────────────────────────

    IpcHandler {
        target: "task"

        readonly property var states: ["todo", "doing", "done"]

        function add(text: string, due: string, state: string, notes: string): string {
            if (!text)
                return root.fail("a task needs some text")
            const when = root.day(due)
            if (when === null)
                return root.fail(`not a date: "${due}" (try today, tomorrow, fri, 12 oct or 2026-10-12)`)
            if (state && states.indexOf(state) < 0)
                return root.fail(`not a state: "${state}" (todo, doing or done)`)
            const key = TasksService.add(text, when, state || "todo", notes || "")
            return root.ok({ key: key, due: when })
        }

        function list(state: string): string {
            if (state && states.indexOf(state) < 0)
                return root.fail(`not a state: "${state}" (todo, doing or done)`)
            const rows = state ? TasksService.inState(state) : TasksService.tasks
            return root.ok({ tasks: rows.map(task => root.taskRow(task)) })
        }

        function move(key: string, state: string): string {
            if (!TasksService.entry(key))
                return root.fail(`no task ${key}`)
            if (states.indexOf(state) < 0)
                return root.fail(`not a state: "${state}" (todo, doing or done)`)
            TasksService.setState(key, state)
            return root.ok({ key: key, state: state })
        }

        function done(key: string): string {
            return move(key, "done")
        }

        function due(key: string, when: string): string {
            if (!TasksService.entry(key))
                return root.fail(`no task ${key}`)
            const parsed = root.day(when)
            if (parsed === null)
                return root.fail(`not a date: "${when}"`)
            TasksService.setDue(key, parsed)
            return root.ok({ key: key, due: parsed })
        }

        function remove(key: string): string {
            if (!TasksService.entry(key))
                return root.fail(`no task ${key}`)
            TasksService.remove(key)
            return root.ok({ key: key })
        }

        function addReminder(text: string, date: string, time: string): string {
            if (!text)
                return root.fail("a reminder needs some text")
            const parsed = date ? root.day(date) : TasksService.todayKey
            const when = parsed === null ? TasksService.todayKey : parsed
            const hhmm = (time || "").trim() || "09:00"
            const key = TasksService.addReminder(text, when, hhmm)
            return root.ok({ key: key, due: when, reminderTime: hhmm })
        }
    }

    // ── ALARMS, CALENDAR & CAMERA (FOR ATRIUM AI) ───────────────────────────

    IpcHandler {
        target: "alarm"

        function list(): string {
            return root.ok({ alarms: ClockService.alarms || [] })
        }

        function add(hour: int, minute: int, label: string): string {
            ClockService.addAlarm(hour, minute, label || "Alarm", [0, 1, 2, 3, 4, 5, 6], 5, "none", "easy")
            return root.ok({ added: true, hour: hour, minute: minute, label: label || "Alarm" })
        }

        function remove(id: string): string {
            ClockService.deleteAlarm(id)
            return root.ok({ removed: id })
        }
    }

    IpcHandler {
        target: "calendar"

        function list(date: string): string {
            const d = date ? root.day(date) : TasksService.todayKey
            const day = d === null ? TasksService.todayKey : d
            return root.ok({ date: day, events: CalendarService.eventsOn(day) || [] })
        }

        function add(title: string, date: string, time: string): string {
            if (!title)
                return root.fail("event needs a title")
            const d = date ? root.day(date) : TasksService.todayKey
            const day = d === null ? TasksService.todayKey : d
            const id = CalendarService.addEvent({
                title: title,
                date: day,
                startTime: (time || "").trim(),
                allDay: (time || "").trim() === "",
                category: "personal"
            })
            return root.ok({ id: id, date: day, title: title })
        }

        function remove(id: string): string {
            CalendarService.removeEvent(id)
            return root.ok({ removed: id })
        }
    }

    IpcHandler {
        target: "camera"

        function snap(): string {
            const home = Quickshell.env("HOME") || "/tmp"
            const outDir = `${home}/Pictures/Camera`
            const stamp = Qt.formatDateTime(new Date(), "yyyyMMdd_HHmmss")
            const outPath = `${outDir}/atrium_${stamp}.jpg`
            Quickshell.execDetached([
                "sh", "-c",
                `mkdir -p "${outDir}" && (ffmpeg -y -f v4l2 -i /dev/video0 -frames:v 1 -q:v 2 "${outPath}" >/dev/null 2>&1 || true)`
            ])
            return root.ok({ path: outPath })
        }
    }

    // ── SNAP LAYOUTS & SNAP ASSIST ──────────────────────────────────────────

    IpcHandler {
        target: "snap"

        function show(addr: string): string {
            if (!root.snapOverlay)
                return root.fail("snap overlay not ready")
            root.snapOverlay.openForWindow(addr || "")
            return root.ok()
        }

        function toggle(): string {
            if (!root.snapOverlay)
                return root.fail("snap overlay not ready")
            if (root.snapOverlay.active) root.snapOverlay.close()
            else root.snapOverlay.openForWindow("")
            return root.ok()
        }

        function close(): string {
            if (root.snapOverlay) root.snapOverlay.close()
            return root.ok()
        }
    }

    // ── PANELS ──────────────────────────────────────────────────────────────

    IpcHandler {
        target: "panel"

        readonly property var names: ["launcher", "controls", "overview", "appearance", "palette",
            "stats", "session", "pet", "games", "notes", "board", "keys", "packages", "capture",
            "machines", "servers", "screentime", "camera", "photos", "calculator", "clock",
            "wifi", "bluetooth", "sound", "microphone", "brightness", "nightlight", "carousel"]

        function open(name: string): string {
            if (names.indexOf(name) < 0)
                return root.fail(`not a panel: "${name}" (${names.join(", ")})`)
            root.island?.open(name)
            return root.ok({ panel: name })
        }

        function close(): string {
            root.island?.close()
            return root.ok()
        }

        function list(): string {
            return root.ok({ panels: names })
        }
    }

    // ── VIRTUAL MACHINES ────────────────────────────────────────────────────

    IpcHandler {
        target: "machine"

        function list(): string {
            return root.ok({ machines: VmService.machines.map(machine => ({
                name: machine.name, title: machine.title, running: machine.running,
                paused: machine.paused, cores: machine.cores, memory: machine.ram
            })) })
        }

        function start(name: string): string { return root.machineDo("start", name) }
        function stop(name: string): string { return root.machineDo("stop", name) }
        function kill(name: string): string { return root.machineDo("kill", name) }
        function pause(name: string): string { return root.machineDo("pause", name) }
        function resume(name: string): string { return root.machineDo("resume", name) }
        function open(name: string): string { return root.machineDo("open", name) }
    }

    // ── MUSIC ───────────────────────────────────────────────────────────────

    IpcHandler {
        target: "media"

        function get(): string {
            return root.ok({ media: MediaService.available
                ? { title: MediaService.title, artist: MediaService.artist,
                    player: MediaService.identity, playing: MediaService.playing }
                : null })
        }

        function play(): string {
            if (!MediaService.available)
                return root.fail("nothing to play")
            if (!MediaService.playing)
                MediaService.toggle()
            return root.ok({ playing: true })
        }

        function pause(): string {
            if (!MediaService.available)
                return root.fail("nothing is playing")
            if (MediaService.playing)
                MediaService.toggle()
            return root.ok({ playing: false })
        }

        function toggle(): string {
            if (!MediaService.available)
                return root.fail("nothing to play")
            const playing = !MediaService.playing
            MediaService.toggle()
            return root.ok({ playing: playing })
        }

        function next(): string {
            if (!MediaService.canNext)
                return root.fail("no next track")
            MediaService.next()
            return root.ok()
        }

        function prev(): string {
            if (!MediaService.canPrevious)
                return root.fail("no previous track")
            MediaService.previous()
            return root.ok()
        }
    }

    // ── CAPTURE ─────────────────────────────────────────────────────────────

    // The interactive ones: the capture surface, as its key opens it. A
    // shot of the whole screen to a file needs no shell, and the command
    // takes it itself.
    IpcHandler {
        target: "capture"

        function open(shape: string): string {
            if (CaptureService.shapes.indexOf(shape) < 0)
                return root.fail(`not a shape: "${shape}" (${CaptureService.shapes.join(", ")})`)
            CaptureService.open(shape, "photo", "file", CaptureService.settle)
            return root.ok({ shape: shape })
        }
    }

    // ── THE DESK ────────────────────────────────────────────────────────────

    IpcHandler {
        target: "game"

        function set(word: string): string {
            const on = root.switched(word, SettingsService.gameMode)
            if (on === null)
                return root.fail("on, off or toggle")
            SettingsService.set("gameMode", on)
            return root.ok({ game: on })
        }
    }

    IpcHandler {
        target: "layout"

        function set(name: string): string {
            const ids = CompositorService.windowLayouts.map(entry => entry.id)
            if (name === "next" || name === "") {
                CompositorService.cycleLayout()
                return root.ok({ layout: CompositorService.windowLayout })
            }
            if (ids.indexOf(name) < 0)
                return root.fail(`not a layout: "${name}" (${ids.join(", ")} or next)`)
            CompositorService.remember("general:layout", name)
            return root.ok({ layout: name })
        }
    }

    IpcHandler {
        target: "focus"

        function set(word: string): string {
            const on = root.switched(word, SettingsService.doNotDisturb)
            if (on === null)
                return root.fail("on, off or toggle")
            if (on !== SettingsService.doNotDisturb)
                NotificationService.toggleDoNotDisturb()
            return root.ok({ focus: on })
        }
    }

    IpcHandler {
        target: "nightlight"

        function set(word: string): string {
            const on = root.switched(word, SunsetService.on)
            if (on === null)
                return root.fail("on, off or toggle")
            if (!SunsetService.available)
                return root.fail("the night light needs hyprsunset")
            if (on !== SunsetService.on)
                SunsetService.toggle()
            return root.ok({ nightLight: on })
        }
    }

    IpcHandler {
        target: "bar"

        function toggle(): void {
            SettingsService.set("barHidden", !SettingsService.barHidden)
        }
    }

    IpcHandler {
        target: "widgets"

        function toggle(): void {
            SettingsService.set("desktopHidden", !SettingsService.desktopHidden)
        }
    }

    // ── SOUND AND LIGHT ─────────────────────────────────────────────────────

    IpcHandler {
        target: "volume"

        function set(percent: string): string {
            const value = parseInt(percent)
            if (isNaN(value) || value < 0 || value > 100)
                return root.fail("a volume from 0 to 100")
            AudioService.setVolume(value)
            return root.ok({ volume: value })
        }

        function mute(word: string): string {
            const on = root.switched(word, AudioService.muted)
            if (on === null)
                return root.fail("on, off or toggle")
            if (on !== AudioService.muted)
                AudioService.toggleMute()
            return root.ok({ muted: on })
        }

        function get(): string {
            return root.ok({ volume: AudioService.volume, muted: AudioService.muted })
        }
    }

    IpcHandler {
        target: "brightness"

        function set(percent: string): string {
            const value = parseInt(percent)
            if (isNaN(value) || value < 0 || value > 100)
                return root.fail("a brightness from 0 to 100")
            BrightnessService.setPercent(value)
            return root.ok({ brightness: value })
        }

        function get(): string {
            return root.ok({ brightness: BrightnessService.percent })
        }
    }

    // ── LOOKS ───────────────────────────────────────────────────────────────

    IpcHandler {
        target: "theme"

        function list(): string {
            return root.ok({ current: ThemeService.activeId,
                             palettes: ThemeService.availableThemes.map(entry => ({ id: entry.id, name: entry.name })) })
        }

        function set(id: string): string {
            if (!ThemeService.availableThemes.some(entry => entry.id === id))
                return root.fail(`not a palette: "${id}" (atrium theme list)`)
            ThemeService.setTheme(id)
            return root.ok({ palette: id })
        }
    }

    IpcHandler {
        target: "wallpaper"

        // Kept as it was: the file manager's "Set as Wallpaper" calls it.
        function set(path: string): string {
            if (!path)
                return "usage: qs ipc call wallpaper set <path>"
            WallpaperService.apply(path)
            return path
        }

        function list(): string {
            return root.ok({ current: WallpaperService.chosen,
                             wallpapers: WallpaperService.allWallpapers })
        }

        function random(): string {
            const all = WallpaperService.allWallpapers.map(entry => entry.path).filter(path => path !== WallpaperService.chosen)
            if (all.length === 0)
                return root.fail("no other wallpaper")
            const path = all[Math.floor(Math.random() * all.length)]
            WallpaperService.apply(path)
            return root.ok({ wallpaper: path })
        }
    }

    // ── THE ISLAND SAYS SOMETHING ───────────────────────────────────────────

    IpcHandler {
        target: "osd"

        // Not `show`: `qs ipc show` is a command of its own.
        function say(text: string, icon: string): string {
            if (!text)
                return root.fail("say something")
            OsdService.requested(icon || "󰍡", text, -1)
            return root.ok()
        }
    }

    // ── SETTINGS ────────────────────────────────────────────────────────────

    IpcHandler {
        target: "settings"

        function open(): string {
            if (root.settingsWindow) {
                root.settingsWindow.open()
                return root.ok({ shown: true })
            }
            return root.fail("settings window unavailable")
        }

        function section(name: string): string {
            if (root.settingsWindow) {
                root.settingsWindow.showSection(name)
                return root.ok({ shown: true, section: name })
            }
            return root.fail("settings window unavailable")
        }

        function scrollBottom(): string {
            if (root.settingsWindow) {
                root.settingsWindow.scrollToBottom()
                return root.ok({ scrolled: true })
            }
            return root.fail("settings window unavailable")
        }

        function close(): string {
            if (root.settingsWindow) {
                root.settingsWindow.close()
                return root.ok({ shown: false })
            }
            return root.fail("settings window unavailable")
        }

        function toggle(): string {
            if (root.settingsWindow) {
                root.settingsWindow.toggle()
                return root.ok({ shown: root.settingsWindow.shown })
            }
            return root.fail("settings window unavailable")
        }

        function set(key: string, jsonVal: string): string {
            const k = (key || "").trim()
            if (!k)
                return root.fail("missing setting key")
            let val = jsonVal
            try {
                val = JSON.parse(jsonVal)
            } catch (e) {
                if (jsonVal === "true") val = true
                else if (jsonVal === "false") val = false
                else if (jsonVal !== "" && !isNaN(Number(jsonVal))) val = Number(jsonVal)
            }
            if (k === "desktopPreset" || k === "preset") {
                PresetService.apply(String(val))
                return root.ok({ key: "desktopPreset", value: String(val) })
            }
            if (SettingsService[k] === undefined)
                return root.fail("unknown setting: " + k)
            SettingsService.set(k, val)
            return root.ok({ key: k, value: val })
        }

        function get(key: string): string {
            const k = (key || "").trim()
            if (!k || SettingsService[k] === undefined)
                return root.fail("unknown setting: " + k)
            return root.ok({ key: k, value: SettingsService[k] })
        }
    }

    // ── APPS (STANDALONE WINDOWS) ──────────────────────────────────────────

    function launchAppWindow(name: string, arg: string): var {
        const clean = (name || "").toLowerCase().trim()
        const extra = (arg || "").trim()
        root.island?.close()

        if (clean === "notes" || clean === "notes-tasks" || clean === "notestasks") {
            if (!root.notesTasksWindow)
                return { error: "notes window unavailable" }
            const isFile = extra !== "" && (extra.startsWith("/") || extra.startsWith("~/"))
            const mode = isFile ? "notes" : (extra === "board" || extra === "list" || extra === "notes" || extra === "split" ? extra : "split")
            root.notesTasksWindow.openOn(mode, isFile ? extra : "")
            return { app: "notes", mode: mode, file: isFile ? extra : "", shown: true }
        }
        if (clean === "tasks" || clean === "todo" || clean === "board") {
            if (!root.notesTasksWindow)
                return { error: "notes window unavailable" }
            const mode = extra === "list" || extra === "notes" || extra === "split" ? extra : "board"
            root.notesTasksWindow.openOn(mode, "")
            return { app: "tasks", mode: mode, shown: true }
        }
        if (clean === "calendar") {
            if (!root.calendarWindow)
                return { error: "calendar window unavailable" }
            root.calendarWindow.openOnDate(extra)
            return { app: "calendar", date: extra, shown: true }
        }
        if (clean === "taskmanager" || clean === "task-manager" || clean === "stats") {
            if (!root.taskManagerWindow)
                return { error: "task manager window unavailable" }
            root.taskManagerWindow.openOnTab(extra || "home")
            return { app: "taskmanager", tab: extra || "home", shown: true }
        }
        if (clean === "camera") {
            if (!root.cameraWindow)
                return { error: "camera window unavailable" }
            root.cameraWindow.open()
            return { app: "camera", shown: true }
        }
        if (clean === "photos" || clean === "gallery") {
            if (!root.photosWindow)
                return { error: "photos window unavailable" }
            if (extra === "global" || extra === "gallery") {
                PhotosService.activePage = extra
            } else if (extra && extra !== "") {
                PhotosService.openInPhotos(extra)
            }
            root.photosWindow.open()
            return { app: "photos", page: PhotosService.activePage, openedFile: extra || "", shown: true }
        }
        if (clean === "calculator" || clean === "calc") {
            if (!root.calculatorWindow)
                return { error: "calculator window unavailable" }
            if (extra === "scientific" || extra === "converter" || extra === "standard")
                CalculatorService.mode = extra
            root.calculatorWindow.open()
            return { app: "calculator", mode: CalculatorService.mode, shown: true }
        }
        if (clean === "weather") {
            if (!root.weatherWindow)
                return { error: "weather window unavailable" }
            root.weatherWindow.open()
            return { app: "weather", shown: true }
        }
        if (clean === "clock" || clean === "timers" || clean === "alarms" || clean === "stopwatch") {
            if (!root.clockWindow)
                return { error: "clock window unavailable" }
            if (extra === "timers" || extra === "world" || extra === "stopwatch" || extra === "alarms")
                ClockService.activeTab = extra
            else if (clean === "alarms" || clean === "stopwatch" || clean === "timers")
                ClockService.activeTab = clean
            root.clockWindow.open()
            return { app: "clock", tab: ClockService.activeTab, shown: true }
        }
        if (clean === "shelly" || clean === "store" || clean === "appstore") {
            if (!root.shellyWindow)
                return { error: "shelly window unavailable" }
            if (extra === "home" || extra === "search" || extra === "flatpak" || extra === "installed") {
                ShellyService.activeSection = extra
                if (extra === "flatpak" && ShellyService.flatpakResults.length === 0)
                    ShellyService.loadFlatpak("", "all")
            }
            root.shellyWindow.open()
            return { app: "shelly", section: ShellyService.activeSection, shown: true }
        }
        if (clean === "appmanager" || clean === "apps" || clean === "manager" || clean === "app-manager") {
            if (!root.appManagerWindow)
                return { error: "appmanager window unavailable" }
            if (extra === "runners" || extra === "proton" || extra === "wine") {
                AppRegistryService.activePage = "runners"
                AppRegistryService.loadRunners(false)
            } else if (extra === "wam" || extra === "mam" || extra === "dam" || extra === "lam" || extra === "all") {
                AppRegistryService.activePage = "apps"
                AppRegistryService.activeFilter = extra
            }
            root.appManagerWindow.open()
            return { app: "appmanager", page: AppRegistryService.activePage, filter: AppRegistryService.activeFilter, shown: true }
        }
        if (clean === "assistant" || clean === "anid" || clean === "hermes" || clean === "hermes-agent" || clean === "ai") {
            if (!root.hermesWindow)
                return { error: "assistant window unavailable" }
            root.hermesWindow.openOnTab(extra || "chat")
            return { app: "assistant", tab: HermesService.activeTab, shown: true }
        }
        return { error: `unknown app: "${name}"` }
    }

    IpcHandler {
        target: "app"

        function open(name: string): string {
            const res = root.launchAppWindow(name, "")
            return res.error ? root.fail(res.error) : root.ok(res)
        }

        function openAt(name: string, arg: string): string {
            const res = root.launchAppWindow(name, arg)
            return res.error ? root.fail(res.error) : root.ok(res)
        }

        function close(name: string): string {
            const clean = (name || "").toLowerCase().trim()
            if (clean === "notes" || clean === "tasks" || clean === "todo" || clean === "board") {
                if (root.notesTasksWindow) { root.notesTasksWindow.close(); return root.ok({ closed: clean }) }
            } else if (clean === "calendar") {
                if (root.calendarWindow) { root.calendarWindow.close(); return root.ok({ closed: clean }) }
            } else if (clean === "taskmanager" || clean === "stats") {
                if (root.taskManagerWindow) { root.taskManagerWindow.close(); return root.ok({ closed: clean }) }
            } else if (clean === "camera") {
                if (root.cameraWindow) { root.cameraWindow.close(); return root.ok({ closed: clean }) }
            } else if (clean === "photos" || clean === "gallery") {
                if (root.photosWindow) { root.photosWindow.close(); return root.ok({ closed: clean }) }
            } else if (clean === "calculator" || clean === "calc") {
                if (root.calculatorWindow) { root.calculatorWindow.close(); return root.ok({ closed: clean }) }
            } else if (clean === "weather") {
                if (root.weatherWindow) { root.weatherWindow.close(); return root.ok({ closed: clean }) }
            } else if (clean === "clock" || clean === "timers" || clean === "alarms" || clean === "stopwatch") {
                if (root.clockWindow) { root.clockWindow.close(); return root.ok({ closed: clean }) }
            } else if (clean === "shelly" || clean === "store") {
                if (root.shellyWindow) { root.shellyWindow.close(); return root.ok({ closed: clean }) }
            } else if (clean === "appmanager" || clean === "apps" || clean === "manager" || clean === "app-manager") {
                if (root.appManagerWindow) { root.appManagerWindow.close(); return root.ok({ closed: clean }) }
            } else if (clean === "assistant" || clean === "anid" || clean === "hermes" || clean === "hermes-agent" || clean === "ai") {
                if (root.hermesWindow) { root.hermesWindow.close(); return root.ok({ closed: clean }) }
            }
            return root.fail(`unknown app: "${name}"`)
        }
    }

    IpcHandler {
        target: "shelly"

        function openAt(section: string, query: string): string {
            if (!root.shellyWindow)
                return root.fail("shelly window unavailable")
            const sec = (section || "home").toLowerCase().trim()
            const q = (query || "").trim()
            if (sec === "flatpak") {
                ShellyService.activeSection = "flatpak"
                ShellyService.loadFlatpak(q, "all")
            } else if (sec === "installed" || sec === "updates") {
                ShellyService.activeSection = "installed"
                ShellyService.loadInstalled()
            } else if (sec === "search" || q !== "") {
                ShellyService.activeSection = "search"
                ShellyService.runSearch(q)
            } else {
                ShellyService.activeSection = "home"
            }
            root.shellyWindow.open()
            return root.ok({ section: ShellyService.activeSection, query: q, shown: true })
        }

        function inspectFlatpak(appId: string): string {
            if (!root.shellyWindow)
                return root.fail("shelly window unavailable")
            ShellyService.activeSection = "flatpak"
            if (ShellyService.flatpakResults.length === 0)
                ShellyService.loadFlatpak("", "all")
            const match = (ShellyService.flatpakResults || []).find(c => c.id === appId)
            ShellyService.inspectFlatpak(match || { id: appId, title: appId, summary: "", developer: "Flathub", installed: false })
            root.shellyWindow.open()
            return root.ok({ id: appId, shown: true })
        }

        function install(source: string, pkg: string): string {
            if (!root.shellyWindow)
                return root.fail("shelly window unavailable")
            ShellyService.installPackage(pkg, source || "standard")
            const tx = ShellyService.txForPkg(pkg)
            if (tx) ShellyService.toggleTxExpanded(tx.id)
            root.shellyWindow.open()
            return root.ok({ pkg: pkg, source: source || "standard", queued: true })
        }

        function remove(source: string, pkg: string): string {
            if (!root.shellyWindow)
                return root.fail("shelly window unavailable")
            ShellyService.removePackage(pkg, source || "standard", "system")
            root.shellyWindow.open()
            return root.ok({ pkg: pkg, removing: true })
        }

        function cancelPkg(pkg: string): string {
            const tx = ShellyService.txForPkg(pkg)
            if (!tx)
                return root.fail("no active transaction for " + pkg)
            ShellyService.cancelTransaction(tx.id)
            return root.ok({ cancelled: pkg, id: tx.id })
        }
    }

    IpcHandler {
        target: "hello"

        function open(): string {
            if (!root.firstBootWindow)
                return root.fail("onboarding window unavailable")
            root.firstBootWindow.open()
            return root.ok({ shown: true })
        }
    }

    IpcHandler {
        target: "assistant"

        function open(): string {
            if (!root.hermesWindow)
                return root.fail("assistant window unavailable")
            root.hermesWindow.openOnTab(HermesService.activeTab || "chat")
            return root.ok({ shown: root.hermesWindow.shown, tab: HermesService.activeTab })
        }

        function toggle(): string {
            if (!root.hermesWindow)
                return root.fail("assistant window unavailable")
            root.hermesWindow.toggle()
            return root.ok({ shown: root.hermesWindow.shown, tab: HermesService.activeTab })
        }

        function openTab(tab: string): string {
            if (!root.hermesWindow)
                return root.fail("assistant window unavailable")
            root.hermesWindow.openOnTab(tab || "chat")
            return root.ok({ shown: true, tab: HermesService.activeTab })
        }

        function syncDaemonState(): string {
            HermesService.syncDaemonStateFromDisk()
            return root.ok({ phase: HermesService.daemonPhase })
        }

        function offload(): string {
            HermesService.offloadLlm()
            return root.ok({ offloading: true })
        }

        function load(): string {
            HermesService.startLlm()
            return root.ok({ loading: true })
        }
    }

    IpcHandler {
        target: "hermes"

        function toggle(): string {
            if (!root.hermesWindow)
                return root.fail("hermes window unavailable")
            root.hermesWindow.toggle()
            return root.ok({ shown: root.hermesWindow.shown, tab: HermesService.activeTab })
        }

        function openTab(tab: string): string {
            if (!root.hermesWindow)
                return root.fail("hermes window unavailable")
            root.hermesWindow.openOnTab(tab || "chat")
            return root.ok({ shown: true, tab: HermesService.activeTab })
        }

        function offload(): string {
            HermesService.offloadLlm()
            return root.ok({ offloading: true })
        }

        function load(): string {
            HermesService.startLlm()
            return root.ok({ loading: true })
        }
    }

    // ── QUICK LOOK ─────────────────────────────────────────────────────────

    IpcHandler {
        target: "quicklook"

        function preview(path: string): string {
            if (root.quickLookOverlay) {
                root.quickLookOverlay.show(path)
                return root.ok({ shown: true, path: path })
            }
            return root.fail("quicklook overlay unavailable")
        }

        function toggle(path: string): string {
            if (root.quickLookOverlay) {
                root.quickLookOverlay.toggle(path)
                return root.ok({ toggled: true, path: path })
            }
            return root.fail("quicklook overlay unavailable")
        }

        function close(): string {
            if (root.quickLookOverlay) {
                root.quickLookOverlay.close()
                return root.ok({ closed: true })
            }
            return root.fail("quicklook overlay unavailable")
        }
    }

    // ── APP MANAGERS (WAM / MAM / DAM / LAM) ────────────────────────────────

    IpcHandler {
        target: "runner"

        function open(manager: string, path: string): string {
            if (!root.appRunnerWindow)
                return root.fail("app runner window unavailable")
            root.island?.close()
            root.appRunnerWindow.openManager(manager, path)
            return root.ok({ manager: manager, path: path, shown: true })
        }

        function close(): string {
            if (root.appRunnerWindow) {
                root.appRunnerWindow.close()
                return root.ok({ closed: true })
            }
            return root.fail("app runner window unavailable")
        }
    }

    IpcHandler {
        target: "launcher"

        function refresh(): string {
            LauncherService.refresh()
            return root.ok({ refreshed: true })
        }
    }

    IpcHandler {
        target: "plugin"

        function list(): string {
            return root.ok({
                plugins: PluginService.allPlugins,
                open: PluginService.openAppIds,
                reloadCount: PluginService.reloadCount,
                lastReloadMs: PluginService.lastReloadMs
            })
        }

        function reload(): string {
            PluginService.reload()
            return root.ok({ reloading: true, count: PluginService.plugins.length })
        }

        function open(id: string): string {
            const p = PluginService.findPlugin(id)
            if (!p)
                return root.fail(`unknown plugin: ${id}`)
            if (p.kind === "app")
                return root.ok({ opened: PluginService.openApp(id), id: id })
            if (p.kind === "island") {
                PluginService.openIslandPlugin(id)
                return root.ok({ opened: true, id: id, kind: "island" })
            }
            return root.fail(`plugin '${id}' of kind '${p.kind}' cannot be opened as a window or island panel`)
        }

        function close(id: string): string {
            return root.ok({ closed: PluginService.closeApp(id), id: id })
        }

        function toggle(id: string): string {
            const p = PluginService.findPlugin(id)
            if (!p)
                return root.fail(`unknown plugin: ${id}`)
            if (p.kind === "app")
                return root.ok({ open: PluginService.toggleApp(id), id: id })
            if (p.kind === "island") {
                if (root.island?.state?.openPanel === "plugin" && PluginService.activeIslandPluginId === id) {
                    root.island.close()
                    return root.ok({ open: false, id: id })
                }
                PluginService.openIslandPlugin(id)
                return root.ok({ open: true, id: id })
            }
            return root.fail(`plugin '${id}' of kind '${p.kind}' cannot be toggled`)
        }
    }

    // ── SESSION ─────────────────────────────────────────────────────────────

    IpcHandler {
        target: "lock"

        function lock(): string {
            LockService.lock()
            return root.ok()
        }
    }

    IpcHandler {
        target: "preset"

        function apply(name: string): string {
            const valid = PresetService.presets.some(p => p.id === name)
            if (!valid)
                return root.fail(`unknown preset: ${name}`)
            PresetService.applyPreset(name)
            return root.ok({ preset: name })
        }

        function current(): string {
            return root.ok({ preset: PresetService.currentPreset })
        }
    }

    IpcHandler {
        target: "shell"

        function reload(): void {
            Quickshell.reload(false)
        }
    }
}
