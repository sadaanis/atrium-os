import QtQuick
import QtQuick.Layouts

import "../theme"
import "../services"
import "../components"

SettingsSection {
    id: root

    property string tab: "wifi"

    ColumnLayout {
        Layout.fillWidth: true
        spacing: root.spacing
        visible: root.tab === "wifi" || root.tab === ""

        SettingGroup {
            title: Tr.t("Radio & Connectivity")
            note: Tr.t("Quickly disable all wireless radios including Wi-Fi and Bluetooth.")

            SettingRow {
                label: Tr.t("Airplane Mode")
                reading: ControlsService.airborne ? Tr.t("Radios disabled") : Tr.t("Radios active")

                ToggleSwitch {
                    checked: ControlsService.airborne
                    onToggled: checked => {
                        if (checked !== ControlsService.airborne)
                            ControlsService.toggleAirplane()
                    }
                }
            }
        }

        NetworkSection {
            tab: ""
        }
    }

    VpnSection {
        visible: root.tab === "vpn"
        tab: ""
    }
}
