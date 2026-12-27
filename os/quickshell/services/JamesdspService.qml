// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   J A M E S D S P   S E R V I C E                                        │
// │   system-wide audio processing suite · pipewire filter control           │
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

    // Native zero-GUI PipeWire Filter-Chain Audio DSP backend (`anid-sysd dsp`)
    // Completely replaces the hidden full Qt6 JamesDSP GUI binary & Python helper.
    readonly property string sysdBin: `${Quickshell.env("HOME")}/.local/bin/anid-sysd`

    property bool available: true
    property bool masterEnable: false
    property real masterPostgain: 0
    property real masterLimthreshold: 0
    property real masterLimrelease: 60

    property bool bassEnable: false
    property real bassMaxgain: 4

    property bool stereowideEnable: false
    property real stereowideLevel: 50

    property bool tubeEnable: false
    property real tubePregain: 100

    property bool companderEnable: false
    property bool crossfeedEnable: false

    property bool reverbEnable: false
    property real reverbWet: -8
    property real reverbDecay: 2.0

    property bool graphiceqEnable: false
    property bool toneEnable: true
    property string toneEq: "25.0;40.0;63.0;100.0;160.0;250.0;400.0;630.0;1000.0;1600.0;2500.0;4000.0;6300.0;10000.0;16000.0;0;0;0;0;0;0;0;0;0;0;0;0;0;0;0"

    // Convolver & Impulse Responses (IR)
    property bool convolverEnable: false
    property string convolverFile: ""
    readonly property string convolverFilename: {
        if (!root.convolverFile) return "None selected"
        const idx = root.convolverFile.lastIndexOf("/")
        return idx !== -1 ? root.convolverFile.substring(idx + 1) : root.convolverFile
    }

    property var irsList: []
    property var presetList: ["Flat / Neutral", "Bass Master", "Warm Tube Acoustic", "Vocal & Clarity", "Immersive Cinema", "Club & EDM"]
    property string currentPreset: "Warm Tube Acoustic"

    // Automatic preset switching between Headphones & Speakers
    property bool autoSwitchPresets: true
    property string headphonePreset: "Warm Tube Acoustic"
    property string speakerPreset: "Flat / Neutral"
    property string lastDetectedType: ""

    function detectSinkType(): string {
        const name = (AudioService.sink?.name ?? "").toLowerCase()
        const desc = (AudioService.sink?.description ?? name).toLowerCase()
        // Never overwrite the user's preset just because Atrium Audio Engine became default sink!
        if (name === "atrium_dsp_sink" || desc.indexOf("atrium audio engine") >= 0) {
            return root.lastDetectedType || "speaker"
        }
        if (desc.indexOf("headphone") >= 0 || desc.indexOf("headset") >= 0 ||
            desc.indexOf("earbud") >= 0 || desc.indexOf("buds") >= 0 ||
            desc.indexOf("airpods") >= 0 || desc.indexOf("bluez") >= 0) {
            return "headphone"
        }
        return "speaker"
    }

    readonly property Connections sinkWatch: Connections {
        target: AudioService
        function onSinkChanged() {
            if (!root.autoSwitchPresets) return
            const type = root.detectSinkType()
            if (type !== root.lastDetectedType) {
                root.lastDetectedType = type
                if (type === "headphone") {
                    root.applyPreset(root.headphonePreset)
                } else {
                    root.applyPreset(root.speakerPreset)
                }
            }
        }
    }

    Component.onCompleted: {
        root.refresh()
        root.fetchIrs()
        root.fetchPresets()
        root.lastDetectedType = root.detectSinkType()
    }

    readonly property Process reader: Process {
        command: [root.sysdBin, "dsp", "get"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                if (!text || text.trim() === "")
                    return
                try {
                    const data = JSON.parse(text)
                    root.available = data.available === "true"
                    if (data.master_enable !== undefined)
                        root.masterEnable = data.master_enable === "true"
                    if (data.master_postgain !== undefined)
                        root.masterPostgain = parseFloat(data.master_postgain) || 0
                    if (data.master_limthreshold !== undefined)
                        root.masterLimthreshold = parseFloat(data.master_limthreshold) || 0
                    if (data.master_limrelease !== undefined)
                        root.masterLimrelease = parseFloat(data.master_limrelease) || 60
                    if (data.bass_enable !== undefined)
                        root.bassEnable = data.bass_enable === "true"
                    if (data.bass_maxgain !== undefined)
                        root.bassMaxgain = parseFloat(data.bass_maxgain) || 0
                    if (data.stereowide_enable !== undefined)
                        root.stereowideEnable = data.stereowide_enable === "true"
                    if (data.stereowide_level !== undefined)
                        root.stereowideLevel = parseFloat(data.stereowide_level) || 0
                    if (data.tube_enable !== undefined)
                        root.tubeEnable = data.tube_enable === "true"
                    if (data.tube_pregain !== undefined)
                        root.tubePregain = parseFloat(data.tube_pregain) || 0
                    if (data.compander_enable !== undefined)
                        root.companderEnable = data.compander_enable === "true"
                    if (data.crossfeed_enable !== undefined)
                        root.crossfeedEnable = data.crossfeed_enable === "true"
                    if (data.reverb_enable !== undefined)
                        root.reverbEnable = data.reverb_enable === "true"
                    if (data.reverb_wet !== undefined)
                        root.reverbWet = parseFloat(data.reverb_wet) || -8
                    if (data.reverb_decay !== undefined)
                        root.reverbDecay = parseFloat(data.reverb_decay) || 2.0
                    if (data.graphiceq_enable !== undefined)
                        root.graphiceqEnable = data.graphiceq_enable === "true"
                    if (data.tone_enable !== undefined)
                        root.toneEnable = data.tone_enable === "true"
                    if (data.tone_eq !== undefined)
                        root.toneEq = data.tone_eq
                    if (data.convolver_enable !== undefined)
                        root.convolverEnable = data.convolver_enable === "true"
                    if (data.convolver_file !== undefined)
                        root.convolverFile = data.convolver_file
                } catch (e) {
                    console.warn("JamesdspService error parsing data:", e)
                }
            }
        }
    }

    readonly property Process irsReader: Process {
        stdout: StdioCollector {
            onStreamFinished: {
                if (!text || text.trim() === "") return
                try {
                    root.irsList = JSON.parse(text)
                } catch (e) {}
            }
        }
    }

    readonly property Process presetsReader: Process {
        stdout: StdioCollector {
            onStreamFinished: {
                if (!text || text.trim() === "") return
                try {
                    root.presetList = JSON.parse(text)
                } catch (e) {}
            }
        }
    }

    function refresh(): void {
        if (!root.reader.running)
            root.reader.running = true
    }

    function fetchIrs(): void {
        root.irsReader.command = [root.sysdBin, "dsp", "list_irs"]
        root.irsReader.running = true
    }

    function fetchPresets(): void {
        root.presetsReader.command = [root.sysdBin, "dsp", "presets"]
        root.presetsReader.running = true
    }

    property var _pendingParams: ({})

    readonly property Timer _writeDebounce: Timer {
        interval: 45
        repeat: false
        onTriggered: {
            const keys = Object.keys(root._pendingParams)
            if (keys.length === 0) return
            if (paramWriter.running) return
            const batch = keys.map(k => `${k}=${root._pendingParams[k]}`)
            root._pendingParams = ({})
            paramWriter.command = [root.sysdBin, "dsp", "set_batch"].concat(batch)
            paramWriter.running = true
        }
    }

    readonly property Process paramWriter: Process {
        onExited: {
            if (Object.keys(root._pendingParams).length > 0)
                root._writeDebounce.restart()
        }
    }

    function setParam(key: string, value: string): void {
        switch (key) {
        case "master_enable": root.masterEnable = (value === "true"); break
        case "master_postgain": root.masterPostgain = parseFloat(value) || 0; break
        case "master_limthreshold": root.masterLimthreshold = parseFloat(value) || 0; break
        case "master_limrelease": root.masterLimrelease = parseFloat(value) || 60; break
        case "bass_enable": root.bassEnable = (value === "true"); break
        case "bass_maxgain": root.bassMaxgain = parseFloat(value) || 0; break
        case "stereowide_enable": root.stereowideEnable = (value === "true"); break
        case "stereowide_level": root.stereowideLevel = parseFloat(value) || 0; break
        case "tube_enable": root.tubeEnable = (value === "true"); break
        case "tube_pregain": root.tubePregain = parseFloat(value) || 0; break
        case "compander_enable": root.companderEnable = (value === "true"); break
        case "crossfeed_enable": root.crossfeedEnable = (value === "true"); break
        case "reverb_enable": root.reverbEnable = (value === "true"); break
        case "reverb_wet": root.reverbWet = parseFloat(value) || 0; break
        case "reverb_decay": root.reverbDecay = parseFloat(value) || 0; break
        case "graphiceq_enable": root.graphiceqEnable = (value === "true"); break
        case "tone_enable": root.toneEnable = (value === "true"); break
        case "convolver_enable": root.convolverEnable = (value === "true"); break
        case "convolver_file": root.convolverFile = value; break
        case "tone_eq": root.toneEq = value; break
        }
        const next = Object.assign({}, root._pendingParams)
        next[key] = String(value)
        root._pendingParams = next
        root._writeDebounce.restart()
    }

    function applyPreset(name: string): void {
        root.currentPreset = name
        presetActionProc.command = [root.sysdBin, "dsp", "apply_preset", name]
        presetActionProc.running = true
    }

    function savePreset(name: string): void {
        if (!name || name.trim() === "") return
        presetActionProc.command = [root.sysdBin, "dsp", "save_preset", name]
        presetActionProc.running = true
    }

    function setIrsFile(target: string): void {
        presetActionProc.command = [root.sysdBin, "dsp", "set_irs", target]
        presetActionProc.running = true
    }

    function importIrsFile(filePath: string): void {
        presetActionProc.command = [root.sysdBin, "dsp", "import_irs", filePath]
        presetActionProc.running = true
    }

    readonly property Process presetActionProc: Process {
        onExited: {
            root.refresh()
            root.fetchIrs()
            root.fetchPresets()
        }
    }
}
