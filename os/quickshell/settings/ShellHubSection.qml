import QtQuick
import QtQuick.Layouts

import "../components"

SettingsSection {
    id: root

    property string tab: "bar"
    signal arranging()

    BarSection {
        visible: root.tab === "bar" || root.tab === ""
        tab: ""
    }

    IslandSection {
        visible: root.tab === "island"
        tab: "island"
    }

    DockSection {
        visible: root.tab === "dock"
        tab: ""
    }

    ControlsSection {
        visible: root.tab === "controls"
        tab: ""
        onArranging: root.arranging()
    }
}
