import QtQuick
import QtQuick.Layouts
import Quickshell

import "../services"
import "../components"

SettingsSection {
    id: root

    property string tab: "power"

    PowerSection {
        visible: root.tab === "power" || root.tab === ""
        tab: ""
    }

    SettingGroup {
        visible: root.tab === "power" || root.tab === ""
        title: Tr.t("Atrium Engines & Runtimes")
        note: Tr.t("Quick access to Atrium Assistant, Native Audio DSP, and Windows/Android/Linux app runtimes.")

        SettingRow {
            label: Tr.t("Atrium Assistant")
            reading: Tr.t("AI model, voice, fast-path actions & visual overlay")

            PillButton {
                text: Tr.t("Open")
                icon: "󰚩"
                active: true
                implicitHeight: 30
                onClicked: Quickshell.execDetached(["anidos-app", "assistant"])
            }
        }

        SettingRow {
            label: Tr.t("App Runtimes (Proton-CachyOS · Wine Staging · Tiny11 VM)")
            reading: Tr.t("Manage Windows, Android (Waydroid) & AppImage runners")

            PillButton {
                text: Tr.t("Open")
                icon: "󰏗"
                implicitHeight: 30
                onClicked: Quickshell.execDetached(["anidos-app", "appmanager"])
            }
        }
    }

    SessionSection {
        visible: root.tab === "idle"
        tab: "idle"
    }
}
