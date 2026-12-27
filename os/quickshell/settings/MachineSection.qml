// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   M A C H I N E   S E C T I O N                                          │
// │   hardware specifications, system info and language                      │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Layouts
import Quickshell

import "../theme"
import "../services"
import "../components"

SettingsSection {
    id: root

    property string tab: ""

    function describe(text: string): var {
        const found = /^(v[^-]+)(?:-(\d+)-g([0-9a-f]+))?(-dirty)?$/.exec(text)
        if (!found)
            return { name: text, note: [] }
        const bits = []
        if (found[2])
            bits.push(`+${found[2]} · ${found[3]}`)
        if (found[4])
            bits.push(Tr.t("edited"))
        return { name: found[1], note: bits }
    }

    readonly property var release: {
        const found = root.describe(VersionService.version)
        return { name: found.name || "—",
                 note: [VersionService.branch].concat(found.note)
                     .filter(bit => bit !== "").join(" · ") }
    }

    function spell(seconds: int): string {
        const days = Math.floor(seconds / 86400)
        const hours = Math.floor((seconds % 86400) / 3600)
        const minutes = Math.floor((seconds % 3600) / 60)
        if (days > 0)
            return `${days}d ${hours}h`
        if (hours > 0)
            return `${hours}h ${minutes}m`
        return `${minutes}m`
    }

    // ── 1. HARDWARE SPECIFICATIONS ──────────────────────────────────────────
    SettingGroup {
        title: Tr.t("Hardware & System Specifications")
        note: Tr.t("Live performance metrics, memory utilization and host info.")

        SettingBlock {
            RowLayout {
                Layout.fillWidth: true
                spacing: 14

                Figure {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    label: Tr.t("PROCESSOR")
                    value: StatsService.cpuModel || "—"
                    note: `${StatsService.cores.length} ${Tr.t("threads")}`
                }

                Figure {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    label: Tr.t("MEMORY")
                    value: StatsService.memoryTotal > 0
                        ? `${(StatsService.memoryTotal / 1024 / 1024 / 1024).toFixed(1)} GiB`
                        : "—"
                    note: `${Math.round(StatsService.memoryFraction * 100)}${Tr.t("% in use")}`
                }

                Figure {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    label: Tr.t("UPTIME")
                    value: StatsService.uptime > 0 ? root.spell(StatsService.uptime) : "—"
                    note: Tr.t("since boot")
                }

                Figure {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    label: Tr.t("VERSION")
                    value: root.release.name
                    note: root.release.note
                }
            }
        }
    }

    // ── 3. OPERATING SYSTEM & ABOUT ─────────────────────────────────────────
    Item {
        Layout.fillWidth: true
        Layout.topMargin: 16
        Layout.bottomMargin: 12
        implicitHeight: colophon.implicitHeight

        Column {
            id: colophon

            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 3

            Image {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 76
                height: 76
                source: "file:///usr/share/atrium/branding/icon.svg"
                sourceSize: Qt.size(152, 152)
                fillMode: Image.PreserveAspectFit
                smooth: true
                mipmap: true
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                topPadding: 6
                text: "Atrium OS"
                font.family: Theme.fontSignature
                font.pixelSize: 32
                font.weight: Font.Bold
                color: Theme.accent
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Tr.t("Hyprland Wayland Desktop")
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.textMuted
            }

            Item { width: 1; height: 6 }

            PillButton {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Tr.t("Replay Atrium Welcome")
                icon: "󰑐"
                implicitHeight: 30
                onClicked: Quickshell.execDetached(["qs", "ipc", "call", "hello", "open"])
            }
        }
    }
}
