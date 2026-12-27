// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   S N A P S H O T S   &   B O O T   S E C T I O N                        │
// │   btrfs snapper snapshots, rollback & limine-snapper-sync integration    │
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

    property string tab: "snapshots"
    property string selectedConfig: "root"
    property string newDescription: ""
    property int confirmDeleteId: -1
    property int espLimitDraft: SnapshotsService.limine.limit_usage_percent || 85

    readonly property var configOptions: {
        const list = SnapshotsService.configs || []
        if (list.length === 0)
            return [{ id: "root", label: "root (/)" }]
        return list.map(c => ({ id: c.name, label: `${c.name} (${c.subvolume})` }))
    }

    readonly property var activeSnapshots: SnapshotsService.snapshotsFor(root.selectedConfig)

    Component.onCompleted: {
        SnapshotsService.refresh()
        if (SnapshotsService.configs.length > 0)
            root.selectedConfig = SnapshotsService.configs[0].name
    }

    // Status banner for messages / errors
    Rectangle {
        visible: SnapshotsService.lastError !== "" || SnapshotsService.lastMessage !== ""
        Layout.fillWidth: true
        implicitHeight: feedbackRow.implicitHeight + 18
        radius: Theme.radiusMedium
        color: Theme.surfaceIn(QsWindow.window)
        border.color: SnapshotsService.lastError !== "" ? "#f38ba8" : Theme.accent
        border.width: 1

        RowLayout {
            id: feedbackRow
            anchors.fill: parent
            anchors.margins: 9
            spacing: 10

            Text {
                text: SnapshotsService.lastError !== "" ? "󰅙" : "󰄬"
                font.family: Theme.fontMono
                font.pixelSize: 15
                color: SnapshotsService.lastError !== "" ? "#f38ba8" : Theme.accent
            }

            Text {
                Layout.fillWidth: true
                text: SnapshotsService.lastError !== "" ? SnapshotsService.lastError : SnapshotsService.lastMessage
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.text
                wrapMode: Text.WordWrap
            }

            PillButton {
                text: Tr.t("Dismiss")
                implicitHeight: 26
                onClicked: {
                    SnapshotsService.lastError = ""
                    SnapshotsService.lastMessage = ""
                }
            }
        }
    }

    // ── TAB 1: BTRFS SNAPSHOTS ──────────────────────────────────────────────

    ColumnLayout {
        visible: root.tab === "snapshots" || root.tab === ""
        Layout.fillWidth: true
        spacing: 20

        SettingGroup {
            title: Tr.t("Filesystem & Snapper Access")
            note: Tr.t("Btrfs root storage and administrator snapshot access.")

            SettingRow {
                visible: SnapshotsService.rootFs !== null
                label: Tr.t("Root Subvolume (/)")
                reading: SnapshotsService.rootFs
                    ? `${SnapshotsService.rootFs.used_gb} GB / ${SnapshotsService.rootFs.size_gb} GB (${SnapshotsService.rootFs.percent}% used) · ${SnapshotsService.rootFs.fstype}`
                    : ""

                PillButton {
                    text: SnapshotsService.snapshotsLoaded ? Tr.t("Reload Snapshots") : Tr.t("Unlock & Load Snapshots")
                    icon: SnapshotsService.snapshotsLoaded ? "󰑐" : "󰌾"
                    active: !SnapshotsService.snapshotsLoaded
                    enabled: SnapshotsService.snapperInstalled && !SnapshotsService.busy
                    onClicked: SnapshotsService.loadSnapshots()
                }
            }

            SettingRow {
                visible: root.configOptions.length > 1
                label: Tr.t("Snapper Configuration")
                reading: Tr.t("Select subvolume timeline to inspect")

                SegmentedControl {
                    options: root.configOptions
                    current: root.selectedConfig
                    onSelected: id => {
                        root.selectedConfig = id
                        root.confirmDeleteId = -1
                    }
                }
            }

            SettingField {
                label: Tr.t("Create Snapshot")
                reading: `${Tr.t("Subvolume")}: ${root.selectedConfig}`
                placeholder: Tr.t("Description (e.g. Before driver update)")
                value: root.newDescription
                onEdited: value => root.newDescription = value
            }

            SettingRow {
                label: Tr.t("Take Snapshot Now")
                reading: Tr.t("Creates a Btrfs snapshot and updates Limine boot entries if enabled")

                PillButton {
                    text: Tr.t("Create Snapshot")
                    icon: "󰄀"
                    active: true
                    enabled: SnapshotsService.snapperInstalled && !SnapshotsService.busy
                    onClicked: {
                        SnapshotsService.createSnapshot(root.selectedConfig, root.newDescription)
                        root.newDescription = ""
                    }
                }
            }
        }

        SettingGroup {
            title: `${Tr.t("Snapshots")} (${root.activeSnapshots.length})`
            note: Tr.t("Timeline, pre/post upgrade and manual Btrfs snapshots.")

            SettingRow {
                visible: !SnapshotsService.snapshotsLoaded
                label: Tr.t("Snapshots locked")
                reading: Tr.t("Click 'Unlock & Load Snapshots' above to list and manage snapshots")

                PillButton {
                    text: Tr.t("Unlock")
                    icon: "󰌾"
                    enabled: SnapshotsService.snapperInstalled && !SnapshotsService.busy
                    onClicked: SnapshotsService.loadSnapshots()
                }
            }

            SettingRow {
                visible: SnapshotsService.snapshotsLoaded && root.activeSnapshots.length === 0
                label: Tr.t("No snapshots found")
                reading: `${Tr.t("No snapshots recorded yet for")} "${root.selectedConfig}"`
            }

            Repeater {
                model: SnapshotsService.snapshotsLoaded ? root.activeSnapshots : []

                SettingRow {
                    required property var modelData
                    readonly property bool confirmingDelete: root.confirmDeleteId === modelData.id

                    label: `#${modelData.id} · ${modelData.description}`
                    reading: `${modelData.date} · ${modelData.type}${modelData.cleanup ? " (" + modelData.cleanup + ")" : ""}`

                    RowLayout {
                        spacing: 8

                        PillButton {
                            text: Tr.t("Restore")
                            icon: "󰦛"
                            enabled: !SnapshotsService.busy
                            onClicked: SnapshotsService.restoreInteractive(root.selectedConfig, modelData.id)
                        }

                        PillButton {
                            text: confirmingDelete ? Tr.t("Confirm Delete") : Tr.t("Delete")
                            icon: confirmingDelete ? "󰀦" : "󰆴"
                            active: confirmingDelete
                            enabled: !SnapshotsService.busy
                            onClicked: {
                                if (confirmingDelete) {
                                    root.confirmDeleteId = -1
                                    SnapshotsService.deleteSnapshot(root.selectedConfig, modelData.id)
                                } else {
                                    root.confirmDeleteId = modelData.id
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ── TAB 2: LIMINE BOOTLOADER ────────────────────────────────────────────

    ColumnLayout {
        visible: root.tab === "limine" || root.tab === ""
        Layout.fillWidth: true
        spacing: 20

        SettingGroup {
            title: Tr.t("Limine & Snapshot Sync")
            note: Tr.t("Configure automatic Limine boot menu entries for Btrfs snapshots.")

            SettingRow {
                visible: SnapshotsService.bootFs !== null
                label: `${Tr.t("Boot ESP")} (${SnapshotsService.limine.esp_path})`
                reading: SnapshotsService.bootFs
                    ? `${SnapshotsService.bootFs.used_gb} GB / ${SnapshotsService.bootFs.size_gb} GB (${SnapshotsService.bootFs.percent}% used) · ${SnapshotsService.bootFs.fstype}`
                    : ""

                PillButton {
                    text: Tr.t("Sync Boot Entries")
                    icon: "󰓦"
                    active: true
                    enabled: SnapshotsService.limineSyncInstalled && !SnapshotsService.busy
                    onClicked: SnapshotsService.syncLimine()
                }
            }

            SettingRow {
                visible: (SnapshotsService.limine.boot_order || "") !== ""
                label: Tr.t("Boot Order")
                reading: SnapshotsService.limine.boot_order || ""
            }

            SettingSlider {
                label: Tr.t("ESP Snapshot Storage Cap")
                reading: `${Math.round(value)}%`
                value: root.espLimitDraft
                from: 40
                to: 95
                stepSize: 5
                onMoved: value => root.espLimitDraft = Math.round(value)
            }

            SettingRow {
                visible: root.espLimitDraft !== SnapshotsService.limine.limit_usage_percent
                label: Tr.t("Save ESP Storage Cap")
                reading: `${Tr.t("Update LIMIT_USAGE_PERCENT to")} ${root.espLimitDraft}%`

                PillButton {
                    text: Tr.t("Apply Cap")
                    icon: "󰆓"
                    active: true
                    enabled: !SnapshotsService.busy
                    onClicked: SnapshotsService.setLimitPercent(root.espLimitDraft)
                }
            }

            SettingRow {
                visible: SnapshotsService.limineSyncInstalled
                label: Tr.t("Automatic Limine Snapshot Sync")
                reading: Tr.t("Keeps Limine boot entries synchronized with Snapper")

                ToggleSwitch {
                    checked: !!SnapshotsService.limine.sync_service_enabled
                    onToggled: checked => SnapshotsService.toggleUnit("limine-snapper-sync.service", checked)
                }
            }

            SettingRow {
                label: Tr.t("Hourly Timeline Snapshots")
                reading: Tr.t("snapper-timeline.timer — automatic periodic Btrfs snapshots")

                ToggleSwitch {
                    checked: !!SnapshotsService.limine.timeline_timer_enabled
                    onToggled: checked => SnapshotsService.toggleUnit("snapper-timeline.timer", checked)
                }
            }

            SettingRow {
                label: Tr.t("Automatic Snapshot Cleanup")
                reading: Tr.t("snapper-cleanup.timer — prunes expired snapshots safely")

                ToggleSwitch {
                    checked: !!SnapshotsService.limine.cleanup_timer_enabled
                    onToggled: checked => SnapshotsService.toggleUnit("snapper-cleanup.timer", checked)
                }
            }
        }

        SettingGroup {
            visible: SnapshotsService.snapshotsLoaded
            title: `${Tr.t("Synced Limine Entries")} (${SnapshotsService.limineEntries.length})`
            note: Tr.t("Snapshot entries currently registered in the Limine boot menu.")

            SettingRow {
                visible: SnapshotsService.limineEntries.length === 0
                label: Tr.t("No snapshot boot entries synced yet")
                reading: Tr.t("Use 'Sync Boot Entries' above after creating a snapshot")
            }

            Repeater {
                model: SnapshotsService.limineEntries

                SettingRow {
                    required property string modelData
                    label: modelData
                    reading: Tr.t("Available at boot under Limine → Snapshots")
                }
            }
        }
    }
}
