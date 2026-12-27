// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   B L U E T O O T H   S E R V I C E                                      │
// │   adapter state and what is connected to it                              │
// │                                                                          │
// │   github.com/andreumassanet/impasto                                      │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth

import "../theme"

// The default adapter, flattened for the control centre.
//
// `enabled` on the adapter is writable, so nothing shells out here: the toggle
// is a property assignment and the state comes back over D-Bus.
Singleton {
    id: root

    readonly property BluetoothAdapter adapter: Bluetooth.defaultAdapter
    readonly property bool adapterPresent: root.adapter !== null
    readonly property bool available: true
    readonly property bool enabled: root.adapterPresent && root.adapter.enabled

    // Everything BlueZ currently knows about, listed or not.
    readonly property var allDevices: {
        if (!root.adapterPresent || !root.adapter.devices)
            return []
        return root.adapter.devices.values
    }

    function isDevicePaired(device: var): bool {
        if (!device) return false
        return device.paired === true
    }

    readonly property var connectedDevices: root.devices.filter(device => device.connected)

    // A single device is named; several are counted.
    readonly property string summary: {
        if (!root.available)
            return Tr.t("Unavailable")
        if (!root.enabled)
            return Tr.t("Off")
        const connected = root.connectedDevices
        if (connected.length === 0)
            return Tr.t("No devices")
        if (connected.length === 1)
            return connected[0].name
        return Tr.t("%1 devices").arg(connected.length)
    }

    readonly property string icon: {
        if (!root.available)
            return "󰂲"
        if (!root.enabled)
            return "󰂲"
        return root.connectedDevices.length > 0 ? "󰂱" : "󰂯"
    }

    // `name` is BlueZ's Alias, which falls back to the MAC address when the
    // device never advertised a name; `deviceName` is BlueZ's advertised Name.
    function isNamed(device: var): bool {
        if (!device) return false
        const dn = (device.deviceName ?? "").trim()
        if (dn.length > 0) return true
        const n = (device.name ?? "").trim()
        const a = (device.address ?? "").trim()
        if (n.length > 0 && n !== a && n !== a.replace(/:/g, "-") && n !== a.replace(/:/g, "_")) return true
        return false
    }

    // Persistent device storage so devices (like AirPods Pro) never disappear
    // even if they go into sleep / charge mode or pairing times out.
    property var savedDevices: []

    readonly property FileView deviceFile: FileView {
        path: `${SettingsService.stateDirectory}/bluetooth_devices.json`
        watchChanges: true

        onLoaded: {
            try {
                const parsed = JSON.parse(text())
                if (Array.isArray(parsed) && parsed.length > 0) {
                    root.savedDevices = parsed
                }
            } catch (e) {
                console.warn("Could not read bluetooth_devices.json:", e)
            }
        }

        onLoadFailed: error => {
            if (error === FileViewError.FileNotFound) {
                root.saveDevices()
            }
        }
    }

    readonly property Process saveProcess: Process {}

    function saveDevices(): void {
        const json = JSON.stringify(root.savedDevices, null, 2)
        root.saveProcess.command = ["python3", "-c", "import sys; open(sys.argv[1], 'w').write(sys.argv[2])", `${SettingsService.stateDirectory}/bluetooth_devices.json`, json]
        root.saveProcess.running = true
    }

    function rememberDevice(device: var): void {
        if (!device || !device.address) return
        const addr = (device.address ?? "").toUpperCase()
        const name = (device.name || device.deviceName || "").trim()
        if (name.length === 0 || name === addr || name === addr.replace(/:/g, "-")) return

        const isPairedNow = root.isDevicePaired(device)
        const existing = root.savedDevices.findIndex(d => (d.address ?? "").toUpperCase() === addr)
        const entry = {
            address: device.address,
            name: name,
            icon: device.icon || root.deviceIcon(device),
            paired: isPairedNow
        }

        let updated = false
        const nextList = root.savedDevices.slice()
        if (existing >= 0) {
            if (nextList[existing].name !== name || (isPairedNow && !nextList[existing].paired)) {
                nextList[existing] = entry
                updated = true
            }
        } else if (isPairedNow || root.isNamed(device)) {
            nextList.push(entry)
            updated = true
        }

        if (updated) {
            root.savedDevices = nextList
            root.saveDevices()
        }
    }

    // Named, paired, connected, pairing or remembered devices.
    readonly property var devices: {
        const live = root.allDevices
        const liveMap = ({})
        const result = []

        for (let i = 0; i < live.length; ++i) {
            const d = live[i]
            const addr = (d.address ?? "").toUpperCase()
            if (addr.length > 0) liveMap[addr] = true

            const deviceIsPaired = root.isDevicePaired(d)

            if (root.isNamed(d) || deviceIsPaired || d.connected || d.pairing) {
                result.push({
                    raw: d,
                    address: d.address,
                    name: d.name || d.deviceName,
                    deviceName: d.deviceName || d.name,
                    paired: deviceIsPaired,
                    trusted: d.trusted === true,
                    connected: d.connected === true,
                    pairing: d.pairing === true || (root.pairingAddress !== "" && root.pairingAddress.toUpperCase() === addr),
                    icon: d.icon || root.deviceIcon(d),
                    batteryAvailable: d.batteryAvailable === true,
                    battery: d.battery ?? 0,
                    connect: () => root.connectDevice(d),
                    disconnect: () => root.disconnectDevice(d)
                })
            }
        }

        // Include any remembered named device that is not currently active in BlueZ
        for (let j = 0; j < root.savedDevices.length; ++j) {
            const s = root.savedDevices[j]
            const sAddr = (s.address ?? "").toUpperCase()
            if (!liveMap[sAddr]) {
                result.push({
                    raw: null,
                    address: s.address,
                    name: s.name,
                    deviceName: s.name,
                    paired: s.paired !== false,
                    trusted: true,
                    connected: false,
                    pairing: (root.pairingAddress !== "" && root.pairingAddress.toUpperCase() === sAddr),
                    icon: s.icon || "audio-headphones",
                    batteryAvailable: false,
                    battery: 0,
                    connect: () => root.connect(s.address),
                    disconnect: () => {}
                })
            }
        }

        // Connected first, then paired, then whatever else is in range.
        return result.sort((a, b) => {
            if (a.connected !== b.connected) return a.connected ? -1 : 1
            if (a.paired !== b.paired) return a.paired ? -1 : 1
            return (a.name ?? "").localeCompare(b.name ?? "")
        })
    }

    // Everything else, shown in a collapsed second list.
    readonly property var unnamedDevices: {
        const rest = root.allDevices.filter(device => !(root.isNamed(device)
            || root.isDevicePaired(device) || device.connected || device.pairing))
        return rest.sort((a, b) => (a.address ?? "").localeCompare(b.address ?? ""))
    }

    readonly property int unnamedCount: root.unnamedDevices.length

    readonly property bool discovering: root.adapterPresent && root.adapter.discovering

    function deviceIcon(device: var): string {
        if (!device) return "󰂯"
        const name = ((device.name ?? "") + " " + (device.deviceName ?? "")).toLowerCase()
        if (name.includes("airpod") || name.includes("buds") || name.includes("headphone") || name.includes("headset") || name.includes("earphone") || name.includes("audio"))
            return "󰋋"
        switch (device.icon) {
        case "audio-headset":
        case "audio-headphones": return "󰋋"
        case "audio-card": return "󰓃"
        case "input-mouse": return "󰍽"
        case "input-keyboard": return "󰌌"
        case "phone": return "󰄜"
        case "computer": return "󰟀"
        default: return "󰂯"
        }
    }

    readonly property string script: Quickshell.shellPath("scripts/bluetooth.py")

    // Keep adapter pairable whenever Bluetooth is on
    Binding {
        target: root.adapter
        property: "pairable"
        value: true
        when: root.adapterPresent && root.enabled
    }

    property string pairingAddress: ""
    property string lastError: ""

    Timer {
        id: pairingWatchdog
        interval: 16000
        repeat: false
        onTriggered: {
            if (root.pairingAddress !== "") {
                root.cancelPairing()
                root.lastError = Tr.t("Pairing timed out: Device did not respond. Check that the device is nearby, powered on, and ready to pair.")
            }
        }
    }

    readonly property Process pairProcess: Process {
        stdout: StdioCollector {
            onStreamFinished: {
                pairingWatchdog.stop()
                const targetAddr = root.pairingAddress
                root.pairingAddress = ""
                const raw = (text ?? "").trim()
                if (raw.length > 0) {
                    try {
                        const res = JSON.parse(raw)
                        if (!res.ok) {
                            root.lastError = res.error || Tr.t("Pairing failed: Device did not respond.")
                        } else {
                            root.lastError = ""
                            if (targetAddr) {
                                const found = root.allDevices.find(d => (d.address ?? "").toUpperCase() === targetAddr.toUpperCase())
                                if (found) root.rememberDevice(found)
                            }
                        }
                    } catch (e) {
                        if (root.lastError === "") {
                            root.lastError = raw
                        }
                    }
                } else {
                    if (root.lastError === "") {
                        root.lastError = Tr.t("Pairing timed out: Device did not respond. Check that the device is nearby, powered on, and ready to pair.")
                    }
                }
            }
        }
    }

    onConnectedDevicesChanged: {
        for (let i = 0; i < root.connectedDevices.length; ++i) {
            const d = root.connectedDevices[i]
            if (root.isNamed(d)) {
                root.rememberDevice(d)
            }
        }
    }

    Timer {
        id: pairLaunchTimer
        interval: 350
        repeat: false
        property string pendingAddress: ""
        onTriggered: {
            if (pendingAddress !== "") {
                root.pairProcess.command = [root.script, "pair", pendingAddress]
                root.pairProcess.running = true
            }
        }
    }

    function pairDevice(device: var): void {
        if (!device || !device.address) return
        root.lastError = ""
        root.pairingAddress = device.address
        pairingWatchdog.restart()

        if (root.adapter && root.discovering) {
            root.adapter.discovering = false
            pairLaunchTimer.pendingAddress = device.address
            pairLaunchTimer.restart()
        } else {
            root.pairProcess.command = [root.script, "pair", device.address]
            root.pairProcess.running = true
        }
    }

    readonly property Process cancelProcess: Process {}

    function cancelPairing(): void {
        pairingWatchdog.stop()
        pairLaunchTimer.stop()
        const oldAddr = root.pairingAddress
        root.pairingAddress = ""
        root.pairProcess.running = false
        if (oldAddr !== "") {
            root.cancelProcess.command = ["bluetoothctl", "cancel-pairing", oldAddr]
            root.cancelProcess.running = true
        }
    }

    // Route connections through bluetooth.py so dual-mode audio devices (AirPods/Beats)
    // connect over BR/EDR audio profiles instead of hanging on BlueZ's LE bearer.
    function connect(address: string): void {
        if (!address) return
        root.lastError = ""
        root.pairProcess.command = [root.script, "connect", address]
        root.pairProcess.running = true
    }

    function connectDevice(device: var): void {
        if (!device) return
        root.lastError = ""
        if (device.connected) {
            device.connected = false
            if (device.disconnect) {
                try { device.disconnect() } catch (e) {}
            }
        } else if (device.address) {
            if (device.paired !== true) {
                root.pairDevice(device)
            } else {
                root.pairProcess.command = [root.script, "connect", device.address]
                root.pairProcess.running = true
            }
        } else if (device.connect) {
            try { device.connect() } catch (e) {}
        }
    }

    function disconnectDevice(device: var): void {
        if (!device) return
        device.connected = false
        if (device.disconnect) {
            try { device.disconnect() } catch (e) {}
        } else if (device.address) {
            root.pairProcess.command = [root.script, "disconnect", device.address]
            root.pairProcess.running = true
        }
    }

    readonly property Process removeProcess: Process {}

    function forgetDevice(device: var): void {
        if (!device || !device.address) return
        const addr = (device.address ?? "").toUpperCase()

        root.savedDevices = root.savedDevices.filter(d => (d.address ?? "").toUpperCase() !== addr)
        root.saveDevices()

        root.removeProcess.command = ["bluetoothctl", "remove", device.address]
        root.removeProcess.running = true
    }

    function setDiscovering(on: bool): void {
        if (root.adapterPresent)
            root.adapter.discovering = on
    }

    readonly property Process toggleProcess: Process {}

    function toggle(): void {
        if (root.enabled) {
            if (root.adapterPresent) {
                root.adapter.enabled = false
            } else {
                root.toggleProcess.command = ["bluetoothctl", "power", "off"]
                root.toggleProcess.running = true
            }
        } else {
            root.toggleProcess.command = ["sh", "-c", "rfkill unblock bluetooth; sleep 0.15; bluetoothctl power on"]
            root.toggleProcess.running = true
            if (root.adapterPresent) {
                root.adapter.enabled = true
            }
        }
    }
}
