import QtQuick
import QtQuick.Layouts

import "../components"

SettingsSection {
    id: root

    property string tab: "displays"

    MonitorsSection {
        visible: true
        tab: ""
    }
}
