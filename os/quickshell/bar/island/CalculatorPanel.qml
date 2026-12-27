import QtQuick
import QtQuick.Layouts
import Quickshell

import "../../components"
import "../../services"
import "../../theme"

ColumnLayout {
    id: root

    signal closed()

    implicitWidth: 340
    implicitHeight: 330
    spacing: 8

    Component.onCompleted: root.forceActiveFocus()

    Keys.onPressed: event => {
        if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_C) {
            CalculatorService.copyResult()
            event.accepted = true
            return
        }
        if (CalculatorService.handleKeyEvent(event, false))
            event.accepted = true
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        Text {
            text: "󰪚"
            font.family: Theme.fontMono
            font.pixelSize: 15
            color: Theme.accent
        }

        Text {
            text: Tr.t("Quick Calculator")
            font.family: Theme.fontFamily
            font.pixelSize: 13
            font.weight: Font.Bold
            color: Theme.textIn(QsWindow.window)
        }

        Item { Layout.fillWidth: true }

        PillButton {
            icon: "󰆏"
            text: Tr.t("Copy")
            implicitHeight: 24
            onClicked: CalculatorService.copyResult()
        }

        PillButton {
            icon: "󰪚"
            text: Tr.t("Full App")
            active: true
            implicitHeight: 24
            onClicked: {
                Quickshell.execDetached(["qs", "ipc", "call", "app", "open", "calculator"])
                root.closed()
            }
        }
    }

    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 62
        radius: 12
        color: Theme.surfaceIn(QsWindow.window)
        border.width: 1
        border.color: Theme.borderIn(QsWindow.window)

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 10
            spacing: 2

            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignRight
                text: CalculatorService.livePreview !== "" && !CalculatorService.justEvaluated
                    ? `= ${CalculatorService.livePreview}` : ""
                font.family: Theme.fontMono
                font.pixelSize: 10
                color: Theme.textMutedIn(QsWindow.window)
            }

            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignRight
                text: CalculatorService.displayValue
                font.family: Theme.fontMono
                font.pixelSize: 22
                font.weight: Font.Bold
                color: Theme.textIn(QsWindow.window)
                elide: Text.ElideLeft
            }
        }
    }

    GridLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        columns: 4
        rowSpacing: 6
        columnSpacing: 6

        Repeater {
            model: [
                { label: "AC", kind: "danger", act: () => CalculatorService.clearAll() },
                { label: "⌫", kind: "sec", act: () => CalculatorService.backspace() },
                { label: "%", kind: "sec", act: () => CalculatorService.inputToken("%") },
                { label: "÷", kind: "op", act: () => CalculatorService.inputToken("÷") },

                { label: "7", kind: "num", act: () => CalculatorService.inputToken("7") },
                { label: "8", kind: "num", act: () => CalculatorService.inputToken("8") },
                { label: "9", kind: "num", act: () => CalculatorService.inputToken("9") },
                { label: "×", kind: "op", act: () => CalculatorService.inputToken("×") },

                { label: "4", kind: "num", act: () => CalculatorService.inputToken("4") },
                { label: "5", kind: "num", act: () => CalculatorService.inputToken("5") },
                { label: "6", kind: "num", act: () => CalculatorService.inputToken("6") },
                { label: "−", kind: "op", act: () => CalculatorService.inputToken("−") },

                { label: "1", kind: "num", act: () => CalculatorService.inputToken("1") },
                { label: "2", kind: "num", act: () => CalculatorService.inputToken("2") },
                { label: "3", kind: "num", act: () => CalculatorService.inputToken("3") },
                { label: "+", kind: "op", act: () => CalculatorService.inputToken("+") },

                { label: "(", kind: "sec", act: () => CalculatorService.inputToken("(") },
                { label: "0", kind: "num", act: () => CalculatorService.inputToken("0") },
                { label: ".", kind: "num", act: () => CalculatorService.inputToken(".") },
                { label: "=", kind: "eq", act: () => CalculatorService.evaluate() }
            ]

            Rectangle {
                required property var modelData
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 10
                color: modelData.kind === "eq" ? Theme.accent
                    : (modelData.kind === "op" ? Qt.alpha(Theme.accent, 0.18) : Theme.surfaceIn(QsWindow.window))
                border.width: 1
                border.color: modelData.kind === "eq" ? Theme.accent : Theme.borderIn(QsWindow.window)

                Text {
                    anchors.centerIn: parent
                    text: parent.modelData.label
                    font.family: Theme.fontMono
                    font.pixelSize: 14
                    font.weight: Font.Bold
                    color: parent.modelData.kind === "eq" ? Theme.accentText
                        : (parent.modelData.kind === "op" ? Theme.accent : Theme.textIn(QsWindow.window))
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: parent.modelData.act()
                }
            }
        }
    }
}
