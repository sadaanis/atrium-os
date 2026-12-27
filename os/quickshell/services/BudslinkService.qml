// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   B U D S L I N K   S E R V I C E                                        │
// │   wireless earbuds integration · ANC, battery status and earbud controls │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

import "../services"

Singleton {
    id: root

    readonly property string script: Quickshell.shellPath("scripts/budslink.py")
    readonly property string repoPath: `${Quickshell.env("HOME")}/.local/share/budslink`

    property string deviceName: ""
    property string deviceAddress: ""
    property string deviceType: "none"
    property bool isConnected: false

    property int batteryLeft: -1
    property int batteryRight: -1
    property int batteryCase: -1
    property bool leftCharging: false
    property bool rightCharging: false
    property bool caseCharging: false

    readonly property int primaryBattery: {
        if (batteryLeft >= 0 && batteryRight >= 0)
            return Math.min(batteryLeft, batteryRight)
        if (batteryLeft >= 0) return batteryLeft
        if (batteryRight >= 0) return batteryRight
        if (batteryCase >= 0) return batteryCase
        return -1
    }

    readonly property bool anyCharging: leftCharging || rightCharging || caseCharging

    property string ancMode: "off"           // "anc", "off", "transparency"
    property string ancLevel: "high"         // "low", "mid", "high", "adaptive"
    property bool ancSupported: false

    property bool inEarDetection: true
    property bool conversationalAwareness: false
    property bool gameMode: false
    property bool spatialAudio: false
    property int bassBoost: 0
    property string equalizer: "balanced"

    // Headphone Connection / Lid-Open Popup state
    property bool popupVisible: false
    property string popupDeviceName: ""
    property string popupDeviceAddress: ""
    property bool popupIsConnected: false
    property string _lastPopupAddress: ""
    property bool _initialLoadComplete: false

    function triggerPopup(name: string, address: string, connected: bool): void {
        root.popupDeviceName = name || "Wireless Headphones"
        root.popupDeviceAddress = address || ""
        root.popupIsConnected = connected
        root.popupVisible = true
        autoHideTimer.restart()
    }

    function dismissPopup(): void {
        root.popupVisible = false
        autoHideTimer.stop()
    }

    Timer {
        id: autoHideTimer
        interval: 9000
        repeat: false
        onTriggered: root.popupVisible = false
    }

    // Real-time synchronization with BluetoothService
    readonly property var connectedBuds: {
        const devs = BluetoothService.devices || []
        for (let i = 0; i < devs.length; ++i) {
            const d = devs[i]
            const n = ((d.name ?? "") + " " + (d.deviceName ?? "")).toLowerCase()
            const ic = (d.icon ?? "").toLowerCase()
            const isAudio = n.includes("buds") || n.includes("airpod") || n.includes("beats")
                         || n.includes("ear") || n.includes("wh-") || n.includes("wf-")
                         || n.includes("headphone") || n.includes("headset") || ic.includes("audio")
            if (d.connected && isAudio) {
                return d
            }
        }
        return null
    }

    // Detect nearby paired or discovered earbuds whose lid just opened (strong RSSI / available)
    readonly property var nearbyLidOpenBuds: {
        const devs = BluetoothService.devices || []
        for (let i = 0; i < devs.length; ++i) {
            const d = devs[i]
            const n = ((d.name ?? "") + " " + (d.deviceName ?? "")).toLowerCase()
            const isEarbuds = n.includes("airpod") || n.includes("beats") || n.includes("buds") || n.includes("nothing ear")
            if (!d.connected && isEarbuds && d.rssi !== undefined && d.rssi > -56) {
                return d
            }
        }
        return null
    }

    onNearbyLidOpenBudsChanged: {
        if (nearbyLidOpenBuds && !root.isConnected && root._initialLoadComplete) {
            const addr = nearbyLidOpenBuds.address || ""
            if (addr && addr !== root._lastPopupAddress) {
                root._lastPopupAddress = addr
                root.triggerPopup(nearbyLidOpenBuds.name || nearbyLidOpenBuds.deviceName || "Wireless Earbuds", addr, false)
            }
        }
    }

    onConnectedBudsChanged: {
        if (connectedBuds) {
            const name = connectedBuds.name || connectedBuds.deviceName || "Wireless Earbuds"
            const addr = connectedBuds.address || ""
            const wasConnected = root.isConnected && (root.deviceAddress === addr)
            root.deviceName = name
            root.deviceAddress = addr
            root.isConnected = true
            // Wait 4.5s for BlueZ + PipeWire A2DP handshake to settle before opening L2CAP 0x1001
            // so BudsLink never collides with AVDTP/HFP profile setup or triggers reconnect loops.
            connectSettleTimer.restart()
            if (!wasConnected) {
                root._lastPopupAddress = addr
                root.triggerPopup(name, addr, true)
            }
        } else {
            connectSettleTimer.stop()
            root.isConnected = false
            root.deviceName = ""
            root.deviceAddress = ""
            root.deviceType = "none"
            root.batteryLeft = -1
            root.batteryRight = -1
            root.batteryCase = -1
            root._lastPopupAddress = ""
            root.refresh()
        }
    }

    Timer {
        id: initTimer
        interval: 2000
        repeat: false
        running: true
        onTriggered: root._initialLoadComplete = true
    }

    Timer {
        id: connectSettleTimer
        interval: 4500
        repeat: false
        onTriggered: {
            if (root.isConnected)
                root.refresh()
        }
    }

    Timer {
        id: telemetryPollTimer
        interval: 45000
        repeat: true
        running: root.isConnected
        onTriggered: root.refresh()
    }

    // Storage file watcher
    readonly property FileView stateFile: FileView {
        path: `${SettingsService.stateDirectory}/budslink.json`
        watchChanges: true

        onFileChanged: reload()
        onLoaded: {
            try {
                const data = JSON.parse(text())
                if (data.activeDevice && data.activeDevice.connected) {
                    root.deviceName = data.activeDevice.name || ""
                    root.deviceAddress = data.activeDevice.address || ""
                    root.deviceType = data.activeDevice.type || "generic"
                    root.isConnected = true
                    if (data.showPopup) {
                        root.triggerPopup(root.deviceName, root.deviceAddress, true)
                    }
                } else if (!root.connectedBuds) {
                    root.deviceName = ""
                    root.deviceAddress = ""
                    root.deviceType = "none"
                    root.isConnected = false
                }
                if (data.battery) {
                    root.batteryLeft = data.battery.left ?? -1
                    root.batteryRight = data.battery.right ?? -1
                    root.batteryCase = data.battery.case ?? -1
                    root.leftCharging = data.battery.leftCharging ?? false
                    root.rightCharging = data.battery.rightCharging ?? false
                    root.caseCharging = data.battery.caseCharging ?? false
                }
                if (data.anc) {
                    root.ancMode = data.anc.mode ?? "off"
                    root.ancLevel = data.anc.level ?? "high"
                    root.ancSupported = data.anc.supported ?? false
                }
                if (data.features) {
                    root.inEarDetection = data.features.inEarDetection ?? true
                    root.conversationalAwareness = data.features.conversationalAwareness ?? false
                    root.gameMode = data.features.gameMode ?? false
                    root.spatialAudio = data.features.spatialAudio ?? false
                    root.bassBoost = data.features.bassBoost ?? 0
                    root.equalizer = data.features.equalizer ?? "balanced"
                }
            } catch (e) {
                console.warn("BudslinkService: failed to parse budslink.json:", e)
            }
        }
    }

    readonly property Process runner: Process {}

    function setAnc(mode: string, level = "high"): void {
        if (!root.isConnected) return
        root.ancMode = mode
        root.ancLevel = level
        root.runner.command = ["python3", root.script, "set-anc", mode, level]
        root.runner.running = true
    }

    function setFeature(name: string, value): void {
        if (!root.isConnected) return
        if (name === "inEarDetection") root.inEarDetection = value
        else if (name === "conversationalAwareness") root.conversationalAwareness = value
        else if (name === "gameMode") root.gameMode = value
        else if (name === "spatialAudio") root.spatialAudio = value
        else if (name === "bassBoost") root.bassBoost = value
        else if (name === "equalizer") root.equalizer = value

        root.runner.command = ["python3", root.script, "set-feature", name, String(value)]
        root.runner.running = true
    }

    function refresh(): void {
        root.runner.command = ["python3", root.script, "status"]
        root.runner.running = true
    }

    Component.onCompleted: refresh()
}
