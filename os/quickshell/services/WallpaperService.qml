// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   W A L L P A P E R   S E R V I C E                                      │
// │   wallpaper listing and application                                      │
// │                                                                          │
// │   github.com/andreumassanet/impasto                                      │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

// Lists the bundled wallpapers and the animated ones, and applies them. Emits
// `applied` instead of calling ThemeService, so the dependency only runs one
// way.
//
// An animated wallpaper is a video mpvpaper plays over a still of it (its
// poster) that awww shows. `currentWallpaper` is always a picture — the
// poster while a video plays — so everything that draws the wallpaper keeps
// drawing one kind of file; `currentMotion` is the video, or empty.
QtObject {
    id: root

    signal applied(string path)

    readonly property string script: Quickshell.shellPath("scripts/theme_manager.py")

    property var wallpapers: []
    // `{ name, path, poster }`, from the `animated` folder beside the stills.
    property var animated: []
    // Stills, animated videos, and HTML / Wallpaper Engine web wallpapers combined
    property var webWallpapers: []
    readonly property var allWallpapers: root.wallpapers.concat(root.animated).concat(root.webWallpapers)
    property string currentWallpaper: ""
    property string currentMotion: ""
    property bool scanning: false

    // What was picked: the video/web wallpaper while one plays, else the picture.
    readonly property string chosen: root.currentMotion || root.currentWallpaper

    readonly property var motionExtensions: /\.(mp4|webm|mkv|mov|gif)$/i
    readonly property var webExtensions: /\.(html|htm|zip)$/i

    function isWeb(path: string): bool {
        if (!path) return false
        return root.webExtensions.test(path) || /project\.json$/i.test(path) || path.indexOf("/wallpapers/web/") >= 0
    }

    function isMotion(path: string): bool {
        return root.motionExtensions.test(path) || root.isWeb(path)
    }

    readonly property Process webProcess: Process {
        command: [root.script, "list-web"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const list = root.parseJson(text)
                if (Array.isArray(list))
                    root.webWallpapers = list
            }
        }
    }

    readonly property Process scanProcess: Process {
        command: [root.script, "list-wallpapers"]
        running: true
        onExited: root.scanning = false
        stdout: StdioCollector {
            onStreamFinished: {
                const list = root.parseJson(text)
                if (Array.isArray(list))
                    root.wallpapers = list
            }
        }
    }

    // Posters are made on the first listing, so this one can take a second.
    readonly property Process animatedProcess: Process {
        command: [root.script, "list-animated"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const list = root.parseJson(text)
                if (Array.isArray(list))
                    root.animated = list
            }
        }
    }

    readonly property Process currentProcess: Process {
        command: [root.script, "get-state"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const state = root.parseJson(text)
                if (state) {
                    if (state.currentWallpaper)
                        root.currentWallpaper = state.currentWallpaper
                    root.currentMotion = state.currentMotion ?? ""
                }
                if (root.asked !== "") {
                    root.asked = ""
                    root.applied(root.currentWallpaper)
                }
            }
        }
    }

    // A video's poster is only known once the script has made it, so the
    // state is read back before anything repaints.
    property string asked: ""

    readonly property Process applyProcess: Process {
        onExited: exitCode => {
            if (exitCode === 0) {
                root.currentProcess.running = true
            } else {
                console.warn("Could not apply wallpaper:", root.asked)
                // the warning alone only reaches the log
                OsdService.requested("󰀦", "Could not apply wallpaper", -1)
                // `apply` named it already: read back what is really up
                root.asked = ""
                root.currentProcess.running = true
            }
        }
    }

    // ── RESTORE AT LOGIN ────────────────────────────────────────────────────
    //
    // awww's own cache stores the resolved path and breaks if the file moves,
    // so restore from the shell's record, which points at the copy in the
    // data directory. The script only paints outputs that show nothing, so a
    // shell restart does not repaint; it exits 3 while the daemon is still
    // starting (quickshell is launched first), hence the retry.
    readonly property Process restoreProcess: Process {
        command: [root.script, "restore"]
        running: true
        onExited: exitCode => {
            if (exitCode === 3 && restoreRetry.tries < 8) {
                restoreRetry.tries += 1
                restoreRetry.restart()
            }
        }
    }

    readonly property Timer restoreRetry: Timer {
        property int tries: 0
        interval: 1500
        onTriggered: root.restoreProcess.running = true
    }

    // ── HOTPLUG ─────────────────────────────────────────────────────────────
    //
    // awww does not paint outputs added after the wallpaper was set. The
    // restore above only touches empty outputs, so rerun it.
    readonly property Connections hotplug: Connections {
        target: Hyprland

        function onRawEvent(event): void {
            if (event.name === "monitoradded" || event.name === "monitoraddedv2")
                root.arriving.restart()
        }
    }

    // One hotplug emits several events, and awww needs a moment to see the
    // new output.
    readonly property Timer arriving: Timer {
        interval: 700
        onTriggered: {
            root.restoreRetry.tries = 0
            root.restoreProcess.running = true
        }
    }

    function parseJson(text: string): var {
        if (!text || text.trim() === "")
            return null
        try {
            return JSON.parse(text)
        } catch (error) {
            console.warn("Cannot parse the wallpaper list:", error)
            return null
        }
    }

    function scan(): void {
        root.scanning = true
        root.scanProcess.running = false
        root.scanProcess.running = true
        root.animatedProcess.running = false
        root.animatedProcess.running = true
        root.webProcess.running = false
        root.webProcess.running = true
    }

    property bool picking: false

    readonly property Process pickProcess: Process {
        command: [root.script, "pick-wallpaper"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.picking = false
                const res = root.parseJson(text)
                if (res && res.ok && res.path) {
                    if (res.isWeb) {
                        const existing = root.webWallpapers.filter(w => w.path !== res.path)
                        existing.unshift({
                            name: res.name,
                            path: res.path,
                            poster: res.poster || "",
                            isWeb: true
                        })
                        root.webWallpapers = existing
                    } else {
                        root.scan()
                    }
                    root.currentProcess.running = false
                    root.currentProcess.running = true
                    root.applied(res.path)
                }
            }
        }
        onExited: root.picking = false
    }

    function pickAndAdd(): void {
        if (root.picking) return
        root.picking = true
        root.pickProcess.running = true
    }

    function addFile(path: string): void {
        root.applyProcess.command = [root.script, "add-wallpaper", path]
        root.applyProcess.running = true
    }

    // ── TRANSITIONS ─────────────────────────────────────────────────────────
    //
    // awww transition types under the shell's labels. `random` picks from
    // these rows rather than using awww's own, which can pick `none`.
    readonly property var transitions: [
        { id: "fade",   label: "Fade",   type: "fade" },
        { id: "wipe",   label: "Wipe",   type: "wipe" },
        { id: "wave",   label: "Wave",   type: "wave" },
        { id: "circle", label: "Circle", type: "center" },
        { id: "outer",  label: "Outer",  type: "outer" },
        { id: "none",   label: "None",   type: "none" },
        { id: "random", label: "Random", type: "" }
    ]

    function transitionType(id: string): string {
        if (id === "random") {
            const pool = root.transitions.filter(entry => entry.type !== "" && entry.type !== "none")
            return pool[Math.floor(Math.random() * pool.length)].type
        }
        const entry = root.transitions.find(entry => entry.id === id)
        return entry && entry.type !== "" ? entry.type : "wipe"
    }

    function setWallpaper(path: string): void {
        apply(path)
    }

    function apply(path: string): void {
        if (!path)
            return
        if (root.isMotion(path)) {
            root.currentMotion = path
        } else {
            root.currentMotion = ""
            root.currentWallpaper = path
        }
        root.asked = path
        root.applyProcess.command = [root.script, "set-wallpaper", path,
                                     root.transitionType(SettingsService.wallpaperTransition)]
        root.applyProcess.running = true
    }

    // ── PER-WORKSPACE FULLSCREEN PAUSE FOR MPVPAPER ─────────────────────────
    // Only pause animated wallpaper when the *currently visible* workspace
    // has a fullscreen window (fullscreen >= 2), never across all workspaces!
    property bool _motionPaused: false
    readonly property string mpvSockPath: `${Quickshell.env("XDG_RUNTIME_DIR") || "/run/user/1000"}/mpvpaper.sock`

    readonly property Timer motionPauseDebounce: Timer {
        interval: 120
        repeat: false
        onTriggered: root.syncMotionFullscreen()
    }

    function syncMotionFullscreen(): void {
        if (!root.currentMotion)
            return
        const activeWs = Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : -1
        let covered = false
        if (activeWs > 0 && Hyprland.toplevels && Hyprland.toplevels.values) {
            for (const top of Hyprland.toplevels.values) {
                const ipc = top?.lastIpcObject
                if (!ipc) continue
                const wsId = ipc.workspace?.id ?? -1
                if (wsId === activeWs && (ipc.fullscreen ?? 0) >= 2) {
                    covered = true
                    break
                }
            }
        }
        if (covered === root._motionPaused)
            return
        root._motionPaused = covered
        const payload = JSON.stringify({ command: ["set_property", "pause", covered] })
        Quickshell.execDetached([
            "python3", "-c",
            "import socket,sys,os; p=sys.argv[1]; os.path.exists(p) and (lambda s: (s.settimeout(0.4), s.connect(p), s.sendall((sys.argv[2]+'\\n').encode()), s.close()))(socket.socket(socket.AF_UNIX,socket.SOCK_STREAM))",
            root.mpvSockPath, payload
        ])
    }

    readonly property Connections motionPauseConn: Connections {
        target: Hyprland
        function onFocusedWorkspaceChanged(): void { root.motionPauseDebounce.restart() }
        function onRawEvent(event): void {
            if (!event || !event.name) return
            if (event.name === "fullscreen" || event.name === "workspace" || event.name === "workspacev2" || event.name === "closewindow")
                root.motionPauseDebounce.restart()
        }
    }
}
