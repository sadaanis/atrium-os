pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    // Four store sections: "home" | "search" | "flatpak" | "installed"
    property string activeSection: "home"
    property string selectedCategoryFilter: "all"

    property bool loadingHome: false
    property bool searching: false
    property bool loadingFlatpak: false
    property bool loadingFlatpakMeta: false
    property bool loadingInstalled: false
    property bool rebuildingIndex: false

    property var banners: []
    property var categories: []
    property int totalCurated: 0
    property string activeTheme: "hicolor"

    property string searchQuery: ""
    property string searchFilter: "all" // "all" | "official" | "aur" | "themes"
    property var searchResults: []

    // Dedicated Flatpak Store (Flathub AppStream + Permissions)
    property string flatpakQuery: ""
    property string flatpakCategory: "all"
    property bool flatpakUserScope: true
    property int flatpakCatalogTotal: 0
    property var flatpakResults: []
    property var selectedFlatpakMeta: null
    property var selectedFlatpakCard: null

    property var installedApps: []
    property string installedFilter: "app" // "app" | "explicit" | "all" | "aur" | "flatpak"
    property string installedQuery: ""
    property int installedTotalCount: 0
    property int installedAppCount: 0
    property int installedExplicitCount: 0
    property var updates: []
    property int iconIndexCount: 0
    property int flatpakInstalledCount: 0

    readonly property var filteredInstalledApps: {
        const list = root.installedApps || []
        const f = root.installedFilter || "all"
        const q = (root.installedQuery || "").trim().toLowerCase()
        return list.filter(item => {
            if (f === "app" && item.category && item.category !== "app") return false
            if (f === "explicit" && !item.explicit) return false
            if (f === "aur" && item.source !== "aur") return false
            if (f === "flatpak" && item.source !== "flatpak") return false
            if (q !== "") {
                const t = String(item.title || "").toLowerCase()
                const p = String(item.pkg || "").toLowerCase()
                const d = String(item.description || "").toLowerCase()
                if (!t.includes(q) && !p.includes(q) && !d.includes(q)) return false
            }
            return true
        })
    }

    // Live In-Backend Transaction Queue & Log Stream (Zero external terminal windows)
    property var activeTransactions: [] // [{ id, pkg, label, source, stage, progress, blockedBy, done, ok, expanded, cancelled }]
    property var _txLogsMap: ({})
    property int logVersion: 0
    property var txQueue: []
    property bool txRunning: false
    property var currentTx: null
    property bool txCancelling: false
    property string _lastLoggedKey: ""

    function logsForTx(txId: string, _rev: int): var {
        if (!txId) return []
        return root._txLogsMap[txId] || []
    }

    readonly property var displayTx: {
        const list = root.activeTransactions || []
        if (list.length === 0) return ({})
        if (root.currentTx) {
            const running = list.find(t => t.id === root.currentTx.id)
            if (running) return running
        }
        const pending = list.find(t => !t.done)
        return pending || list[0]
    }

    property string statusToast: ""

    readonly property string sysdBin: `${Quickshell.env("HOME")}/.local/bin/anid-sysd`

    readonly property var filteredSearchResults: {
        const f = root.searchFilter
        if (f === "all")
            return root.searchResults
        return root.searchResults.filter(item => {
            if (f === "official") return item.official === true
            if (f === "aur") return item.official === false
            if (f === "themes") return item.isTheme === true
            return true
        })
    }

    readonly property var visibleCategories: {
        if (root.selectedCategoryFilter === "all")
            return root.categories
        return root.categories.filter(c => c.id === root.selectedCategoryFilter)
    }

    function showToast(msg: string): void {
        root.statusToast = msg
        toastTimer.restart()
    }

    Timer {
        id: toastTimer
        interval: 3200
        onTriggered: root.statusToast = ""
    }

    function loadHome(): void {
        if (homeProc.running)
            return
        root.loadingHome = true
        homeProc.exec([root.sysdBin, "shelly-store", "home"])
    }

    function loadInstalled(): void {
        if (!installedProc.running) {
            root.loadingInstalled = true
            installedProc.exec([root.sysdBin, "shelly-store", "installed"])
        }
        if (!updatesProc.running)
            updatesProc.exec([root.sysdBin, "shelly-store", "updates"])
    }

    function runSearch(q: string): void {
        const clean = (q || "").trim()
        root.searchQuery = clean
        if (clean !== "")
            root.activeSection = "search"
        if (searchProc.running)
            searchProc.running = false
        root.searching = true
        searchProc.exec([root.sysdBin, "shelly-store", "search", clean])
    }

    function loadFlatpak(q = "", cat = ""): void {
        const cleanQ = (q !== undefined && q !== null) ? String(q).trim() : root.flatpakQuery
        const cleanCat = (cat && cat !== "") ? cat : root.flatpakCategory
        root.flatpakQuery = cleanQ
        root.flatpakCategory = cleanCat
        if (flatpakProc.running)
            flatpakProc.running = false
        root.loadingFlatpak = true
        flatpakProc.exec([root.sysdBin, "shelly-store", "flatpak", "--cat", cleanCat, cleanQ])
    }

    function inspectFlatpak(appCard): void {
        if (!appCard || !appCard.id)
            return
        root.selectedFlatpakCard = appCard
        root.selectedFlatpakMeta = null
        root.loadingFlatpakMeta = true
        if (flatpakFastProc.running)
            flatpakFastProc.running = false
        if (flatpakMetaProc.running)
            flatpakMetaProc.running = false
        flatpakFastProc.exec([root.sysdBin, "shelly-store", "flatpak-fast", appCard.id])
        flatpakMetaProc.exec([root.sysdBin, "shelly-store", "flatpak-meta", appCard.id])
    }

    function closeFlatpakDetail(): void {
        root.selectedFlatpakCard = null
        root.selectedFlatpakMeta = null
    }

    function rebuildLocalIndex(): void {
        if (rebuildProc.running)
            return
        root.rebuildingIndex = true
        root.showToast("Rebuilding local icon & Flatpak AppStream cache…")
        rebuildProc.exec([root.sysdBin, "shelly-store", "rebuild-index"])
    }

    // ── 100% Native Rust Store Transactions (Zero /usr/bin/shelly!) ─────────

    function launchPackage(pkg: string, source = "standard"): void {
        if (!pkg) return
        Quickshell.execDetached([root.sysdBin, "store", "launch", pkg, source])
    }

    function installPackage(pkg: string, sourceOrOfficial = true, installLevel = ""): void {
        let src = "standard"
        if (typeof sourceOrOfficial === "string") {
            src = (sourceOrOfficial === "official") ? "standard" : sourceOrOfficial
        } else {
            src = sourceOrOfficial ? "standard" : "aur"
        }
        const scope = (src === "flatpak")
            ? (installLevel === "system" ? "system" : (installLevel === "user" || root.flatpakUserScope ? "user" : "system"))
            : "system"
        const cmd = [root.sysdBin, "store", "tx", "install", src, pkg, scope]
        _enqueueTx(pkg, `Installing ${pkg}`, src, cmd)
    }

    function removePackage(pkg: string, source = "standard", installLevel = "user"): void {
        const src = (source === "official") ? "standard" : source
        const scope = (installLevel === "system") ? "system" : "user"
        const cmd = [root.sysdBin, "store", "tx", "remove", src, pkg, scope]
        _enqueueTx(pkg, `Removing ${pkg}`, src, cmd)
    }

    function removePackageCascade(pkg: string, source = "standard"): void {
        const src = (source === "official") ? "standard" : source
        const cmd = [root.sysdBin, "store", "tx", "remove-cascade", src, pkg, "system"]
        _enqueueTx(pkg, `Removing ${pkg} & dependents`, src, cmd)
    }

    function upgradeAll(): void {
        const list = root.updates || []
        const stdUpdates = list.filter(u => u && u.source !== "aur" && u.source !== "flatpak")
        const aurUpdates = list.filter(u => u && u.source === "aur")
        const fpUpdates = list.filter(u => u && u.source === "flatpak")

        if (stdUpdates.length > 0 || (aurUpdates.length === 0 && fpUpdates.length === 0)) {
            _enqueueTx("system", "Upgrading System Packages", "standard", [root.sysdBin, "store", "tx", "upgrade", "standard", "system"])
        }
        if (fpUpdates.length > 0) {
            _enqueueTx("flatpak-updates", "Upgrading Flatpak Apps", "flatpak", [root.sysdBin, "store", "tx", "upgrade", "flatpak", "all"])
        }
        for (let i = 0; i < aurUpdates.length; i++) {
            const pkg = aurUpdates[i].pkg
            if (pkg)
                _enqueueTx(pkg, `Upgrading ${pkg} (AUR)`, "aur", [root.sysdBin, "store", "tx", "install", "aur", pkg])
        }
    }

    function toggleTxExpanded(txId: string): void {
        const list = (root.activeTransactions || []).map(tx => {
            if (tx.id !== txId) return tx
            return Object.assign({}, tx, { expanded: !tx.expanded })
        })
        root.activeTransactions = list
    }

    function dismissTransaction(txId: string): void {
        root.activeTransactions = (root.activeTransactions || []).filter(tx => tx.id !== txId || !tx.done)
    }

    function txForPkg(pkg: string): var {
        if (!pkg) return null
        const list = root.activeTransactions || []
        for (let i = 0; i < list.length; i++) {
            if (list[i].pkg === pkg && !list[i].done)
                return list[i]
        }
        return null
    }

    function cancelTransaction(txId: string): void {
        if (!txId) return
        if (root.currentTx && root.currentTx.id === txId) {
            const cur = (root.activeTransactions || []).find(t => t.id === txId)
            const pkgName = cur ? cur.pkg : ""
            if (txProc.running) {
                root.txCancelling = true
                _appendLogsDirect(txId, ["⚠ Cancellation requested by user…"])
                _patchTx(txId, { stage: "Cancelling…", cancelled: true })
                txProc.running = false
                Quickshell.execDetached([root.sysdBin, "store", "cancel", pkgName])
                cancelFailsafeTimer.restart()
                root.showToast(`Cancelling ${root.currentTx.pkg}…`)
            } else {
                // Process already exited — reset state cleanly so queue is never wedged
                root.txCancelling = false
                root.txRunning = false
                root.currentTx = null
                _patchTx(txId, { done: true, ok: false, cancelled: true, progress: 0, stage: "Cancelled" })
                Quickshell.execDetached([root.sysdBin, "store", "cancel", pkgName])
                root.showToast(`${pkgName || "Transaction"} cancelled`)
                _pumpTxQueue()
            }
            return
        }
        const queued = (root.txQueue || []).find(t => t.id === txId)
        if (queued) {
            root.txQueue = (root.txQueue || []).filter(t => t.id !== txId)
            _patchTx(txId, { done: true, ok: false, cancelled: true, progress: 0, stage: "Cancelled" })
            root.showToast(`Cancelled queued ${queued.pkg}`)
            dismissLater(txId)
        }
    }

    Timer {
        id: cancelFailsafeTimer
        interval: 3000
        repeat: false
        onTriggered: {
            if (root.txCancelling && root.currentTx) {
                const cur = root.currentTx
                root.txCancelling = false
                root.txRunning = false
                root.currentTx = null
                _patchTx(cur.id, { done: true, ok: false, cancelled: true, progress: 0, stage: "Cancelled" })
                root.showToast(`${cur.pkg} cancelled`)
                _pumpTxQueue()
            }
        }
    }

    function dismissLater(txId: string): void {
        const idx = (root.activeTransactions || []).findIndex(t => t.id === txId)
        if (idx >= 0) {
            // Keep brief status visible or immediately drop queued cancellations
            root.activeTransactions = (root.activeTransactions || []).filter(t => t.id !== txId || !t.cancelled)
        }
    }

    function _appendLogsDirect(txId: string, lines): void {
        if (!txId || !lines || lines.length === 0) return
        const prev = root._txLogsMap[txId] || []
        const nextMap = Object.assign({}, root._txLogsMap)
        nextMap[txId] = prev.concat(lines).slice(-140)
        root._txLogsMap = nextMap
        root.logVersion = root.logVersion + 1
    }

    function _enqueueTx(pkg: string, label: string, source: string, cmd): void {
        // Avoid duplicate active enqueue for the same package
        if (txForPkg(pkg) !== null) {
            root.showToast(`${pkg} is already queued or in progress`)
            return
        }
        const id = `${Date.now()}_${Math.floor(Math.random() * 10000)}`
        const tx = {
            id: id,
            pkg: pkg,
            label: label,
            source: source,
            cmd: cmd,
            stage: "Queued",
            progress: -1,
            blockedBy: [],
            done: false,
            ok: false,
            cancelled: false,
            expanded: false
        }
        _appendLogsDirect(id, [`Starting ${label}…`])
        root.activeTransactions = (root.activeTransactions || []).filter(t => !t.done).concat([tx]).slice(-6)
        root.txQueue = (root.txQueue || []).concat([tx])
        _pumpTxQueue()
    }

    function _pumpTxQueue(): void {
        if (root.txRunning || !root.txQueue || root.txQueue.length === 0)
            return
        const next = root.txQueue[0]
        root.txQueue = root.txQueue.slice(1)
        root.currentTx = next
        root.txRunning = true
        root.txCancelling = false
        root._lastLoggedKey = ""
        _patchTx(next.id, { stage: "Starting backend…", progress: -1 })
        root.showToast(next.label + "…")
        txProc.exec(["/usr/bin/setsid", "-w"].concat(next.cmd))
    }

    function _stripAnsi(s: string): string {
        return (s || "").replace(/\x1b\[[0-9;?]*[A-Za-z]/g, "").trim()
    }

    function _decodeB64Utf8(b64: string): string {
        const chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
        const clean = (b64 || "").replace(/[^A-Za-z0-9+/=]/g, "")
        const bytes = []
        for (let i = 0; i < clean.length; i += 4) {
            const c1 = chars.indexOf(clean[i])
            const c2 = chars.indexOf(clean[i + 1])
            const c3 = clean[i + 2] === "=" ? -1 : chars.indexOf(clean[i + 2])
            const c4 = clean[i + 3] === "=" ? -1 : chars.indexOf(clean[i + 3])
            if (c1 < 0 || c2 < 0) break
            bytes.push((c1 << 2) | (c2 >> 4))
            if (c3 >= 0) {
                bytes.push(((c2 & 15) << 4) | (c3 >> 2))
                if (c4 >= 0) bytes.push(((c3 & 3) << 6) | c4)
            }
        }
        try {
            let esc = ""
            for (let j = 0; j < bytes.length; j++)
                esc += "%" + ("00" + bytes[j].toString(16)).slice(-2)
            return decodeURIComponent(esc)
        } catch (_e) {
            return bytes.map(b => String.fromCharCode(b)).join("")
        }
    }

    function _patchTx(txId: string, patch): void {
        root.activeTransactions = (root.activeTransactions || []).map(tx => {
            if (tx.id !== txId) return tx
            const updated = Object.assign({}, tx, patch)
            if (root.currentTx && root.currentTx.id === txId)
                root.currentTx = updated
            return updated
        })
    }

    property var _pendingLogLines: []
    property string _pendingStage: ""
    property int _pendingProgress: -1
    property var _pendingBlockedBy: null

    readonly property Timer _logFlushTimer: Timer {
        interval: 100
        repeat: false
        onTriggered: root._flushTxBuffer()
    }

    function _flushTxBuffer(): void {
        if (!root.currentTx) {
            root._pendingLogLines = []
            root._pendingBlockedBy = null
            return
        }
        const id = root.currentTx.id
        const cur = (root.activeTransactions || []).find(t => t.id === id)
        if (!cur) return

        // Flush log lines to decoupled _txLogsMap so 100+ package card delegates NEVER re-evaluate!
        if (root._pendingLogLines.length > 0) {
            _appendLogsDirect(id, root._pendingLogLines)
            root._pendingLogLines = []
        }

        const patch = {}
        if (root._pendingStage !== "" && root._pendingStage !== cur.stage) {
            patch.stage = root._pendingStage
        }
        root._pendingStage = ""

        if (root._pendingProgress >= 0 && root._pendingProgress !== cur.progress) {
            patch.progress = root._pendingProgress
        }
        root._pendingProgress = -1

        if (Array.isArray(root._pendingBlockedBy) && root._pendingBlockedBy.length > 0) {
            patch.blockedBy = root._pendingBlockedBy
            patch.expanded = true
            root._pendingBlockedBy = null
        }

        if (Object.keys(patch).length > 0)
            _patchTx(id, patch)
    }

    function _appendTxLine(rawLine: string): void {
        if (!root.currentTx)
            return
        const clean = _stripAnsi(rawLine)
        if (!clean)
            return

        // Native Rust NDJSON event stream from `anid-sysd store tx`
        if (clean.startsWith("{") && clean.endsWith("}")) {
            try {
                const ev = JSON.parse(clean)
                if (ev.stage) root._pendingStage = String(ev.stage)
                if (typeof ev.progress === "number" && ev.progress >= 0)
                    root._pendingProgress = Math.min(100, Math.round(ev.progress))
                if (Array.isArray(ev.blockedBy) && ev.blockedBy.length > 0)
                    root._pendingBlockedBy = ev.blockedBy
                if (ev.log) root._pendingLogLines.push(String(ev.log))
                if (!root._logFlushTimer.running) root._logFlushTimer.start()
                return
            } catch (_e) {}
        }

        const pctMatch = clean.match(/(\d{1,3})\s*%/)
        if (pctMatch) {
            const p = Math.min(100, Math.max(0, parseInt(pctMatch[1])))
            if (!isNaN(p)) root._pendingProgress = p
        }
        root._pendingLogLines.push(clean)
        if (!root._logFlushTimer.running) root._logFlushTimer.start()
    }

    Process {
        id: txProc
        stdinEnabled: false
        stdout: SplitParser {
            onRead: line => root._appendTxLine(line)
        }
        stderr: SplitParser {
            onRead: line => root._appendTxLine(line)
        }
        onExited: (code, _status) => {
            root._logFlushTimer.stop()
            root._flushTxBuffer()
            const cur = root.currentTx
            const wasCancelled = root.txCancelling
            root.txCancelling = false
            root.txRunning = false
            root.currentTx = null
            if (cur) {
                const success = (!wasCancelled && code === 0)
                _patchTx(cur.id, {
                    done: true,
                    ok: success,
                    cancelled: wasCancelled,
                    progress: success ? 100 : 0,
                    stage: wasCancelled ? "Cancelled" : (success ? "Completed" : `Failed (exit ${code})`)
                })
                root.showToast(
                    wasCancelled ? `${cur.pkg} cancelled`
                    : (success ? `${cur.pkg} finished successfully` : `${cur.pkg} failed (exit ${code})`)
                )
                root.loadHome()
                root.loadInstalled()
                if (cur.source === "atrium")
                    LauncherService.refresh()
                if (root.searchQuery !== "")
                    root.runSearch(root.searchQuery)
                if (root.activeSection === "flatpak" || cur.source === "flatpak")
                    root.loadFlatpak(root.flatpakQuery, root.flatpakCategory)
            }
            _pumpTxQueue()
        }
    }

    Process {
        id: homeProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.loadingHome = false
                const raw = (text || "").trim()
                if (!raw) return
                try {
                    const d = JSON.parse(raw)
                    if (d && d.ok) {
                        root.banners = d.banners || []
                        root.categories = d.categories || []
                        root.totalCurated = d.totalCurated || 0
                        root.activeTheme = d.activeTheme || "hicolor"
                        if (d.iconCount !== undefined) root.iconIndexCount = d.iconCount
                    }
                } catch (e) {
                    console.warn("ShellyService home parse error:", e)
                }
            }
        }
        onExited: root.loadingHome = false
    }

    Process {
        id: searchProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.searching = false
                const raw = (text || "").trim()
                if (!raw) return
                try {
                    const d = JSON.parse(raw)
                    if (d && d.ok)
                        root.searchResults = d.results || []
                } catch (e) {
                    console.warn("ShellyService search parse error:", e)
                }
            }
        }
        onExited: root.searching = false
    }

    Process {
        id: flatpakProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.loadingFlatpak = false
                const raw = (text || "").trim()
                if (!raw) return
                try {
                    const d = JSON.parse(raw)
                    if (d && d.ok) {
                        root.flatpakResults = d.results || []
                        root.flatpakCatalogTotal = d.totalCatalog || root.flatpakResults.length
                    }
                } catch (e) {
                    console.warn("ShellyService flatpak parse error:", e)
                }
            }
        }
        onExited: root.loadingFlatpak = false
    }

    Process {
        id: flatpakFastProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text.trim())
                    if (d && d.ok) {
                        if (root.selectedFlatpakCard && d.id === root.selectedFlatpakCard.id) {
                            const cur = root.selectedFlatpakCard
                            root.selectedFlatpakCard = Object.assign({}, cur, {
                                title: d.title || cur.title,
                                summary: d.summary || cur.summary,
                                icon: d.icon || cur.icon,
                                developer: d.developer || cur.developer,
                                license: d.license || cur.license
                            })
                        }
                        if (!root.selectedFlatpakMeta)
                            root.selectedFlatpakMeta = d
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: flatpakMetaProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.loadingFlatpakMeta = false
                try {
                    const d = JSON.parse(text.trim())
                    if (d && d.ok) {
                        root.selectedFlatpakMeta = Object.assign({}, root.selectedFlatpakMeta || ({}), d)
                    }
                } catch (e) {}
            }
        }
        onExited: root.loadingFlatpakMeta = false
    }

    Process {
        id: installedProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.loadingInstalled = false
                try {
                    const d = JSON.parse(text.trim())
                    if (d && d.ok) {
                        root.installedApps = d.installedApps || []
                        root.installedTotalCount = d.totalCount || root.installedApps.length
                        root.installedAppCount = d.appCount || 0
                        root.installedExplicitCount = d.explicitCount || 0
                        root.updates = d.updates || []
                        root.iconIndexCount = d.iconIndexCount || root.iconIndexCount
                        root.flatpakInstalledCount = d.flatpakCount || 0
                        root.activeTheme = d.activeTheme || root.activeTheme
                    }
                } catch (e) {}
            }
        }
        onExited: root.loadingInstalled = false
    }

    Process {
        id: updatesProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text.trim())
                    if (d && d.ok && Array.isArray(d.updates))
                        root.updates = d.updates
                } catch (e) {}
            }
        }
    }

    Process {
        id: rebuildProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.rebuildingIndex = false
                try {
                    const d = JSON.parse(text.trim())
                    if (d && d.ok) {
                        root.iconIndexCount = d.iconIndexCount || root.iconIndexCount
                        root.showToast(`Indexed ${d.iconIndexCount} icons & ${d.flatpakCount} Flatpak apps in ${d.elapsedMs}ms`)
                        root.loadHome()
                        root.loadInstalled()
                        if (root.activeSection === "flatpak")
                            root.loadFlatpak(root.flatpakQuery, root.flatpakCategory)
                    }
                } catch (e) {}
            }
        }
        onExited: root.rebuildingIndex = false
    }

    Component.onCompleted: {
        root.loadHome()
        root.loadInstalled()
        root.runSearch("")
    }
}
