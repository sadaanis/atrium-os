// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   K E R N E L   S E R V I C E                                            │
// │   kernels, sched-ext (scxctl), chwd drivers & system tweaks              │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool loading: false
    property bool busy: false
    property string lastMessage: ""
    property string lastError: ""

    // Kernels
    property string release: ""
    property string activePackage: ""
    property var kernels: []

    // SchedExt (scx)
    property bool scxAvailable: false
    property bool scxLoaderEnabled: false
    property bool scxLoaderActive: false
    property bool scxRunning: false
    property string scxCurrentSched: ""
    property string scxCurrentMode: "Auto"
    property string scxRawStatus: ""
    property string scxDefaultSched: ""
    property string scxDefaultMode: "Auto"
    property var scxSchedulers: []

    // Drivers (chwd)
    property bool chwdAvailable: false
    property var chwdInstalled: []
    property var chwdDetected: []

    // System Tweaks
    property bool ananicyAvailable: false
    property bool ananicyEnabled: false
    property bool ananicyActive: false
    property bool oomdEnabled: false
    property bool rateMirrorsAvailable: false
    property real pacmanCacheMb: 0
    property bool shellyAvailable: false

    Component.onCompleted: root.refresh()

    function refresh(): void {
        if (reader.running)
            return
        root.loading = true
        reader.running = true
    }

    function applyData(data: var): void {
        const ki = data.kernels_info || {}
        root.release = ki.release || ""
        root.activePackage = ki.active_package || ""
        root.kernels = ki.kernels || []

        const scx = data.scx || {}
        root.scxAvailable = !!scx.available
        root.scxLoaderEnabled = !!scx.loader_enabled
        root.scxLoaderActive = !!scx.loader_active
        root.scxRunning = !!scx.running
        root.scxCurrentSched = scx.current_sched || ""
        root.scxCurrentMode = scx.current_mode || "Auto"
        root.scxRawStatus = scx.raw_status || ""
        root.scxDefaultSched = scx.default_sched || ""
        root.scxDefaultMode = scx.default_mode || "Auto"
        root.scxSchedulers = scx.schedulers || []

        const ch = data.chwd || {}
        root.chwdAvailable = !!ch.available
        root.chwdInstalled = ch.installed || []
        root.chwdDetected = ch.detected || []

        const tw = data.tweaks || {}
        root.ananicyAvailable = !!tw.ananicy_available
        root.ananicyEnabled = !!tw.ananicy_enabled
        root.ananicyActive = !!tw.ananicy_active
        root.oomdEnabled = !!tw.oomd_enabled
        root.rateMirrorsAvailable = !!tw.rate_mirrors_available
        root.pacmanCacheMb = Number(tw.pacman_cache_mb || 0)
        root.shellyAvailable = !!tw.shelly_available
    }

    function runOneShot(cmd: var, okNote: string): void {
        if (root.busy)
            return
        root.busy = true
        root.lastError = ""
        root.lastMessage = ""
        const proc = Qt.createQmlObject('import Quickshell.Io; Process { stdout: StdioCollector {}; stderr: StdioCollector {} }', root)
        proc.command = cmd
        proc.exited.connect((code) => {
            root.busy = false
            const err = (proc.stderr.text || proc.stdout.text || "").trim()
            if (code === 0) {
                root.lastMessage = okNote
            } else {
                root.lastError = err || `Command failed with exit code ${code}`
            }
            proc.destroy()
            root.refresh()
        })
        proc.running = true
    }

    function runInTerminal(title: string, shellCmd: string): void {
        const script = `${shellCmd}; echo ""; read -n 1 -s -r -p "Press any key to close..."`
        const proc = Qt.createQmlObject('import Quickshell.Io; Process {}', root)
        proc.command = ["kitty", "--class", "impasto-update", "--title", title, "bash", "-c", script]
        proc.exited.connect(() => {
            proc.destroy()
            root.refresh()
        })
        proc.running = true
    }

    function applyScx(sched: string, mode: string): void {
        if (!sched)
            return
        const m = (mode || "Auto").toLowerCase()
        const verb = root.scxRunning ? "switch" : "start"
        root.runOneShot(["scxctl", verb, "-s", sched, "-m", m], `Active scheduler: scx_${sched} (${mode || "Auto"})`)
    }

    function stopScx(): void {
        root.runOneShot(["scxctl", "stop"], "Stopped active sched-ext scheduler (kernel default restored)")
    }

    function setScxBoot(enabled: bool, defaultSched: string, defaultMode: string): void {
        const schedName = defaultSched ? (defaultSched.startsWith("scx_") ? defaultSched : `scx_${defaultSched}`) : ""
        const modeVal = defaultMode || "Auto"
        const py = [
            "import os, subprocess, sys",
            "en, sched, mode = sys.argv[1], sys.argv[2], sys.argv[3]",
            "os.makedirs('/etc/scx_loader', exist_ok=True)",
            "lines = []",
            "if sched: lines.append(f'default_sched = \"{sched}\"')",
            "if mode: lines.append(f'default_mode = \"{mode}\"')",
            "open('/etc/scx_loader/config.toml', 'w').write('\\n'.join(lines) + '\\n')",
            "subprocess.run(['systemctl', 'enable' if en == '1' else 'disable', 'scx_loader.service'], check=True)",
        ].join("\n")
        root.runOneShot(["pkexec", "python3", "-c", py, enabled ? "1" : "0", schedName, modeVal],
                        enabled ? `Saved boot scheduler ${schedName || "auto"}` : "Disabled scx_loader at boot")
    }

    function installKernel(pkg: string, withHeaders: bool): void {
        if (!/^[a-z0-9._-]+$/.test(pkg))
            return
        const pkgs = withHeaders ? `${pkg} ${pkg}-headers` : pkg
        root.runInTerminal(`Install ${pkg}`, `sudo pacman -S --needed ${pkgs} && sudo limine-mkinitcpio 2>/dev/null || true`)
    }

    function removeKernel(pkg: string): void {
        if (!/^[a-z0-9._-]+$/.test(pkg) || pkg === root.activePackage)
            return
        root.runInTerminal(`Remove ${pkg}`, `sudo pacman -Rns ${pkg} ${pkg}-headers 2>/dev/null || sudo pacman -Rns ${pkg}`)
    }

    function installChwdProfile(profile: string): void {
        if (!/^[a-zA-Z0-9._-]+$/.test(profile))
            return
        root.runInTerminal(`Install Driver: ${profile}`, `sudo chwd -i ${profile}`)
    }

    function autoConfigureDrivers(): void {
        root.runInTerminal("Auto-Configure Hardware Drivers (chwd)", "sudo chwd -a")
    }

    function toggleAnanicy(enable: bool): void {
        const action = enable ? "enable" : "disable"
        root.runOneShot(["pkexec", "systemctl", action, "--now", "ananicy-cpp.service"],
                        enable ? "ananicy-cpp enabled & started" : "ananicy-cpp stopped & disabled")
    }

    function rateMirrors(): void {
        root.runInTerminal("Rate Fastest CachyOS Mirrors", "sudo cachyos-rate-mirrors")
    }

    function cleanPacmanCache(): void {
        root.runInTerminal("Clean Pacman Package Cache", "sudo paccache -rk2 && sudo pacman -Sc")
    }

    function openSoftwareManager(): void {
        Quickshell.execDetached(["anidos-app", "shelly"])
    }

    readonly property Process reader: Process {
        command: [Quickshell.shellPath("scripts/kernel_scx.py")]
        stdout: StdioCollector {
            onStreamFinished: {
                root.loading = false
                if (!text || text.trim() === "")
                    return
                try {
                    root.applyData(JSON.parse(text))
                } catch (e) {
                    root.lastError = `KernelService parse error: ${e}`
                }
            }
        }
    }
}
