import QtQuick
import QtQuick.Layouts
import Quickshell

import "../components"
import "../components/ui"
import "../services"
import "../theme"

AppWindowFrame {
    id: root

    title: "Calculator"
    implicitWidth: 480
    implicitHeight: 620

    contentComponent: Component {
        Item {
            id: page
            anchors.fill: parent
            focus: true

            property bool historyOverride: false
            property bool historyPrefSet: false
            readonly property bool showHistory: page.historyPrefSet
                ? page.historyOverride
                : (page.width >= 660)
            property string copyBanner: ""

            function ensureCalculatorFocus(): void {
                if (root.visible && CalculatorService.mode !== "converter")
                    page.forceActiveFocus()
            }

            Component.onCompleted: page.ensureCalculatorFocus()

            Connections {
                target: root
                function onVisibleChanged(): void { page.ensureCalculatorFocus() }
            }

            Connections {
                target: CalculatorService
                function onModeChanged(): void { page.ensureCalculatorFocus() }
            }

            TapHandler {
                onTapped: {
                    if (CalculatorService.mode !== "converter")
                        page.forceActiveFocus()
                }
            }

            function flashCopied(): void {
                CalculatorService.copyResult()
                page.copyBanner = "Copied result to clipboard"
                copyTimer.restart()
            }

            Timer {
                id: copyTimer
                interval: 1800
                onTriggered: page.copyBanner = ""
            }

            Keys.onPressed: event => {
                if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_C && CalculatorService.mode !== "converter") {
                    page.flashCopied()
                    event.accepted = true
                    return
                }
                if (CalculatorService.handleKeyEvent(event, true))
                    event.accepted = true
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 10

                // ── COMPACT TOOLBAR ─────────────────────────────────────────
                AnidCompactBar {
                    leading: [
                        Rectangle {
                            Layout.preferredHeight: 32
                            height: 32
                            radius: 16
                            color: Theme.cardIn(QsWindow.window)
                            border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                            border.color: Theme.cardBorderIn(QsWindow.window)
                            implicitWidth: modeTabs.implicitWidth + 6

                            RowLayout {
                                id: modeTabs
                                anchors.centerIn: parent
                                spacing: 2

                                Repeater {
                                    model: [
                                        { id: "standard", label: page.width < 430 ? "Std" : "Standard", icon: "󰪚" },
                                        { id: "scientific", label: page.width < 430 ? "Sci" : "Scientific", icon: "󰂓" },
                                        { id: "converter", label: page.width < 430 ? "Conv" : "Converter", icon: "󰑐" }
                                    ]

                                    Rectangle {
                                        required property var modelData
                                        Layout.preferredHeight: 26
                                        Layout.preferredWidth: mRow.implicitWidth + (page.width < 430 ? 12 : 16)
                                        radius: 13
                                        readonly property bool active: CalculatorService.mode === modelData.id
                                        color: active ? Theme.accent : (mHover.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : "transparent")
                                        Behavior on color { ColorAnimation { duration: Theme.durationFast } }

                                        Row {
                                            id: mRow
                                            anchors.centerIn: parent
                                            spacing: 5
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: parent.parent.modelData.icon
                                                font.family: Theme.fontMono
                                                font.pixelSize: 12
                                                color: parent.parent.active ? Theme.accentText : Theme.text
                                            }
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: parent.parent.modelData.label
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 11
                                                font.weight: parent.parent.active ? Font.Bold : Font.Medium
                                                color: parent.parent.active ? Theme.accentText : Theme.text
                                            }
                                        }

                                        MouseArea {
                                            id: mHover
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: CalculatorService.mode = parent.modelData.id
                                        }
                                    }
                                }
                            }
                        }
                    ]

                    PillButton {
                        visible: CalculatorService.mode === "scientific"
                        text: CalculatorService.angleUnit
                        active: CalculatorService.angleUnit === "RAD"
                        implicitHeight: 32
                        horizontalPadding: 10
                        onClicked: CalculatorService.angleUnit = (CalculatorService.angleUnit === "DEG" ? "RAD" : "DEG")
                    }

                    PillButton {
                        icon: "󰆏"
                        text: page.copyBanner !== "" ? "Copied" : ""
                        active: page.copyBanner !== ""
                        implicitHeight: 32
                        horizontalPadding: page.copyBanner !== "" ? 10 : 9
                        onClicked: page.flashCopied()
                    }

                    PillButton {
                        icon: "󰋚"
                        text: CalculatorService.history.length > 0 ? String(CalculatorService.history.length) : ""
                        active: page.showHistory
                        implicitHeight: 32
                        horizontalPadding: 10
                        onClicked: {
                            page.historyOverride = !page.showHistory
                            page.historyPrefSet = true
                        }
                    }
                }

                // ── MAIN WORKSPACE: CALCULATOR / CONVERTER + COLLAPSIBLE TAPE ─
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    readonly property bool dockHistory: page.width >= 660

                    RowLayout {
                        anchors.fill: parent
                        spacing: 12

                    // Left/Center Main Calculator Column
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 10

                        // ── DISPLAY READOUT CARD (Standard & Scientific) ────
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 116
                            visible: CalculatorService.mode !== "converter"
                            radius: Theme.radiusLarge
                            color: Theme.cardIn(QsWindow.window)
                            border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                            border.color: Theme.cardBorderIn(QsWindow.window)

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 16
                                spacing: 4

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text {
                                        visible: CalculatorService.hasMemory
                                        text: `M = ${CalculatorService.memoryValue}`
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                        color: Theme.accent
                                    }
                                    Item { Layout.fillWidth: true }
                                    Text {
                                        text: CalculatorService.livePreview !== "" && !CalculatorService.justEvaluated
                                            ? `= ${CalculatorService.livePreview}`
                                            : (CalculatorService.history.length > 0 ? `${CalculatorService.history[0].expression} =` : "")
                                        font.family: Theme.fontMono
                                        font.pixelSize: 13
                                        color: Theme.textMuted
                                        elide: Text.ElideLeft
                                    }
                                }

                                Item { Layout.fillHeight: true }

                                Text {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignRight
                                    text: CalculatorService.displayValue
                                    font.family: Theme.fontMono
                                    font.pixelSize: CalculatorService.displayValue.length > 20 ? 22
                                        : (CalculatorService.displayValue.length > 14 ? 28
                                        : (CalculatorService.displayValue.length > 10 ? 34 : 42))
                                    font.weight: Font.Bold
                                    fontSizeMode: Text.HorizontalFit
                                    minimumPixelSize: 18
                                    color: CalculatorService.displayValue === "Error" ? Theme.red : Theme.text
                                    elide: Text.ElideLeft
                                }
                            }
                        }

                        // ── MEMORY ROW (MC, MR, M+, M-, ( , )) ──────────────
                        RowLayout {
                            Layout.fillWidth: true
                            visible: CalculatorService.mode !== "converter"
                            spacing: 8

                            Repeater {
                                model: [
                                    { label: "MC", act: () => CalculatorService.memoryClear() },
                                    { label: "MR", act: () => CalculatorService.memoryRecall() },
                                    { label: "M+", act: () => CalculatorService.memoryAdd(1) },
                                    { label: "M−", act: () => CalculatorService.memoryAdd(-1) },
                                    { label: "(", act: () => CalculatorService.inputToken("(") },
                                    { label: ")", act: () => CalculatorService.inputToken(")") }
                                ]

                                Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 34
                                    radius: 10
                                    color: memMouse.containsMouse ? Qt.alpha(Theme.accent, 0.16) : Theme.cardIn(QsWindow.window)

                                    Text {
                                        anchors.centerIn: parent
                                        text: parent.modelData.label
                                        font.family: Theme.fontMono
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                        color: Theme.textMuted
                                    }

                                    MouseArea {
                                        id: memMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: parent.modelData.act()
                                    }
                                }
                            }
                        }

                        // ── SCIENTIFIC EXTRA KEYS GRID ──────────────────────
                        GridLayout {
                            Layout.fillWidth: true
                            visible: CalculatorService.mode === "scientific"
                            columns: 6
                            rowSpacing: 8
                            columnSpacing: 8

                            Repeater {
                                model: [
                                    { label: "sin", fn: "sin" },
                                    { label: "cos", fn: "cos" },
                                    { label: "tan", fn: "tan" },
                                    { label: "log", fn: "log" },
                                    { label: "ln", fn: "ln" },
                                    { label: "√", fn: "√" },
                                    { label: "asin", fn: "asin" },
                                    { label: "acos", fn: "acos" },
                                    { label: "atan", fn: "atan" },
                                    { label: "x²", tok: "^2" },
                                    { label: "xʸ", tok: "^" },
                                    { label: "x!", tok: "!" },
                                    { label: "π", tok: "π" },
                                    { label: "e", tok: "e" },
                                    { label: "|x|", fn: "abs" },
                                    { label: "1/x", tok: "^(-1)" },
                                    { label: "10ˣ", tok: "10^(" },
                                    { label: "eˣ", tok: "e^(" }
                                ]

                                Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 40
                                    radius: 10
                                    color: sciHover.containsMouse ? Qt.alpha(Theme.accent, 0.22) : Theme.cardIn(QsWindow.window)

                                    Text {
                                        anchors.centerIn: parent
                                        text: parent.modelData.label
                                        font.family: Theme.fontMono
                                        font.pixelSize: 12
                                        font.weight: Font.Bold
                                        color: Theme.accent
                                    }

                                    MouseArea {
                                        id: sciHover
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (parent.modelData.fn)
                                                CalculatorService.inputFunction(parent.modelData.fn)
                                            else
                                                CalculatorService.inputToken(parent.modelData.tok)
                                        }
                                    }
                                }
                            }
                        }

                        // ── MAIN NUMPAD & OPERATORS (4x5) ───────────────────
                        GridLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            visible: CalculatorService.mode !== "converter"
                            columns: 4
                            rowSpacing: 8
                            columnSpacing: 8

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

                                    { label: "±", kind: "sec", act: () => CalculatorService.toggleSign() },
                                    { label: "0", kind: "num", act: () => CalculatorService.inputToken("0") },
                                    { label: ".", kind: "num", act: () => CalculatorService.inputToken(".") },
                                    { label: "=", kind: "eq", act: () => CalculatorService.evaluate() }
                                ]

                                Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: 14
                                    color: {
                                        if (modelData.kind === "eq")
                                            return keyArea.pressed ? Qt.darker(Theme.accent, 1.15) : Theme.accent
                                        if (modelData.kind === "op")
                                            return keyArea.containsMouse ? Qt.alpha(Theme.accent, 0.28) : Qt.alpha(Theme.accent, 0.16)
                                        if (modelData.kind === "danger")
                                            return keyArea.containsMouse ? Qt.alpha(Theme.red, 0.25) : Qt.alpha(Theme.red, 0.14)
                                        return keyArea.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                                    }

                                    Text {
                                        anchors.centerIn: parent
                                        text: parent.modelData.label
                                        font.family: Theme.fontMono
                                        font.pixelSize: 20
                                        font.weight: Font.Bold
                                        color: {
                                            if (parent.modelData.kind === "eq") return Theme.accentText
                                            if (parent.modelData.kind === "op") return Theme.accent
                                            if (parent.modelData.kind === "danger") return Theme.red
                                            return Theme.text
                                        }
                                    }

                                    MouseArea {
                                        id: keyArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: parent.modelData.act()
                                    }
                                }
                            }
                        }

                        // ── UNIT CONVERTER VIEW ─────────────────────────────
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            visible: CalculatorService.mode === "converter"
                            spacing: 12

                            // Category selector strip
                            Flow {
                                Layout.fillWidth: true
                                spacing: 6

                                Repeater {
                                    model: ["Length", "Weight", "Temperature", "Data", "Speed", "Time"]

                                    Rectangle {
                                        required property string modelData
                                        implicitWidth: Math.max(82, cTxt.implicitWidth + 24)
                                        height: 34
                                        radius: 17
                                        readonly property bool active: CalculatorService.convCategory === modelData
                                        color: active ? Theme.accent : Theme.cardIn(QsWindow.window)

                                        Text {
                                            id: cTxt
                                            anchors.centerIn: parent
                                            text: parent.modelData
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 12
                                            font.weight: parent.active ? Font.Bold : Font.Medium
                                            color: parent.active ? Theme.accentText : Theme.text
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                CalculatorService.convCategory = parent.modelData
                                                CalculatorService.convFromIdx = 0
                                                CalculatorService.convToIdx = 1
                                            }
                                        }
                                    }
                                }
                            }

                            // From Unit Card
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: fromCardCol.implicitHeight + 28
                                radius: Theme.radiusLarge
                                color: Theme.cardIn(QsWindow.window)
                                border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                                border.color: Theme.cardBorderIn(QsWindow.window)

                                ColumnLayout {
                                    id: fromCardCol
                                    anchors.fill: parent
                                    anchors.margins: 14
                                    spacing: 8

                                    Text {
                                        text: "FROM"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                        color: Theme.textMuted
                                    }

                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        Repeater {
                                            model: CalculatorService.converterUnits[CalculatorService.convCategory] || []

                                            Rectangle {
                                                required property var modelData
                                                required property int index
                                                height: 26
                                                radius: 13
                                                implicitWidth: uFromTxt.implicitWidth + 18
                                                readonly property bool selected: CalculatorService.convFromIdx === index
                                                color: selected ? Theme.accent : Theme.cardElevatedIn(QsWindow.window)

                                                Text {
                                                    id: uFromTxt
                                                    anchors.centerIn: parent
                                                    text: parent.modelData.name
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 11
                                                    font.weight: parent.selected ? Font.Bold : Font.Normal
                                                    color: parent.selected ? Theme.accentText : Theme.text
                                                }

                                                MouseArea {
                                                    anchors.fill: parent
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: CalculatorService.convFromIdx = parent.index
                                                }
                                            }
                                        }
                                    }

                                    TextInput {
                                        id: convFromInput
                                        Layout.fillWidth: true
                                        text: CalculatorService.convInput
                                        font.family: Theme.fontMono
                                        font.pixelSize: 24
                                        font.weight: Font.Bold
                                        color: Theme.text
                                        onTextEdited: CalculatorService.convInput = text
                                    }
                                }
                            }

                            // To Unit Card
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: toCardCol.implicitHeight + 28
                                radius: Theme.radiusLarge
                                color: Qt.tint(Theme.cardIn(QsWindow.window), Qt.alpha(Theme.accent, 0.08))
                                border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                                border.color: Qt.alpha(Theme.accent, 0.25)

                                ColumnLayout {
                                    id: toCardCol
                                    anchors.fill: parent
                                    anchors.margins: 14
                                    spacing: 8

                                    Text {
                                        text: "TO (CONVERTED RESULT)"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                        color: Theme.accent
                                    }

                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        Repeater {
                                            model: CalculatorService.converterUnits[CalculatorService.convCategory] || []

                                            Rectangle {
                                                required property var modelData
                                                required property int index
                                                height: 26
                                                radius: 13
                                                implicitWidth: uToTxt.implicitWidth + 18
                                                readonly property bool selected: CalculatorService.convToIdx === index
                                                color: selected ? Theme.accent : Theme.cardElevatedIn(QsWindow.window)

                                                Text {
                                                    id: uToTxt
                                                    anchors.centerIn: parent
                                                    text: parent.modelData.name
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 11
                                                    font.weight: parent.selected ? Font.Bold : Font.Normal
                                                    color: parent.selected ? Theme.accentText : Theme.text
                                                }

                                                MouseArea {
                                                    anchors.fill: parent
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: CalculatorService.convToIdx = parent.index
                                                }
                                            }
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: CalculatorService.convOutput
                                        font.family: Theme.fontMono
                                        font.pixelSize: 28
                                        font.weight: Font.Bold
                                        color: Theme.accent
                                    }
                                }
                            }

                            Item { Layout.fillHeight: true }
                        }
                    }

                    // Right Sidebar: Calculation History Tape (docked when wide, overlay sheet when narrow)
                    Rectangle {
                        id: tapeCard
                        Layout.preferredWidth: Math.min(248, Math.max(196, page.width * 0.30))
                        Layout.fillHeight: true
                        visible: page.showHistory && parent.parent.dockHistory
                        radius: Theme.radiusLarge
                        color: Theme.cardIn(QsWindow.window)
                        border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 8

                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: "HISTORY TAPE"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    color: Theme.textMuted
                                }
                                Item { Layout.fillWidth: true }
                                Text {
                                    visible: CalculatorService.history.length > 0
                                    text: "Clear"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    color: Theme.red

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: CalculatorService.clearHistory()
                                    }
                                }
                            }

                            ListView {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                spacing: 6
                                model: CalculatorService.history

                                delegate: Rectangle {
                                    required property var modelData
                                    width: ListView.view.width
                                    implicitHeight: histCol.implicitHeight + 16
                                    radius: 10
                                    color: histMouse.containsMouse ? Qt.alpha(Theme.accent, 0.14) : Theme.cardElevatedIn(QsWindow.window)

                                    ColumnLayout {
                                        id: histCol
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        spacing: 2

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text {
                                                text: modelData.time || ""
                                                font.family: Theme.fontMono
                                                font.pixelSize: 9
                                                color: Theme.textMuted
                                            }
                                            Item { Layout.fillWidth: true }
                                            Text {
                                                text: `${modelData.expression} =`
                                                font.family: Theme.fontMono
                                                font.pixelSize: 11
                                                color: Theme.textMuted
                                                elide: Text.ElideLeft
                                            }
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            horizontalAlignment: Text.AlignRight
                                            text: modelData.result
                                            font.family: Theme.fontMono
                                            font.pixelSize: 15
                                            font.weight: Font.Bold
                                            color: Theme.text
                                        }
                                    }

                                    MouseArea {
                                        id: histMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            CalculatorService.expression = modelData.result
                                            CalculatorService.displayValue = modelData.result
                                            CalculatorService.justEvaluated = true
                                        }
                                    }
                                }

                                Text {
                                    anchors.centerIn: parent
                                    visible: CalculatorService.history.length === 0
                                    text: "No calculations yet"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: Theme.textMuted
                                }
                            }
                        }
                    }
                } // RowLayout inside workspace Item

                // Narrow-mode overlay History Drawer
                Rectangle {
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.right: parent.right
                    width: Math.min(parent.width * 0.78, 250)
                    visible: page.showHistory && !parent.dockHistory
                    z: 10
                    radius: Theme.radiusLarge
                    color: Theme.cardElevatedIn(QsWindow.window)
                    border.width: 1
                    border.color: Theme.cardBorderIn(QsWindow.window)

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: "HISTORY TAPE"
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: Theme.textMuted
                            }
                            Item { Layout.fillWidth: true }
                            Text {
                                visible: CalculatorService.history.length > 0
                                text: "Clear"
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                                color: Theme.red
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: CalculatorService.clearHistory()
                                }
                            }
                            Text {
                                text: "✕"
                                font.pixelSize: 12
                                color: Theme.textMuted
                                Layout.leftMargin: 6
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        page.historyOverride = false
                                        page.historyPrefSet = true
                                    }
                                }
                            }
                        }

                        ListView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            spacing: 6
                            model: CalculatorService.history

                            delegate: Rectangle {
                                required property var modelData
                                width: ListView.view.width
                                implicitHeight: histOvCol.implicitHeight + 16
                                radius: 10
                                color: histOvMouse.containsMouse ? Qt.alpha(Theme.accent, 0.16) : Theme.cardIn(QsWindow.window)

                                ColumnLayout {
                                    id: histOvCol
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    spacing: 2
                                    Text {
                                        Layout.fillWidth: true
                                        text: `${modelData.expression} =`
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        color: Theme.textMuted
                                        elide: Text.ElideLeft
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        horizontalAlignment: Text.AlignRight
                                        text: modelData.result
                                        font.family: Theme.fontMono
                                        font.pixelSize: 15
                                        font.weight: Font.Bold
                                        color: Theme.text
                                    }
                                }

                                MouseArea {
                                    id: histOvMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        CalculatorService.expression = modelData.result
                                        CalculatorService.displayValue = modelData.result
                                        CalculatorService.justEvaluated = true
                                        page.historyOverride = false
                                        page.historyPrefSet = true
                                    }
                                }
                            }

                            Text {
                                anchors.centerIn: parent
                                visible: CalculatorService.history.length === 0
                                text: "No calculations yet"
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                color: Theme.textMuted
                            }
                        }
                    }
                }
            } // workspace Item
            }
        }
    }
}
