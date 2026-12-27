import QtQuick
import QtQuick.Layouts

import "../components"

SettingsSection {
    id: root

    property string tab: "about"

    MachineSection {
        visible: root.tab === "about" || root.tab === ""
        tab: ""
    }

    Loader {
        id: updatesLoader
        Layout.fillWidth: true
        visible: root.tab === "updates"
        active: visible
        sourceComponent: Component {
            UpdatesSection {
                width: updatesLoader.width
                tab: ""
            }
        }
    }

    Loader {
        id: snapshotsLoader
        Layout.fillWidth: true
        visible: root.tab === "snapshots"
        active: visible
        sourceComponent: Component {
            SnapshotsSection {
                width: snapshotsLoader.width
                tab: ""
            }
        }
    }

    Loader {
        id: kernelLoader
        Layout.fillWidth: true
        visible: root.tab === "kernel"
        active: visible
        sourceComponent: Component {
            KernelSection {
                width: kernelLoader.width
                tab: ""
            }
        }
    }
}
