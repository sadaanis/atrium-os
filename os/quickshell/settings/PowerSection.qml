// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   P O W E R   S E C T I O N                                              │
// │   battery status, performance profiles and power management              │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

import "../theme"
import "../services"
import "../components"
import "../components/ui"

SettingsSection {
    id: root

    property string tab: ""
    property string activeProfile: "balanced"

    readonly property Process profileQuery: Process {
        command: ["powerprofilesctl", "get"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                if (text && text.trim() !== "")
                    root.activeProfile = text.trim()
            }
        }
    }

    function setProfile(profile: string): void {
        root.activeProfile = profile
        const proc = Qt.createQmlObject('import Quickshell.Io; Process {}', root)
        proc.command = ["powerprofilesctl", "set", profile]
        proc.exited.connect(() => proc.destroy())
        proc.running = true
    }

    property bool oledPsrEnabled: false
    property string liveWattage: ""

    readonly property Process psrQuery: Process {
        command: ["sh", "-c", "grep -q 'xe.enable_psr=1' /etc/default/limine 2>/dev/null && echo 1 || echo 0"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: root.oledPsrEnabled = text.trim() === "1"
        }
    }

    readonly property Process wattQuery: Process {
        command: ["sh", "-c", "for b in /sys/class/power_supply/BAT*; do [ -d \"$b\" ] || continue; if [ -r \"$b/power_now\" ]; then awk '{printf \"%.1f W\", $1/1e6}' \"$b/power_now\"; elif [ -r \"$b/current_now\" ] && [ -r \"$b/voltage_now\" ]; then awk 'NR==1{c=$1} NR==2{printf \"%.1f W\", (c*$1)/1e12}' \"$b/current_now\" \"$b/voltage_now\"; fi; exit 0; done"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: root.liveWattage = (text || "").trim()
        }
    }

    Timer {
        interval: 4000
        repeat: true
        running: root.visible && BatteryService.available
        onTriggered: if (!root.wattQuery.running) root.wattQuery.running = true
    }

    function toggleOledPsr(enabled: bool): void {
        root.oledPsrEnabled = enabled
        const proc = Qt.createQmlObject('import Quickshell.Io; Process {}', root)
        proc.command = ["pkexec", "/usr/lib/anid/anidos-helperd", "set-oled-psr", enabled ? "on" : "off"]
        proc.exited.connect(() => proc.destroy())
        proc.running = true
    }

    SettingGroup {
        title: Tr.t("Battery & Charging")
        note: Tr.t("Current battery level and estimated operating time.")

        SettingRow {
            label: Tr.t("Battery Level")
            reading: BatteryService.available ? `${BatteryService.percent}%` : Tr.t("Desktop (AC Power)")
        }

        SettingRow {
            visible: BatteryService.available && root.liveWattage !== ""
            label: Tr.t("Live Power Draw")
            reading: root.liveWattage
        }

        SettingRow {
            visible: BatteryService.available
            label: Tr.t("Power Source")
            reading: BatteryService.charging ? Tr.t("Charging (AC Attached)") : (BatteryService.full ? Tr.t("Fully Charged") : Tr.t("On Battery"))
        }

        SettingRow {
            visible: BatteryService.available && BatteryService.estimate !== ""
            label: Tr.t("Estimated Time")
            reading: BatteryService.estimate
        }

        SettingRow {
            visible: BatteryService.available
            label: Tr.t("Deep OLED Power Saving (PSR)")
            reading: root.oledPsrEnabled ? Tr.t("On (reboot to apply)") : Tr.t("Off (flicker-safe)")

            ToggleSwitch {
                checked: root.oledPsrEnabled
                onToggled: checked => root.toggleOledPsr(checked)
            }
        }
    }

    SettingGroup {
        title: Tr.t("Power Profile")
        note: Tr.t("Tune CPU governor and hardware frequency for battery life or peak performance.")
        bare: true

        GridLayout {
            Layout.fillWidth: true
            columns: root.width >= 560 ? 3 : 1
            rowSpacing: 10
            columnSpacing: 10

            Repeater {
                model: [
                    { id: "power-saver", icon: "󰌪", title: Tr.t("Power Saver"), subtitle: Tr.t("Maximum battery & quiet fans"), accent: Theme.green },
                    { id: "balanced",    icon: "󰾅", title: Tr.t("Balanced"),    subtitle: Tr.t("Dynamic scaling for daily work"), accent: Theme.accent },
                    { id: "performance", icon: "󰓅", title: Tr.t("Turbo"),       subtitle: Tr.t("Peak clocks & low latency"), accent: Theme.yellow }
                ]

                delegate: AnidOptionCard {
                    id: pProfCard
                    required property var modelData
                    selected: root.activeProfile === pProfCard.modelData.id
                    icon: pProfCard.modelData.icon
                    title: pProfCard.modelData.title
                    subtitle: pProfCard.modelData.subtitle
                    accentColor: pProfCard.modelData.accent
                    onPicked: root.setProfile(pProfCard.modelData.id)
                }
            }
        }
    }

    SettingGroup {
        title: Tr.t("Local AI & Memory Efficiency")
        note: Tr.t("Automatically unload local LLM weights and TTS runtime from VRAM/RAM after inactivity.")

        SettingRow {
            label: Tr.t("Idle VRAM / TTS Offload")
            reading: HermesService.idleOffloadMinutes === 0
                ? Tr.t("Keep local AI models loaded indefinitely")
                : `${Tr.t("Auto-offload after")} ${HermesService.idleOffloadMinutes} ${Tr.t("min idle")}`

            RowLayout {
                spacing: 6

                Repeater {
                    model: [3, 5, 10, 15, 30, 0]
                    delegate: PillButton {
                        required property int modelData
                        implicitHeight: 28
                        text: modelData === 0 ? Tr.t("Never") : (modelData === 10 ? "10m (Default)" : (modelData + "m"))
                        active: HermesService.idleOffloadMinutes === modelData
                        onClicked: HermesService.updateConfig({ idle_offload_minutes: modelData })
                    }
                }
            }
        }

        SettingRow {
            label: Tr.t("AI Runtime Actions")
            reading: HermesService.llmRunning
                ? Tr.t("Local LLM server active in memory")
                : Tr.t("Local LLM server is offloaded")

            PillButton {
                icon: "󰒲"
                text: Tr.t("Offload AI Now")
                implicitHeight: 28
                onClicked: {
                    Quickshell.execDetached([`${Quickshell.env("HOME")}/.local/bin/anid-ai-engine`, "--offload-now"])
                    HermesService.controlLlm("offload")
                }
            }
        }
    }

    SettingGroup {
        title: Tr.t("Sleep & Display Timeouts")
        note: Tr.t("Automatically turn off screens or lock the system when idle.")

        SettingSlider {
            label: Tr.t("Turn Off Screen")
            value: SettingsService.idleScreen
            from: 1
            to: 60
            stepSize: 1
            unit: " min"
            onMoved: value => SettingsService.set("idleScreen", Math.round(value))
        }

        SettingSlider {
            label: Tr.t("Lock System")
            value: SettingsService.idleLock
            from: 1
            to: 60
            stepSize: 1
            unit: " min"
            onMoved: value => SettingsService.set("idleLock", Math.round(value))
        }

        SettingSlider {
            label: Tr.t("Suspend When Inactive")
            reading: SettingsService.idleSuspend === 0 ? Tr.t("Never") : `${SettingsService.idleSuspend} min`
            value: SettingsService.idleSuspend
            from: 0
            to: 120
            stepSize: 5
            onMoved: value => SettingsService.set("idleSuspend", Math.round(value))
        }
    }
}
