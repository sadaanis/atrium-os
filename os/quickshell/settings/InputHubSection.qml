import QtQuick
import QtQuick.Layouts

import "../components"

SettingsSection {
    id: root

    property string tab: "input"

    InputSection {
        visible: root.tab === "input" || root.tab === ""
        tab: ""
    }

    KeysSection {
        visible: root.tab === "keys"
        tab: ""
    }
}
