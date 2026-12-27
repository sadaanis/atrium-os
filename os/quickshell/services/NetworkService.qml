// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   N E T W O R K   S E R V I C E                                          │
// │   what we are connected to, wifi radio, saved profiles & technical info   │
// │                                                                          │
// │   github.com/andreumassanet/impasto                                      │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking

import "../theme"

// Connection state read from NetworkManager through Quickshell's own module,
// plus helper scripts for full network scanning, saved profiles, and nerdy technical details.
Singleton {
    id: root

    readonly property var devices: Networking.devices.values

    readonly property NetworkDevice wifiDevice:
        root.devices.find(device => device.type === DeviceType.Wifi) ?? null
    readonly property NetworkDevice wiredDevice:
        root.devices.find(device => device.type === DeviceType.Ethernet) ?? null

    readonly property bool wifiEnabled: root.radioOn
    readonly property bool wifiConnected: root.wifiDevice !== null && root.wifiDevice.connected
    readonly property bool wiredConnected: root.wiredDevice !== null && root.wiredDevice.connected

    readonly property bool online: Networking.connectivity === NetworkConnectivity.Full

    // The name of whatever is actually carrying traffic.
    readonly property string connectionName: {
        if (root.wiredConnected)
            return Tr.t("Wired")
        if (root.wifiConnected && root.wifiDevice.networks) {
            const active = root.wifiDevice.networks.values.find(network => network.connected)
            if (active)
                return active.name
        }
        if (!root.radioOn)
            return Tr.t("Off")
        return root.wifiDevice ? Tr.t("Not connected") : Tr.t("Unavailable")
    }

    // Signal of the connected Wi-Fi network, 0–1. Zero on a cable or offline.
    readonly property real strength: {
        if (!root.wifiConnected || !root.wifiDevice.networks)
            return 0
        const active = root.wifiDevice.networks.values.find(network => network.connected)
        if (!active)
            return 0
        const raw = active.signalStrength ?? 0
        return raw > 1 ? raw / 100 : raw
    }

    // Link type and state, shown under `connectionName`, so it never repeats
    readonly property string stateLine: {
        if (root.wiredConnected)
            return root.online ? Tr.t("Ethernet · online") : Tr.t("Ethernet · no internet")
        if (root.wifiConnected)
            return root.online ? Tr.t("Wi-Fi · online") : Tr.t("Wi-Fi · no internet")
        if (!root.wifiEnabled)
            return Tr.t("Wi-Fi radio off")
        return root.online ? Tr.t("Online") : Tr.t("Nothing reaches the internet")
    }

    readonly property string icon: {
        if (root.wiredConnected)
            return "󰈁"
        if (!root.radioOn)
            return "󰤮"
        return root.wifiConnected ? "󰤨" : "󰤯"
    }

    property bool radioOn: false

    readonly property Process radioQuery: Process {
        command: ["nmcli", "-t", "-f", "WIFI", "radio", "all"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: root.radioOn = text.trim() === "enabled"
        }
    }

    readonly property Process radioToggle: Process {
        onExited: {
            root.radioQuery.running = true
            root.settleTimer.restart()
        }
    }

    onRadioOnChanged: {
        if (root.radioOn) {
            root.settleTimer.restart()
        } else {
            root.networks = []
        }
        root.fetchSaved()
        root.fetchDetails()
    }

    readonly property Timer settleTimer: Timer {
        interval: 1200
        onTriggered: root.scan(false)
    }

    function refresh(): void {
        root.radioQuery.running = true
        root.fetchSaved()
        root.fetchDetails()
    }

    function toggleWifi(): void {
        root.radioToggle.command = ["nmcli", "radio", "wifi", root.radioOn ? "off" : "on"]
        root.radioToggle.running = true
    }

    function setWifi(on: bool): void {
        root.radioToggle.command = ["nmcli", "radio", "wifi", on ? "on" : "off"]
        root.radioToggle.running = true
    }

    // ── SCANNING, SAVED NETWORKS & DETAILS ───────────────────────────────────

    property var networks: []
    property var savedNetworks: []
    property var technicalDetails: ({})
    property var inspectProfile: ({})
    property bool scanning: false
    property bool detailsLoading: false
    property bool profileLoading: false
    property string busySsid: ""
    property string lastError: ""
    property string updateStatus: ""

    readonly property string script: Quickshell.shellPath("scripts/network.py")

    function strengthIcon(signal: int): string {
        if (signal >= 75) return "󰤨"
        if (signal >= 50) return "󰤥"
        if (signal >= 25) return "󰤢"
        return "󰤟"
    }

    readonly property Process listProcess: Process {
        onExited: root.scanning = false
        stdout: StdioCollector {
            onStreamFinished: {
                if (!text || text.trim() === "")
                    return
                try {
                    root.networks = JSON.parse(text)
                } catch (error) {
                    console.warn("Cannot parse network list:", error)
                }
            }
        }
    }

    readonly property Process savedProcess: Process {
        stdout: StdioCollector {
            onStreamFinished: {
                if (!text || text.trim() === "")
                    return
                try {
                    root.savedNetworks = JSON.parse(text)
                } catch (error) {
                    console.warn("Cannot parse saved networks:", error)
                }
            }
        }
    }

    readonly property Process detailsProcess: Process {
        onExited: root.detailsLoading = false
        stdout: StdioCollector {
            onStreamFinished: {
                if (!text || text.trim() === "")
                    return
                try {
                    root.technicalDetails = JSON.parse(text)
                } catch (error) {
                    console.warn("Cannot parse technical details:", error)
                }
            }
        }
    }

    readonly property Process profileProcess: Process {
        onExited: root.profileLoading = false
        stdout: StdioCollector {
            onStreamFinished: {
                if (!text || text.trim() === "")
                    return
                try {
                    root.inspectProfile = JSON.parse(text)
                } catch (error) {
                    console.warn("Cannot parse profile:", error)
                }
            }
        }
    }

    readonly property Process updateProfileProcess: Process {
        stdout: StdioCollector {
            onStreamFinished: {
                if (!text || text.trim() === "")
                    return
                try {
                    const res = JSON.parse(text)
                    if (res.success) {
                        root.updateStatus = "Saved successfully"
                    } else {
                        root.updateStatus = res.error || "Save failed"
                    }
                } catch (e) {
                    root.updateStatus = text.trim()
                }
            }
        }
        onExited: (exitCode) => {
            root.refresh()
            root.scan(false)
            root.fetchSaved()
            if (root.inspectProfile && root.inspectProfile.id) {
                root.fetchProfile(root.inspectProfile.id)
                root.fetchDetails(root.inspectProfile.id)
            }
        }
    }

    readonly property Process connectProcess: Process {
        stdout: StdioCollector {
            onStreamFinished: {
                if (text && text.trim() !== "") {
                    try {
                        const res = JSON.parse(text)
                        if (!res.success && res.error) {
                            root.lastError = res.error
                        }
                    } catch (e) {}
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                if (text && text.trim() !== "") {
                    root.lastError = text.trim()
                }
            }
        }
        onExited: (exitCode) => {
            root.busySsid = ""
            if (exitCode === 0) {
                root.lastError = ""
            }
            root.refresh()
            root.scan(false)
            root.fetchSaved()
            root.fetchDetails()
        }
    }

    readonly property Process actionProcess: Process {
        onExited: {
            root.busySsid = ""
            root.refresh()
            root.scan(false)
            root.fetchSaved()
            root.fetchDetails()
        }
    }

    function scan(rescan = false): void {
        root.scanning = true
        root.listProcess.command = [root.script, rescan ? "rescan" : "list"]
        root.listProcess.running = true
        root.fetchSaved()
    }

    function fetchSaved(): void {
        root.savedProcess.command = [root.script, "saved"]
        root.savedProcess.running = true
    }

    function fetchDetails(target = ""): void {
        root.detailsLoading = true
        root.detailsProcess.command = target === ""
            ? [root.script, "details"]
            : [root.script, "details", target]
        root.detailsProcess.running = true
    }

    function fetchProfile(target: string): void {
        root.profileLoading = true
        root.updateStatus = ""
        root.profileProcess.command = [root.script, "profile", target]
        root.profileProcess.running = true
    }

    function updateProfile(target: string, configObj: var): void {
        root.updateStatus = "Saving…"
        root.updateProfileProcess.command = [root.script, "update", target, JSON.stringify(configObj)]
        root.updateProfileProcess.running = true
    }

    function connect(ssid: string, password = ""): void {
        root.busySsid = ssid
        root.lastError = ""
        root.connectProcess.command = password === ""
            ? [root.script, "connect", ssid]
            : [root.script, "connect", ssid, password]
        root.connectProcess.running = true
    }

    function disconnect(ssid: string): void {
        root.busySsid = ssid
        root.actionProcess.command = [root.script, "disconnect", ssid]
        root.actionProcess.running = true
    }

    function forget(ssid: string): void {
        root.busySsid = ssid
        root.actionProcess.command = [root.script, "forget", ssid]
        root.actionProcess.running = true
    }

    function setAutoconnect(ssid: string, state: bool): void {
        root.actionProcess.command = [root.script, "autoconnect", ssid, state ? "yes" : "no"]
        root.actionProcess.running = true
    }

    function openEditor(uuid = ""): void {
        root.actionProcess.command = uuid === ""
            ? [root.script, "editor"]
            : [root.script, "editor", uuid]
        root.actionProcess.running = true
    }
}
