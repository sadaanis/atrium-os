// ╭──────────────────────────────────────────────────────────────────────────╮
// │   A T R I U M   O S   I N S T A L L E R                                  │
// │   fullscreen · frosted Atrium glass · native Qt6/QML · Zero Calamares    │
// ╰──────────────────────────────────────────────────────────────────────────╯
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Io

ShellRoot {
    id: app

    // ── environment ─────────────────────────────────────────────────────────
    readonly property bool dry: Quickshell.env("ANID_DRY") === "1"
    readonly property string backend: Quickshell.env("ANID_BACKEND") || "/usr/share/anid/installer/installer_backend.py"
    readonly property string assets: "file://" + (Quickshell.env("ANID_ASSETS") || "/usr/share/atrium/branding")

    // ── palette (Atrium OS Clean Architectural Split-Pane) ──────────────────
    readonly property color cBg: "#0b0b0d"
    readonly property color cCard: Qt.rgba(0.08, 0.08, 0.095, 0.88)
    readonly property color cGlass: Qt.rgba(1, 1, 1, 0.055)
    readonly property color cGlassHover: Qt.rgba(1, 1, 1, 0.10)
    readonly property color cGlassSel: Qt.rgba(0.039, 0.518, 1.0, 0.18)
    readonly property color cText: "#f5f5f7"
    readonly property color cMuted: "#98989f"
    readonly property color cLine: Qt.rgba(1, 1, 1, 0.08)
    readonly property color cRimTop: Qt.rgba(1, 1, 1, 0.12)
    readonly property color cAccent: "#0a84ff"
    readonly property color cAccent2: "#0a84ff"
    readonly property color cCyan: "#409cff"
    readonly property color cOk: "#30d158"
    readonly property color cWarn: "#ff453a"
    readonly property string font: "Inter"

    // ── state ───────────────────────────────────────────────────────────────
    property int step: dry ? parseInt(Quickshell.env("ANID_STEP") || "0") : 0
    readonly property var stepNames: ["Network", "Location", "Desktop", "Apps", "Storage", "Account", "Install"]

    // Network / Wi-Fi state
    property var wifiNetworks: []
    property bool wifiScanning: false
    property bool wifiConnecting: false
    property string wifiPassword: ""
    property string selectedSsid: ""
    property string wifiError: ""
    property bool isOnline: false
    property string activeConnection: ""

    // Location / Timezone state
    property string locale: "en_US.UTF-8"
    property string keymap: "us"
    property string timezone: "UTC"
    property string tzCity: "UTC"
    property string tzCountry: ""
    property real tzLat: 51.5074
    property real tzLon: 0.1278
    property var tzData: []
    property string tzFilter: ""

    // Desktop Environment & Bootloader state
    property string desktopEnv: "anidos"
    property string preset: "anidos"     // "anidos", "macos", "windows", "hyprland-classic"
    property string bootloader: "limine" // "limine", "grub", "systemd-boot"

    // Features & granular toggleable/sub-toggleable Apps catalog
    property bool fGaming: false
    property bool fOffice: true
    property bool fContainers: false
    property bool fOnlyOffice: true
    property bool fVscodium: false
    property string aiSize: "small"
    property var appSelections: ({
        "onlyoffice-bin": true,
        "obsidian": false,
        "libreoffice-fresh": false,
        "vscodium-bin": false,
        "docker": false,
        "podman": false,
        "vesktop": false,
        "telegram-desktop": false,
        "signal-desktop": false,
        "steam": false,
        "lutris": false,
        "mangohud": false,
        "gamemode": false,
        "obs-studio": false,
        "gimp": false,
        "blender": false,
        "kdenlive": false
    })
    property var expandedGroups: ({ "browsers": true, "office": true, "dev": true, "comms": false, "gaming": false, "creative": false, "media": false, "utils": false })
    readonly property var appGroups: [
        {
            id: "browsers", icon: "󰖟", name: "Browsers & Web", desc: "Fast, private desktop web browsers",
            apps: [
                { pkg: "firefox",           name: "Firefox",             desc: "Fast, open-source private browser" },
                { pkg: "zen-browser-bin",   name: "Zen Browser",         desc: "Calm workspace-focused Firefox browser" },
                { pkg: "brave-bin",         name: "Brave",               desc: "Privacy-shielded Chromium browser" },
                { pkg: "google-chrome",     name: "Google Chrome",       desc: "Standard web & Google Workspace browser" }
            ]
        },
        {
            id: "office", icon: "󰈙", name: "Productivity & Office", desc: "Documents, spreadsheets, notes & knowledge bases",
            apps: [
                { pkg: "onlyoffice-bin",    name: "OnlyOffice Suite",    desc: "Full MS Office compatible docs, sheets & slides" },
                { pkg: "obsidian",          name: "Obsidian",            desc: "Local-first Markdown knowledge graph" },
                { pkg: "libreoffice-fresh", name: "LibreOffice Fresh",   desc: "Classic open-source office suite" },
                { pkg: "thunderbird",       name: "Thunderbird",         desc: "Desktop email, contacts & calendar client" }
            ]
        },
        {
            id: "dev", icon: "󰨞", name: "Developer Tools", desc: "Editors, containers, runtimes & Git tools",
            apps: [
                { pkg: "vscodium-bin",      name: "VSCodium IDE",        desc: "Telemetry-free VS Code editor" },
                { pkg: "zed",               name: "Zed",                 desc: "GPU-accelerated multiplayer code editor" },
                { pkg: "docker",            name: "Docker & Compose",    desc: "Industry-standard container engine" },
                { pkg: "podman",            name: "Podman",              desc: "Rootless daemonless container runtime" },
                { pkg: "github-cli",        name: "GitHub CLI (gh)",     desc: "Manage PRs, issues & repos from terminal" }
            ]
        },
        {
            id: "comms", icon: "󰭹", name: "Communication", desc: "Chat, voice, video & secure messaging",
            apps: [
                { pkg: "vesktop",           name: "Vesktop (Discord)",   desc: "Lightweight Wayland Discord client with Vencord" },
                { pkg: "telegram-desktop",  name: "Telegram",            desc: "Fast native desktop messenger" },
                { pkg: "signal-desktop",    name: "Signal",              desc: "End-to-end encrypted private messaging" },
                { pkg: "slack-desktop",     name: "Slack",               desc: "Team workspace messaging & huddles" }
            ]
        },
        {
            id: "gaming", icon: "󰺵", name: "Gaming & Emulation", desc: "Launchers, overlays, Proton & frame pacing",
            apps: [
                { pkg: "steam",             name: "Steam",               desc: "PC gaming library with Proton compatibility" },
                { pkg: "lutris",            name: "Lutris",              desc: "Unified launcher for Epic, GOG & Wine games" },
                { pkg: "heroic-games-launcher-bin", name: "Heroic Games", desc: "Native Epic, GOG & Amazon launcher" },
                { pkg: "mangohud",          name: "MangoHud",            desc: "Real-time FPS, frametime & GPU telemetry HUD" },
                { pkg: "gamemode",          name: "Feral GameMode",      desc: "Automatic CPU governor & I/O priority boost" }
            ]
        },
        {
            id: "creative", icon: "󰏘", name: "Creative & Design", desc: "Recording, image editing, 3D & video production",
            apps: [
                { pkg: "obs-studio",        name: "OBS Studio",          desc: "Hardware-accelerated screen recording & streaming" },
                { pkg: "gimp",              name: "GIMP",                desc: "Raster image editor & photo retouching" },
                { pkg: "krita",             name: "Krita",               desc: "Digital painting & illustration studio" },
                { pkg: "inkscape",          name: "Inkscape",            desc: "Vector graphics & SVG illustration" },
                { pkg: "blender",           name: "Blender",             desc: "3D modeling, sculpting & rendering studio" },
                { pkg: "kdenlive",          name: "Kdenlive",            desc: "Multi-track nonlinear video editor" }
            ]
        },
        {
            id: "media", icon: "󰝚", name: "Audio & Video", desc: "Streaming music, players & podcasts",
            apps: [
                { pkg: "spotify",           name: "Spotify",             desc: "Music & podcasts streaming client" },
                { pkg: "vlc",               name: "VLC Media Player",    desc: "Play any local video, audio or stream" },
                { pkg: "mpv",               name: "mpv",                 desc: "Minimal hardware-decoded video player" },
                { pkg: "audacity",          name: "Audacity",            desc: "Multi-track audio editor & recorder" }
            ]
        },
        {
            id: "utils", icon: "󰒓", name: "System & Utilities", desc: "Disks, backups, remote access & power tools",
            apps: [
                { pkg: "btop",              name: "btop++",              desc: "Modern terminal system resource monitor" },
                { pkg: "gparted",           name: "GParted",             desc: "Graphical disk partition editor" },
                { pkg: "localsend-bin",     name: "LocalSend",           desc: "Cross-platform LAN AirDrop alternative" },
                { pkg: "tailscale",         name: "Tailscale",           desc: "Zero-config WireGuard mesh VPN" },
                { pkg: "bitwarden",         name: "Bitwarden",           desc: "Open-source password manager" }
            ]
        }
    ]

    function isAppChecked(pkg) { return !!app.appSelections[pkg] }
    function toggleAppPkg(pkg) {
        const next = Object.assign({}, app.appSelections)
        next[pkg] = !next[pkg]
        app.appSelections = next
    }
    function groupCheckState(grp) {
        let on = 0
        for (let i = 0; i < grp.apps.length; i++) if (app.appSelections[grp.apps[i].pkg]) on++
        return on === 0 ? 0 : (on === grp.apps.length ? 2 : 1)
    }
    function toggleAppGroup(grp) {
        const turnOn = app.groupCheckState(grp) < 2
        const next = Object.assign({}, app.appSelections)
        for (let i = 0; i < grp.apps.length; i++) next[grp.apps[i].pkg] = turnOn
        app.appSelections = next
    }
    function toggleGroupExpand(gid) {
        const next = Object.assign({}, app.expandedGroups)
        next[gid] = !next[gid]
        app.expandedGroups = next
    }
    function selectedDeferredPackages() {
        const out = []
        for (const k in app.appSelections) if (app.appSelections[k]) out.push(k)
        return out
    }

    property real asciiPhase: 0.0
    property string asciiFrame: ""
    property int showcaseIdx: 0
    readonly property var installShowcase: [
        { icon: "󰣇", badge: "Super + Space", img: "previews/preset-anidos.png", title: "Dynamic Island & Glass Dock", desc: "Your dock, notifications, media & quick controls live seamlessly inside one adaptive glass island." },
        { icon: "󰋊", badge: "Super + U",     img: "previews/app-treemaps.png", title: "Task Manager Treemaps", desc: "Visualize Disk, RAM, and CPU usage in real time with safe Trash staging powered by native Rust." },
        { icon: "󰠮", badge: "Super + S",     img: "previews/app-notes.png",    title: "Notes & Markdown Studio", desc: "Default editor for .md and .txt files with live split preview, sticky notes, and synced task boards." },
        { icon: "󰏗", badge: "Atrium Store",  img: "previews/app-store.png",    title: "Native Atrium App Store", desc: "Install Arch, AUR, and Flatpak apps natively in Rust with strict verification and seamless authentication." }
    ]

    // Storage & partitioning state
    property string disk: ""
    property string diskName: ""
    property string diskPtable: "gpt"
    property string installMode: "clean" // "clean", "alongside", "custom"
    property int customSizeGb: 64
    property int diskTotalGb: 64
    property int diskFreeGb: 0
    property int diskAvailableFreeGb: 0
    property int diskUnallocatedGb: 0
    property int diskShrinkableGb: 0
    property string otherOsName: "Other OS"
    property int otherOsUsedGb: 0
    property int otherOsTotalGb: 0
    property bool diskHasWin: false
    property bool diskHasParts: false
    property var diskPartitions: []
    property var diskFreeBlocks: []
    property string diskEspPart: ""
    property string shrinkPart: ""
    property string customRootPart: ""
    property string customEfiPart: ""
    property bool formatCustomEfi: false
    property bool encrypt: false
    property string encPass: ""
    property var disks: []
    property bool scanningDisks: false

    // Account state
    property string fullName: ""
    property string username: ""
    property string hostname: "atrium"
    property string password: ""
    property string password2: ""
    property bool userEditedName: false

    // Hardware & system state
    property var hw: ({ ram_mb: 0, cpu: "", gpu: "", uefi: true, online: false })
    property bool confirming: false
    property bool installing: false
    property bool finished: false
    property string failure: ""
    property real progress: 0
    property string phase: "Preparing"
    property string logText: ""
    property bool showLog: false
    property real installStartMs: 0
    property real installElapsedSec: 0

    readonly property var languages: [
        ["English (US)", "en_US.UTF-8"], ["English (UK)", "en_GB.UTF-8"], ["Español", "es_ES.UTF-8"],
        ["Français", "fr_FR.UTF-8"], ["Deutsch", "de_DE.UTF-8"], ["Italiano", "it_IT.UTF-8"],
        ["Português (Brasil)", "pt_BR.UTF-8"], ["Русский", "ru_RU.UTF-8"], ["Türkçe", "tr_TR.UTF-8"],
        ["Polski", "pl_PL.UTF-8"], ["日本語", "ja_JP.UTF-8"], ["简体中文", "zh_CN.UTF-8"],
        ["한국어", "ko_KR.UTF-8"], ["العربية", "ar_SA.UTF-8"], ["हिन्दी", "hi_IN.UTF-8"]
    ]
    readonly property var keymaps: [
        ["US English", "us"], ["UK English", "gb"], ["Spanish", "es"], ["Latin American", "latam"],
        ["French", "fr"], ["German", "de"], ["Italian", "it"], ["Portuguese (Brazil)", "br"],
        ["Russian", "ru"], ["Turkish", "tr"], ["Polish", "pl"], ["Japanese", "jp"], ["Arabic", "ara"]
    ]

    readonly property var desktopOptions: [
        { id: "anidos", preset: "anidos", name: "Atrium Signature", tag: "Frosted glass Dynamic Island · built-in dock · tiled Hyprland", preview: "previews/preset-anidos.gif", fallback: "previews/preset-anidos.png", c1: "#01d2fb", c2: "#6228df", offline: true },
        { id: "anidos_mac", preset: "macos", name: "macOS Style", tag: "Top menu bar · floating glass dock · traffic-light titlebars", preview: "previews/preset-macos.gif", fallback: "previews/preset-macos.png", c1: "#01d2fb", c2: "#0b80ea", offline: true },
        { id: "anidos_win", preset: "windows", name: "Windows 11 Style", tag: "Centered bottom taskbar · start hub · floating windows", preview: "previews/preset-windows.gif", fallback: "previews/preset-windows.png", c1: "#0b80ea", c2: "#6228df", offline: true },
        { id: "anidos_omarchy", preset: "hyprland-classic", name: "Hyprland Classic", tag: "Keyboard-first native Atrium tiling · crisp Waybar · clean chrome", preview: "previews/preset-omarchy.gif", fallback: "previews/preset-omarchy.png", c1: "#01d2fb", c2: "#6228df", offline: true }
    ]
    readonly property var currentDesktopOption: {
        for (let i = 0; i < desktopOptions.length; i++)
            if (desktopOptions[i].preset === preset) return desktopOptions[i]
        return desktopOptions[0]
    }

    readonly property var bootloaderOptions: [
        { id: "limine", name: "Limine Bootloader", tag: "Recommended · Ultra-fast · Btrfs Snapper rollbacks · Dual-boot & Offline Ready", badge: "Recommended · Offline", offline: true },
        { id: "grub", name: "GRUB 2", tag: "Classic universal bootloader · os-prober Windows detection · Offline Ready", badge: "Offline Ready", offline: true },
        { id: "systemd-boot", name: "systemd-boot", tag: "Minimalist UEFI boot manager built into systemd · Offline Ready", badge: "UEFI · Offline", offline: true }
    ]

    function fmtSize(b) { return b >= 1e12 ? (b / 1e12).toFixed(1) + " TB" : Math.round(b / 1e9) + " GB" }
    function fmtTime(sec) {
        const s = Math.max(0, Math.round(sec))
        const m = Math.floor(s / 60), r = s % 60
        return (m < 10 ? "0" : "") + m + ":" + (r < 10 ? "0" : "") + r
    }
    function slug(s) { return s.toLowerCase().replace(/[^a-z0-9]+/g, "").substring(0, 24) }
    function pwOk() { return password.length >= 4 && password === password2 }
    function userOk() { return /^[a-z_][a-z0-9_-]{0,30}$/.test(username) && fullName.length > 0 && /^[a-z0-9][a-z0-9-]*$/.test(hostname) }

    function selectedShrinkCapGb() {
        const gapMax = (diskFreeBlocks || []).reduce((mx, fb) => Math.max(mx, Math.floor(fb.size_gb || 0)), 0)
        const sp = (diskPartitions || []).find(p => p.path === shrinkPart)
        const partCap = sp ? Math.floor(sp.shrinkable_gb || 0) : 0
        return Math.max(gapMax, partCap, diskAvailableFreeGb)
    }

    function canNext() {
        if (step === 0 || step === 1 || step === 3) return true
        if (step === 2) {
            if (desktopEnv !== "anidos" && !isOnline) return false
            return true
        }
        if (step === 4) {
            if (encrypt && encPass.length < 4) return false
            if (installMode === "custom") {
                if (!customRootPart) return false
                if (hw.uefi && (!customEfiPart || customEfiPart === customRootPart)) return false
                return true
            }
            if (disk === "") return false
            if (installMode === "alongside") {
                const cap = selectedShrinkCapGb()
                return cap >= 20 && customSizeGb >= 20 && customSizeGb <= cap
            }
            return true
        }
        if (step === 5) return userOk() && pwOk()
        return true
    }

    // Timezone lookup by coordinate
    function pickClosestTz(lat, lon) {
        if (!tzData || tzData.length === 0) return
        var best = tzData[0]
        var minDist = 999999999
        for (var i = 0; i < tzData.length; i++) {
            var z = tzData[i]
            var dLat = z.lat - lat
            var dLon = z.lon - lon
            var dist = dLat * dLat + dLon * dLon
            if (dist < minDist) {
                minDist = dist
                best = z
            }
        }
        if (best) {
            app.timezone = best.name
            app.tzCity = best.city
            app.tzCountry = best.country
            app.tzLat = best.lat
            app.tzLon = best.lon
        }
    }

    function setTzByName(tzName) {
        if (!tzData || tzData.length === 0) {
            app.timezone = tzName
            return
        }
        for (var i = 0; i < tzData.length; i++) {
            if (tzData[i].name === tzName) {
                var z = tzData[i]
                app.timezone = z.name
                app.tzCity = z.city
                app.tzCountry = z.country
                app.tzLat = z.lat
                app.tzLon = z.lon
                return
            }
        }
        app.timezone = tzName
    }

    function scanWifi() {
        wifiScanning = true
        wifiError = ""
        wifiScanProc.running = true
        netStatusProc.running = true
    }

    function connectWifi(ssid, pw) {
        wifiConnecting = true
        wifiError = ""
        selectedSsid = ssid
        wifiConnectProc.command = ["python3", app.backend, "wifi-connect", ssid, pw]
        wifiConnectProc.running = true
    }

    Component.onCompleted: {
        scanWifi()
        if (dry && Quickshell.env("ANID_AUTOSTART") === "1") {
            disk = "/dev/nvme0n1"; diskName = "Test disk"; fullName = "Ada Lovelace"; username = "ada"; password = "test"
            startInstall()
        }
    }

    function selectDisk(d0) {
        if (!d0) return
        app.disk = d0.path || ""
        app.diskName = d0.name || "Disk"
        app.diskPtable = d0.ptable || "gpt"
        app.diskTotalGb = d0.size_gb || Math.floor((d0.size || 0) / 1e9)
        app.diskFreeGb = d0.free_gb || 0
        app.diskAvailableFreeGb = d0.available_free_gb !== undefined ? d0.available_free_gb : (d0.free_gb || 0)
        app.diskUnallocatedGb = d0.unallocated_gb || 0
        app.diskShrinkableGb = d0.shrinkable_gb || 0
        app.otherOsName = d0.other_os_name || (d0.has_windows ? "Windows" : "Other OS")
        app.otherOsUsedGb = d0.other_os_used_gb || 0
        app.otherOsTotalGb = d0.other_os_total_gb || 0
        app.diskHasWin = !!d0.has_windows
        app.diskHasParts = !!d0.has_partitions
        app.diskPartitions = d0.partitions || []
        app.diskFreeBlocks = d0.free_blocks || []
        app.diskEspPart = d0.esp_part || ""
        app.shrinkPart = d0.best_shrink_part || ""

        // Seed manual partition choices intelligently
        const rootCand = (app.diskPartitions || []).find(p => p.can_root)
        app.customRootPart = rootCand ? rootCand.path : ""
        app.customEfiPart = app.diskEspPart
        app.formatCustomEfi = false

        if (app.diskHasWin || app.diskHasParts) {
            app.installMode = "alongside"
            const cap = app.selectedShrinkCapGb()
            app.customSizeGb = cap >= 20 ? Math.min(120, Math.max(20, Math.floor(cap * 0.75))) : 20
        } else {
            app.installMode = "clean"
            app.customSizeGb = app.diskTotalGb
        }
    }

    function rescanDisks() {
        app.scanningDisks = true
        disksProc.running = true
    }

    function startInstall() {
        confirming = false; step = 6; installing = true; finished = false; failure = ""; progress = 0
        installStartMs = Date.now(); installElapsedSec = 0
        logText = "Starting Atrium OS v1.0 installer...\n"
        const cfg = {
            disk: disk, locale: locale, keymap: keymap, timezone: timezone, preset: preset,
            desktopEnv: "anidos", bootloader: "limine",
            encrypt: encrypt, encPass: encPass, fullName: fullName, username: username,
            hostname: hostname, password: password,
            bundles: { gaming: isAppChecked("steam"), office: isAppChecked("onlyoffice-bin") || isAppChecked("libreoffice-fresh"), containers: isAppChecked("docker") || isAppChecked("podman") },
            optionalApps: { onlyoffice: isAppChecked("onlyoffice-bin"), vscodium: isAppChecked("vscodium-bin") },
            selectedPackages: app.selectedDeferredPackages(),
            ai: aiSize,
            installMode: installMode,
            shrinkPart: shrinkPart,
            customRootPart: customRootPart,
            customEfiPart: customEfiPart,
            formatCustomEfi: formatCustomEfi,
            sizeGb: installMode === "alongside" ? customSizeGb : (customSizeGb < diskTotalGb ? customSizeGb : 0)
        }
        writer.command = ["python3", "-c", "import sys; open('/tmp/anid-install.json', 'w').write(sys.argv[1])", JSON.stringify(cfg)]
        writer.running = true
    }

    Timer {
        interval: 500
        repeat: true
        running: app.installing
        onTriggered: if (app.installStartMs > 0) app.installElapsedSec = (Date.now() - app.installStartMs) / 1000.0
    }

    Timer {
        interval: 120
        repeat: true
        running: app.step === 6 && !app.finished
        triggeredOnStart: true
        onTriggered: {
            if (asciiProc.running) return
            app.asciiPhase = (app.asciiPhase + 0.14) % 62.8318
            asciiProc.command = ["anid-ascii", "--frame", app.asciiPhase.toFixed(2), "--width", "28", "--plain", "--compact"]
            asciiProc.running = true
        }
    }

    Timer {
        interval: 4800
        repeat: true
        running: app.step === 6 && app.installing
        onTriggered: app.showcaseIdx = (app.showcaseIdx + 1) % app.installShowcase.length
    }

    Process {
        id: asciiProc
        stdout: StdioCollector {
            onStreamFinished: if (text && text.length > 0) app.asciiFrame = text
        }
    }

    // ── processes ───────────────────────────────────────────────────────────
    Process {
        id: infoProc
        command: ["python3", app.backend, "info"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const j = JSON.parse(text)
                    app.hw = j
                    app.isOnline = !!j.online
                    if (j.timezones_data && j.timezones_data.length > 0) {
                        app.tzData = j.timezones_data
                        if (j.timezone) app.setTzByName(j.timezone)
                    }
                } catch (e) { console.warn("info parse failed: " + e) }
            }
        }
    }

    Process {
        id: netStatusProc
        command: ["python3", app.backend, "net-status"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const j = JSON.parse(text)
                    app.isOnline = !!j.online
                    app.activeConnection = j.connection || ""
                } catch (e) { console.warn("net-status parse failed: " + e) }
            }
        }
    }

    Process {
        id: wifiScanProc
        command: ["python3", app.backend, "wifi-scan"]
        running: false
        onRunningChanged: if (!running) app.wifiScanning = false
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    app.wifiNetworks = JSON.parse(text)
                } catch (e) { console.warn("wifi-scan parse failed: " + e) }
            }
        }
    }

    Process {
        id: wifiConnectProc
        command: ["python3", app.backend, "wifi-connect", "", ""]
        running: false
        onRunningChanged: if (!running) {
            app.wifiConnecting = false
            app.scanWifi()
        }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const j = JSON.parse(text)
                    if (j.success) {
                        app.isOnline = true
                        app.activeConnection = j.ssid
                        app.wifiError = ""
                    } else {
                        app.wifiError = j.error || "Connection failed. Please check password."
                    }
                } catch (e) { app.wifiError = "Connection error: " + text }
            }
        }
    }

    Process {
        id: disksProc
        command: ["sh", "-c", "sudo -n python3 \"$@\" 2>/dev/null || python3 \"$@\"", "--", app.backend, "disks"]
        running: true
        onRunningChanged: if (!running) app.scanningDisks = false
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    app.disks = JSON.parse(text)
                    if (app.disks.length > 0) {
                        app.disks.sort((a, b) => {
                            const kA = a.kind === "NVMe" ? 0 : (a.kind === "USB" ? 2 : 1)
                            const kB = b.kind === "NVMe" ? 0 : (b.kind === "USB" ? 2 : 1)
                            return kA - kB
                        })
                        const match = app.disks.find(d => d.path === app.disk) || app.disks[0]
                        app.selectDisk(match)
                    }
                } catch (e) { console.warn("disks parse failed: " + e + " len=" + text.length) }
            }
        }
    }

    Process {
        id: writer
        command: ["python3", "-c", "import sys; open('/tmp/anid-install.json', 'w').write('{}')"]
        onRunningChanged: if (!running && app.installing) {
            const base = app.dry ? ["python3", app.backend, "install", "/tmp/anid-install.json", "--dry-run"]
                                 : ["sudo", "-n", "python3", app.backend, "install", "/tmp/anid-install.json"]
            installer.command = base
            installer.running = true
        }
    }

    Process {
        id: installer
        stdout: SplitParser {
            onRead: data => {
                try {
                    const j = JSON.parse(data)
                    if (j.progress !== undefined) app.progress = j.progress
                    if (j.step) app.phase = j.step
                    if (j.log) app.logText += j.log + "\n"
                    if (j.error) { app.failure = j.error; app.logText += "ERROR: " + j.error + "\n" }
                    if (j.elapsed_sec !== undefined) app.installElapsedSec = j.elapsed_sec
                    if (j.done) { app.finished = true; app.installing = false }
                } catch (e) {
                    if (data.trim() !== "") app.logText += data + "\n"
                }
            }
        }
        stderr: SplitParser {
            onRead: data => {
                if (data.trim() !== "") {
                    app.logText += "[stderr] " + data + "\n"
                }
            }
        }
        onRunningChanged: if (!running && app.installing && !app.finished) {
            app.installing = false
            if (!app.failure) {
                const lines = app.logText.trim().split("\n").filter(l => l.trim() !== "" && !l.startsWith("Starting Atrium OS"))
                const last = lines.length > 0 ? lines[lines.length - 1] : ""
                app.failure = last ? last : "The installer stopped unexpectedly."
            }
            if (app.logText.trim() === "" || app.logText.trim() === "Starting Atrium OS v1.0 installer...") {
                app.logText += "ERROR: " + app.failure + "\n(Details recorded in /tmp/anid-install.json or system log)\n"
            }
            app.showLog = true
        }
    }

    Process { id: shellRun }
    function run(cmd) { if (!app.dry) { shellRun.command = cmd; shellRun.running = true } }

    // ── window ──────────────────────────────────────────────────────────────
    FloatingWindow {
        id: win
        visible: true
        color: app.cBg
        title: "Atrium OS Installer"
        implicitWidth: 1200
        implicitHeight: 740

        // Clean Atrium Obsidian Studio Canvas (no noisy photo/AI backdrop)
        Rectangle {
            id: ambientBg
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: "#0c0f14" }
                GradientStop { position: 0.55; color: "#080a0e" }
                GradientStop { position: 1.0; color: "#050608" }
            }

            Rectangle {
                anchors.centerIn: parent
                width: Math.min(parent.width * 0.88, 1260)
                height: Math.min(parent.height * 0.82, 800)
                radius: height / 2
                color: Qt.rgba(0.55, 0.62, 0.78, 0.045)
                layer.enabled: true
                layer.effect: MultiEffect {
                    blurEnabled: true
                    blur: 1.0
                    blurMax: 64
                }
            }
        }

        // Crisp Atrium Frosted Glass Installer Surface (matched 20px outer/inner radii)
        Item {
            id: card
            anchors.centerIn: parent
            width: Math.min(1200, win.contentItem.width - 28)
            height: Math.min(740, win.contentItem.height - 28)
            opacity: 0
            scale: 0.985
            Component.onCompleted: { opacity = 1; scale = 1 }
            Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }

            Rectangle {
                id: glassClip
                anchors.fill: parent
                radius: 20
                clip: true
                color: Qt.rgba(0.048, 0.062, 0.098, 0.86)
                border.color: Qt.rgba(1, 1, 1, 0.10)
                border.width: 1

                // Clean top specular hairline
                Rectangle {
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: 1
                    color: Qt.rgba(1, 1, 1, 0.16)
                }

                // Soft top-left Atrium glass sheen (matched 20px radius)
                Rectangle {
                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                    height: 150; radius: 20
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.06) }
                        GradientStop { position: 0.45; color: Qt.rgba(1, 1, 1, 0.02) }
                        GradientStop { position: 1.0; color: "#00ffffff" }
                    }
                }
            }

            // Directional Atrium cyan-blue-violet lit glass bezel (exact 20px radius matching glassClip!)
            Canvas {
                anchors.fill: parent
                onPaint: {
                    const ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    const r = 20
                    const g = ctx.createLinearGradient(0, 0, width * 0.85, height)
                    g.addColorStop(0.0, "rgba(255, 255, 255, 0.22)")
                    g.addColorStop(0.38, "rgba(255, 255, 255, 0.10)")
                    g.addColorStop(0.75, "rgba(255, 255, 255, 0.06)")
                    g.addColorStop(1.0, "rgba(255, 255, 255, 0.08)")
                    ctx.strokeStyle = g
                    ctx.lineWidth = 1.25
                    ctx.beginPath()
                    ctx.roundedRect(0.625, 0.625, width - 1.25, height - 1.25, r, r)
                    ctx.stroke()
                }
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 20
                spacing: 12

                // header
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Rectangle {
                        Layout.preferredWidth: brandRow.implicitWidth + 18
                        Layout.preferredHeight: 36
                        radius: 18
                        color: "#1effffff"
                        border.color: "#3dffffff"
                        border.width: 1
                        RowLayout {
                            id: brandRow
                            anchors.centerIn: parent
                            spacing: 8
                            Image {
                                source: Qt.resolvedUrl("icon.svg")
                                sourceSize: Qt.size(48, 48)
                                Layout.preferredWidth: 22
                                Layout.preferredHeight: 22
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                            }
                            Text {
                                text: "Atrium OS"
                                color: "#f1f5f9"
                                font.family: app.font
                                font.pixelSize: 14
                                font.weight: Font.Bold
                                font.letterSpacing: 0.6
                            }
                        }
                    }
                    Item { Layout.fillWidth: true }
                    Row {
                        spacing: card.width < 1000 ? 3 : 5
                        Repeater {
                            model: app.stepNames
                            delegate: Item {
                                width: lbl.implicitWidth + (card.width < 1050 ? 12 : 18); height: 26
                                readonly property bool active: index === app.step
                                readonly property bool past: index < app.step
                                Rectangle {
                                    anchors.fill: parent; radius: 13
                                    color: parent.active ? Qt.rgba(0.043, 0.502, 0.918, 0.24) : "transparent"
                                    border.color: parent.active ? app.cAccent : (parent.past ? Qt.rgba(0.004, 0.824, 0.984, 0.42) : app.cLine)
                                    Behavior on color { ColorAnimation { duration: 200 } }
                                }
                                Text {
                                    id: lbl
                                    anchors.centerIn: parent
                                    text: (parent.past ? "✓ " : "") + modelData
                                    font.family: app.font; font.pixelSize: card.width < 1050 ? 11 : 12
                                    font.weight: parent.active ? Font.DemiBold : Font.Normal
                                    color: parent.active ? app.cText : app.cMuted
                                }
                            }
                        }
                    }
                    Item { Layout.fillWidth: true }
                    Btn { text: "Try live"; small: true; visible: !app.installing && !app.finished && card.width > 860
                        onClicked: { app.run(["/usr/bin/anidos-switch-to-desktop"]); Qt.quit() } }
                    Btn { text: "Terminal"; small: true; visible: !app.installing && card.width > 780
                        onClicked: app.run(["kitty"]) }
                    Btn { text: "⏻"; small: true; onClicked: powerMenu.visible = !powerMenu.visible }
                }

                // pages
                Item {
                    id: pager
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true

                    // 0 · network (Wi-Fi) ───────────────────────────────────
                    Item {
                        id: p0
                        width: pager.width; height: pager.height
                        x: (0 - app.step) * pager.width
                        opacity: app.step === 0 ? 1 : 0
                        Behavior on x { SpringAnimation { spring: 2.2; damping: 0.26 } }
                        Behavior on opacity { NumberAnimation { duration: 280 } }

                        ColumnLayout {
                            anchors.fill: parent; anchors.margins: 10; spacing: 14
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10
                                ColumnLayout {
                                    spacing: 2
                                    Text { text: "Connect to Wi-Fi"; color: app.cText; font.family: app.font; font.pixelSize: 28; font.weight: Font.Bold }
                                    Text { text: "Optional: download extra desktops or packages. You can skip to install 100% offline."; color: app.cMuted; font.family: app.font; font.pixelSize: 12 }
                                }
                                Item { Layout.fillWidth: true }
                                RowLayout {
                                    spacing: 10
                                    Rectangle {
                                        Layout.preferredHeight: 32
                                        Layout.preferredWidth: netStatTxt.implicitWidth + 24
                                        radius: 16
                                        color: app.isOnline ? "#1a22c55e" : app.cGlass
                                        border.color: app.isOnline ? "#6622c55e" : app.cLine; border.width: 1
                                        Text {
                                            id: netStatTxt
                                            anchors.centerIn: parent
                                            text: app.isOnline ? ("● " + (app.activeConnection || "Online")) : "○ Offline"
                                            color: app.isOnline ? app.cOk : app.cMuted
                                            font.family: app.font; font.pixelSize: 12; font.weight: Font.DemiBold
                                        }
                                    }
                                    Btn {
                                        text: app.wifiScanning ? "Scanning..." : "󰑐 Rescan"
                                        small: true
                                        enabled: !app.wifiScanning
                                        onClicked: app.scanWifi()
                                    }
                                }
                            }

                            // Error banner if any
                            Rectangle {
                                visible: app.wifiError !== ""
                                Layout.fillWidth: true; Layout.preferredHeight: 38; radius: 10
                                color: Qt.rgba(0.957, 0.247, 0.369, 0.16); border.color: app.cWarn; border.width: 1
                                Text {
                                    anchors.centerIn: parent
                                    text: "󰀦 " + app.wifiError
                                    color: app.cWarn; font.family: app.font; font.pixelSize: 12
                                }
                            }

                            // Wi-Fi list card
                            Rectangle {
                                Layout.fillWidth: true; Layout.fillHeight: true; radius: 20
                                color: "#0cffffff"; border.color: app.cLine; border.width: 1
                                clip: true

                                ListView {
                                    id: wifiLv
                                    anchors.fill: parent; anchors.margins: 10
                                    model: app.wifiNetworks
                                    spacing: 6
                                    boundsBehavior: Flickable.StopAtBounds
                                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                    delegate: Rectangle {
                                        width: wifiLv.width - 8
                                        height: (app.selectedSsid === modelData.ssid && !modelData.connected && modelData.requires_password) ? 102 : 52
                                        radius: 14
                                        color: modelData.connected ? Qt.rgba(0.18, 0.82, 0.44, 0.09) : (wfm.containsMouse ? "#12ffffff" : "#07ffffff")
                                        border.color: modelData.connected ? Qt.rgba(0.18, 0.82, 0.44, 0.36) : (wfm.containsMouse ? Qt.rgba(1, 1, 1, 0.22) : app.cLine)
                                        border.width: modelData.connected ? 1.5 : 1
                                        Behavior on height { NumberAnimation { duration: 180 } }
                                        Behavior on color { ColorAnimation { duration: 150 } }

                                        ColumnLayout {
                                            anchors.fill: parent; anchors.margins: 12; spacing: 8
                                            RowLayout {
                                                Layout.fillWidth: true; spacing: 12
                                                // Signal icon
                                                Text {
                                                    text: modelData.signal >= 75 ? "󰤨" : (modelData.signal >= 50 ? "󰖩" : "󰤨")
                                                    font.pixelSize: 16
                                                }
                                                Text {
                                                    text: modelData.ssid
                                                    color: app.cText; font.family: app.font; font.pixelSize: 15; font.weight: Font.DemiBold
                                                    Layout.fillWidth: true
                                                }
                                                Rectangle {
                                                    visible: !!modelData.security && modelData.security !== "--"
                                                    width: secTxt.implicitWidth + 14; height: 22; radius: 11
                                                    color: "#18ffffff"; border.color: app.cLine; border.width: 1
                                                    Text { id: secTxt; anchors.centerIn: parent; text: "󰌾 " + modelData.security; color: app.cMuted; font.family: app.font; font.pixelSize: 10 }
                                                }
                                                Rectangle {
                                                    visible: modelData.connected
                                                    width: 90; height: 26; radius: 13
                                                    color: app.cOk
                                                    Text { anchors.centerIn: parent; text: "✓ Connected"; color: "#0a0c11"; font.family: app.font; font.pixelSize: 11; font.weight: Font.Bold }
                                                }
                                                Btn {
                                                    visible: !modelData.connected
                                                    text: (app.selectedSsid === modelData.ssid && app.wifiConnecting) ? "Connecting..." : "Connect"
                                                    small: true
                                                    enabled: !app.wifiConnecting
                                                    onClicked: {
                                                        if (modelData.requires_password) {
                                                            app.selectedSsid = (app.selectedSsid === modelData.ssid ? "" : modelData.ssid)
                                                            app.wifiPassword = ""
                                                        } else {
                                                            app.connectWifi(modelData.ssid, "")
                                                        }
                                                    }
                                                }
                                            }

                                            // Inline password input
                                            RowLayout {
                                                visible: app.selectedSsid === modelData.ssid && !modelData.connected && modelData.requires_password
                                                Layout.fillWidth: true; spacing: 10
                                                Field {
                                                    Layout.fillWidth: true
                                                    placeholder: "Enter Wi-Fi Password"
                                                    password: true
                                                    onTextChanged: app.wifiPassword = text
                                                }
                                                Btn {
                                                    text: "Join"
                                                    small: true; primary: true
                                                    enabled: app.wifiPassword.length > 0 && !app.wifiConnecting
                                                    onClicked: app.connectWifi(modelData.ssid, app.wifiPassword)
                                                }
                                            }
                                        }

                                        MouseArea {
                                            id: wfm; anchors.fill: parent; hoverEnabled: true
                                            enabled: !modelData.connected && app.selectedSsid !== modelData.ssid
                                            onClicked: {
                                                if (modelData.requires_password) {
                                                    app.selectedSsid = modelData.ssid
                                                    app.wifiPassword = ""
                                                } else {
                                                    app.connectWifi(modelData.ssid, "")
                                                }
                                            }
                                        }
                                    }
                                }

                                Text {
                                    anchors.centerIn: parent
                                    visible: app.wifiNetworks.length === 0 && !app.wifiScanning
                                    text: "No wireless networks found. You can proceed offline or plug in Ethernet."
                                    color: app.cMuted; font.family: app.font; font.pixelSize: 14
                                }
                            }
                        }
                    }

                    // 1 · location & map ─────────────────────────────────────
                    Item {
                        id: p1
                        width: pager.width; height: pager.height
                        x: (1 - app.step) * pager.width
                        opacity: app.step === 1 ? 1 : 0
                        Behavior on x { SpringAnimation { spring: 2.2; damping: 0.26 } }
                        Behavior on opacity { NumberAnimation { duration: 280 } }

                        ColumnLayout {
                            anchors.fill: parent; anchors.margins: 8; spacing: 10
                            ColumnLayout {
                                spacing: 2
                                Text { text: "Where are you?"; color: app.cText; font.family: app.font; font.pixelSize: 30; font.weight: Font.Bold }
                                Text { text: "Click anywhere on the world map to set your timezone, or choose below."; color: app.cMuted; font.family: app.font; font.pixelSize: 13 }
                            }

                            RowLayout {
                                Layout.fillWidth: true; Layout.fillHeight: true; spacing: 16

                                // Left Column: Language & Keyboard
                                ColumnLayout {
                                    Layout.preferredWidth: Math.min(280, card.width * 0.3); Layout.fillHeight: true; spacing: 8
                                    PickList {
                                        title: "Language"
                                        model: app.languages
                                        current: app.locale
                                        onPicked: v => app.locale = v
                                    }
                                    PickList {
                                        title: "Keyboard Layout"
                                        model: app.keymaps
                                        current: app.keymap
                                        onPicked: v => app.keymap = v
                                    }
                                    Field { Layout.fillWidth: true; placeholder: "Test your keyboard here" }
                                }

                                // Right Column: Large Aspect-Accurate Interactive World Map
                                ColumnLayout {
                                    Layout.fillWidth: true; Layout.fillHeight: true; spacing: 10

                                    // Large Map Container preserving natural 2:1 projection (zero stretch!)
                                    Rectangle {
                                        id: mapBox
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        Layout.minimumHeight: 280
                                        radius: 16
                                        color: "#0a0e17"; border.color: app.cLine; border.width: 1
                                        clip: true

                                        Image {
                                            id: mapImg
                                            anchors.fill: parent
                                            anchors.margins: 6
                                            source: Qt.resolvedUrl("world_map.png")
                                            fillMode: Image.PreserveAspectFit
                                            smooth: true
                                        }

                                        readonly property real mapOffX: mapImg.x + (mapImg.width - mapImg.paintedWidth) / 2
                                        readonly property real mapOffY: mapImg.y + (mapImg.height - mapImg.paintedHeight) / 2
                                        readonly property real mapW: Math.max(1, mapImg.paintedWidth)
                                        readonly property real mapH: Math.max(1, mapImg.paintedHeight)

                                        // Animated Interactive Map Pin mapped accurately to paintedWidth/paintedHeight
                                        Item {
                                            id: mapPin
                                            readonly property real px: mapBox.mapOffX + ((app.tzLon + 180.0) / 360.0) * mapBox.mapW
                                            readonly property real py: mapBox.mapOffY + ((90.0 - app.tzLat) / 180.0) * mapBox.mapH
                                            x: Math.max(10, Math.min(mapBox.width - 10, px))
                                            y: Math.max(10, Math.min(mapBox.height - 10, py))
                                            Behavior on x { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                                            Behavior on y { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

                                            // Outer animated radar pulse ring
                                            Rectangle {
                                                anchors.centerIn: parent
                                                width: 32; height: 32; radius: 16
                                                color: "transparent"
                                                border.color: app.cAccent; border.width: 1
                                                SequentialAnimation on scale {
                                                    loops: Animation.Infinite
                                                    NumberAnimation { from: 0.6; to: 1.8; duration: 1400; easing.type: Easing.OutQuad }
                                                }
                                                SequentialAnimation on opacity {
                                                    loops: Animation.Infinite
                                                    NumberAnimation { from: 0.9; to: 0.0; duration: 1400; easing.type: Easing.OutQuad }
                                                }
                                            }

                                            // Solid pin dot
                                            Rectangle {
                                                anchors.centerIn: parent
                                                width: 12; height: 12; radius: 6
                                                color: app.cAccent
                                                border.color: "#ffffff"; border.width: 2
                                            }

                                            // Pin Tooltip
                                            Rectangle {
                                                anchors.bottom: parent.top; anchors.bottomMargin: 8
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                width: pinLbl.implicitWidth + 16; height: 24; radius: 7
                                                color: "#ee0f121a"; border.color: app.cAccent; border.width: 1
                                                Text {
                                                    id: pinLbl
                                                    anchors.centerIn: parent
                                                    text: (app.tzCity || app.timezone)
                                                    color: app.cText; font.family: app.font; font.pixelSize: 11; font.weight: Font.Bold
                                                }
                                            }
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.CrossCursor
                                            onClicked: mouse => {
                                                const rx = Math.max(0, Math.min(mapBox.mapW, mouse.x - mapBox.mapOffX))
                                                const ry = Math.max(0, Math.min(mapBox.mapH, mouse.y - mapBox.mapOffY))
                                                const mLon = (rx / mapBox.mapW) * 360.0 - 180.0
                                                const mLat = 90.0 - (ry / mapBox.mapH) * 180.0
                                                app.pickClosestTz(mLat, mLon)
                                            }
                                        }
                                    }

                                    // Compact Timezone Info & Search Row tucked cleanly below the map
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 10
                                        Rectangle {
                                            Layout.preferredHeight: 38; radius: 10
                                            color: app.cGlassSel; border.color: app.cAccent; border.width: 1
                                            Layout.preferredWidth: tzSelTxt.implicitWidth + 38
                                            RowLayout {
                                                anchors.centerIn: parent; spacing: 6
                                                Text { font.family: "JetBrainsMono Nerd Font Mono"; text: "󰍎"; color: app.cCyan; font.pixelSize: 14 }
                                                Text {
                                                    id: tzSelTxt
                                                    text: app.timezone + (app.tzCity ? (" · " + app.tzCity) : "")
                                                    color: app.cText; font.family: app.font; font.pixelSize: 12; font.weight: Font.DemiBold
                                                }
                                            }
                                        }
                                        Field {
                                            id: tzSearchInput
                                            Layout.fillWidth: true
                                            implicitHeight: 38
                                            placeholder: "Search city or timezone (e.g. Dubai, London, New York)..."
                                            onTextChanged: app.tzFilter = text.toLowerCase()
                                        }
                                    }

                                    // Compact single-row Quick City Chips below search
                                    Flow {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 36
                                        spacing: 6
                                        clip: true
                                        Repeater {
                                            model: {
                                                if (!app.tzData || app.tzData.length === 0) return []
                                                if (!app.tzFilter) return app.tzData.slice(0, 6)
                                                return app.tzData.filter(z =>
                                                    z.name.toLowerCase().indexOf(app.tzFilter) >= 0 ||
                                                    z.city.toLowerCase().indexOf(app.tzFilter) >= 0
                                                ).slice(0, 6)
                                            }
                                            delegate: Chip {
                                                text: modelData.city
                                                sel: app.timezone === modelData.name
                                                onClicked: {
                                                    app.timezone = modelData.name
                                                    app.tzCity = modelData.city
                                                    app.tzCountry = modelData.country
                                                    app.tzLat = modelData.lat
                                                    app.tzLon = modelData.lon
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // 2 · desktop environment ───────────────────────────────
                    Item {
                        id: p2
                        width: pager.width; height: pager.height
                        x: (2 - app.step) * pager.width
                        opacity: app.step === 2 ? 1 : 0
                        Behavior on x { SpringAnimation { spring: 2.2; damping: 0.26 } }
                        Behavior on opacity { NumberAnimation { duration: 280 } }

                        ColumnLayout {
                            anchors.fill: parent; anchors.margins: 10; spacing: 10
                            ColumnLayout {
                                spacing: 2
                                Text { text: "Choose your Desktop Style"; color: app.cText; font.family: app.font; font.pixelSize: 28; font.weight: Font.Bold }
                                Text { text: "All four Atrium OS presets are built-in and work 100% offline — you can switch or customize every detail anytime later in Settings."; color: app.cMuted; font.family: app.font; font.pixelSize: 13 }
                            }

                            // Left Preset Selector List + Very Large Animated GIF Preview on Right
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 18

                                ColumnLayout {
                                    Layout.preferredWidth: 276
                                    Layout.minimumWidth: 276
                                    Layout.maximumWidth: 276
                                    Layout.fillHeight: true
                                    spacing: 10

                                    Repeater {
                                        model: app.desktopOptions
                                        delegate: Rectangle {
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            radius: 14
                                            readonly property bool isSel: app.preset === modelData.preset
                                            color: isSel ? app.cGlassSel : (dem.containsMouse ? app.cGlassHover : app.cGlass)
                                            border.width: isSel ? 2 : 1
                                            border.color: isSel ? app.cAccent : (dem.containsMouse ? app.cRimTop : app.cLine)
                                            Behavior on color { ColorAnimation { duration: 150 } }

                                            ColumnLayout {
                                                anchors.fill: parent; anchors.margins: 14; spacing: 4
                                                RowLayout {
                                                    Layout.fillWidth: true; spacing: 8
                                                    Text { text: modelData.name; color: app.cText; font.family: app.font; font.pixelSize: 15; font.weight: Font.Bold }
                                                    Item { Layout.fillWidth: true }
                                                    Rectangle {
                                                        visible: isSel
                                                        width: 20; height: 20; radius: 10
                                                        color: app.cAccent
                                                        Text { anchors.centerIn: parent; text: "✓"; color: "#ffffff"; font.pixelSize: 11; font.weight: Font.Bold }
                                                    }
                                                }
                                                Text {
                                                    text: modelData.tag; color: app.cMuted; font.family: app.font; font.pixelSize: 11
                                                    wrapMode: Text.WordWrap; Layout.fillWidth: true; lineHeight: 1.3
                                                }
                                            }

                                            MouseArea {
                                                id: dem; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                onClicked: { app.desktopEnv = "anidos"; app.preset = modelData.preset }
                                            }
                                        }
                                    }
                                }

                                // Very Large Live Animated GIF Showcase Panel
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: 16
                                    color: "#080a0f"
                                    border.color: app.cLine
                                    border.width: 1
                                    clip: true

                                    AnimatedImage {
                                        id: presetGif
                                        anchors.fill: parent
                                        anchors.margins: 10
                                        anchors.bottomMargin: 44
                                        source: Qt.resolvedUrl(app.currentDesktopOption.preview)
                                        fillMode: Image.PreserveAspectFit
                                        playing: app.step === 2
                                        smooth: true
                                        asynchronous: true
                                    }

                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        height: 36
                                        color: "#cc0e1118"
                                        border.color: app.cLine
                                        border.width: 1
                                        RowLayout {
                                            anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 14
                                            Text {
                                                text: app.currentDesktopOption.name + "  ·  " + app.currentDesktopOption.tag
                                                color: app.cText; font.family: app.font; font.pixelSize: 12; font.weight: Font.Medium
                                                elide: Text.ElideRight; Layout.fillWidth: true
                                            }
                                            Text {
                                                text: "Switch anytime in Settings"
                                                color: app.cCyan; font.family: app.font; font.pixelSize: 11; font.weight: Font.DemiBold
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // 3 · apps & software bundles (toggleable & sub-toggleable, Limine automatic)
                    Item {
                        id: p3
                        width: pager.width; height: pager.height
                        x: (3 - app.step) * pager.width
                        opacity: app.step === 3 ? 1 : 0
                        Behavior on x { SpringAnimation { spring: 2.2; damping: 0.26 } }
                        Behavior on opacity { NumberAnimation { duration: 280 } }

                        ColumnLayout {
                            anchors.fill: parent; anchors.margins: 10; spacing: 12
                            RowLayout {
                                Layout.fillWidth: true
                                ColumnLayout {
                                    spacing: 2
                                    Text { text: "Choose Your Apps"; color: app.cText; font.family: app.font; font.pixelSize: 28; font.weight: Font.Bold }
                                    Text { text: "Toggle entire categories or expand to pick individual apps. Selected apps install automatically on first internet connection."; color: app.cMuted; font.family: app.font; font.pixelSize: 12 }
                                }
                                Item { Layout.fillWidth: true }
                                Rectangle {
                                    Layout.preferredHeight: 30
                                    Layout.preferredWidth: selCountTxt.implicitWidth + 24
                                    radius: 15
                                    color: app.cGlassSel; border.color: app.cAccent; border.width: 1
                                    Text {
                                        id: selCountTxt; anchors.centerIn: parent
                                        text: app.selectedDeferredPackages().length + " optional selected"
                                        color: app.cCyan; font.family: app.font; font.pixelSize: 12; font.weight: Font.DemiBold
                                    }
                                }
                            }

                            Flickable {
                                Layout.fillWidth: true; Layout.fillHeight: true
                                contentWidth: width; contentHeight: appGroupsCol.implicitHeight + 12
                                clip: true; boundsBehavior: Flickable.StopAtBounds
                                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                ColumnLayout {
                                    id: appGroupsCol
                                    width: parent.width - 6; spacing: 10

                                    Repeater {
                                        model: app.appGroups
                                        delegate: Rectangle {
                                            id: grpCard
                                            required property var modelData
                                            readonly property int checkState: { void app.appSelections; return app.groupCheckState(modelData) }
                                            readonly property bool isExpanded: !!app.expandedGroups[modelData.id]
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: grpInner.implicitHeight + 24
                                            radius: 14
                                            color: checkState > 0 ? "#131c2e" : app.cGlass
                                            border.width: 1
                                            border.color: checkState > 0 ? "#333b82f6" : app.cLine

                                            ColumnLayout {
                                                id: grpInner
                                                anchors.fill: parent; anchors.margins: 12; spacing: 10

                                                // Group Header Row (Group Toggle + Expand/Collapse)
                                                RowLayout {
                                                    Layout.fillWidth: true; spacing: 12

                                                    // Group Checkbox (None / Partial / All)
                                                    Rectangle {
                                                        Layout.preferredWidth: 22; Layout.preferredHeight: 22; radius: 6
                                                        color: grpCard.checkState > 0 ? app.cAccent : "transparent"
                                                        border.width: grpCard.checkState > 0 ? 0 : 1.5
                                                        border.color: app.cMuted
                                                        Text {
                                                            anchors.centerIn: parent
                                                            text: grpCard.checkState === 2 ? "✓" : (grpCard.checkState === 1 ? "−" : "")
                                                            color: "#ffffff"; font.pixelSize: 13; font.weight: Font.Bold
                                                        }
                                                        MouseArea {
                                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                            onClicked: app.toggleAppGroup(grpCard.modelData)
                                                        }
                                                    }

                                                    Text { text: grpCard.modelData.icon; font.family: "JetBrainsMono Nerd Font Mono"; font.pixelSize: 18; color: app.cCyan }

                                                    ColumnLayout {
                                                        Layout.fillWidth: true; spacing: 1
                                                        Text { text: grpCard.modelData.name; color: app.cText; font.family: app.font; font.pixelSize: 15; font.weight: Font.Bold }
                                                        Text { text: grpCard.modelData.desc; color: app.cMuted; font.family: app.font; font.pixelSize: 11 }
                                                    }

                                                    // Expand / Collapse Pill
                                                    Rectangle {
                                                        Layout.preferredHeight: 28; Layout.preferredWidth: expLbl.implicitWidth + 20; radius: 8
                                                        color: expMa.containsMouse ? app.cGlassHover : "#0f141e"
                                                        border.color: app.cLine; border.width: 1
                                                        Text {
                                                            id: expLbl; anchors.centerIn: parent
                                                            text: (grpCard.isExpanded ? "▾ Hide apps" : "▸ Choose apps (" + grpCard.modelData.apps.length + ")")
                                                            color: app.cMuted; font.family: app.font; font.pixelSize: 11; font.weight: Font.Medium
                                                        }
                                                        MouseArea {
                                                            id: expMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                            onClicked: app.toggleGroupExpand(grpCard.modelData.id)
                                                        }
                                                    }
                                                }

                                                // Expandable Individual Sub-Apps Grid
                                                GridLayout {
                                                    visible: grpCard.isExpanded
                                                    Layout.fillWidth: true; Layout.leftMargin: 34
                                                    columns: 2; columnSpacing: 10; rowSpacing: 8

                                                    Repeater {
                                                        model: grpCard.modelData.apps
                                                        delegate: Rectangle {
                                                            id: subTile
                                                            required property var modelData
                                                            readonly property bool on: { void app.appSelections; return app.isAppChecked(modelData.pkg) }
                                                            Layout.fillWidth: true; Layout.preferredWidth: 0; Layout.preferredHeight: 54
                                                            radius: 10
                                                            color: on ? app.cGlassSel : (subMa.containsMouse ? app.cGlassHover : "#0e121a")
                                                            border.width: 1
                                                            border.color: on ? app.cAccent : app.cLine

                                                            RowLayout {
                                                                anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 10
                                                                Rectangle {
                                                                    Layout.preferredWidth: 18; Layout.preferredHeight: 18; radius: 5
                                                                    color: subTile.on ? app.cAccent : "transparent"
                                                                    border.width: subTile.on ? 0 : 1.5; border.color: app.cMuted
                                                                    Text { anchors.centerIn: parent; visible: subTile.on; text: "✓"; color: "#ffffff"; font.pixelSize: 11; font.weight: Font.Bold }
                                                                }
                                                                ColumnLayout {
                                                                    Layout.fillWidth: true; spacing: 1
                                                                    Text { text: subTile.modelData.name; color: app.cText; font.family: app.font; font.pixelSize: 13; font.weight: Font.DemiBold; elide: Text.ElideRight; Layout.fillWidth: true }
                                                                    Text { text: subTile.modelData.desc; color: app.cMuted; font.family: app.font; font.pixelSize: 10; elide: Text.ElideRight; Layout.fillWidth: true }
                                                                }
                                                            }

                                                            MouseArea {
                                                                id: subMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                                onClicked: app.toggleAppPkg(subTile.modelData.pkg)
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // 4 · storage ───────────────────────────────────────────
                    Item {
                        id: p4
                        width: pager.width; height: pager.height
                        x: (4 - app.step) * pager.width
                        opacity: app.step === 4 ? 1 : 0
                        Behavior on x { SpringAnimation { spring: 2.2; damping: 0.26 } }
                        Behavior on opacity { NumberAnimation { duration: 280 } }

                        Flickable {
                            anchors.fill: parent
                            contentWidth: width
                            contentHeight: col4.implicitHeight + 20
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                            ColumnLayout {
                                id: col4
                                width: parent.width; spacing: 12

                                RowLayout {
                                    Layout.fillWidth: true; spacing: 12
                                    ColumnLayout {
                                        spacing: 2
                                        Text { text: "Storage & Partitioning"; color: app.cText; font.family: app.font; font.pixelSize: 30; font.weight: Font.Bold }
                                        Text {
                                            text: app.installMode === "custom"
                                                ? "Manual layout: choose an existing partition for Atrium OS root (formatted Btrfs) without wiping sibling partitions."
                                                : (app.installMode === "alongside"
                                                    ? (app.diskHasWin
                                                        ? "Dual-boot ready: shrinks safely or uses free space while preserving Windows Boot Manager."
                                                        : "Dual-boot mode: allocate space alongside existing partitions.")
                                                    : "Clean install: wipes target disk with GPT, Btrfs subvolumes (@, @home, @snapshots), and instant boot.")
                                            color: app.installMode === "clean" ? app.cWarn : app.cCyan
                                            font.family: app.font; font.pixelSize: 12
                                        }
                                    }
                                    Item { Layout.fillWidth: true }
                                    Btn {
                                        text: app.scanningDisks ? "Scanning..." : "⟳ Rescan Disks"
                                        small: true
                                        enabled: !app.scanningDisks
                                        onClicked: app.rescanDisks()
                                    }
                                }

                                // Disks cards row
                                Flow {
                                    Layout.fillWidth: true; spacing: 12
                                    Repeater {
                                        model: app.disks
                                        delegate: Rectangle {
                                            width: 280; height: 96; radius: 16
                                            readonly property bool sel: app.disk === modelData.path
                                            color: sel ? app.cGlassSel : (dm.containsMouse ? app.cGlassHover : app.cGlass)
                                            border.width: (sel || dm.containsMouse) ? 2 : 1
                                            border.color: sel ? app.cAccent : (dm.containsMouse ? Qt.rgba(0.043, 0.502, 0.918, 0.45) : app.cLine)
                                            Behavior on color { ColorAnimation { duration: 180 } }

                                            ColumnLayout {
                                                anchors.fill: parent; anchors.margins: 12; spacing: 3
                                                RowLayout {
                                                    Layout.fillWidth: true; spacing: 6
                                                    Text { text: modelData.kind; color: app.cCyan; font.family: app.font; font.pixelSize: 11; font.weight: Font.Bold; font.letterSpacing: 1.4 }
                                                    Rectangle {
                                                        visible: modelData.ptable && modelData.ptable !== "none"
                                                        width: ptTxt.implicitWidth + 10; height: 18; radius: 9; color: "#1cffffff"
                                                        Text { id: ptTxt; anchors.centerIn: parent; text: (modelData.ptable || "").toUpperCase(); color: app.cMuted; font.family: app.font; font.pixelSize: 9; font.weight: Font.Bold }
                                                    }
                                                    Item { Layout.fillWidth: true }
                                                    Rectangle {
                                                        visible: !!modelData.has_windows
                                                        width: 70; height: 18; radius: 9; color: "#2b62d9"
                                                        Text { anchors.centerIn: parent; text: "Windows"; color: "white"; font.family: app.font; font.pixelSize: 10; font.weight: Font.Bold }
                                                    }
                                                }
                                                Text { text: modelData.name; color: app.cText; font.family: app.font; font.pixelSize: 14; font.weight: Font.DemiBold; elide: Text.ElideRight; Layout.fillWidth: true }
                                                Text { text: app.fmtSize(modelData.size) + " · " + modelData.path + " · " + (modelData.partitions ? modelData.partitions.length : 0) + " parts"; color: app.cMuted; font.family: app.font; font.pixelSize: 11 }
                                            }
                                            MouseArea {
                                                id: dm; anchors.fill: parent; hoverEnabled: true
                                                onClicked: app.selectDisk(modelData)
                                            }
                                        }
                                    }
                                    Text { visible: app.disks.length === 0; text: "No installable disk found."; color: app.cWarn; font.family: app.font; font.pixelSize: 14 }
                                }

                                // Mode selection buttons: Dual Boot | Erase Disk | Custom / Manual
                                RowLayout {
                                    Layout.fillWidth: true; Layout.maximumWidth: 960; spacing: 10

                                    Repeater {
                                        model: [
                                            { id: "alongside", icon: "󰒟", title: "Install Alongside", sub: "Dual-boot · preserves existing OS & files.", warn: false },
                                            { id: "clean", icon: "󱐋", title: "Erase Entire Disk", sub: "100% clean GPT + Btrfs layout.", warn: true },
                                            { id: "custom", icon: "󰒓", title: "Manual Partitions", sub: "Pick exact Root & EFI partitions.", warn: false }
                                        ]
                                        delegate: Rectangle {
                                            Layout.fillWidth: true; Layout.preferredHeight: 58; radius: 14
                                            readonly property bool sel: app.installMode === modelData.id
                                            color: sel ? (modelData.warn ? Qt.rgba(0.957, 0.247, 0.369, 0.18) : app.cGlassSel) : (mMouse.containsMouse ? app.cGlassHover : app.cGlass)
                                            border.width: (sel || mMouse.containsMouse) ? 2 : 1
                                            border.color: sel ? (modelData.warn ? app.cWarn : app.cAccent) : (mMouse.containsMouse ? Qt.rgba(0.043, 0.502, 0.918, 0.40) : app.cLine)
                                            ColumnLayout {
                                                anchors.fill: parent; anchors.margins: 10; spacing: 2
                                                RowLayout {
                                                    spacing: 6
                                                    Text { text: modelData.icon; font.pixelSize: 13 }
                                                    Text { text: modelData.title; color: app.cText; font.family: app.font; font.pixelSize: 13; font.weight: Font.DemiBold }
                                                }
                                                Text { text: modelData.sub; color: app.cMuted; font.family: app.font; font.pixelSize: 10; elide: Text.ElideRight; Layout.fillWidth: true }
                                            }
                                            MouseArea {
                                                id: mMouse; anchors.fill: parent; hoverEnabled: true
                                                onClicked: {
                                                    app.installMode = modelData.id
                                                    if (modelData.id === "alongside") {
                                                        const cap = app.selectedShrinkCapGb()
                                                        app.customSizeGb = cap >= 20 ? Math.min(cap, Math.max(20, app.customSizeGb)) : 20
                                                    } else if (modelData.id === "clean") {
                                                        app.customSizeGb = app.diskTotalGb
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Real-time Visual Partition Table Map for selected disk
                                ColumnLayout {
                                    visible: app.diskPartitions && app.diskPartitions.length > 0 && app.installMode !== "clean"
                                    Layout.fillWidth: true; Layout.maximumWidth: 960; spacing: 6

                                    Text { text: "CURRENT DISK LAYOUT (" + app.disk + ")"; color: app.cMuted; font.family: app.font; font.pixelSize: 10; font.letterSpacing: 1.2; font.weight: Font.Bold }

                                    Rectangle {
                                        Layout.fillWidth: true; Layout.preferredHeight: 36; radius: 10
                                        color: "#11151d"; border.color: app.cLine; border.width: 1; clip: true
                                        readonly property real totalPartGb: {
                                            let sum = 0
                                            const arr = app.diskPartitions || []
                                            for (let i = 0; i < arr.length; i++)
                                                sum += Math.max(0.05, Number(arr[i].size_gb || 0))
                                            return Math.max(1, sum)
                                        }
                                        Row {
                                            id: partRow
                                            anchors.fill: parent; anchors.margins: 3; spacing: 2
                                            readonly property real usableW: Math.max(0, width - Math.max(0, (app.diskPartitions ? app.diskPartitions.length - 1 : 0)) * spacing)
                                            Repeater {
                                                model: app.diskPartitions
                                                delegate: Rectangle {
                                                    readonly property real rawFrac: Math.max(0.05, Number(modelData.size_gb || 0)) / parent.parent.totalPartGb
                                                    width: Math.max(4, Math.floor(partRow.usableW * rawFrac))
                                                    height: partRow.height
                                                    radius: Math.min(6, width / 2)
                                                    readonly property bool isTarget: (app.installMode === "alongside" && app.shrinkPart === modelData.path) ||
                                                                                     (app.installMode === "custom" && (app.customRootPart === modelData.path || app.customEfiPart === modelData.path))
                                                    color: modelData.is_esp ? Qt.rgba(0.961, 0.620, 0.043, 0.68)
                                                          : (modelData.locked && !modelData.can_root) ? Qt.rgba(0.957, 0.247, 0.369, 0.50)
                                                          : modelData.fstype === "ntfs" ? Qt.rgba(0.24, 0.56, 0.94, 0.62)
                                                          : (modelData.fstype === "btrfs" || (modelData.fstype || "").indexOf("ext") === 0) ? Qt.rgba(0.18, 0.78, 0.44, 0.60)
                                                          : "#55718096"
                                                    border.width: isTarget ? 2 : 0
                                                    border.color: "#f8fafc"
                                                    Text {
                                                        visible: parent.width >= 48
                                                        anchors.centerIn: parent
                                                        width: parent.width - 8
                                                        horizontalAlignment: Text.AlignHCenter
                                                        elide: Text.ElideRight
                                                        text: "p" + modelData.num + " · " + (modelData.size_gb < 1 ? (Math.round(modelData.size_gb * 1024) + "M") : (Math.round(modelData.size_gb) + "G"))
                                                        color: "#f8fafc"; font.family: app.font; font.pixelSize: 10; font.weight: Font.Bold
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // Scrollable Partition Inspector / Shrink Target Selector (in alongside mode)
                                    Flow {
                                        Layout.fillWidth: true; spacing: 8
                                        visible: app.installMode === "alongside"
                                        Repeater {
                                            model: app.diskPartitions
                                            delegate: Rectangle {
                                                width: 230; height: 60; radius: 12
                                                readonly property bool isSel: app.shrinkPart === modelData.path
                                                opacity: modelData.resizable ? 1.0 : 0.55
                                                color: isSel ? app.cGlassSel : (pm.containsMouse && modelData.resizable ? app.cGlassHover : app.cGlass)
                                                border.width: isSel ? 2 : 1
                                                border.color: isSel ? app.cAccent : app.cLine
                                                ColumnLayout {
                                                    anchors.fill: parent; anchors.margins: 8; spacing: 1
                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Text { text: modelData.path + " (" + modelData.fstype + ")"; color: app.cText; font.family: app.font; font.pixelSize: 11; font.weight: Font.DemiBold }
                                                        Item { Layout.fillWidth: true }
                                                        Text { text: Math.round(modelData.size_gb) + " GB"; color: app.cCyan; font.family: app.font; font.pixelSize: 11; font.weight: Font.Bold }
                                                    }
                                                    Text {
                                                        text: modelData.resizable
                                                            ? ("Free: " + modelData.free_gb + " GB · Shrinkable: " + modelData.shrinkable_gb + " GB")
                                                            : (modelData.locked_reason || "Cannot shrink (< 15 GB free)")
                                                        color: modelData.resizable ? app.cOk : app.cWarn
                                                        font.family: app.font; font.pixelSize: 10; elide: Text.ElideRight; Layout.fillWidth: true
                                                    }
                                                }
                                                MouseArea {
                                                    id: pm; anchors.fill: parent; hoverEnabled: true; enabled: !!modelData.resizable
                                                    onClicked: {
                                                        app.shrinkPart = modelData.path
                                                        const cap = app.selectedShrinkCapGb()
                                                        app.customSizeGb = Math.max(20, Math.min(cap, app.customSizeGb))
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Manual / Custom Partition Pickers
                                RowLayout {
                                    visible: app.installMode === "custom"
                                    Layout.fillWidth: true; Layout.maximumWidth: 960; spacing: 14

                                    ColumnLayout {
                                        Layout.fillWidth: true; spacing: 6
                                        Text { text: "Atrium OS Root Partition (will format Btrfs)"; color: app.cText; font.family: app.font; font.pixelSize: 12; font.weight: Font.DemiBold }
                                        Repeater {
                                            model: app.diskPartitions.filter(p => p.can_root)
                                            delegate: Rectangle {
                                                Layout.fillWidth: true; Layout.preferredHeight: 44; radius: 12
                                                readonly property bool sel: app.customRootPart === modelData.path
                                                color: sel ? app.cGlassSel : app.cGlass
                                                border.width: sel ? 2 : 1
                                                border.color: sel ? app.cAccent : app.cLine
                                                RowLayout {
                                                    anchors.fill: parent; anchors.margins: 10
                                                    Text { text: modelData.path + " · " + modelData.role; color: app.cText; font.family: app.font; font.pixelSize: 12; font.weight: Font.DemiBold }
                                                    Item { Layout.fillWidth: true }
                                                    Text { text: modelData.size_gb + " GB"; color: app.cCyan; font.family: app.font; font.pixelSize: 12 }
                                                }
                                                MouseArea { anchors.fill: parent; onClicked: app.customRootPart = modelData.path }
                                            }
                                        }
                                        Text { visible: app.diskPartitions.filter(p => p.can_root).length === 0; text: "No >= 15 GB partition available for Root."; color: app.cWarn; font.family: app.font; font.pixelSize: 11 }
                                    }

                                    ColumnLayout {
                                        visible: app.hw.uefi
                                        Layout.fillWidth: true; spacing: 6
                                        Text { text: "UEFI EFI System Partition (FAT32)"; color: app.cText; font.family: app.font; font.pixelSize: 12; font.weight: Font.DemiBold }
                                        Repeater {
                                            model: app.diskPartitions.filter(p => p.is_esp || p.fstype === "vfat" || p.fstype === "fat32")
                                            delegate: Rectangle {
                                                Layout.fillWidth: true; Layout.preferredHeight: 44; radius: 12
                                                readonly property bool sel: app.customEfiPart === modelData.path
                                                color: sel ? app.cGlassSel : app.cGlass
                                                border.width: sel ? 2 : 1
                                                border.color: sel ? app.cAccent : app.cLine
                                                RowLayout {
                                                    anchors.fill: parent; anchors.margins: 10
                                                    Text { text: modelData.path + " (" + modelData.size_mb + " MiB)"; color: app.cText; font.family: app.font; font.pixelSize: 12; font.weight: Font.DemiBold }
                                                    Item { Layout.fillWidth: true }
                                                    Text { text: modelData.is_esp ? "Existing ESP" : "FAT32"; color: app.cOk; font.family: app.font; font.pixelSize: 11 }
                                                }
                                                MouseArea { anchors.fill: parent; onClicked: app.customEfiPart = modelData.path }
                                            }
                                        }
                                        Toggle {
                                            title: "Format selected EFI partition"
                                            sub: "Keep OFF if sharing Windows EFI Boot Manager!"
                                            on: app.formatCustomEfi; onToggled: app.formatCustomEfi = !app.formatCustomEfi
                                            Layout.fillWidth: true; Layout.preferredHeight: 54
                                        }
                                    }
                                }

                                // Interactive Partition Slider Container (Clean & Alongside)
                                ColumnLayout {
                                    visible: app.installMode !== "custom"
                                    Layout.fillWidth: true; Layout.maximumWidth: 960; spacing: 8

                                    Rectangle {
                                        visible: app.installMode === "alongside" && app.selectedShrinkCapGb() < 20
                                        Layout.fillWidth: true; Layout.preferredHeight: 40; radius: 12
                                        color: Qt.rgba(0.957, 0.247, 0.369, 0.18); border.color: app.cWarn; border.width: 1
                                        Text {
                                            anchors.centerIn: parent
                                            text: "󰀦 Less than 20 GB available for Dual-Boot on this disk. Free space in Windows/OS, use Manual Partitions, or choose Erase Entire Disk."
                                            color: app.cWarn; font.family: app.font; font.pixelSize: 11
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text {
                                            text: app.installMode === "alongside" ? "Atrium OS Allocation Size" : "Atrium OS Partition Size"
                                            color: app.cText; font.family: app.font; font.pixelSize: 14; font.weight: Font.DemiBold
                                        }
                                        Item { Layout.fillWidth: true }
                                        Text {
                                            text: app.customSizeGb + " GB (" + Math.round((app.customSizeGb / Math.max(1, app.diskTotalGb)) * 100) + "% of disk)"
                                            color: app.cAccent; font.family: app.font; font.pixelSize: 14; font.weight: Font.Bold
                                        }
                                    }

                                    // Visual allocation preview bar
                                    Rectangle {
                                        Layout.fillWidth: true; Layout.preferredHeight: 32; radius: 10
                                        color: "#220a0d16"; border.color: app.cLine; border.width: 1
                                        clip: true

                                        Rectangle {
                                            anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
                                            width: Math.max(85, Math.min(parent.width, (app.customSizeGb / Math.max(1, app.diskTotalGb)) * parent.width))
                                            radius: 10
                                            gradient: Gradient {
                                                orientation: Gradient.Horizontal
                                                GradientStop { position: 0; color: app.cAccent }
                                                GradientStop { position: 1; color: app.cAccent2 }
                                            }
                                            Text {
                                                anchors.centerIn: parent
                                                text: "Atrium OS · " + app.customSizeGb + " GB"
                                                color: "#ffffff"; font.family: app.font; font.pixelSize: 11; font.weight: Font.Bold
                                            }
                                        }

                                        Text {
                                            anchors.right: parent.right; anchors.rightMargin: 12
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: app.installMode === "alongside"
                                                ? (app.otherOsName + " / Other: " + Math.max(0, app.diskTotalGb - app.customSizeGb) + " GB")
                                                : "Unallocated: " + Math.max(0, app.diskTotalGb - app.customSizeGb) + " GB"
                                            color: app.cMuted; font.family: app.font; font.pixelSize: 11
                                        }
                                    }

                                    // Draggable Slider
                                    Item {
                                        id: sldItem
                                        Layout.fillWidth: true; Layout.preferredHeight: 34
                                        readonly property real minVal: 20
                                        readonly property real maxVal: app.installMode === "alongside"
                                            ? Math.max(20, app.selectedShrinkCapGb())
                                            : Math.max(20, app.diskTotalGb)

                                        Rectangle {
                                            id: sldTrack
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.left: parent.left; anchors.right: parent.right
                                            height: 8; radius: 4; color: "#28ffffff"

                                            Rectangle {
                                                height: parent.height; radius: 4
                                                width: Math.max(0, Math.min(sldTrack.width, ((app.customSizeGb - sldItem.minVal) / Math.max(1, sldItem.maxVal - sldItem.minVal)) * sldTrack.width))
                                                gradient: Gradient {
                                                    orientation: Gradient.Horizontal
                                                    GradientStop { position: 0; color: app.cAccent }
                                                    GradientStop { position: 1; color: app.cAccent2 }
                                                }
                                            }
                                        }

                                        Rectangle {
                                            id: sldThumb
                                            width: 22; height: 22; radius: 11
                                            anchors.verticalCenter: parent.verticalCenter
                                            x: Math.max(0, Math.min(sldTrack.width - width, ((app.customSizeGb - sldItem.minVal) / Math.max(1, sldItem.maxVal - sldItem.minVal)) * sldTrack.width - width / 2))
                                            color: "white"
                                            border.color: app.cAccent; border.width: 3
                                            scale: sldMa.pressed ? 1.2 : (sldMa.containsMouse ? 1.1 : 1.0)
                                            Behavior on scale { SpringAnimation { spring: 5; damping: 0.3 } }
                                        }

                                        MouseArea {
                                            id: sldMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            preventStealing: true
                                            function updateFromPos(mouseX) {
                                                const ratio = Math.max(0, Math.min(1, mouseX / sldTrack.width))
                                                const val = Math.round(sldItem.minVal + ratio * (sldItem.maxVal - sldItem.minVal))
                                                app.customSizeGb = Math.max(sldItem.minVal, Math.min(sldItem.maxVal, val))
                                            }
                                            onPressed: mouse => updateFromPos(mouse.x)
                                            onPositionChanged: mouse => { if (pressed) updateFromPos(mouse.x) }
                                        }
                                    }

                                    // Quick Presets Row
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 8
                                        Text { text: "Presets:"; color: app.cMuted; font.family: app.font; font.pixelSize: 12 }
                                        Repeater {
                                            model: [
                                                ["24 GB", 24],
                                                ["40 GB", 40],
                                                ["64 GB", 64],
                                                ["120 GB", 120],
                                                ["50%", Math.max(20, Math.floor(sldItem.maxVal * 0.5))],
                                                ["Max", Math.floor(sldItem.maxVal)]
                                            ]
                                            delegate: Chip {
                                                visible: modelData[1] <= sldItem.maxVal && modelData[1] >= sldItem.minVal
                                                text: modelData[0]
                                                sel: app.customSizeGb === modelData[1]
                                                onClicked: app.customSizeGb = modelData[1]
                                            }
                                        }
                                        Item { Layout.fillWidth: true }
                                        Chip {
                                            text: "- 10G"
                                            onClicked: app.customSizeGb = Math.max(sldItem.minVal, app.customSizeGb - 10)
                                        }
                                        Chip {
                                            text: "+ 10G"
                                            onClicked: app.customSizeGb = Math.min(sldItem.maxVal, app.customSizeGb + 10)
                                        }
                                    }
                                }

                                Toggle {
                                    title: "Encrypt with LUKS2"
                                    sub: "Full partition encryption for Atrium OS. Requires passphrase at every boot."
                                    on: app.encrypt; onToggled: app.encrypt = !app.encrypt
                                    Layout.fillWidth: true; Layout.maximumWidth: 960; Layout.preferredHeight: 58
                                }
                                Field {
                                    visible: app.encrypt; Layout.fillWidth: true; Layout.maximumWidth: 960
                                    placeholder: "Encryption passphrase (4+ characters)"; password: true
                                    onTextChanged: app.encPass = text
                                }
                            }
                        }
                    }

                    // 5 · account ───────────────────────────────────────────
                    Item {
                        id: p5
                        width: pager.width; height: pager.height
                        x: (5 - app.step) * pager.width
                        opacity: app.step === 5 ? 1 : 0
                        Behavior on x { SpringAnimation { spring: 2.2; damping: 0.26 } }
                        Behavior on opacity { NumberAnimation { duration: 280 } }

                        ColumnLayout {
                            anchors.fill: parent; anchors.margins: 10; spacing: 16
                            ColumnLayout {
                                spacing: 2
                                Text { text: "Who are you?"; color: app.cText; font.family: app.font; font.pixelSize: 32; font.weight: Font.Bold }
                                Text { text: "This account is the administrator of the machine."; color: app.cMuted; font.family: app.font; font.pixelSize: 13 }
                            }

                            // Mathematically zero-shift fixed-column Account form (validation lives outside grid!)
                            ColumnLayout {
                                Layout.preferredWidth: 640
                                spacing: 14

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: 2; columnSpacing: 18; rowSpacing: 14
                                    ColumnLayout { Layout.preferredWidth: 311; Layout.minimumWidth: 311; Layout.maximumWidth: 311; spacing: 4
                                        Text { text: "Your name"; color: app.cMuted; font.family: app.font; font.pixelSize: 12 }
                                        Field { Layout.fillWidth: true; placeholder: "Ada Lovelace"
                                            onTextChanged: { app.fullName = text; if (!app.userEditedName) app.username = app.slug(text) } } }
                                    ColumnLayout { Layout.preferredWidth: 311; Layout.minimumWidth: 311; Layout.maximumWidth: 311; spacing: 4
                                        Text { text: "Username"; color: app.cMuted; font.family: app.font; font.pixelSize: 12 }
                                        Field { Layout.fillWidth: true; text: app.username
                                            onTextEdited: { app.userEditedName = true; app.username = text } } }
                                    ColumnLayout { Layout.preferredWidth: 311; Layout.minimumWidth: 311; Layout.maximumWidth: 311; spacing: 4
                                        Text { text: "Password"; color: app.cMuted; font.family: app.font; font.pixelSize: 12 }
                                        Field { Layout.fillWidth: true; password: true; placeholder: "4+ characters"; onTextChanged: app.password = text } }
                                    ColumnLayout { Layout.preferredWidth: 311; Layout.minimumWidth: 311; Layout.maximumWidth: 311; spacing: 4
                                        Text { text: "Confirm password"; color: app.cMuted; font.family: app.font; font.pixelSize: 12 }
                                        Field { Layout.fillWidth: true; password: true; placeholder: "Again"; onTextChanged: app.password2 = text } }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 4
                                    Text { text: "Computer name"; color: app.cMuted; font.family: app.font; font.pixelSize: 12 }
                                    Field { Layout.fillWidth: true; text: app.hostname; onTextChanged: app.hostname = text }
                                }

                                Item {
                                    Layout.fillWidth: true; Layout.preferredHeight: 22
                                    Text {
                                        anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                        text: {
                                            if (app.password.length === 0 && app.password2.length === 0) return ""
                                            if (app.password.length < 4)
                                                return "Password must be at least 4 characters."
                                            if (app.password2.length > 0 && app.password !== app.password2)
                                                return "Passwords don't match yet."
                                            if (app.password.length >= 4 && app.password === app.password2)
                                                return "Passwords match ✓"
                                            return ""
                                        }
                                        color: (app.password.length >= 4 && app.password === app.password2) ? app.cOk : app.cWarn
                                        font.family: app.font; font.pixelSize: 12; font.weight: Font.Medium
                                    }
                                }
                            }
                            Item { Layout.fillHeight: true }
                        }
                    }

                    // 6 · install progress ──────────────────────────────────
                    Item {
                        id: p6
                        width: pager.width; height: pager.height
                        x: (6 - app.step) * pager.width
                        opacity: app.step === 6 ? 1 : 0
                        Behavior on x { SpringAnimation { spring: 2.2; damping: 0.26 } }
                        Behavior on opacity { NumberAnimation { duration: 280 } }

                        ColumnLayout {
                            anchors.fill: parent; anchors.margins: 10; spacing: 18
                            Item { Layout.fillHeight: true }
                            ColumnLayout {
                                Layout.alignment: Qt.AlignHCenter; Layout.fillWidth: true; Layout.maximumWidth: 980; spacing: 18

                                // Strictly bounded 3-column Install Hero (zero layout overflow!)
                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 248
                                    spacing: 22

                                    // Left: Borderless symmetrical Braille vortex
                                    Item {
                                        Layout.preferredWidth: 196
                                        Layout.minimumWidth: 196
                                        Layout.maximumWidth: 196
                                        Layout.fillHeight: true

                                        Text {
                                            anchors.centerIn: parent
                                            text: app.asciiFrame
                                            font.family: "JetBrainsMono Nerd Font Mono"
                                            font.pixelSize: 9
                                            lineHeight: 0.90
                                            color: app.finished ? app.cOk : (app.failure ? app.cWarn : app.cCyan)
                                        }
                                    }

                                    // Center: Strict fixed 16:10 framed preview screenshot (never pushes text off-screen!)
                                    Rectangle {
                                        Layout.preferredWidth: 384
                                        Layout.minimumWidth: 384
                                        Layout.maximumWidth: 384
                                        Layout.preferredHeight: 240
                                        Layout.maximumHeight: 240
                                        Layout.alignment: Qt.AlignVCenter
                                        radius: 14; clip: true
                                        color: "#090b10"; border.color: app.cLine; border.width: 1
                                        Image {
                                            anchors.fill: parent
                                            source: Qt.resolvedUrl(app.installShowcase[app.showcaseIdx].img)
                                            fillMode: Image.PreserveAspectCrop
                                            smooth: true
                                        }
                                    }

                                    // Right: Feature title, description & interactive pager dots
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 220
                                        Layout.fillHeight: true
                                        spacing: 10

                                        Item { Layout.fillHeight: true }

                                        Rectangle {
                                            Layout.preferredHeight: 24
                                            Layout.preferredWidth: scBadge.implicitWidth + 18
                                            radius: 12
                                            color: app.cGlassSel; border.color: app.cAccent; border.width: 1
                                            Text {
                                                id: scBadge; anchors.centerIn: parent
                                                text: app.installShowcase[app.showcaseIdx].icon + "  " + app.installShowcase[app.showcaseIdx].badge
                                                color: app.cCyan; font.family: app.font; font.pixelSize: 11; font.weight: Font.DemiBold
                                            }
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            text: app.installShowcase[app.showcaseIdx].title
                                            color: app.cText
                                            font.family: app.font; font.pixelSize: 19; font.weight: Font.Bold
                                            wrapMode: Text.WordWrap
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            text: app.installShowcase[app.showcaseIdx].desc
                                            color: app.cMuted
                                            font.family: app.font; font.pixelSize: 13; lineHeight: 1.45
                                            wrapMode: Text.WordWrap
                                        }

                                        Row {
                                            spacing: 6; Layout.topMargin: 6
                                            Repeater {
                                                model: app.installShowcase.length
                                                Rectangle {
                                                    required property int index
                                                    width: index === app.showcaseIdx ? 22 : 7
                                                    height: 5; radius: 2.5
                                                    color: index === app.showcaseIdx ? app.cAccent : "#2d3748"
                                                    Behavior on width { NumberAnimation { duration: 200 } }
                                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: app.showcaseIdx = index }
                                                }
                                            }
                                        }

                                        Item { Layout.fillHeight: true }
                                    }
                                }

                                Text {
                                    text: app.finished ? ("Installed in " + app.fmtTime(app.installElapsedSec) + " — Ready to Boot!") : (app.failure ? "Installation Paused" : app.phase)
                                    color: app.failure ? app.cWarn : (app.finished ? app.cOk : app.cText)
                                    font.family: app.font; font.pixelSize: 26; font.weight: Font.Bold
                                    horizontalAlignment: Text.AlignHCenter; Layout.fillWidth: true
                                }
                                RowLayout {
                                    visible: !app.finished && !app.failure
                                    Layout.alignment: Qt.AlignHCenter; spacing: 10
                                    Text {
                                        text: app.desktopEnv.toUpperCase() + " (" + app.preset + ") · " + app.bootloader.toUpperCase()
                                        color: app.cMuted; font.family: app.font; font.pixelSize: 13
                                    }
                                    Rectangle {
                                        width: elLbl.implicitWidth + 16; height: 22; radius: 11
                                        color: Qt.rgba(0.043, 0.502, 0.918, 0.20); border.color: Qt.rgba(0.004, 0.824, 0.984, 0.42); border.width: 1
                                        Text {
                                            id: elLbl; anchors.centerIn: parent
                                            text: {
                                                if (app.progress >= 5 && app.progress < 99 && app.installElapsedSec >= 2) {
                                                    const totalEst = app.installElapsedSec / (app.progress / 100.0)
                                                    const rem = Math.max(2, Math.round(totalEst - app.installElapsedSec))
                                                    return "󰅐 Est. " + app.fmtTime(rem) + " remaining"
                                                }
                                                return app.progress >= 99 ? "󰅐 Finalizing…" : "󰅐 Estimating time remaining…"
                                            }
                                            color: app.cCyan; font.family: app.font; font.pixelSize: 11; font.weight: Font.DemiBold
                                        }
                                    }
                                }

                                // Liquid Glass Progress bar
                                Rectangle {
                                    visible: !app.finished && !app.failure
                                    Layout.fillWidth: true; height: 14; radius: 7; color: "#20ffffff"; border.color: app.cLine; clip: true
                                    Rectangle {
                                        height: parent.height; radius: 7
                                        width: Math.max(10, parent.width * (app.progress / 100))
                                        gradient: Gradient { orientation: Gradient.Horizontal
                                            GradientStop { position: 0; color: app.cAccent }
                                            GradientStop { position: 0.5; color: app.cCyan }
                                            GradientStop { position: 1; color: app.cAccent2 } }
                                        Behavior on width { SpringAnimation { spring: 3; damping: 0.35 } }
                                    }
                                }

                                RowLayout {
                                    visible: app.finished
                                    Layout.alignment: Qt.AlignHCenter; spacing: 14
                                    Btn { text: "Restart now"; primary: true; onClicked: app.run(["systemctl", "reboot"]) }
                                    Btn { text: "Continue in live session"; onClicked: Qt.quit() }
                                }

                                RowLayout {
                                    visible: !!app.failure
                                    Layout.alignment: Qt.AlignHCenter; spacing: 14
                                    Btn { text: app.showLog ? "Hide details" : "Show details"; small: true; onClicked: app.showLog = !app.showLog }
                                    Btn { text: "Try again"; primary: true; onClicked: app.startInstall() }
                                }

                                // Expandable log terminal
                                Rectangle {
                                    visible: app.showLog || app.finished
                                    Layout.fillWidth: true; Layout.preferredHeight: 165; radius: 14
                                    color: "#99070b14"; border.color: app.cLine; clip: true
                                    Flickable {
                                        id: logFlick
                                        anchors.fill: parent; anchors.margins: 12
                                        contentWidth: width
                                        contentHeight: logLbl.implicitHeight
                                        boundsBehavior: Flickable.StopAtBounds
                                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                                        Text {
                                            id: logLbl
                                            width: parent.width
                                            text: app.logText
                                            color: app.cMuted
                                            font.family: "monospace"
                                            font.pixelSize: 11
                                            wrapMode: Text.WrapAnywhere
                                            onTextChanged: logFlick.contentY = Math.max(0, logLbl.implicitHeight - logFlick.height)
                                        }
                                    }
                                }
                            }
                            Item { Layout.fillHeight: true }
                        }
                    }
                }

                // footer navigation
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 44
                    visible: app.step < 6
                    spacing: 12
                    Btn { text: "Back"; visible: app.step > 0; onClicked: app.step-- }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: app.isOnline ? ("● Connected" + (app.activeConnection ? (": " + app.activeConnection) : "") + " (Online)") : "○ Offline Ready"
                        color: app.isOnline ? app.cOk : app.cMuted; font.family: app.font; font.pixelSize: 12
                        visible: card.width > 750
                    }
                    Item { Layout.fillWidth: true }
                    Btn {
                        visible: app.step === 0 && !app.isOnline
                        text: "Skip (Continue offline)"
                        onClicked: app.step++
                    }
                    Btn {
                        primary: true
                        text: app.step === 5 ? "Install" : (app.step === 0 ? (app.isOnline ? "Continue" : "Next") : "Continue")
                        enabled: app.canNext()
                        onClicked: app.step === 5 ? app.confirming = true : app.step++
                    }
                }
            }

            // power menu
            Rectangle {
                id: powerMenu
                visible: false
                anchors.right: parent.right; anchors.top: parent.top
                anchors.margins: 70
                width: 160; height: 90; radius: 14; color: "#d80d1220"; border.color: app.cRimTop
                Column {
                    anchors.centerIn: parent; spacing: 8
                    Btn { text: "Restart"; small: true; onClicked: app.run(["systemctl", "reboot"]) }
                    Btn { text: "Shut down"; small: true; onClicked: app.run(["systemctl", "poweroff"]) }
                }
            }
        }

        // confirmation modal
        Rectangle {
            anchors.fill: parent
            color: "#9e050811"
            visible: opacity > 0
            opacity: app.confirming ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 220 } }
            MouseArea { anchors.fill: parent }
            Rectangle {
                anchors.centerIn: parent
                width: 560; height: 360; radius: 20
                color: Qt.rgba(0.052, 0.068, 0.108, 0.92); border.color: app.cRimTop; border.width: 1
                scale: app.confirming ? 1 : 0.94
                Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                ColumnLayout {
                    anchors.fill: parent; anchors.margins: 28; spacing: 12
                    Text {
                        text: app.installMode === "alongside"
                            ? ("Install Atrium OS alongside " + app.otherOsName + "?")
                            : (app.installMode === "custom"
                                ? ("Install Atrium OS on " + app.customRootPart + "?")
                                : ("Erase " + (app.diskName || app.disk) + " and install?"))
                        color: app.cText; font.family: app.font; font.pixelSize: 22; font.weight: Font.Bold; wrapMode: Text.WordWrap; Layout.fillWidth: true
                    }
                    Text {
                        text: app.installMode === "alongside"
                            ? ("Atrium OS will allocate " + app.customSizeGb + " GB on " + (app.diskName || app.disk) + ".\nYour existing " + app.otherOsName + " partitions (" + Math.max(0, app.diskTotalGb - app.customSizeGb) + " GB remaining) remain untouched.")
                            : (app.installMode === "custom"
                                ? ("Partition " + app.customRootPart + " will be formatted Btrfs" + (app.encrypt ? " + LUKS2" : "") + ".\nEFI: " + (app.customEfiPart || "BIOS") + (app.formatCustomEfi ? " (WILL FORMAT)" : " (preserved)") + ". Sibling partitions remain untouched.")
                                : ("Everything on " + app.disk + " (" + app.fmtSize((app.disks.find(d => d.path === app.disk) || { size: 0 }).size) + ") will be permanently erased."))
                        color: app.installMode === "clean" ? app.cWarn : app.cCyan
                        font.family: app.font; font.pixelSize: 13; wrapMode: Text.WordWrap; Layout.fillWidth: true
                    }
                    Text {
                        text: app.fullName + " · " + app.username + "@" + app.hostname + "\nDesktop: ATRIUM OS (" + app.currentDesktopOption.name + ") · Bootloader: " + app.bootloader.toUpperCase() + "\n" + app.locale + " · " + app.keymap + " · " + app.timezone + (app.encrypt ? " · encrypted" : "") + (app.installMode === "alongside" ? (" · " + app.customSizeGb + " GB") : "")
                        color: app.cMuted; font.family: app.font; font.pixelSize: 13; Layout.fillWidth: true
                    }
                    Item { Layout.fillHeight: true }
                    RowLayout {
                        Btn { text: "Go back"; onClicked: app.confirming = false }
                        Item { Layout.fillWidth: true }
                        Btn {
                            text: app.installMode === "alongside" ? "Install Alongside" : (app.installMode === "custom" ? "Install on Custom" : "Erase and install")
                            primary: true
                            danger: app.installMode === "clean"
                            onClicked: app.startInstall()
                        }
                    }
                }
            }
        }
    }

    // ── components (Liquid Glass controls) ──────────────────────────────────
    component Btn: Item {
        id: b
        property string text: ""
        property bool primary: false
        property bool small: false
        property bool danger: false
        signal clicked()
        implicitWidth: bt.implicitWidth + (small ? 24 : 44)
        implicitHeight: small ? 34 : 44
        opacity: enabled ? 1 : 0.4
        scale: ma.pressed ? 0.96 : 1
        Behavior on scale { SpringAnimation { spring: 5; damping: 0.35 } }
        Rectangle {
            anchors.fill: parent
            radius: 10
            color: b.primary
                ? (b.danger ? (ma.containsMouse ? "#dc2626" : "#ef4444") : (ma.containsMouse ? "#2563eb" : app.cAccent))
                : (ma.containsMouse ? app.cGlassHover : app.cGlass)
            border.width: b.primary ? 0 : 1
            border.color: ma.containsMouse ? app.cRimTop : app.cLine
            Behavior on color { ColorAnimation { duration: 140 } }
        }
        Text { id: bt; anchors.centerIn: parent; text: b.text; color: b.primary ? "#ffffff" : app.cText
            font.family: app.font; font.pixelSize: b.small ? 12 : 14; font.weight: Font.DemiBold }
        MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; enabled: b.enabled; onClicked: b.clicked() }
    }

    component Chip: Item {
        id: ch
        property string text: ""
        property bool sel: false
        signal clicked()
        implicitWidth: ct.implicitWidth + 24; implicitHeight: 32
        Rectangle { anchors.fill: parent; radius: 16
            color: ch.sel ? app.cGlassSel : app.cGlass; border.color: ch.sel ? app.cAccent : app.cLine
            Behavior on color { ColorAnimation { duration: 200 } } }
        Text { id: ct; anchors.centerIn: parent; text: ch.text; color: ch.sel ? app.cText : app.cMuted; font.family: app.font; font.pixelSize: 12 }
        MouseArea { anchors.fill: parent; onClicked: ch.clicked() }
    }

    component Toggle: Rectangle {
        id: tg
        property string title: ""
        property string sub: ""
        property bool on: false
        signal toggled()
        radius: 16
        color: on ? app.cGlassSel : (tm.containsMouse ? app.cGlassHover : app.cGlass)
        border.width: (on || tm.containsMouse) ? 2 : 1
        border.color: on ? app.cAccent : (tm.containsMouse ? Qt.rgba(0.043, 0.502, 0.918, 0.42) : app.cLine)
        Behavior on color { ColorAnimation { duration: 200 } }
        Behavior on border.color { ColorAnimation { duration: 200 } }
        RowLayout {
            anchors.fill: parent; anchors.margins: 14; spacing: 10
            ColumnLayout { Layout.fillWidth: true; spacing: 2
                Text { text: tg.title; color: app.cText; font.family: app.font; font.pixelSize: 14; font.weight: Font.DemiBold }
                Text { text: tg.sub; color: app.cMuted; font.family: app.font; font.pixelSize: 11; wrapMode: Text.WordWrap; Layout.fillWidth: true } }
            Rectangle { // switch
                Layout.preferredWidth: 42; Layout.preferredHeight: 24; radius: 12
                color: tg.on ? app.cAccent : "#33ffffff"
                Behavior on color { ColorAnimation { duration: 200 } }
                Rectangle { width: 18; height: 18; radius: 9; y: 3; color: "white"
                    x: tg.on ? 21 : 3
                    Behavior on x { SpringAnimation { spring: 5; damping: 0.4 } } }
            }
        }
        MouseArea { id: tm; anchors.fill: parent; hoverEnabled: true; onClicked: tg.toggled() }
    }

    component Field: Rectangle {
        id: fl
        property alias text: ti.text
        property string placeholder: ""
        property bool password: false
        signal textEdited()
        implicitHeight: 40
        radius: 12
        color: "#18ffffff"
        border.color: ti.activeFocus ? app.cAccent : app.cLine
        border.width: ti.activeFocus ? 2 : 1
        Behavior on border.color { ColorAnimation { duration: 180 } }
        TextInput {
            id: ti
            anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12
            verticalAlignment: TextInput.AlignVCenter
            color: app.cText; font.family: app.font; font.pixelSize: 14
            echoMode: fl.password ? TextInput.Password : TextInput.Normal
            selectByMouse: true; clip: true
            onTextEdited: fl.textEdited()
        }
        Text { visible: !ti.text && !ti.activeFocus; anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 12
            text: fl.placeholder; color: "#6c768e"; font.family: app.font; font.pixelSize: 13 }
    }

    component PickList: ColumnLayout {
        id: pl
        property string title: ""
        property var model: []
        property string current: ""
        signal picked(string value)
        Layout.fillWidth: true; Layout.fillHeight: true
        spacing: 6
        Text { visible: pl.title !== ""; text: pl.title; color: app.cMuted; font.family: app.font; font.pixelSize: 11; font.capitalization: Font.AllUppercase; font.letterSpacing: 1.2 }
        Rectangle {
            Layout.fillWidth: true; Layout.fillHeight: true
            radius: 14; color: app.cGlass; border.color: app.cLine; clip: true
            ListView {
                id: lv
                anchors.fill: parent; anchors.margins: 4
                model: pl.model; clip: true; spacing: 2
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                delegate: Rectangle {
                    width: lv.width - 6; height: 34; radius: 8
                    readonly property bool sel: modelData[1] === pl.current
                    color: sel ? app.cGlassSel : (dm.containsMouse ? app.cGlassHover : "transparent")
                    Behavior on color { ColorAnimation { duration: 150 } }
                    Text { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 12
                        text: modelData[0]; color: sel ? app.cText : "#d0d7e6"; font.family: app.font; font.pixelSize: 13
                        font.weight: sel ? Font.DemiBold : Font.Normal }
                    Text { visible: sel; anchors.verticalCenter: parent.verticalCenter; anchors.right: parent.right; anchors.rightMargin: 12; text: "✓"; color: app.cAccent }
                    MouseArea { id: dm; anchors.fill: parent; hoverEnabled: true; onClicked: pl.picked(modelData[1]) }
                }
            }
        }
    }
}
