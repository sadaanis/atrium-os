import QtQuick
import QtQuick.Layouts

import "../components"

SettingsSection {
    id: root

    property string tab: "usage"

    ScreenTimeSection {
        visible: root.tab === "usage" || root.tab === "limits" || root.tab === ""
        tab: (root.tab === "limits") ? "limits" : "usage"
    }

    IslandSection {
        visible: root.tab === "notifications"
        tab: "notifications"
    }
}
