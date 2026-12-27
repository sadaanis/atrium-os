import QtQuick
import QtQuick.Layouts

import "../components"

SettingsSection {
    id: root

    property string tab: "profile"
    signal goTo(string section, string tab)

    AccountSection {
        visible: root.tab === "profile" || root.tab === ""
        tab: ""
        onGoTo: (sec, sub) => root.goTo(sec, sub)
    }

    SessionSection {
        visible: root.tab === "lock" || root.tab === "face"
        tab: root.tab
    }
}
