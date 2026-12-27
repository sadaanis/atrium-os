import QtQuick
import QtQuick.Layouts

import "../components"

SettingsSection {
    id: root

    property string tab: "launcher"

    LauncherSection {
        visible: root.tab === "launcher" || root.tab === ""
        tab: "launcher"
    }

    LauncherSection {
        visible: root.tab === "clipboard"
        tab: "clipboard"
    }

    ModulesSection {
        visible: root.tab === "modules"
        tab: ""
    }
}
