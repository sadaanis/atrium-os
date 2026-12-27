// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   D O C K   S E R V I C E                                                │
// │   dock · pinned and running applications                                 │
// │                                                                          │
// │   github.com/andreumassanet/impasto                                      │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

pragma Singleton

import QtQml
import QtQuick
import Quickshell

import "../theme"

// Dock state: pinned applications, running windows, and the geometry.
//
// Pinned entries come first in their saved order, then other running
// applications. A pinned application that is running is a single item, which
// means matching Wayland window classes to desktop entries (below).
//
// ── MATCHING WINDOWS TO DESKTOP ENTRIES ─────────────────────────────────────
//
// `StartupWMClass` is the intended field but many entries lack it, so the
// entry's file id, its last dotted segment, its `Exec` binary and its name
// are also scored, and the highest claim on a class wins. When several entries
// share a `StartupWMClass` (a browser and its web apps), the one whose id
// matches it wins. Unmatched windows are still shown under their class.
Singleton {
    id: root

    // ── SETTINGS ────────────────────────────────────────────────────────────

    readonly property bool enabled: SettingsService.dockEnabled
    readonly property string edge: SettingsService.dockEdge
    readonly property string alignment: SettingsService.dockAlignment
    readonly property bool showsRunning: SettingsService.dockRunning
    readonly property bool autohide: SettingsService.dockAutohide
    readonly property bool dodge: SettingsService.dockDodge
    readonly property bool fitScreen: SettingsService.dockFitScreen
    readonly property string preset: SettingsService.dockPreset || "anid"

    function applyPreset(presetId: string): void {
        switch (presetId) {
        case "macos":
            SettingsService.setMany({
                islandGlanceDock: false,
                dockEnabled: true,
                dockPreset: "macos",
                dockEdge: "bottom",
                dockAlignment: "center",
                dockFitScreen: false,
                dockMagnify: true,
                dockIconSize: 50,
                dockGround: "liquid",
                dockOpacity: 68,
                dockShadow: true,
                dockDodge: false,
                dockAutohide: false,
                dockLauncher: true,
                dockRunning: true,
                dockWindowPreview: true,
            })
            break
        case "windows":
            SettingsService.setMany({
                islandGlanceDock: false,
                dockEnabled: false,
                dockPreset: "windows",
                barLayout: "taskbar",
                barEdge: "bottom",
                dockEdge: "bottom",
                dockAlignment: "center",
                dockFitScreen: true,
                dockMagnify: false,
                dockIconSize: 40,
                dockGround: "glass",
                dockOpacity: 88,
                dockShadow: false,
                dockDodge: false,
                dockAutohide: false,
                dockLauncher: true,
                dockRunning: true,
                dockWindowPreview: true,
            })
            break
        case "island":
        case "anid":
        default:
            // Atrium Signature keeps apps inside the Dynamic Island hover glance (no bottom dock)
            SettingsService.setMany({
                islandGlanceDock: true,
                dockEnabled: false,
                dockPreset: "island",
                barLayout: "island",
                barStyle: "island",
                barEdge: "top",
                waybarEnabled: false,
                barHidden: false,
            })
            break
        }
    }

    // Optional launcher button at the start of the dock, outside the
    // draggable row. It opens the island's launcher.
    readonly property bool hasLauncher: SettingsService.dockLauncher

    // Space the launcher button takes, including its divider.
    readonly property real lead:
        root.hasLauncher ? Theme.dockLauncher + 2 * Theme.dockGap : 0

    // Hover index for the launcher button; negative because it is not in
    // `items`.
    readonly property int launcherIndex: -2

    readonly property bool vertical: root.edge !== "bottom"

    // On every screen, or only on the one being worked on. The surface is on
    // every screen either way (`Dock.qml`).
    readonly property bool everywhere: SettingsService.dockEverywhere

    // Windows Taskbar counts as a first-class dock surface.
    readonly property bool taskbarActive: SettingsService.barLayout === "taskbar" && !SettingsService.waybarEnabled
    readonly property bool hasDockSurface: root.enabled || root.taskbarActive

    // Never render two docks simultaneously: hide the standalone edge dock only
    // while the user has the dock hosted inside the Dynamic Island or taskbar.
    readonly property bool suppressedByPreset: SettingsService.islandGlanceDock || root.taskbarActive
    readonly property bool supressedByPreset: root.suppressedByPreset

    // Whether it is painted on a screen: away under a fullscreen window on
    // that screen alone, and completely controllable from Dock settings.
    function shownOn(name: string): bool {
        return !root.suppressedByPreset
            && root.enabled && (root.count > 0 || root.hasLauncher)
            && root.coveredScreens.indexOf(" " + name + " ") < 0
    }

    // The band the desktop keeps clear of it, since its surface ignores
    // exclusive zones (see `Desktop`). Includes the Windows Taskbar height.
    readonly property int zone: {
        if (root.taskbarActive && !root.autohide && !root.dodge)
            return Theme.taskbarHeight
        return !root.suppressedByPreset
            && root.enabled && !root.autohide && !root.dodge
            && (root.count > 0 || root.hasLauncher)
            ? Theme.dockMargin + Theme.dockThickness : 0
    }

    // ── PINNED ──────────────────────────────────────────────────────────────
    //
    // Kept locally and written to the settings on a debounce. Reading back
    // from the JsonAdapter mid-edit returns a stale value, so consecutive
    // reorders would build on the wrong list.
    property var pinned: SettingsService.dockPinned ?? []

    Connections {
        target: SettingsService

        function onDockPinnedChanged(): void {
            if (saver.running)
                return
            root.pinned = SettingsService.dockPinned ?? []
        }
    }

    readonly property Timer saver: Timer {
        interval: 120
        onTriggered: SettingsService.set("dockPinned", root.pinned)
    }

    function write(next: var): void {
        root.pinned = next
        saver.restart()
    }

    function isPinned(id: string): bool {
        return id !== "" && root.pinned.indexOf(id) >= 0
    }

    function pin(id: string): void {
        if (id === "" || root.isPinned(id))
            return
        root.write(root.pinned.concat([id]))
    }

    function unpin(id: string): void {
        root.write(root.pinned.filter(entry => entry !== id))
    }

    function togglePin(id: string): void {
        if (root.isPinned(id))
            root.unpin(id)
        else
            root.pin(id)
    }

    // `from` and `to` are positions in the pinned list.
    function reorder(from: int, to: int): void {
        if (from < 0 || from >= root.pinned.length || to < 0 || to >= root.pinned.length
                || from === to)
            return
        const next = root.pinned.slice()
        next.splice(to, 0, next.splice(from, 1)[0])
        root.write(next)
    }

    // ── APPLICATION INDEX ───────────────────────────────────────────────────

    readonly property var applications: LauncherService.applications

    function entryOf(id: string): var {
        return root.applications.find(app => app.id === id) ?? null
    }

    // `/usr/bin/foo %U` -> `foo`.
    function binaryOf(exec: string): string {
        const first = (exec ?? "").trim().split(/\s+/)[0] ?? ""
        return first.replace(/"/g, "").split("/").pop()
    }

    // Window class -> best-scoring entry id. Built once from the application
    // list instead of searched on every focus change.
    readonly property var classIndex: {
        const best = ({})
        const claim = (key, id, score) => {
            const normalised = (key ?? "").trim().toLowerCase()
            if (normalised === "")
                return
            const held = best[normalised]
            if (!held || score > held.score)
                best[normalised] = { id: id, score: score }
        }
        for (const app of root.applications) {
            const base = app.id.replace(/\.desktop$/, "")
            const wmclass = app.wmclass ?? ""
            claim(app.name, app.id, 1)
            claim(root.binaryOf(app.exec), app.id, 2)
            // `org.kde.okular` often has the window class `okular`.
            claim(base.split(".").pop(), app.id, 3)
            claim(base, app.id, 4)
            // AnidOS standalone apps share the `org.quickshell` process class
            // and are disambiguated by title in `idForClient`. Do not let one
            // `anidos-*.desktop` claim all `org.quickshell` windows generically.
            if (!(wmclass.toLowerCase() === "org.quickshell" && app.id.startsWith("anidos-"))) {
                // Bonus when the id matches too: breaks ties between a browser
                // and its web apps.
                claim(wmclass, app.id,
                      wmclass.toLowerCase() === base.toLowerCase() ? 6 : 5)
            }
        }
        return best
    }

    function idFor(windowClass: string): string {
        const key = (windowClass ?? "").trim().toLowerCase()
        if (key === "")
            return ""
        let found = root.classIndex[key]
        if (!found) {
            const base = key.replace(/-(app|bin|desktop|gui|wayland|electron)$/i, "")
            if (base !== key && base !== "")
                found = root.classIndex[base]
        }
        return found ? found.id : ""
    }

    function idForClient(client: var): string {
        const cls = (client && client.class ? client.class : "").trim()
        if (cls.toLowerCase() === "org.quickshell") {
            const title = (client.title ?? "").trim().toLowerCase()
            if (title === "settings" || title === Tr.t("Settings").toLowerCase())
                return "anidos-settings.desktop"
            if (title === "task manager" || title === Tr.t("Task Manager").toLowerCase())
                return "anidos-taskmanager.desktop"
            if (title === "notes & tasks" || title === "notes & to-do"
                    || title === Tr.t("Notes & Tasks").toLowerCase()
                    || title === Tr.t("Notes & To-Do").toLowerCase())
                return "anidos-notes.desktop"
            if (title === "calendar" || title === Tr.t("Calendar").toLowerCase())
                return "anidos-calendar.desktop"
            if (title === "camera" || title === Tr.t("Camera").toLowerCase())
                return "anidos-camera.desktop"
            if (title === "photos" || title === Tr.t("Photos").toLowerCase())
                return "anidos-photos.desktop"
            if (title === "calculator" || title === Tr.t("Calculator").toLowerCase())
                return "anidos-calculator.desktop"
            if (title === "weather" || title === Tr.t("Weather").toLowerCase())
                return "anidos-weather.desktop"
            if (title === "clock" || title === Tr.t("Clock").toLowerCase())
                return "anidos-clock.desktop"
            if (title === "store" || title === "shelly" || title === "shelly store" || title === Tr.t("Store").toLowerCase() || title === Tr.t("Shelly").toLowerCase())
                return "com.shellyorg.shelly.desktop"
            if (title === "assistant" || title === "anid" || title === "hermes" || title === "hermes agent" || title === Tr.t("Assistant").toLowerCase())
                return "anidos-assistant.desktop"
        }
        return root.idFor(cls)
    }

    // ── RUNNING ─────────────────────────────────────────────────────────────
    //
    // Keeps `HyprlandService.clients` live while the dock or any note deck
    // needs it (both test for fullscreen windows). Decks are read from the
    // settings, not `DesktopService`, which depends on this service's zone.
    readonly property bool decksExist: {
        const list = SettingsService.desktopWidgets
        const length = list && typeof list.length === "number" ? list.length : 0
        for (let index = 0; index < length; index++) {
            if (list[index] && list[index].edge)
                return true
        }
        return false
    }

    readonly property bool watchingDockClients: root.enabled || SettingsService.islandGlanceDock || SettingsService.barLayout === "taskbar" || root.decksExist

    readonly property Binding watching: Binding {
        target: HyprlandService
        property: "watchClients"
        value: root.watchingDockClients
    }

    onWatchingDockClientsChanged: {
        if (root.watchingDockClients)
            HyprlandService.loadClients()
    }

    Component.onCompleted: {
        if (root.watchingDockClients)
            HyprlandService.loadClients()
    }

    // One group per application in first-opened order. Windows without a
    // class are skipped.
    readonly property var groups: {
        const order = []
        const seen = ({})
        for (const client of HyprlandService.clients) {
            const cls = (client.class ?? "").trim()
            if (cls === "")
                continue
            const id = root.idForClient(client)
            const key = id !== "" ? id : (
                cls.toLowerCase() === "org.quickshell" && (client.title ?? "").trim() !== ""
                    ? `qs:${client.title.trim().toLowerCase()}`
                    : `class:${cls.toLowerCase()}`
            )
            if (!seen[key]) {
                seen[key] = { key: key, id: id, cls: cls, windows: [] }
                order.push(seen[key])
            }
            seen[key].windows.push(client)
        }
        return order
    }

    function groupFor(key: string): var {
        return root.groups.find(group => group.key === key) ?? null
    }

    // A fullscreen window on the workspace a screen is showing. Hyprland
    // reports maximised as 1 and fullscreen as 2; only the latter hides the
    // dock — and only on its own screen.
    function coveredOn(name: string): bool {
        const workspace = HyprlandService.activeOn(name)
        return workspace > 0 && HyprlandService.clients.some(
            client => (client.fullscreen ?? 0) >= 2
                && client.workspace && client.workspace.id === workspace)
    }

    // The screens it is away from, as one padded string. A plain value rather
    // than a list, so the desktop's insets are worked out again when the
    // answer changes and not every time a window changes its title: the client
    // list is read here, once, instead of by a board's every binding.
    readonly property string coveredScreens: {
        let out = " "
        for (const screen of Quickshell.screens)
            if (root.coveredOn(screen.name))
                out += screen.name + " "
        return out
    }

    // ── ITEMS ───────────────────────────────────────────────────────────────
    //
    // Pinned in their order, then other running applications in the order
    // they were opened. A running pinned app stays in its pinned slot.
    readonly property var items: {
        const list = []
        const usedIds = new Set()
        const browserFallbacks = [
            "brave-origin.desktop",
            "brave-origin-nightly.desktop",
            "floorp.desktop",
            "chromium.desktop",
            "firefox.desktop"
        ]
        for (const id of root.pinned) {
            let resolvedId = id
            if (root.applications.length > 0 && !root.entryOf(id) && browserFallbacks.includes(id)) {
                const alt = browserFallbacks.find(cand => cand !== id && root.entryOf(cand) !== null)
                if (alt)
                    resolvedId = alt
            }
            if (usedIds.has(resolvedId))
                continue
            usedIds.add(resolvedId)
            list.push(root.describe(resolvedId, "", root.groupFor(resolvedId)))
        }
        if (!root.showsRunning)
            return list
        for (const group of root.groups) {
            if (group.id !== "" && (root.isPinned(group.id) || usedIds.has(group.id)))
                continue
            list.push(root.describe(group.id, group.cls, group))
        }
        return list
    }

    // A pinned entry whose desktop file is gone keeps its slot under its id,
    // so it can still be unpinned.
    function describe(id: string, cls: string, group: var): var {
        const entry = id !== "" ? root.entryOf(id) : null
        const windows = group ? group.windows : []
        return {
            key: id !== "" ? id : `class:${cls.toLowerCase()}`,
            id: id,
            name: entry ? entry.name : (cls !== "" ? cls : id.replace(/\.desktop$/, "")),
            icon: entry ? entry.icon : cls.toLowerCase(),
            pinned: root.isPinned(id),
            // Listed individually for the context menu.
            windows: windows.map(client => ({
                address: client.address,
                class: client.class || "",
                title: client.title || client.class,
                workspace: client.workspace ? client.workspace.id : 0,
                // The focused window, so a repeat click can cycle to the next
                // one. Uses the focused address rather than `focusHistoryID`,
                // which is stale after focusing an empty workspace.
                front: client.address === HyprlandService.focusedAddress
            })),
            running: windows.length > 0,
            active: windows.some(client => client.address === HyprlandService.focusedAddress)
        }
    }

    readonly property int count: root.items.length

    // A divider is drawn only when there are both pinned and unpinned items.
    readonly property int pinnedCount: root.pinned.length
    readonly property bool divides:
        root.pinnedCount > 0 && root.count > root.pinnedCount

    // ── GEOMETRY ────────────────────────────────────────────────────────────
    //
    // Computed rather than measured: the input mask is cut from these numbers
    // and would lag a frame behind a layout pass.

    // Offsets from the start of the capsule.
    readonly property real launcherOffset: Theme.dockPadding

    // Computed layout metrics per surface (`surfaceWidth`, `surfaceHeight`).
    // When `fitScreen` is enabled, grows icon size cleanly up to a compact height
    // cap (~60px icon / ~76px dock) so it never gets too tall, then expands gap
    // spacing evenly until the capsule covers both sides minus breathing margins.
    function metrics(surfaceWidth: real, surfaceHeight: real): var {
        const vert = root.vertical
        const along = vert ? surfaceHeight : surfaceWidth
        const across = vert ? surfaceWidth : surfaceHeight
        const n = root.count
        const hasL = root.hasLauncher
        const div = root.divides

        const gapCount = Math.max(0, n + (hasL ? 1 : 0) - 1)
            + (hasL && n > 0 ? 1 : 0)
            + (div ? 1 : 0)

        let icon = Theme.dockIcon
        let launcher = Theme.dockLauncher
        let padding = Theme.dockPadding
        let gap = Theme.dockGap
        let sideMargin = Theme.dockMargin
        let length = 0

        if (root.fitScreen && (n > 0 || hasL) && along > 120) {
            sideMargin = Math.max(Theme.dockMargin * 2, 20)
            const vertClear = vert ? Theme.barClearance : 0
            const availAlong = Math.max(160, along - 2 * sideMargin - vertClear)
            // Keep dock sleek in height ("doesn't become too tall"): cap icon at <= 60px (or user size up to 64)
            const maxIconCap = Math.min(64, Math.max(Theme.dockIcon, Math.min(60, Math.round(across * 0.056))))
            const weight = n + (hasL ? 0.7 : 0)
            const maxFitIcon = weight > 0
                ? Math.floor((availAlong - 2 * Theme.dockPadding - gapCount * Theme.dockGap) / weight)
                : Theme.dockIcon
            icon = Math.max(28, Math.min(maxIconCap, maxFitIcon))
            launcher = Math.round(icon * 0.7)
            padding = Math.min(8, Math.max(Theme.dockPadding, Math.round(icon * 0.13)))
            const iconsSpan = (hasL ? launcher : 0) + n * icon
            gap = gapCount > 0
                ? Math.max(Theme.dockGap, (availAlong - 2 * padding - iconsSpan) / gapCount)
                : Theme.dockGap
            length = availAlong
        } else {
            if (n === 0) {
                length = hasL ? 2 * padding + launcher : 0
            } else {
                const lLead = hasL ? launcher + 2 * gap : 0
                length = padding + lLead + (n - 1) * (icon + gap) + (div ? gap : 0) + icon + padding
            }
        }

        const thickness = icon + 2 * padding
        const start = root.fitScreen
            ? ((vert ? Theme.barClearance : 0) + sideMargin)
            : (root.alignment === "start"
                ? Theme.dockMargin
                : (root.alignment === "end"
                    ? along - length - Theme.dockMargin
                    : (along - length) / 2))
        const away = root.edge === "left"
            ? Theme.dockMargin
            : across - Theme.dockMargin - thickness

        return {
            icon: icon,
            launcher: launcher,
            padding: padding,
            gap: gap,
            thickness: thickness,
            length: length,
            sideMargin: sideMargin,
            x: vert ? away : start,
            y: vert ? start : away,
            width: vert ? thickness : length,
            height: vert ? length : thickness,
        }
    }

    function offsetFor(m: var, index: int): real {
        const lLead = root.hasLauncher ? m.launcher + 2 * m.gap : 0
        return m.padding + lLead
            + index * (m.icon + m.gap)
            + (root.divides && index >= root.pinnedCount ? m.gap : 0)
    }

    function offsetOf(index: int): real {
        return Theme.dockPadding + root.lead
            + index * (Theme.dockIcon + Theme.dockGap)
            + (root.divides && index >= root.pinnedCount ? Theme.dockGap : 0)
    }

    readonly property real length: {
        if (root.count === 0)
            return root.hasLauncher ? 2 * Theme.dockPadding + Theme.dockLauncher : 0
        return root.offsetOf(root.count - 1) + Theme.dockIcon + Theme.dockPadding
    }

    // The capsule's rectangle inside the full-screen surface. The surface
    // never resizes (resizing a layer surface flickers), which also leaves
    // room for menus larger than the dock.
    function box(surfaceWidth: real, surfaceHeight: real): var {
        const m = root.metrics(surfaceWidth, surfaceHeight)
        return { x: m.x, y: m.y, width: m.width, height: m.height }
    }

    // Offset that moves a hidden dock and its shadow fully off screen.
    readonly property real retreat: Math.max(Theme.dockThickness, 68 + 16) + Theme.dockMargin

    readonly property real hiddenX: root.edge === "left"
        ? -root.retreat : (root.edge === "right" ? root.retreat : 0)
    readonly property real hiddenY: root.edge === "bottom" ? root.retreat : 0

    // ── DRAG ────────────────────────────────────────────────────────────────
    //
    // Only pinned items reorder. During a drag the list is untouched and
    // delegates shift by binding to these values, so no delegate is recreated
    // and the pointer grab survives. The list is written once, on drop.
    property string dragging: ""
    property int dragFrom: -1
    property int dropAt: -1

    // Display index of `index` while a drag is in progress.
    function shifted(index: int): int {
        if (root.dragging === "" || root.dragFrom < 0 || root.dropAt < 0
                || index === root.dragFrom)
            return index
        if (root.dragFrom < root.dropAt)
            return (index > root.dragFrom && index <= root.dropAt) ? index - 1 : index
        return (index >= root.dropAt && index < root.dragFrom) ? index + 1 : index
    }

    // Drop slot for an offset along the capsule, clamped to the pinned run.
    function slotAt(offset: real, iconSize: real, gapSize: real, padSize: real, launcherSize: real): int {
        const ic = iconSize > 0 ? iconSize : Theme.dockIcon
        const gp = gapSize > 0 ? gapSize : Theme.dockGap
        const pd = padSize > 0 ? padSize : Theme.dockPadding
        const ln = launcherSize > 0 ? launcherSize : Theme.dockLauncher
        const lLead = root.hasLauncher ? ln + 2 * gp : 0
        const step = ic + gp
        const raw = Math.round((offset - pd - lLead) / step)
        return Math.max(0, Math.min(root.pinnedCount - 1, raw))
    }

    function beginDrag(key: string, index: int): void {
        root.dragging = key
        root.dragFrom = index
        root.dropAt = index
    }

    function endDrag(): void {
        if (root.dragging !== "")
            root.reorder(root.dragFrom, root.dropAt)
        root.dragging = ""
        root.dragFrom = -1
        root.dropAt = -1
    }

    // ── ACTIONS ─────────────────────────────────────────────────────────────
    //
    // Click: launch if not running, focus if not focused, otherwise cycle to
    // the application's next window.
    function activate(item: var): void {
        if (!item)
            return
        if (!item.running) {
            root.launch(item)
            return
        }
        if (!item.active) {
            HyprlandService.focusWindow(item.windows[0].address)
            return
        }
        if (item.windows.length < 2) {
            Hyprland.dispatch(`function() hl.dispatch(hl.dsp.window.move({ window = "address:${item.windows[0].address}", workspace = "special:minimized", follow = false })) for _, m in ipairs(hl.get_monitors() or {}) do if m.special_workspace and m.special_workspace.name == "special:minimized" then hl.dispatch(hl.dsp.workspace.toggle_special("minimized")) end end end`)
            return
        }
        const at = item.windows.findIndex(window => window.front)
        HyprlandService.focusWindow(
            item.windows[(at + 1) % item.windows.length].address)
    }

    // New instance. Unmatched windows have no entry to launch from.
    function launch(item: var): void {
        if (!item || item.id === "")
            return
        LauncherService.launchDesktop(item.id)
    }

    function closeAll(item: var): void {
        if (!item)
            return
        for (const window of item.windows)
            HyprlandService.closeWindow(window.address)
    }
}
