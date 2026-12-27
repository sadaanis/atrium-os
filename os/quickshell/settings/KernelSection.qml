// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   K E R N E L   &   S C H E D U L E R   S E C T I O N                    │
// │   cachyos/arch kernels, sched-ext (scxctl), drivers (chwd) & tweaks      │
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

    property string tab: "kernels"
    property string selectedMode: KernelService.scxCurrentMode !== "" ? KernelService.scxCurrentMode : "Auto"
    property bool includeHeaders: true

    readonly property var modeOptions: [
        { id: "Auto", label: Tr.t("Auto") },
        { id: "Gaming", label: Tr.t("Gaming") },
        { id: "LowLatency", label: Tr.t("Low Latency") },
        { id: "PowerSave", label: Tr.t("Power Save") },
        { id: "Server", label: Tr.t("Server") }
    ]

    Component.onCompleted: KernelService.refresh()

    // Status feedback banner (only shown after actions or errors)
    Rectangle {
        visible: KernelService.lastError !== "" || KernelService.lastMessage !== ""
        Layout.fillWidth: true
        implicitHeight: feedbackRow.implicitHeight + 18
        radius: Theme.radiusMedium
        color: Theme.surfaceIn(QsWindow.window)
        border.color: KernelService.lastError !== "" ? "#f38ba8" : Theme.accent
        border.width: 1

        RowLayout {
            id: feedbackRow
            anchors.fill: parent
            anchors.margins: 9
            spacing: 10

            Text {
                text: KernelService.lastError !== "" ? "󰅙" : "󰄬"
                font.family: Theme.fontMono
                font.pixelSize: 15
                color: KernelService.lastError !== "" ? "#f38ba8" : Theme.accent
            }

            Text {
                Layout.fillWidth: true
                text: KernelService.lastError !== "" ? KernelService.lastError : KernelService.lastMessage
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.text
                wrapMode: Text.WordWrap
            }

            PillButton {
                text: Tr.t("Dismiss")
                implicitHeight: 26
                onClicked: {
                    KernelService.lastError = ""
                    KernelService.lastMessage = ""
                }
            }
        }
    }

    // ── TAB 1: KERNELS ──────────────────────────────────────────────────────

    ColumnLayout {
        visible: root.tab === "kernels" || root.tab === ""
        Layout.fillWidth: true
        spacing: 20

        SettingGroup {
            title: Tr.t("Running Kernel")
            note: Tr.t("Active Linux kernel and package build headers option.")

            SettingRow {
                label: KernelService.activePackage !== "" ? KernelService.activePackage : Tr.t("Active Release")
                reading: KernelService.release !== "" ? `${Tr.t("Release")}: ${KernelService.release}` : Tr.t("Reading kernel info…")

                PillButton {
                    text: KernelService.loading ? Tr.t("Scanning…") : Tr.t("Refresh")
                    icon: "󰑐"
                    enabled: !KernelService.loading
                    onClicked: KernelService.refresh()
                }
            }

            SettingRow {
                label: Tr.t("Include kernel headers")
                reading: Tr.t("Automatically install matching -headers package for DKMS modules")

                ToggleSwitch {
                    checked: root.includeHeaders
                    onToggled: checked => root.includeHeaders = checked
                }
            }
        }

        SettingGroup {
            title: Tr.t("Available Kernels")
            note: Tr.t("Install or remove CachyOS and Arch Linux kernels. Active kernel cannot be removed.")

            Repeater {
                model: KernelService.kernels

                SettingRow {
                    required property var modelData
                    readonly property string badge: {
                        const bits = []
                        if (modelData.active)
                            bits.push(Tr.t("Active"))
                        else if (modelData.installed)
                            bits.push(Tr.t("Installed"))
                        if (modelData.headers_installed)
                            bits.push("headers")
                        bits.push(modelData.version || "")
                        if (modelData.repo && modelData.repo !== "local")
                            bits.push(modelData.repo)
                        return bits.filter(x => x !== "").join(" · ")
                    }

                    label: modelData.name
                    reading: `${badge} — ${modelData.description}`

                    RowLayout {
                        spacing: 8

                        PillButton {
                            visible: modelData.active
                            text: Tr.t("Running")
                            icon: "󰄬"
                            active: true
                            enabled: false
                        }

                        PillButton {
                            visible: modelData.installed && !modelData.active
                            text: Tr.t("Remove")
                            icon: "󰆴"
                            enabled: !KernelService.busy
                            onClicked: KernelService.removeKernel(modelData.name)
                        }

                        PillButton {
                            visible: !modelData.installed
                            text: Tr.t("Install")
                            icon: "󰇚"
                            active: false
                            enabled: !KernelService.busy
                            onClicked: KernelService.installKernel(modelData.name, root.includeHeaders)
                        }
                    }
                }
            }
        }
    }

    // ── TAB 2: SCHED-EXT (SCX) ──────────────────────────────────────────────

    ColumnLayout {
        visible: root.tab === "scx" || root.tab === ""
        Layout.fillWidth: true
        spacing: 20

        SettingGroup {
            title: Tr.t("SchedExt Status")
            note: Tr.t("Hot-swap the Linux BPF CPU scheduler cleanly via scxctl & scx_loader.")

            SettingRow {
                label: KernelService.scxRunning
                    ? `scx_${KernelService.scxCurrentSched}`
                    : Tr.t("Kernel Default Scheduler")
                reading: KernelService.scxRunning
                    ? `${Tr.t("Active mode")}: ${KernelService.scxCurrentMode}`
                    : (KernelService.scxAvailable
                        ? Tr.t("No scx scheduler currently loaded (using kernel EEVDF/BORE)")
                        : Tr.t("scxctl not found on system"))

                PillButton {
                    visible: KernelService.scxRunning
                    text: Tr.t("Stop")
                    icon: "󰓛"
                    enabled: !KernelService.busy
                    onClicked: KernelService.stopScx()
                }
            }

            SettingRow {
                label: Tr.t("Scheduler Profile Mode")
                reading: Tr.t("Applied when starting or switching an scx scheduler")

                SegmentedControl {
                    options: root.modeOptions
                    current: root.selectedMode
                    onSelected: id => {
                        root.selectedMode = id
                        if (KernelService.scxRunning && KernelService.scxCurrentSched !== "")
                            KernelService.applyScx(KernelService.scxCurrentSched, id)
                    }
                }
            }

            SettingRow {
                label: Tr.t("Enable scx_loader at Boot")
                reading: KernelService.scxDefaultSched !== ""
                    ? `${Tr.t("Boot default")}: scx_${KernelService.scxDefaultSched} (${KernelService.scxDefaultMode})`
                    : Tr.t("Starts your saved default scheduler automatically on startup")

                RowLayout {
                    spacing: 8

                    PillButton {
                        visible: KernelService.scxRunning
                        text: Tr.t("Save Current as Boot Default")
                        icon: "󰆓"
                        enabled: !KernelService.busy
                        onClicked: KernelService.setScxBoot(true, KernelService.scxCurrentSched, root.selectedMode)
                    }

                    ToggleSwitch {
                        checked: KernelService.scxLoaderEnabled
                        onToggled: checked => KernelService.setScxBoot(
                            checked,
                            KernelService.scxCurrentSched || KernelService.scxDefaultSched || "bpfland",
                            root.selectedMode
                        )
                    }
                }
            }
        }

        SettingGroup {
            title: Tr.t("Available Schedulers")
            note: Tr.t("Select a sched-ext scheduler to load immediately.")

            Repeater {
                model: KernelService.scxSchedulers

                SettingRow {
                    required property var modelData
                    readonly property bool isCurrent: KernelService.scxRunning
                        && KernelService.scxCurrentSched === modelData.id

                    label: modelData.name
                    reading: modelData.description

                    PillButton {
                        text: isCurrent ? Tr.t("Active") : Tr.t("Apply")
                        icon: isCurrent ? "󰄬" : "󰐊"
                        active: isCurrent
                        enabled: !KernelService.busy
                        onClicked: KernelService.applyScx(modelData.id, root.selectedMode)
                    }
                }
            }
        }
    }

    // ── TAB 3: DRIVERS & TWEAKS ─────────────────────────────────────────────

    ColumnLayout {
        visible: root.tab === "tweaks" || root.tab === ""
        Layout.fillWidth: true
        spacing: 20

        SettingGroup {
            title: Tr.t("Hardware Drivers (chwd)")
            note: Tr.t("CachyOS hardware detection and driver profile installer.")

            SettingRow {
                label: Tr.t("Auto-Configure Hardware")
                reading: KernelService.chwdAvailable
                    ? Tr.t("Detect PCI/USB devices and install optimal recommended driver profiles")
                    : Tr.t("chwd package is not installed")

                PillButton {
                    text: Tr.t("Auto-Configure")
                    icon: "󰁨"
                    active: true
                    enabled: KernelService.chwdAvailable && !KernelService.busy
                    onClicked: KernelService.autoConfigureDrivers()
                }
            }

            Repeater {
                model: KernelService.chwdDetected

                SettingRow {
                    required property var modelData
                    label: modelData.name
                    reading: `${Tr.t("Priority")} ${modelData.priority} — ${modelData.device}`

                    PillButton {
                        text: modelData.installed ? Tr.t("Installed") : Tr.t("Install")
                        icon: modelData.installed ? "󰄬" : "󰇚"
                        active: modelData.installed
                        enabled: !KernelService.busy
                        onClicked: KernelService.installChwdProfile(modelData.name)
                    }
                }
            }
        }

        SettingGroup {
            title: Tr.t("System Tweaks & Maintenance")
            note: Tr.t("Desktop responsiveness services, mirror optimization and package tools.")

            SettingRow {
                visible: KernelService.ananicyAvailable
                label: Tr.t("Process Priority Daemon (ananicy-cpp)")
                reading: KernelService.ananicyActive
                    ? Tr.t("Running — automatically tunes CPU/I/O nice priorities for responsiveness")
                    : Tr.t("Stopped")

                ToggleSwitch {
                    checked: KernelService.ananicyEnabled
                    onToggled: checked => KernelService.toggleAnanicy(checked)
                }
            }

            SettingRow {
                label: Tr.t("Out-of-Memory Daemon (systemd-oomd)")
                reading: KernelService.oomdEnabled ? Tr.t("Active") : Tr.t("Inactive")

                PillButton {
                    text: KernelService.oomdEnabled ? Tr.t("Active") : Tr.t("Inactive")
                    active: KernelService.oomdEnabled
                    enabled: false
                }
            }

            SettingRow {
                visible: KernelService.rateMirrorsAvailable
                label: Tr.t("Rank Package Mirrors")
                reading: Tr.t("Benchmark and sort CachyOS & Arch pacman mirrors by speed")

                PillButton {
                    text: Tr.t("Rate Mirrors")
                    icon: "󰓅"
                    enabled: !KernelService.busy
                    onClicked: KernelService.rateMirrors()
                }
            }

            SettingRow {
                label: Tr.t("Pacman Package Cache")
                reading: `${KernelService.pacmanCacheMb.toFixed(0)} MB ${Tr.t("cached in /var/cache/pacman/pkg")}`

                PillButton {
                    text: Tr.t("Clean Cache")
                    icon: "󰃢"
                    enabled: !KernelService.busy
                    onClicked: KernelService.cleanPacmanCache()
                }
            }

            SettingRow {
                visible: KernelService.shellyAvailable
                label: Tr.t("Software Manager")
                reading: Tr.t("Browse, install and manage packages & AUR via Shelly")

                PillButton {
                    text: Tr.t("Open Shelly")
                    icon: "󰏖"
                    onClicked: KernelService.openSoftwareManager()
                }
            }
        }
    }
}
