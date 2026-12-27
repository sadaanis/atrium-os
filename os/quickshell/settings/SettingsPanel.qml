// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   S E T T I N G S   P A N E L                                            │
// │   15-section Information Architecture · Deep Sub-Tab Search · Glass      │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Layouts
import Quickshell

import "../theme"
import "../services"
import "../components"
import "../components/ui"

Item {
    id: root

    signal closed()
    signal panelRequested(string panel)

    property string initialSection: ""
    property string initialTab: ""

    readonly property bool narrow: root.width < 700
    property bool drawerOpen: false

    onNarrowChanged: {
        if (!narrow)
            drawerOpen = false
    }

    onInitialSectionChanged: root.navigateTo(root.initialSection, root.initialTab)
    onInitialTabChanged: root.navigateTo(root.initialSection, root.initialTab)
    Component.onCompleted: root.navigateTo(root.initialSection, root.initialTab)

    function navigateTo(sec: string, wantedTab): void {
        if (sec && sec !== "") {
            const parts = sec.split("/")
            const targetSec = parts[0]
            const targetTab = (parts.length > 1 && parts[1] !== "") ? parts[1] : (wantedTab || "")
            root.go(targetSec, targetTab)
        } else if (wantedTab && wantedTab !== "") {
            root.show(wantedTab)
        }
    }

    function scrollToBottom(): void {
        page.contentY = Math.max(0, page.contentHeight - page.height)
    }

    // ── CATEGORIES (4 LOGICAL GROUPS) ───────────────────────────────────────
    readonly property var categories: [
        { id: "connectivity",    label: Tr.t("Connectivity") },
        { id: "personalization", label: Tr.t("Personalization") },
        { id: "hardware",        label: Tr.t("Hardware & Input") },
        { id: "system",          label: Tr.t("System & Privacy") }
    ]

    // ── 15 COHESIVE SECTIONS + SUB-TAB DEEP SEARCH METADATA ─────────────────
    readonly property var sections: [
        // CONNECTIVITY
        { id: "network", category: "connectivity", title: Tr.t("Network & VPN"), icon: "󰤨",
          page: networkHubPage,
          blurb: Tr.t("Wi-Fi networks, Airplane Mode and VPN tunnels."),
          keywords: "wifi wireless ssid network internet signal password dns ip airplane mode radio vpn wireguard openvpn",
          tabs: [
              { id: "wifi", label: Tr.t("Wi-Fi"), keys: "wifi wireless ssid hotspot password signal dns airplane radio" },
              { id: "vpn",  label: Tr.t("VPN"),   keys: "vpn wireguard openvpn tunnel import connect" }
          ] },

        { id: "bluetooth", category: "connectivity", title: Tr.t("Bluetooth"), icon: "󰂯",
          page: bluetoothPage,
          blurb: Tr.t("Adapters, nearby devices, audio routing and pairing."),
          keywords: "bluetooth bt pair device adapter audio headphones speaker connect",
          tabs: [] },

        // PERSONALIZATION
        { id: "appearance", category: "personalization", title: Tr.t("Appearance"), icon: "󰏘",
          page: appearancePage,
          blurb: Tr.t("Desktop presets, global theme, custom accent color, fonts, animations and profiles."),
          keywords: "appearance theme palette dark light adaptive custom accent color preset atrium anidos macos windows hyprland classic font sans mono nerd animation motion game mode kitty terminal nautilus files profile reset",
          tabs: [
              { id: "presets",    label: Tr.t("Presets & Theme"),  keys: "preset atrium anidos macos windows hyprland classic global theme dark light adaptive palette accent custom color" },
              { id: "typography", label: Tr.t("Fonts & Motion"),   keys: "font typeface sans mono nerd game mode motion animation pace speed" },
              { id: "apps",       label: Tr.t("Terminal & Files"), keys: "kitty terminal files nautilus glass liquid greeting fastfetch hex color" },
              { id: "profiles",   label: Tr.t("Profiles"),         keys: "profile save export import reset defaults" }
          ] },

        { id: "desktop", category: "personalization", title: Tr.t("Desktop & Wallpaper"), icon: "󰸉",
          page: desktopPage,
          blurb: Tr.t("Wallpaper picker, video loops, desktop icons and widgets."),
          keywords: "desktop wallpaper background image video transition awww custom random widgets icons arrange sort size opacity glass spectrum notes",
          tabs: [
              { id: "wallpaper", label: Tr.t("Wallpaper"),       keys: "wallpaper background image video gallery custom random awww transition atrium" },
              { id: "widgets",   label: Tr.t("Icons & Widgets"), keys: "desktop widgets icons arrange sort size grid opacity glass spectrum notes shadow" }
          ] },

        { id: "shell", category: "personalization", title: Tr.t("Bar, Island & Dock"), icon: "󱂬",
          page: shellHubPage,
          blurb: Tr.t("Atrium Bar, Windows Taskbar, Waybar, Dynamic Island, Dock and Control Centre."),
          keywords: "top bar taskbar waybar atrium bar opacity transparency glass liquid workspaces dynamic island music spectrum pet notch clock date seconds dock autohide pinned magnification control centre quick toggles",
          tabs: [
              { id: "bar",      label: Tr.t("Bar & Taskbar"),  keys: "bar taskbar waybar atrium edge capsule opacity transparency glass liquid corners shadow layout modules workspaces slots" },
              { id: "island",   label: Tr.t("Dynamic Island"), keys: "dynamic island music spectrum pet notch beside clock date seconds waybar" },
              { id: "dock",     label: Tr.t("Dock"),           keys: "dock pinned apps autohide magnification size preset windows taskbar opacity" },
              { id: "controls", label: Tr.t("Control Centre"), keys: "control centre center toggles grid shortcuts arrange" }
          ] },

        { id: "windows", category: "personalization", title: Tr.t("Windows & Glass"), icon: "󰖲",
          page: windowsPage,
          blurb: Tr.t("Floating mode, window opacity, blur passes, vibrancy, borders, shadows and titlebars."),
          keywords: "window hyprland floating opacity transparency glass liquid classic blur passes vibrancy refraction shadow intensity rounding border width color gaps titlebar hyprbars exclude",
          tabs: [] },

        { id: "launcher", category: "personalization", title: Tr.t("Launcher & Modules"), icon: "󰍉",
          page: launcherHubPage,
          blurb: Tr.t("App launcher modes, sigil prefixes, clipboard history and module feeds."),
          keywords: "launcher walker quickshell search grid rank sigil prefix clipboard history paste module weather openmeteo city",
          tabs: [
              { id: "launcher",  label: Tr.t("Launcher"),    keys: "launcher walker quickshell list grid rank sigil prefix" },
              { id: "clipboard", label: Tr.t("Clipboard"),   keys: "clipboard history watch paste password lock" },
              { id: "modules",   label: Tr.t("Module Data"), keys: "module weather openmeteo city clock feed" }
          ] },

        // HARDWARE & INPUT
        { id: "displays", category: "hardware", title: Tr.t("Displays & Night Light"), icon: "󰍹",
          page: displaysHubPage,
          blurb: Tr.t("Monitors, resolution, refresh rate, HiDPI scaling, brightness and Night Light."),
          keywords: "display monitor screen resolution refresh hz scale position layout brightness night light warm kelvin temperature sunset schedule lid",
          tabs: [] },

        { id: "audio", category: "hardware", title: Tr.t("Audio"), icon: "󰕾",
          page: audioPage,
          blurb: Tr.t("Speakers, microphones, PipeWire Audio DSP equalizer and earbuds."),
          keywords: "audio sound speaker volume mute microphone pipewire dsp equalizer eq bass compressor limiter convolver irs reverb buds earbuds airpods anc",
          tabs: [
              { id: "general",  label: Tr.t("Output & Input"), keys: "speaker volume microphone input output device pipewire" },
              { id: "dsp",      label: Tr.t("Audio DSP"),      keys: "equalizer eq dsp pipewire filter bass compressor limiter convolver irs reverb preset" },
              { id: "budslink", label: Tr.t("BudsLink"),       keys: "buds earbuds airpods anc transparency noise cancelling" }
          ] },

        { id: "input", category: "hardware", title: Tr.t("Input & Shortcuts"), icon: "󰌌",
          page: inputHubPage,
          blurb: Tr.t("Keyboard layouts, cursor color & size, touchpad physics, mouse and hotkeys."),
          keywords: "keyboard layout repeat rate cursor pointer color colour size shake touchpad natural scroll tap drag mouse sensitivity shortcut keybind hotkey super rebind hyprland",
          tabs: [
              { id: "input", label: Tr.t("Keyboard, Cursor & Mouse"), keys: "keyboard layout repeat rate cursor pointer color colour size shake touchpad natural scroll tap mouse sensitivity" },
              { id: "keys",  label: Tr.t("Shortcuts"),                keys: "keybind shortcut hotkey super key hyprland rebind" }
          ] },

        { id: "printers", category: "hardware", title: Tr.t("Printers & Scanners"), icon: "󰐪",
          page: printPage,
          blurb: Tr.t("CUPS printers, IPP auto-discovery, defaults and print jobs."),
          keywords: "printer print scanner cups ipp ipp-usb queue job network",
          tabs: [] },

        // SYSTEM & PRIVACY
        { id: "power", category: "system", title: Tr.t("Power & AI"), icon: "󰂄",
          page: powerHubPage,
          blurb: Tr.t("Battery power profiles, sleep behavior and AI VRAM idle offload."),
          keywords: "power battery performance balanced saver sleep suspend idle vram ai llm model offload timeout",
          tabs: [
              { id: "power", label: Tr.t("Power & Sleep"),   keys: "battery power profile performance balanced saver sleep suspend" },
              { id: "idle",  label: Tr.t("AI Idle Offload"), keys: "idle ai llm model vram offload sleep lock screen timeout" }
          ] },

        { id: "users", category: "system", title: Tr.t("Users & Lock"), icon: "󰀄",
          page: usersHubPage,
          blurb: Tr.t("Profile avatar, lock screen appearance and Howdy face unlock."),
          keywords: "user profile avatar picture display name account login lock screen blur face unlock howdy infrared camera enroll",
          tabs: [
              { id: "profile", label: Tr.t("Profile"),     keys: "user avatar picture photo display name account login" },
              { id: "lock",    label: Tr.t("Lock Screen"), keys: "lock screen blur clock password" },
              { id: "face",    label: Tr.t("Face Unlock"), keys: "face unlock howdy ir infrared camera enroll" }
          ] },

        { id: "screentime", category: "system", title: Tr.t("Screen Time & Focus"), icon: "󱎫",
          page: focusHubPage,
          blurb: Tr.t("Application usage stats, daily app limits and notification rules."),
          keywords: "screen time focus analytics chart usage app limit timer passcode notification timeout do not disturb dnd",
          tabs: [
              { id: "usage",         label: Tr.t("Usage"),         keys: "screen time usage chart app history stats" },
              { id: "limits",        label: Tr.t("App Limits"),    keys: "app limits passcode lock timer daily limit" },
              { id: "notifications", label: Tr.t("Notifications"), keys: "notification timeout dnd do not disturb popup" }
          ] },

        { id: "region", category: "system", title: Tr.t("Date, Time & Region"), icon: "󰥔",
          page: regionPage,
          blurb: Tr.t("Timezone, NTP clock sync, 12/24h format and interface language."),
          keywords: "date time timezone ntp clock 24h 12h region language english spanish localization",
          tabs: [] },

        { id: "system", category: "system", title: Tr.t("System & Updates"), icon: "󰒓",
          page: systemHubPage,
          blurb: Tr.t("Machine hardware specs, system updates, Snapper boot and kernels."),
          keywords: "about hardware cpu ram memory uptime hostname anidos updates pacman paru arch news snapshots btrfs snapper limine rollback kernel linux zen cachyos scx scheduler sysctl",
          tabs: [
              { id: "about",     label: Tr.t("About"),            keys: "about machine hardware cpu ram memory uptime version anidos" },
              { id: "updates",   label: Tr.t("Updates"),          keys: "update upgrade pacman paru aur arch news" },
              { id: "snapshots", label: Tr.t("Snapshots & Boot"), keys: "snapshot btrfs snapper limine esp bootloader rollback restore" },
              { id: "kernel",    label: Tr.t("Kernel & Drivers"), keys: "kernel linux zen scx scheduler sysctl driver gamemode" }
          ] }
    ]

    // Preserve all old deep links, popups, IPC calls, and internal jumps
    readonly property var legacyRouteMap: ({
        "wifi":                    { section: "network",    tab: "wifi" },
        "airplane":                { section: "network",    tab: "wifi" },
        "vpn":                     { section: "network",    tab: "vpn" },
        "appearance/wallpaper":    { section: "desktop",    tab: "wallpaper" },
        "appearance/type":         { section: "appearance", tab: "typography" },
        "appearance/motion":       { section: "appearance", tab: "typography" },
        "appearance/terminal":     { section: "appearance", tab: "apps" },
        "appearance/files":        { section: "appearance", tab: "apps" },
        "wallpaper":               { section: "desktop",    tab: "wallpaper" },
        "widgets":                 { section: "desktop",    tab: "widgets" },
        "bar":                     { section: "shell",      tab: "bar" },
        "bar/style":               { section: "shell",      tab: "bar" },
        "bar/layout":              { section: "shell",      tab: "bar" },
        "bar/workspaces":          { section: "shell",      tab: "bar" },
        "island":                  { section: "shell",      tab: "island" },
        "island/notifications":    { section: "screentime", tab: "notifications" },
        "dock":                    { section: "shell",      tab: "dock" },
        "controls":                { section: "shell",      tab: "controls" },
        "clipboard":               { section: "launcher",   tab: "clipboard" },
        "modules":                 { section: "launcher",   tab: "modules" },
        "monitors":                { section: "displays",   tab: "" },
        "displays/windows":        { section: "windows",    tab: "" },
        "windows":                 { section: "windows",    tab: "" },
        "keys":                    { section: "input",      tab: "keys" },
        "session":                 { section: "users",      tab: "lock" },
        "session/lock":            { section: "users",      tab: "lock" },
        "session/face":            { section: "users",      tab: "face" },
        "session/idle":            { section: "power",      tab: "idle" },
        "account":                 { section: "users",      tab: "profile" },
        "machine":                 { section: "system",     tab: "about" },
        "updates":                 { section: "system",     tab: "updates" },
        "snapshots":               { section: "system",     tab: "snapshots" },
        "kernel":                  { section: "system",     tab: "kernel" },
        "system/profiles":         { section: "appearance", tab: "profiles" },
        "system/updates":          { section: "system",     tab: "updates" },
        "system/machine":          { section: "system",     tab: "about" }
    })

    // ── NAVIGATION TRAIL (DEFAULT: APPEARANCE > PRESETS & THEME) ────────────
    property var trail: [{ section: "appearance", tab: "presets" }]
    property int cursor: 0

    readonly property string section: root.trail[root.cursor].section
    readonly property string tab: root.trail[root.cursor].tab

    readonly property var current:
        root.sections.find(entry => entry.id === root.section) || root.sections[2]

    readonly property string currentTabLabel: {
        const tabs = root.current ? (root.current.tabs || []) : []
        const hit = tabs.find(t => t.id === root.tab)
        return hit ? hit.label : ""
    }

    property var visited: ({})

    function firstTab(id: string): string {
        const entry = root.sections.find(e => e.id === id)
        return entry && entry.tabs.length > 0 ? entry.tabs[0].id : ""
    }

    function resolveRoute(id: string, wanted: string): var {
        const cleanId = (id || "").trim().toLowerCase()
        const cleanTab = (wanted || "").trim().toLowerCase()
        const combo = cleanTab !== "" ? `${cleanId}/${cleanTab}` : ""
        if (combo !== "" && root.legacyRouteMap[combo])
            return root.legacyRouteMap[combo]
        if (root.legacyRouteMap[cleanId]) {
            const base = root.legacyRouteMap[cleanId]
            return {
                section: base.section,
                tab: base.tab !== "" ? base.tab : cleanTab
            }
        }
        return { section: cleanId, tab: cleanTab }
    }

    function go(id: string, wanted: string): void {
        const resolved = root.resolveRoute(id, wanted)
        const secEntry = root.sections.find(e => e.id === resolved.section)
        if (!secEntry) return

        const hasTab = secEntry.tabs.some(t => t.id === resolved.tab)
        const tab = hasTab
            ? resolved.tab
            : (root.visited[secEntry.id] ?? root.firstTab(secEntry.id))

        if (secEntry.id === root.section && tab === root.tab) {
            root.drawerOpen = false
            return
        }

        const next = root.trail.slice(0, root.cursor + 1)
        next.push({ section: secEntry.id, tab: tab })
        root.trail = next
        root.cursor = next.length - 1
        root.rememberTab(secEntry.id, tab)
        root.drawerOpen = false
        page.contentY = 0
    }

    function show(part: string): void {
        if (part === root.tab) return
        const next = root.trail.slice(0, root.cursor + 1)
        next.push({ section: root.section, tab: part })
        root.trail = next
        root.cursor = next.length - 1
        root.rememberTab(root.section, part)
        page.contentY = 0
    }

    function rememberTab(secId: string, tabId: string): void {
        const kept = Object.assign({}, root.visited)
        kept[secId] = tabId
        root.visited = kept
    }

    function back(): void {
        if (root.cursor > 0) {
            root.cursor -= 1
            page.contentY = 0
        }
    }

    function forward(): void {
        if (root.cursor < root.trail.length - 1) {
            root.cursor += 1
            page.contentY = 0
        }
    }

    // ── SMART DEEP SETTING & SUB-TAB SEARCH ─────────────────────────────────
    property string filter: ""

    readonly property var settingIndex: [
        { label: Tr.t("Desktop Presets (Atrium / macOS / Windows / Hyprland Classic)"), section: "appearance", tab: "presets", icon: "󰏘", keys: "preset atrium macos windows hyprland classic omarchy layout" },
        { label: Tr.t("Custom Accent Color & Hex Picker"), section: "appearance", tab: "presets", icon: "󰏘", keys: "accent color hex custom palette theme" },
        { label: Tr.t("Dark / Light / Adaptive Theme"), section: "appearance", tab: "presets", icon: "󰏘", keys: "dark light adaptive global theme mode" },
        { label: Tr.t("Bar Mode (Atrium Bar / Taskbar / Waybar / Hidden)"), section: "shell", tab: "bar", icon: "󱂬", keys: "bar mode taskbar windows taskbar waybar atrium hidden top bottom" },
        { label: Tr.t("Surface Opacity & Glass Readability"), section: "shell", tab: "bar", icon: "󱂬", keys: "surface opacity transparency frosted glass bar island" },
        { label: Tr.t("Dock Preset, Opacity & Magnification"), section: "shell", tab: "dock", icon: "󱂬", keys: "dock opacity magnification autohide pinned apps" },
        { label: Tr.t("Window Opacity, Blur Passes & Vibrancy"), section: "windows", tab: "", icon: "󰖲", keys: "window opacity transparency blur passes vibrancy glass liquid refraction" },
        { label: Tr.t("Window Rounding, Border Width & Active Border Color"), section: "windows", tab: "", icon: "󰖲", keys: "rounding border width color shadow range intensity gaps floating" },
        { label: Tr.t("Window Titlebars (Hyprbars macOS / Windows)"), section: "windows", tab: "", icon: "󰖲", keys: "hyprbars titlebar maximize minimize close macos windows traffic light" },
        { label: Tr.t("Night Light & Color Temperature"), section: "displays", tab: "", icon: "󰍹", keys: "night light warm kelvin temperature sunset sunrise blue light" },
        { label: Tr.t("Cursor Color, Hex & Size"), section: "input", tab: "input", icon: "󰌌", keys: "cursor pointer color colour hex size shake to find" },
        { label: Tr.t("Touchpad Natural Scroll, Speed & Tap to Click"), section: "input", tab: "input", icon: "󰌌", keys: "touchpad natural scroll speed tap click disable typing acceleration mouse sensitivity" },
        { label: Tr.t("Desktop Icons (Show, Size, Sort & Spacing)"), section: "desktop", tab: "widgets", icon: "󰸉", keys: "desktop icons size sort spacing grid widgets opacity" },
        { label: Tr.t("Native PipeWire Audio DSP & 15-Band EQ"), section: "audio", tab: "dsp", icon: "󰕾", keys: "audio dsp equalizer eq pipewire bass convolver limiter reverb jamesdsp" },
        { label: Tr.t("Atrium Assistant, AI VRAM Offload & App Runtimes"), section: "power", tab: "power", icon: "󰂄", keys: "ai assistant hermes vram offload proton wine tiny11 vm app manager" }
    ]

    readonly property var searchResults: {
        const q = root.filter.trim().toLowerCase()
        if (q === "") return []
        const out = []
        const seen = ({})
        for (const item of root.settingIndex) {
            const hay = `${item.label} ${item.keys}`.toLowerCase()
            if (hay.includes(q)) {
                const sec = root.sections.find(s => s.id === item.section)
                const key = `${item.section}:${item.tab}:${item.label}`
                seen[key] = true
                out.push({
                    section: item.section,
                    tab: item.tab,
                    title: item.label,
                    subtitle: sec ? sec.title : item.section,
                    icon: item.icon
                })
            }
        }
        for (const sec of root.sections) {
            if (sec.tabs && sec.tabs.length > 0) {
                for (const t of sec.tabs) {
                    const hay = `${sec.title} ${t.label} ${t.keys || ""} ${sec.keywords || ""} ${sec.blurb || ""}`.toLowerCase()
                    if (hay.includes(q)) {
                        const key = `${sec.id}:${t.id}:tab`
                        if (!seen[key]) {
                            seen[key] = true
                            out.push({
                                section: sec.id,
                                tab: t.id,
                                title: t.label,
                                subtitle: sec.title,
                                icon: sec.icon
                            })
                        }
                    }
                }
            } else {
                const hay = `${sec.title} ${sec.keywords || ""} ${sec.blurb || ""}`.toLowerCase()
                if (hay.includes(q)) {
                    const key = `${sec.id}::sec`
                    if (!seen[key]) {
                        seen[key] = true
                        out.push({
                            section: sec.id,
                            tab: "",
                            title: sec.title,
                            subtitle: root.categories.find(c => c.id === sec.category)?.label || "",
                            icon: sec.icon
                        })
                    }
                }
            }
        }
        return out.slice(0, 14)
    }

    readonly property var sidebarItems: {
        const rows = []
        for (const group of root.categories) {
            const inGroup = root.sections.filter(s => s.category === group.id)
            if (inGroup.length === 0) continue
            rows.push({ heading: true, label: group.label, id: `h:${group.id}` })
            for (const s of inGroup)
                rows.push({ heading: false, label: s.title, icon: s.icon, id: s.id })
        }
        return rows
    }

    Shortcut {
        sequence: "Ctrl+F"
        onActivated: {
            if (root.narrow)
                root.drawerOpen = true
            search.forceActiveFocus()
            search.selectAll()
        }
    }

    Shortcut {
        sequence: "Alt+Left"
        onActivated: root.back()
    }

    Shortcut {
        sequence: "Alt+Right"
        onActivated: root.forward()
    }

    // ── SIDEBAR (DOCKED ON WIDE, SLIDE-OVER DRAWER ON NARROW) ───────────────
    Rectangle {
        id: sidePane
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: root.narrow
            ? Math.min(272, Math.max(220, root.width * 0.82))
            : 222
        visible: !root.narrow || root.drawerOpen
        z: root.narrow ? 25 : 2
        color: root.narrow
            ? (!Theme.isLight ? Qt.rgba(0.08, 0.09, 0.13, 0.94) : Qt.rgba(0.96, 0.97, 0.99, 0.95))
            : Theme.sidebarIn(QsWindow.window)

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
            spacing: 8

            // Compact User Identity Row
            Rectangle {
                id: userCard
                Layout.fillWidth: true
                height: 46
                radius: Theme.radiusMedium
                color: (root.section === "users" && root.tab === "profile")
                    ? Qt.alpha(Theme.accent, 0.14)
                    : (userMouse.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window))
                border.width: 1
                border.color: (root.section === "users" && root.tab === "profile")
                    ? Qt.alpha(Theme.accent, 0.42)
                    : Theme.cardBorderIn(QsWindow.window)

                Behavior on color { ColorAnimation { duration: Theme.durationFast } }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    spacing: 9

                    Avatar {
                        Layout.preferredWidth: 30
                        Layout.preferredHeight: 30
                        source: AccountService.avatar
                        initials: AccountService.initials
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 0

                        Text {
                            Layout.fillWidth: true
                            text: AccountService.name || AccountService.user
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            font.weight: Font.DemiBold
                            color: Theme.text
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            text: `@${AccountService.user}`
                            font.family: Theme.fontMono
                            font.pixelSize: 10
                            color: Theme.textMuted
                            elide: Text.ElideRight
                        }
                    }
                }

                MouseArea {
                    id: userMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.go("users", "profile")
                }
            }

            // Deep Sub-Tab Search Field (Ctrl+F)
            Rectangle {
                Layout.fillWidth: true
                height: 32
                radius: Theme.radiusSmall
                color: search.activeFocus ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                border.width: 1
                border.color: search.activeFocus ? Theme.accent : Theme.cardBorderIn(QsWindow.window)

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 9
                    anchors.rightMargin: 7
                    spacing: 6

                    Text {
                        text: "󰍉"
                        font.family: Theme.fontMono
                        font.pixelSize: 13
                        color: search.activeFocus ? Theme.accent : Theme.textMuted
                    }

                    TextInput {
                        id: search
                        Layout.fillWidth: true
                        text: root.filter
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.text
                        clip: true
                        selectByMouse: true
                        onTextChanged: root.filter = text

                        Keys.onEscapePressed: {
                            if (search.text !== "") {
                                search.text = ""
                            } else {
                                search.focus = false
                                root.drawerOpen = false
                            }
                        }

                        Keys.onReturnPressed: {
                            if (root.searchResults.length > 0) {
                                const first = root.searchResults[0]
                                root.go(first.section, first.tab)
                            }
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: search.text === "" && !search.activeFocus
                            text: Tr.t("Search settings…")
                            font: search.font
                            color: Theme.textMuted
                        }
                    }

                    Text {
                        visible: search.text !== ""
                        text: "󰅖"
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                        color: Theme.textMuted

                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -4
                            cursorShape: Qt.PointingHandCursor
                            onClicked: search.text = ""
                        }
                    }
                }
            }

            // Navigation Tree OR Deep Jump Results
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: root.filter.trim() === ""
                clip: true
                spacing: 2
                model: root.sidebarItems
                boundsBehavior: Flickable.StopAtBounds

                delegate: Item {
                    id: navEntry
                    required property var modelData
                    readonly property bool isHeading: !!modelData.heading
                    readonly property bool active: !isHeading && root.section === modelData.id

                    width: ListView.view.width
                    height: isHeading ? 24 : 31

                    Text {
                        visible: navEntry.isHeading
                        anchors.left: parent.left
                        anchors.leftMargin: 8
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 3
                        text: navEntry.modelData.label.toUpperCase()
                        font.family: Theme.fontMono
                        font.pixelSize: 9
                        font.weight: Font.Bold
                        font.letterSpacing: 0.7
                        color: Theme.textMuted
                    }

                    Rectangle {
                        visible: !navEntry.isHeading
                        anchors.fill: parent
                        radius: Theme.radiusSmall
                        color: navEntry.active
                            ? Qt.alpha(Theme.accent, 0.16)
                            : (entryMouse.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : "transparent")

                        Behavior on color { ColorAnimation { duration: Theme.durationFast } }

                        Rectangle {
                            visible: navEntry.active
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            width: 3
                            height: 15
                            radius: 1.5
                            color: Theme.accent
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 8
                            spacing: 8

                            Text {
                                text: navEntry.modelData.icon || ""
                                font.family: Theme.fontMono
                                font.pixelSize: 13
                                color: navEntry.active ? Theme.accent : Theme.textMuted
                            }

                            Text {
                                Layout.fillWidth: true
                                text: navEntry.modelData.label
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeSmall
                                font.weight: navEntry.active ? Font.DemiBold : Font.Normal
                                color: navEntry.active ? Theme.text : Theme.textMuted
                                elide: Text.ElideRight
                            }
                        }

                        MouseArea {
                            id: entryMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.go(navEntry.modelData.id, "")
                        }
                    }
                }
            }

            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: root.filter.trim() !== ""
                clip: true
                spacing: 4
                model: root.searchResults
                boundsBehavior: Flickable.StopAtBounds

                delegate: Rectangle {
                    id: hitCard
                    required property var modelData
                    width: ListView.view.width
                    height: 44
                    radius: Theme.radiusSmall
                    color: hitMouse.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                    border.width: 1
                    border.color: Theme.cardBorderIn(QsWindow.window)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 9
                        anchors.rightMargin: 8
                        spacing: 8

                        Text {
                            text: hitCard.modelData.icon
                            font.family: Theme.fontMono
                            font.pixelSize: 14
                            color: Theme.accent
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 0

                            Text {
                                Layout.fillWidth: true
                                text: hitCard.modelData.title
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeSmall
                                font.weight: Font.DemiBold
                                color: Theme.text
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                text: hitCard.modelData.subtitle
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                color: Theme.textMuted
                                elide: Text.ElideRight
                            }
                        }
                    }

                    MouseArea {
                        id: hitMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.go(hitCard.modelData.section, hitCard.modelData.tab)
                    }
                }

                Text {
                    anchors.centerIn: parent
                    visible: root.searchResults.length === 0
                    text: Tr.t("No matching settings")
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.textMuted
                }
            }
        }
    }

    // Scrim behind slide-over drawer when narrow
    Rectangle {
        visible: root.narrow && root.drawerOpen
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.34)
        z: 24

        MouseArea {
            anchors.fill: parent
            onClicked: root.drawerOpen = false
        }
    }

    // ── RIGHT CONTENT STAGE ─────────────────────────────────────────────────
    ColumnLayout {
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        anchors.left: root.narrow ? parent.left : sidePane.right
        spacing: 0

        // 42px Compact Breadcrumb Header Bar
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 42
            color: "transparent"

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 1
                color: Theme.cardBorderIn(QsWindow.window)
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: root.narrow ? 12 : 18
                anchors.rightMargin: root.narrow ? 12 : 18
                spacing: 8

                PillButton {
                    visible: root.narrow
                    icon: "󰍜"
                    text: ""
                    implicitWidth: 30
                    implicitHeight: 28
                    onClicked: root.drawerOpen = !root.drawerOpen
                }

                // Compact Back / Forward History Controls
                RowLayout {
                    spacing: 4

                    Rectangle {
                        width: 26
                        height: 26
                        radius: 13
                        readonly property bool enabledBtn: root.cursor > 0
                        opacity: enabledBtn ? 1.0 : 0.35
                        color: (enabledBtn && backMouse.containsMouse) ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                        border.width: 1
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        Text {
                            anchors.centerIn: parent
                            text: "󰁍"
                            font.family: Theme.fontMono
                            font.pixelSize: 12
                            color: Theme.text
                        }

                        MouseArea {
                            id: backMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: parent.enabledBtn
                            cursorShape: parent.enabledBtn ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: root.back()
                        }
                    }

                    Rectangle {
                        width: 26
                        height: 26
                        radius: 13
                        readonly property bool enabledBtn: root.cursor < root.trail.length - 1
                        opacity: enabledBtn ? 1.0 : 0.35
                        color: (enabledBtn && fwdMouse.containsMouse) ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                        border.width: 1
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        Text {
                            anchors.centerIn: parent
                            text: "󰁔"
                            font.family: Theme.fontMono
                            font.pixelSize: 12
                            color: Theme.text
                        }

                        MouseArea {
                            id: fwdMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: parent.enabledBtn
                            cursorShape: parent.enabledBtn ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: root.forward()
                        }
                    }
                }

                // Breadcrumb: Section › Active Tab
                RowLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 6

                    Text {
                        text: root.current.icon || ""
                        font.family: Theme.fontMono
                        font.pixelSize: 14
                        color: Theme.accent
                    }

                    Text {
                        text: root.current.title || ""
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeMedium
                        font.weight: Font.DemiBold
                        color: Theme.text
                        elide: Text.ElideRight
                    }

                    Text {
                        visible: root.currentTabLabel !== ""
                        text: "›"
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeMedium
                        color: Theme.textMuted
                    }

                    Text {
                        Layout.fillWidth: true
                        visible: root.currentTabLabel !== ""
                        text: root.currentTabLabel
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeMedium
                        font.weight: Font.Medium
                        color: Theme.accent
                        elide: Text.ElideRight
                    }
                }
            }
        }

        // Scrollable Stage (Centered readable max-width 780px)
        Flickable {
            id: page
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: stageCol.implicitHeight + 36
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: stageCol
                readonly property int sidePad: root.narrow ? 14 : 24
                width: Math.min(780, Math.max(260, page.width - sidePad * 2))
                x: Math.round((page.width - width) / 2)
                y: 16
                spacing: 14

                // Compact Wrapping Segmented Pill Strip for Section Tabs
                Flow {
                    Layout.fillWidth: true
                    visible: root.current && root.current.tabs.length > 0
                    spacing: 6

                    Repeater {
                        model: root.current ? root.current.tabs : []

                        delegate: Rectangle {
                            id: tabChip
                            required property var modelData
                            readonly property bool active: root.tab === modelData.id

                            height: 30
                            radius: 15
                            implicitWidth: tabLbl.implicitWidth + 24
                            color: active
                                ? Theme.accent
                                : (tabMouse.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window))
                            border.width: active ? 0 : 1
                            border.color: Theme.cardBorderIn(QsWindow.window)

                            Behavior on color { ColorAnimation { duration: Theme.durationFast } }

                            Text {
                                id: tabLbl
                                anchors.centerIn: parent
                                text: tabChip.modelData.label
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeSmall
                                font.weight: tabChip.active ? Font.DemiBold : Font.Medium
                                color: tabChip.active ? Theme.accentText : Theme.text
                            }

                            MouseArea {
                                id: tabMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.show(tabChip.modelData.id)
                            }
                        }
                    }
                }

                // Active Section Content
                Loader {
                    id: body
                    Layout.fillWidth: true
                    sourceComponent: root.current ? root.current.page : null

                    onLoaded: {
                        if (item && "tab" in item)
                            item.tab = Qt.binding(() => root.tab)
                        if (item && "width" in item)
                            item.width = Qt.binding(() => body.width)
                    }
                }
            }
        }
    }

    // ── SECTION COMPONENT DEFINITIONS ───────────────────────────────────────
    Component { id: networkHubPage;   NetworkHubSection {} }
    Component { id: bluetoothPage;    BluetoothSection {} }
    Component {
        id: appearancePage
        AppearanceSection {
            onPanelRequested: name => root.panelRequested(name)
        }
    }
    Component {
        id: desktopPage
        WidgetsSection {
            onArranging: root.closed()
            onPanelRequested: name => root.panelRequested(name)
        }
    }
    Component {
        id: shellHubPage
        ShellHubSection {
            onArranging: {
                root.panelRequested("controls")
                root.closed()
            }
        }
    }
    Component { id: windowsPage;      WindowsSection {} }
    Component { id: launcherHubPage;  LauncherHubSection {} }
    Component { id: displaysHubPage;  DisplaysHubSection {} }
    Component { id: audioPage;        AudioSection {} }
    Component { id: inputHubPage;     InputHubSection {} }
    Component { id: printPage;        PrintSection {} }
    Component { id: powerHubPage;     PowerHubSection {} }
    Component {
        id: usersHubPage
        UsersHubSection {
            onGoTo: (sec, subTab) => root.go(sec, subTab)
        }
    }
    Component { id: focusHubPage;     FocusHubSection {} }
    Component { id: regionPage;       RegionSection {} }
    Component { id: systemHubPage;    SystemHubSection {} }
}
