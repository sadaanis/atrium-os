// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   R E G I O N   S E C T I O N                                            │
// │   date, time, clock formats, timezone and system localization            │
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

SettingsSection {
    id: root

    property string tab: ""
    property string localTime: ""
    property string timeZone: "Asia/Dubai"
    property bool ntpSynced: true

    readonly property Timer clockTimer: Timer {
        interval: 1000
        running: root.visible
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            root.localTime = Qt.formatDateTime(new Date(), "dddd, MMMM d, yyyy  ·  " + SettingsService.clockFormat)
        }
    }

    readonly property Process timeQuery: Process {
        command: ["timedatectl", "show"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                if (!text) return
                for (const line of text.split("\n")) {
                    if (line.startsWith("Timezone="))
                        root.timeZone = line.slice(9)
                    else if (line.startsWith("NTPSynchronized="))
                        root.ntpSynced = line.slice(16) === "yes"
                }
            }
        }
    }

    SettingGroup {
        title: Tr.t("Date & Time")
        note: Tr.t("System clock and automated network time synchronization.")

        SettingRow {
            label: Tr.t("Current Time")
            reading: root.localTime
        }

        SettingRow {
            label: Tr.t("Timezone")
            reading: root.timeZone
        }

        SettingRow {
            label: Tr.t("Network Time Protocol (NTP)")
            reading: root.ntpSynced ? Tr.t("Synchronized") : Tr.t("Offline")

            ToggleSwitch {
                checked: root.ntpSynced
                onToggled: checked => {
                    const proc = Qt.createQmlObject('import Quickshell.Io; Process {}', root)
                    proc.command = ["timedatectl", "set-ntp", checked ? "true" : "false"]
                    proc.exited.connect(() => {
                        proc.destroy()
                        root.timeQuery.running = true
                    })
                    proc.running = true
                }
            }
        }
    }

    SettingGroup {
        title: Tr.t("Bar Clock Display")
        note: Tr.t("How the time is rendered in the top bar capsule and lock screen.")

        SettingRow {
            label: Tr.t("24-Hour Time Format")
            reading: SettingsService.clockFormat.indexOf("AP") < 0 ? Tr.t("24-hour (14:30)") : Tr.t("12-hour (2:30 PM)")

            ToggleSwitch {
                checked: SettingsService.clockFormat.indexOf("AP") < 0
                onToggled: checked => {
                    SettingsService.set("clockFormat", checked ? "HH:mm" : "hh:mm AP")
                }
            }
        }

        SettingRow {
            label: Tr.t("Show Date in Island Clock")
            reading: SettingsService.clockShowsDate ? Tr.t("Visible") : Tr.t("Hidden")

            ToggleSwitch {
                checked: SettingsService.clockShowsDate
                onToggled: checked => SettingsService.set("clockShowsDate", checked)
            }
        }

        SettingRow {
            label: Tr.t("Show Seconds")
            reading: SettingsService.clockShowsSeconds ? Tr.t("Visible") : Tr.t("Hidden")

            ToggleSwitch {
                checked: SettingsService.clockShowsSeconds
                onToggled: checked => SettingsService.set("clockShowsSeconds", checked)
            }
        }
    }

    SettingGroup {
        title: Tr.t("Region & Language")
        note: Tr.t("The language of the settings and shell interface.")

        SettingRow {
            label: Tr.t("Language")
            reading: SettingsService.language === "es" ? "Español" : "English"

            SegmentedControl {
                options: Tr.languages
                current: SettingsService.language
                onSelected: id => SettingsService.set("language", id)
            }
        }
    }
}
