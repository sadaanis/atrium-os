pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell

import "../../theme"

// Sleek 38px-tall functional toolbar without redundant app title or logo headers.
// Left slot anchors leading tabs/nav/search; right slot hosts contextual actions.
Item {
    id: root

    property int spacing: 8
    property alias leading: leftRow.data
    default property alias trailing: rightRow.data

    Layout.fillWidth: true
    Layout.minimumWidth: 0
    implicitHeight: barFlow.implicitHeight

    readonly property bool tight: root.width < (leftRow.implicitWidth + rightRow.implicitWidth + root.spacing)

    Flow {
        id: barFlow
        width: parent.width
        spacing: root.spacing

        RowLayout {
            id: leftRow
            width: root.tight
                ? barFlow.width
                : Math.max(0, barFlow.width - (rightRow.children.length > 0 ? rightRow.implicitWidth + root.spacing : 0))
            spacing: 8
        }

        Row {
            id: rightRow
            spacing: 6
            visible: children.length > 0
        }
    }
}
