pragma Singleton

import QtQuick
import QtMultimedia
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property string activeTab: "timers" // "timers" | "world" | "stopwatch" | "alarms"
    property date now: new Date()
    property bool _loadedFromDisk: false

    readonly property var builtInSounds: [
        { label: "Alarm Classic", path: "/usr/share/sounds/freedesktop/stereo/alarm-clock-elapsed.oga" },
        { label: "Complete Chime", path: "/usr/share/sounds/freedesktop/stereo/complete.oga" },
        { label: "Bell Alert", path: "/usr/share/sounds/freedesktop/stereo/bell.oga" },
        { label: "Message Soft", path: "/usr/share/sounds/freedesktop/stereo/message-new-instant.oga" }
    ]
    property var customSounds: [] // [{ label, path }]

    function allSounds(): var {
        return root.builtInSounds.concat(root.customSounds || [])
    }

    function addCustomSound(filePath: string): void {
        const clean = String(filePath || "").replace(/^file:\/\//, "").trim()
        if (!clean) return
        const name = clean.split("/").pop().replace(/\.[^.]+$/, "")
        const next = (root.customSounds || []).filter(s => s.path !== clean)
        next.push({ label: name || "Custom Sound", path: clean })
        root.customSounds = next
        root.scheduleSave()
    }

    function removeCustomSound(filePath: string): void {
        root.customSounds = (root.customSounds || []).filter(s => s.path !== filePath)
        root.scheduleSave()
    }

    function previewSound(filePath: string): void {
        const p = filePath || "/usr/share/sounds/freedesktop/stereo/alarm-clock-elapsed.oga"
        alarmPlayer.stop()
        alarmPlayer.loops = 1
        alarmPlayer.source = p.startsWith("file://") ? p : `file://${p}`
        alarmPlayer.play()
    }

    function stopPreview(): void {
        if (!root.activeAlarm)
            alarmPlayer.stop()
    }

    readonly property MediaPlayer alarmPlayer: MediaPlayer {
        id: alarmPlayer
        audioOutput: AudioOutput { volume: 0.9 }
    }

    // ── STOPWATCH STATE ─────────────────────────────────────────────────────
    property bool swRunning: false
    property real swStartedAt: 0
    property real swAccumulatedMs: 0
    property real swElapsedMs: 0
    property real swLastLapTotalMs: 0
    property var swLaps: []
    property bool swShowInIsland: true

    readonly property string swDisplay: root.formatMs(root.swElapsedMs, true)
    readonly property string swShortDisplay: root.formatMs(root.swElapsedMs, false)

    function formatMs(ms: real, showCentis: bool): string {
        const totalSec = Math.floor(ms / 1000)
        const hrs = Math.floor(totalSec / 3600)
        const mins = Math.floor((totalSec % 3600) / 60)
        const secs = totalSec % 60
        const centis = Math.floor((ms % 1000) / 10)
        const pad = n => String(n).padStart(2, "0")
        const base = hrs > 0
            ? `${pad(hrs)}:${pad(mins)}:${pad(secs)}`
            : `${pad(mins)}:${pad(secs)}`
        return showCentis ? `${base}.${pad(centis)}` : base
    }

    Timer {
        id: swTimer
        interval: 33
        repeat: true
        running: root.swRunning
        onTriggered: {
            root.swElapsedMs = root.swAccumulatedMs + (Date.now() - root.swStartedAt)
        }
    }

    function startStopwatch(): void {
        if (root.swRunning)
            return
        root.swStartedAt = Date.now()
        root.swRunning = true
    }

    function pauseStopwatch(): void {
        if (!root.swRunning)
            return
        root.swAccumulatedMs += (Date.now() - root.swStartedAt)
        root.swElapsedMs = root.swAccumulatedMs
        root.swRunning = false
    }

    function toggleStopwatch(): void {
        if (root.swRunning)
            root.pauseStopwatch()
        else
            root.startStopwatch()
    }

    function resetStopwatch(): void {
        root.swRunning = false
        root.swStartedAt = 0
        root.swAccumulatedMs = 0
        root.swElapsedMs = 0
        root.swLastLapTotalMs = 0
        root.swLaps = []
    }

    function lapStopwatch(): void {
        if (root.swElapsedMs <= 0)
            return
        const total = root.swElapsedMs
        const split = total - root.swLastLapTotalMs
        root.swLastLapTotalMs = total
        const lapNum = root.swLaps.length + 1
        const raw = [{
            lap: lapNum,
            splitMs: split,
            splitText: root.formatMs(split, true),
            totalMs: total,
            totalText: root.formatMs(total, true),
            fastest: false,
            slowest: false
        }].concat(root.swLaps)

        if (raw.length >= 2) {
            let minSplit = Infinity
            let maxSplit = -Infinity
            for (let i = 0; i < raw.length; i++) {
                if (raw[i].splitMs < minSplit) minSplit = raw[i].splitMs
                if (raw[i].splitMs > maxSplit) maxSplit = raw[i].splitMs
            }
            for (let i = 0; i < raw.length; i++) {
                raw[i].fastest = (raw[i].splitMs === minSplit && minSplit !== maxSplit)
                raw[i].slowest = (raw[i].splitMs === maxSplit && minSplit !== maxSplit)
            }
        }
        root.swLaps = raw
    }

    // ── WORLD CLOCKS ────────────────────────────────────────────────────────
    readonly property var worldCatalog: [
        { city: "New York", country: "United States", utcOffset: -300 },
        { city: "Los Angeles", country: "United States", utcOffset: -480 },
        { city: "Chicago", country: "United States", utcOffset: -360 },
        { city: "Toronto", country: "Canada", utcOffset: -300 },
        { city: "São Paulo", country: "Brazil", utcOffset: -180 },
        { city: "London", country: "United Kingdom", utcOffset: 0 },
        { city: "Paris", country: "France", utcOffset: 60 },
        { city: "Berlin", country: "Germany", utcOffset: 60 },
        { city: "Madrid", country: "Spain", utcOffset: 60 },
        { city: "Cairo", country: "Egypt", utcOffset: 120 },
        { city: "Istanbul", country: "Turkey", utcOffset: 180 },
        { city: "Moscow", country: "Russia", utcOffset: 180 },
        { city: "Dubai", country: "United Arab Emirates", utcOffset: 240 },
        { city: "Karachi", country: "Pakistan", utcOffset: 300 },
        { city: "Mumbai", country: "India", utcOffset: 330 },
        { city: "Dhaka", country: "Bangladesh", utcOffset: 360 },
        { city: "Bangkok", country: "Thailand", utcOffset: 420 },
        { city: "Singapore", country: "Singapore", utcOffset: 480 },
        { city: "Hong Kong", country: "China", utcOffset: 480 },
        { city: "Beijing", country: "China", utcOffset: 480 },
        { city: "Seoul", country: "South Korea", utcOffset: 540 },
        { city: "Tokyo", country: "Japan", utcOffset: 540 },
        { city: "Sydney", country: "Australia", utcOffset: 600 },
        { city: "Auckland", country: "New Zealand", utcOffset: 720 }
    ]

    property var pinnedWorldCities: ["New York", "London", "Paris", "Dubai", "Singapore", "Tokyo", "Sydney"]

    function addWorldCity(cityName: string): void {
        if (!root.pinnedWorldCities.includes(cityName)) {
            root.pinnedWorldCities = root.pinnedWorldCities.concat([cityName])
            root.scheduleSave()
        }
    }

    function removeWorldCity(cityName: string): void {
        root.pinnedWorldCities = root.pinnedWorldCities.filter(c => c !== cityName)
        root.scheduleSave()
    }

    readonly property var worldClocksComputed: {
        const current = root.now
        const localOffsetMin = -current.getTimezoneOffset()
        const utcMs = current.getTime() + (current.getTimezoneOffset() * 60000)
        const pad = n => String(n).padStart(2, "0")

        const out = []
        for (let i = 0; i < root.pinnedWorldCities.length; i++) {
            const name = root.pinnedWorldCities[i]
            let entry = null
            for (let j = 0; j < root.worldCatalog.length; j++) {
                if (root.worldCatalog[j].city === name) {
                    entry = root.worldCatalog[j]
                    break
                }
            }
            if (!entry)
                continue
            const cityDate = new Date(utcMs + entry.utcOffset * 60000)
            const hr = cityDate.getHours()
            const min = cityDate.getMinutes()
            const sec = cityDate.getSeconds()
            const diffMin = entry.utcOffset - localOffsetMin
            const diffHrs = diffMin / 60
            let diffStr = "LOCAL TIME"
            if (diffMin !== 0) {
                const sign = diffHrs > 0 ? "+" : ""
                diffStr = `${sign}${diffHrs} HRS`
            }
            let dayRel = "TODAY"
            if (cityDate.getDate() !== current.getDate()) {
                dayRel = cityDate > current ? "TOMORROW" : "YESTERDAY"
            }
            out.push({
                city: entry.city,
                country: entry.country,
                time24: `${pad(hr)}:${pad(min)}`,
                seconds: pad(sec),
                hour: hr,
                minute: min,
                second: sec,
                isDay: hr >= 6 && hr < 19,
                diffLabel: `${dayRel} · ${diffStr}`
            })
        }
        return out
    }

    // ── CUSTOM ALARMS & CHALLENGE TASKS (PERSISTED TO clock.json) ───────────
    property var alarms: []

    property var activeAlarm: null
    property string lastTriggeredKey: ""

    // Challenge State
    property bool challengeSolved: false
    property string challengePrompt: ""
    property string challengeAnswer: ""
    property string challengeUserInput: ""
    property var challengeMemoryTargets: []
    property var challengeMemoryPicked: []
    property bool challengeMemoryRevealing: false

    readonly property var enabledAlarmsCount: {
        let c = 0
        for (let i = 0; i < root.alarms.length; i++) {
            if (root.alarms[i].enabled) c++
        }
        return c
    }

    readonly property string nextAlarmSummary: {
        for (let i = 0; i < root.alarms.length; i++) {
            const a = root.alarms[i]
            if (a.enabled) {
                const pad = n => String(n).padStart(2, "0")
                return `${pad(a.hour)}:${pad(a.minute)} · ${a.label}`
            }
        }
        return "No active alarms"
    }

    function formatAlarmTime(h: int, m: int): string {
        const pad = n => String(n).padStart(2, "0")
        return `${pad(h)}:${pad(m)}`
    }

    function taskLabel(taskType: string): string {
        if (taskType === "math") return "🧮 Math Challenge"
        if (taskType === "typing") return "⌨ Typing Phrase Task"
        if (taskType === "memory") return "🧩 Memory Grid Task"
        return "Standard Snooze"
    }

    function toggleAlarm(alarmId: string): void {
        const next = []
        for (let i = 0; i < root.alarms.length; i++) {
            const item = Object.assign({}, root.alarms[i])
            if (item.id === alarmId)
                item.enabled = !item.enabled
            next.push(item)
        }
        root.alarms = next
        root.scheduleSave()
    }

    function deleteAlarm(alarmId: string): void {
        root.alarms = root.alarms.filter(a => a.id !== alarmId)
        root.scheduleSave()
    }

    function setAlarmSound(alarmId: string, soundPath: string): void {
        const next = root.alarms.map(a => a.id === alarmId ? Object.assign({}, a, { sound: soundPath }) : a)
        root.alarms = next
        root.scheduleSave()
    }

    function addAlarm(hour: int, minute: int, label: string, days: var, snoozeMinutes: int, taskType: string, taskDifficulty: string, soundPath = ""): void {
        const newAlarm = {
            id: `alarm-${Date.now()}`,
            hour: hour,
            minute: minute,
            enabled: true,
            label: label.trim() !== "" ? label.trim() : "Alarm",
            days: days || [1, 2, 3, 4, 5],
            snoozeMinutes: snoozeMinutes || 5,
            taskType: taskType || "none",
            taskDifficulty: taskDifficulty || "medium",
            sound: soundPath || "/usr/share/sounds/freedesktop/stereo/alarm-clock-elapsed.oga"
        }
        root.alarms = root.alarms.concat([newAlarm])
        root.scheduleSave()
    }

    function setupChallengeFor(alarmObj): void {
        root.challengeUserInput = ""
        root.challengeMemoryPicked = []
        const t = alarmObj.taskType || "none"
        const diff = alarmObj.taskDifficulty || "medium"

        if (t === "none") {
            root.challengeSolved = true
            root.challengePrompt = "Ready to snooze or dismiss"
            root.challengeAnswer = ""
            return
        }

        root.challengeSolved = false
        if (t === "math") {
            let a = 12, b = 7, c = 19
            if (diff === "easy") {
                a = Math.floor(Math.random() * 15) + 6
                b = Math.floor(Math.random() * 15) + 5
                root.challengePrompt = `${a} + ${b} = ?`
                root.challengeAnswer = String(a + b)
            } else if (diff === "hard") {
                a = Math.floor(Math.random() * 14) + 11
                b = Math.floor(Math.random() * 9) + 6
                c = Math.floor(Math.random() * 40) + 15
                root.challengePrompt = `(${a} × ${b}) + ${c} = ?`
                root.challengeAnswer = String((a * b) + c)
            } else {
                a = Math.floor(Math.random() * 12) + 6
                b = Math.floor(Math.random() * 8) + 4
                c = Math.floor(Math.random() * 20) + 7
                root.challengePrompt = `(${a} × ${b}) + ${c} = ?`
                root.challengeAnswer = String((a * b) + c)
            }
        } else if (t === "typing") {
            const phrases = [
                "rise and shine with focus",
                "today is a great day to build",
                "awake alert and ready now",
                "discipline beats the snooze button"
            ]
            const chosen = phrases[Math.floor(Math.random() * phrases.length)]
            root.challengePrompt = chosen
            root.challengeAnswer = chosen
        } else if (t === "memory") {
            const count = diff === "easy" ? 3 : (diff === "hard" ? 5 : 4)
            const pool = [0, 1, 2, 3, 4, 5, 6, 7, 8]
            const targets = []
            while (targets.length < count && pool.length > 0) {
                const idx = Math.floor(Math.random() * pool.length)
                targets.push(pool[idx])
                pool.splice(idx, 1)
            }
            root.challengeMemoryTargets = targets
            root.challengePrompt = `Memorize the ${count} highlighted tiles!`
            root.challengeMemoryRevealing = true
            memoryRevealTimer.restart()
        }
    }

    Timer {
        id: memoryRevealTimer
        interval: 2200
        onTriggered: {
            root.challengeMemoryRevealing = false
            root.challengePrompt = `Tap the ${root.challengeMemoryTargets.length} tiles that flashed`
        }
    }

    function checkChallengeInput(txt: string): void {
        root.challengeUserInput = txt
        if (!root.activeAlarm)
            return
        if (root.activeAlarm.taskType === "math" || root.activeAlarm.taskType === "typing") {
            if (txt.trim().toLowerCase() === root.challengeAnswer.trim().toLowerCase()) {
                root.challengeSolved = true
            }
        }
    }

    function tapMemoryTile(tileIndex: int): void {
        if (root.challengeMemoryRevealing || root.challengeSolved)
            return
        if (root.challengeMemoryPicked.includes(tileIndex))
            return
        if (root.challengeMemoryTargets.includes(tileIndex)) {
            const next = root.challengeMemoryPicked.concat([tileIndex])
            root.challengeMemoryPicked = next
            if (next.length >= root.challengeMemoryTargets.length) {
                root.challengeSolved = true
                root.challengePrompt = "Memory pattern complete! Unlocked."
            }
        } else {
            // Wrong tile -> flash pattern again briefly!
            root.challengeMemoryPicked = []
            root.challengePrompt = "Wrong tile! Watch the pattern again…"
            root.challengeMemoryRevealing = true
            memoryRevealTimer.restart()
        }
    }

    function triggerAlarm(alarmObj): void {
        root.activeAlarm = alarmObj
        root.setupChallengeFor(alarmObj)
        const snd = (alarmObj && alarmObj.sound) ? alarmObj.sound : "/usr/share/sounds/freedesktop/stereo/alarm-clock-elapsed.oga"
        alarmPlayer.stop()
        alarmPlayer.loops = MediaPlayer.Infinite
        alarmPlayer.source = snd.startsWith("file://") ? snd : `file://${snd}`
        alarmPlayer.play()
        Quickshell.execDetached([
            "notify-send", "-a", "Atrium Clock", "-i", "alarm-clock",
            "Alarm", alarmObj.label || "Alarm ringing"
        ])
    }

    function dismissActiveAlarm(): void {
        if (!root.challengeSolved)
            return
        root.activeAlarm = null
        alarmPlayer.stop()
    }

    function snoozeActiveAlarm(): void {
        if (!root.challengeSolved || !root.activeAlarm)
            return
        const mins = root.activeAlarm.snoozeMinutes || 5
        const lbl = root.activeAlarm.label || "Alarm"
        root.activeAlarm = null
        alarmPlayer.stop()
        TimerService.start(mins * 60 * 1000, `Snoozed: ${lbl}`)
    }

    // Persistent storage in ~/.local/state/quickshell/clock.json
    function scheduleSave(): void {
        if (!root._loadedFromDisk)
            return
        clockSaver.restart()
    }

    readonly property Timer clockSaver: Timer {
        interval: 120
        onTriggered: {
            clockState.alarms = root.alarms
            clockState.pinnedWorldCities = root.pinnedWorldCities
            clockState.customSounds = root.customSounds
            clockFile.writeAdapter()
        }
    }

    readonly property FileView clockFile: FileView {
        id: clockFile
        path: `${SettingsService.stateDirectory}/clock.json`
        onLoaded: {
            root.alarms = Array.isArray(clockState.alarms) ? clockState.alarms : []
            if (Array.isArray(clockState.pinnedWorldCities) && clockState.pinnedWorldCities.length > 0)
                root.pinnedWorldCities = clockState.pinnedWorldCities
            root.customSounds = Array.isArray(clockState.customSounds) ? clockState.customSounds : []
            root._loadedFromDisk = true
        }
        onLoadFailed: error => {
            if (error === FileViewError.FileNotFound) {
                root.alarms = []
                root._loadedFromDisk = true
                clockState.alarms = []
                clockState.pinnedWorldCities = root.pinnedWorldCities
                clockState.customSounds = []
                writeAdapter()
            } else {
                root._loadedFromDisk = true
            }
        }
        JsonAdapter {
            id: clockState
            property var alarms: []
            property var pinnedWorldCities: ["New York", "London", "Paris", "Dubai", "Singapore", "Tokyo", "Sydney"]
            property var customSounds: []
        }
    }

    readonly property bool hasActiveAlarm: {
        const list = root.alarms || []
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].enabled)
                return true
        }
        return false
    }

    // Smart clock tick: 1s only when an alarm is armed (or 30s idle heartbeat)
    Timer {
        interval: root.hasActiveAlarm ? 1000 : 30000
        repeat: true
        running: true
        onTriggered: {
            const d = new Date()
            root.now = d
            if (!root._loadedFromDisk)
                return
            const h = d.getHours()
            const m = d.getMinutes()
            const dow = d.getDay()
            const pad = n => String(n).padStart(2, "0")
            const key = `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(h)}:${pad(m)}`
            if (key !== root.lastTriggeredKey) {
                for (let i = 0; i < root.alarms.length; i++) {
                    const a = root.alarms[i]
                    if (a.enabled && a.hour === h && a.minute === m) {
                        const days = a.days || []
                        if (days.length === 0 || days.includes(dow)) {
                            root.lastTriggeredKey = key
                            root.triggerAlarm(a)
                            break
                        }
                    }
                }
            }
        }
    }
}
