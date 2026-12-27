// ╭──────────────────────────────────────────────────────────────────────────╮
// │   A T R I U M   C L A S S I C   M E N U   &   L A U N C H E R            │
// │   Crisp keyboard-first Hyprland Classic launcher & command menu          │
// │   100% native Atrium OS actions · zero external daemons · zero bloat     │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland

import "../theme"
import "../services"

PanelWindow {
    id: root

    property bool shown: false
    property string mode: "apps"        // "apps" | "menu"
    property string menuRoute: "root"   // "root" | "style" | "presets" | "capture" | "system"
    property string query: ""
    property int selectedIndex: 0

    signal openPanelRequested(string panelName)
    signal openSettingsRequested()
    signal openStoreRequested()
    signal openAssistantRequested()

    function openMode(targetMode: string, route = "root"): void {
        if (root.shown && root.mode === targetMode && (targetMode !== "menu" || root.menuRoute === route)) {
            root.close()
            return
        }
        root.mode = targetMode
        root.menuRoute = route || "root"
        root.query = ""
        root.selectedIndex = 0
        root.shown = true
        Qt.callLater(() => searchField.forceActiveFocus())
    }

    function close(): void {
        root.shown = false
        root.query = ""
        root.menuRoute = "root"
        root.selectedIndex = 0
    }

    visible: root.shown
    color: "transparent"
    WlrLayershell.namespace: "atrium-classic-menu"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    readonly property var menuTree: ({
        "root": [
            { id: "apps",      icon: "󰀻", label: "Apps",                hint: "Launch installed applications",          action: "mode:apps" },
            { id: "store",     icon: "󰏖", label: "Install",             hint: "Atrium Store (Arch · AUR · Flatpak)",    action: "store" },
            { id: "style",     icon: "󰏘", label: "Style & Presets",     hint: "Theme, dark/light, wallpapers, layouts", action: "route:style" },
            { id: "settings",  icon: "󰒓", label: "Settings",            hint: "Atrium OS System Settings",              action: "settings" },
            { id: "capture",   icon: "󰄀", label: "Capture",             hint: "Screenshot & screen recording",          action: "route:capture" },
            { id: "keys",      icon: "󰌌", label: "Keybindings",         hint: "View Hyprland & Atrium shortcuts",       action: "panel:keys" },
            { id: "ai",        icon: "󰚩", label: "Atrium AI",           hint: "Open Atrium AI Assistant",               action: "assistant" },
            { id: "system",    icon: "󰐥", label: "System",              hint: "Lock, suspend, restart, shut down",      action: "route:system" }
        ],
        "style": [
            { id: "back",      icon: "󰁍", label: "Back",                hint: "Return to main menu",                    action: "route:root" },
            { id: "darklight", icon: "󰔎", label: Theme.isLight ? "Switch to Dark Mode" : "Switch to Light Mode", hint: "Auto-pairs Atrium dark/light wallpaper", action: "toggle-theme" },
            { id: "wallpaper", icon: "󰸉", label: "Wallpapers",          hint: "Change wallpaper & palette",             action: "panel:appearance" },
            { id: "presets",   icon: "󰕮", label: "Desktop Presets",     hint: "Atrium · macOS · Windows · Hyprland",    action: "route:presets" },
            { id: "app_set",   icon: "󰏘", label: "Appearance Settings", hint: "Opacity, blur, bar & cursor color",      action: "settings:appearance" }
        ],
        "presets": [
            { id: "back",      icon: "󰁍", label: "Back",                hint: "Return to Style & Presets",              action: "route:style" },
            { id: "p_atrium",  icon: "󰣇", label: "Atrium Signature",    hint: "Unified glass Dynamic Island + tiling",  action: "preset:anidos" },
            { id: "p_mac",     icon: "󰀵", label: "macOS Style",         hint: "Top notch bar + floating bottom dock",   action: "preset:macos" },
            { id: "p_win",     icon: "󰨡", label: "Windows 11",          hint: "Bottom taskbar + floating windows",      action: "preset:windows" },
            { id: "p_hypr",    icon: "󰖲", label: "Hyprland Classic",    hint: "Crisp top bar + sharp tiled borders",    action: "preset:hyprland" }
        ],
        "capture": [
            { id: "back",      icon: "󰁍", label: "Back",                hint: "Return to main menu",                    action: "route:root" },
            { id: "c_area",    icon: "󰩬", label: "Screenshot Region",   hint: "Select an area on screen",               action: "cmd:capture-region" },
            { id: "c_screen",  icon: "󰍹", label: "Screenshot Screen",   hint: "Capture full active monitor",            action: "cmd:capture-screen" },
            { id: "c_rec",     icon: "󰻃", label: "Screen Recorder",     hint: "Toggle screen recording",                action: "cmd:record-toggle" }
        ],
        "system": [
            { id: "back",      icon: "󰁍", label: "Back",                hint: "Return to main menu",                    action: "route:root" },
            { id: "s_lock",    icon: "󰌾", label: "Lock Screen",         hint: "Lock current session",                   action: "sys:lock" },
            { id: "s_susp",    icon: "󰤄", label: "Suspend",             hint: "Put system to sleep",                    action: "sys:suspend" },
            { id: "s_reboot",  icon: "󰜉", label: "Restart",             hint: "Reboot computer",                        action: "sys:reboot" },
            { id: "s_off",     icon: "󰐥", label: "Shut Down",           hint: "Power off computer",                     action: "sys:poweroff" }
        ]
    })

    readonly property var items: {
        const q = (root.query || "").trim().toLowerCase()
        if (root.mode === "menu") {
            const list = root.menuTree[root.menuRoute] || root.menuTree.root
            if (!q) return list
            return list.filter(it =>
                (it.label || "").toLowerCase().indexOf(q) !== -1
                || (it.hint || "").toLowerCase().indexOf(q) !== -1
            )
        }
        // Apps mode: pull from LauncherService and strictly exclude any leftover omarchy apps
        const raw = LauncherService.search(q) || []
        const out = []
        for (let i = 0; i < raw.length && out.length < 40; i++) {
            const entry = raw[i]
            if (!entry) continue
            const nameL = String(entry.name || entry.title || "").toLowerCase()
            const idL = String(entry.id || entry.desktopId || "").toLowerCase()
            if (nameL.indexOf("omarchy") !== -1 || idL.indexOf("omarchy") !== -1)
                continue
            out.push({
                id: entry.id || String(i),
                icon: entry.icon || "",
                glyph: entry.glyph || "󰀻",
                label: entry.name || entry.title || "",
                hint: entry.subtitle || entry.comment || entry.genericName || "",
                entry: entry
            })
        }
        return out
    }

    onItemsChanged: {
        if (root.selectedIndex >= root.items.length)
            root.selectedIndex = Math.max(0, root.items.length - 1)
    }

    function activateCurrent(): void {
        if (root.items.length === 0) return
        const idx = Math.max(0, Math.min(root.selectedIndex, root.items.length - 1))
        const item = root.items[idx]
        if (!item) return

        if (root.mode === "apps") {
            root.close()
            if (item.entry) {
                const k = String(item.entry.kind || "")
                if (k === "panel") {
                    root.openPanelRequested(String(item.entry.panel || item.entry.id || ""))
                } else {
                    LauncherService.activate(item.entry)
                }
            }
            return
        }

        const act = String(item.action || "")
        if (act === "mode:apps") {
            root.mode = "apps"
            root.query = ""
            root.selectedIndex = 0
            searchField.forceActiveFocus()
            return
        }
        if (act.startsWith("route:")) {
            root.menuRoute = act.slice(6)
            root.query = ""
            root.selectedIndex = 0
            return
        }
        root.close()
        if (act === "store") {
            root.openStoreRequested()
        } else if (act === "settings") {
            root.openSettingsRequested()
        } else if (act.startsWith("settings:")) {
            Quickshell.execDetached(["anidos-settings", act.slice(9)])
        } else if (act === "assistant") {
            root.openAssistantRequested()
        } else if (act.startsWith("panel:")) {
            root.openPanelRequested(act.slice(6))
        } else if (act === "toggle-theme") {
            SettingsService.set("globalTheme", Theme.isLight ? "dark" : "light")
        } else if (act.startsWith("preset:")) {
            PresetService.applyPreset(act.slice(7))
        } else if (act === "cmd:capture-region") {
            CaptureService.open("region", "photo", "clipboard", 0)
        } else if (act === "cmd:capture-screen") {
            CaptureService.open("screen", "photo", "clipboard", 0)
        } else if (act === "cmd:record-toggle") {
            RecorderService.toggle()
        } else if (act === "sys:lock") {
            LockService.lock()
        } else if (act === "sys:suspend") {
            Quickshell.execDetached(["systemctl", "suspend"])
        } else if (act === "sys:reboot") {
            Quickshell.execDetached(["systemctl", "reboot"])
        } else if (act === "sys:poweroff") {
            Quickshell.execDetached(["systemctl", "poweroff"])
        }
    }

    // Subtle dim click-outside backdrop
    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.36)
        MouseArea {
            anchors.fill: parent
            onClicked: root.close()
        }
    }

    // Crisp Omarchy-inspired centered sharp-bordered card (Atrium themed)
    Rectangle {
        id: card
        anchors.centerIn: parent
        width: Math.min(560, parent.width - 48)
        height: Math.min(500, Math.max(220, 96 + Math.min(root.items.length, 9) * 44))
        radius: 6
        color: Theme.isLight ? Qt.rgba(0.95, 0.96, 0.98, 0.95) : Qt.rgba(0.06, 0.075, 0.11, 0.94)
        border.width: 2
        border.color: Theme.accent
        clip: true

        MouseArea { anchors.fill: parent } // absorb clicks inside card

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 10

            // Top search + mode tabs
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Text {
                    text: root.mode === "apps" ? "󰍉" : "󰣇"
                    font.family: Theme.fontMono
                    font.pixelSize: 16
                    color: Theme.accent
                }

                TextInput {
                    id: searchField
                    Layout.fillWidth: true
                    text: root.query
                    color: Theme.text
                    selectionColor: Theme.accent
                    font.family: Theme.fontMono
                    font.pixelSize: 14
                    verticalAlignment: TextInput.AlignVCenter
                    onTextChanged: {
                        root.query = text
                        root.selectedIndex = 0
                    }

                    Text {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        visible: !searchField.text
                        text: root.mode === "apps"
                            ? "Search apps…"
                            : (root.menuRoute === "root" ? "Atrium Menu…" : `Atrium Menu › ${root.menuRoute}…`)
                        font.family: Theme.fontMono
                        font.pixelSize: 14
                        color: Theme.textMuted
                    }

                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_Escape) {
                            if (root.mode === "menu" && root.menuRoute !== "root") {
                                root.menuRoute = "root"
                                root.query = ""
                                root.selectedIndex = 0
                            } else {
                                root.close()
                            }
                            event.accepted = true
                        } else if (event.key === Qt.Key_Down || (event.key === Qt.Key_J && (event.modifiers & Qt.ControlModifier))) {
                            if (root.items.length > 0)
                                root.selectedIndex = (root.selectedIndex + 1) % root.items.length
                            event.accepted = true
                        } else if (event.key === Qt.Key_Up || (event.key === Qt.Key_K && (event.modifiers & Qt.ControlModifier))) {
                            if (root.items.length > 0)
                                root.selectedIndex = (root.selectedIndex - 1 + root.items.length) % root.items.length
                            event.accepted = true
                        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                            root.activateCurrent()
                            event.accepted = true
                        } else if (event.key === Qt.Key_Tab) {
                            root.mode = (root.mode === "apps") ? "menu" : "apps"
                            root.menuRoute = "root"
                            root.query = ""
                            root.selectedIndex = 0
                            event.accepted = true
                        } else if (event.key === Qt.Key_Backspace && searchField.text === "" && root.mode === "menu" && root.menuRoute !== "root") {
                            root.menuRoute = "root"
                            root.selectedIndex = 0
                            event.accepted = true
                        }
                    }
                }

                // Compact mode pill (Tab to switch)
                Rectangle {
                    Layout.preferredHeight: 24
                    Layout.preferredWidth: modeLbl.implicitWidth + 16
                    radius: 4
                    color: Qt.alpha(Theme.accent, 0.16)
                    border.width: 1
                    border.color: Qt.alpha(Theme.accent, 0.45)

                    Text {
                        id: modeLbl
                        anchors.centerIn: parent
                        text: root.mode === "apps" ? "Apps · Tab" : "Menu · Tab"
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                        color: Theme.accent
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.mode = (root.mode === "apps") ? "menu" : "apps"
                            root.menuRoute = "root"
                            root.query = ""
                            root.selectedIndex = 0
                            searchField.forceActiveFocus()
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: Qt.alpha(Theme.text, 0.12)
            }

            ListView {
                id: listView
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 2
                model: root.items
                currentIndex: root.selectedIndex
                highlightMoveDuration: 80
                boundsBehavior: Flickable.StopAtBounds

                delegate: Rectangle {
                    id: rowItem
                    required property var modelData
                    required property int index
                    width: listView.width
                    height: 42
                    radius: 4
                    readonly property bool selected: index === root.selectedIndex
                    color: selected
                        ? Qt.alpha(Theme.accent, 0.22)
                        : (rowHover.containsMouse ? Qt.alpha(Theme.text, 0.06) : "transparent")
                    border.width: selected ? 1 : 0
                    border.color: Qt.alpha(Theme.accent, 0.55)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 10

                        // App icon image or Nerd Font glyph
                        Item {
                            Layout.preferredWidth: 22
                            Layout.preferredHeight: 22

                            Image {
                                id: rowIconImg
                                anchors.fill: parent
                                visible: root.mode === "apps" && status === Image.Ready
                                source: (root.mode === "apps" && rowItem.modelData.icon)
                                    ? Theme.appIcon(rowItem.modelData.icon)
                                    : ""
                                sourceSize: Qt.size(32, 32)
                                fillMode: Image.PreserveAspectFit
                                asynchronous: true
                            }

                            Text {
                                anchors.centerIn: parent
                                visible: root.mode === "menu" || !rowIconImg.visible
                                text: root.mode === "menu" ? (rowItem.modelData.icon || "󰣇") : (rowItem.modelData.glyph || "󰀻")
                                font.family: Theme.fontMono
                                font.pixelSize: 15
                                color: rowItem.selected ? Theme.accent : Theme.textMuted
                            }
                        }

                        Text {
                            text: rowItem.modelData.label || ""
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            font.weight: rowItem.selected ? Font.DemiBold : Font.Normal
                            color: Theme.text
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            text: rowItem.modelData.hint || ""
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                            color: Theme.textMuted
                            elide: Text.ElideRight
                            horizontalAlignment: Text.AlignRight
                        }
                    }

                    MouseArea {
                        id: rowHover
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: root.selectedIndex = rowItem.index
                        onClicked: {
                            root.selectedIndex = rowItem.index
                            root.activateCurrent()
                        }
                    }
                }
            }
        }
    }
}
