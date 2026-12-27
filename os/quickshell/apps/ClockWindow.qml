import QtQuick
import QtQuick.Layouts
import QtQuick.Dialogs
import Quickshell

import "../components"
import "../components/ui"
import "../services"
import "../theme"

AppWindowFrame {
    id: root

    title: "Clock"
    implicitWidth: 740
    implicitHeight: 540

    contentComponent: Component {
        Item {
            id: page
            anchors.fill: parent
            focus: true

            property string customTimerInput: "05:00"
            property string customTimerLabel: "Focus Session"
            property bool showOverlayCustomizer: false
            property bool showWorldPicker: false
            property bool showAlarmBuilder: false

            // New Alarm Builder state
            property int newAlarmHour: 8
            property int newAlarmMin: 0
            property string newAlarmLabel: "Morning Routine"
            property var newAlarmDays: [1, 2, 3, 4, 5]
            property int newAlarmSnooze: 5
            property string newAlarmTask: "math"
            property string newAlarmDiff: "medium"
            property string newAlarmSound: "/usr/share/sounds/freedesktop/stereo/alarm-clock-elapsed.oga"

            FileDialog {
                id: ringtonePicker
                title: "Choose Custom Alarm Ringtone"
                nameFilters: ["Audio Files (*.mp3 *.ogg *.oga *.wav *.flac *.m4a)", "All Files (*)"]
                onAccepted: {
                    const p = selectedFile.toString().replace(/^file:\/\//, "")
                    ClockService.addCustomSound(p)
                    page.newAlarmSound = p
                }
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 10

                // ── COMPACT 4-TAB BAR ───────────────────────────────────────
                AnidCompactBar {
                    leading: [
                        Rectangle {
                            height: 32
                            radius: 16
                            color: Theme.cardIn(QsWindow.window)
                            border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                            border.color: Theme.cardBorderIn(QsWindow.window)
                            implicitWidth: tabsRow.implicitWidth + 6

                            RowLayout {
                                id: tabsRow
                                anchors.centerIn: parent
                                spacing: 2

                                Repeater {
                                    model: [
                                        { id: "timers", label: page.width < 520 ? "Timers" : "Timers", icon: "󰔛" },
                                        { id: "world", label: page.width < 520 ? "World" : "World Clock", icon: "󰖟" },
                                        { id: "stopwatch", label: page.width < 520 ? "Stopw." : "Stopwatch", icon: "󱎫" },
                                        { id: "alarms", label: "Alarms", icon: "󰀠" }
                                    ]

                                    Rectangle {
                                        required property var modelData
                                        height: 26
                                        radius: 13
                                        implicitWidth: tRow.implicitWidth + (page.width < 520 ? 14 : 18)
                                        readonly property bool active: ClockService.activeTab === modelData.id
                                        color: active ? Theme.accent : (tHover.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : "transparent")
                                        Behavior on color { ColorAnimation { duration: Theme.durationFast } }

                                        RowLayout {
                                            id: tRow
                                            anchors.centerIn: parent
                                            spacing: 5
                                            Text {
                                                text: parent.parent.modelData.icon
                                                font.family: Theme.fontMono
                                                font.pixelSize: 12
                                                color: parent.parent.active ? Theme.accentText : Theme.text
                                            }
                                            Text {
                                                text: parent.parent.modelData.label
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 11
                                                font.weight: parent.parent.active ? Font.Bold : Font.Medium
                                                color: parent.parent.active ? Theme.accentText : Theme.text
                                            }
                                        }

                                        MouseArea {
                                            id: tHover
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: ClockService.activeTab = parent.modelData.id
                                        }
                                    }
                                }
                            }
                        }
                    ]

                    PillButton {
                        visible: ClockService.activeTab === "world" && page.width < 720
                        icon: "󰐕"
                        text: "City"
                        active: page.showWorldPicker
                        implicitHeight: 32
                        onClicked: page.showWorldPicker = !page.showWorldPicker
                    }

                    PillButton {
                        visible: ClockService.activeTab === "alarms" && page.width < 760
                        icon: "󰐕"
                        text: "New Alarm"
                        active: page.showAlarmBuilder
                        implicitHeight: 32
                        onClicked: page.showAlarmBuilder = !page.showAlarmBuilder
                    }
                }

                // ═════════════════════════════════════════════════════════════
                // TAB 1: TIMERS + COLLAPSIBLE OVERLAY CUSTOMIZER
                // ═════════════════════════════════════════════════════════════
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: ClockService.activeTab === "timers"

                    readonly property bool dockOverlay: page.width >= 760

                    RowLayout {
                        anchors.fill: parent
                        spacing: 12

                    // Left/Main: Countdown Ring + Presets + Custom Start
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: Theme.radiusLarge
                        color: Theme.cardIn(QsWindow.window)
                        border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 16
                            spacing: 12

                            // Header inside Timer Card: single clean Overlay switch + Customize button
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                Text {
                                    Layout.fillWidth: true
                                    text: TimerService.running ? `RUNNING · ${TimerService.label || "Timer"}` : "COUNTDOWN TIMER"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    color: Theme.textMuted
                                    elide: Text.ElideRight
                                }

                                Text {
                                    text: "Overlay"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                    color: Theme.textMuted
                                }

                                ToggleSwitch {
                                    checked: TimerService.overlayEnabled
                                    onToggled: {
                                        TimerService.overlayEnabled = !TimerService.overlayEnabled
                                        if (TimerService.overlayEnabled && !TimerService.running)
                                            TimerService.overlayPreview = true
                                        else if (!TimerService.overlayEnabled)
                                            TimerService.overlayPreview = false
                                    }
                                }

                                PillButton {
                                    icon: "󰒓"
                                    text: "Customize"
                                    active: page.showOverlayCustomizer
                                    implicitHeight: 28
                                    horizontalPadding: 10
                                    onClicked: page.showOverlayCustomizer = !page.showOverlayCustomizer
                                }
                            }

                            // Center Responsive Ring + Readout
                            Item {
                                id: ringStage
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                readonly property int ringDim: Math.max(132, Math.min(204, Math.round(Math.min(width * 0.48, height * 0.90))))

                                Canvas {
                                    id: timerRingCanvas
                                    anchors.centerIn: parent
                                    width: ringStage.ringDim
                                    height: ringStage.ringDim

                                    property real prog: TimerService.running ? TimerService.progress : 1.0
                                    property color rCol: TimerService.resolvedOverlayColor
                                    onWidthChanged: requestPaint()
                                    onProgChanged: requestPaint()
                                    onRColChanged: requestPaint()

                                    onPaint: {
                                        const ctx = getContext("2d")
                                        ctx.reset()
                                        const cx = width / 2
                                        const cy = height / 2
                                        const r = Math.max(24, width / 2 - 12)
                                        ctx.lineWidth = 9
                                        ctx.lineCap = "round"

                                        ctx.beginPath()
                                        ctx.arc(cx, cy, r, 0, Math.PI * 2)
                                        ctx.strokeStyle = "rgba(148, 163, 184, 0.22)"
                                        ctx.stroke()

                                        ctx.beginPath()
                                        const sAngle = -Math.PI / 2
                                        ctx.arc(cx, cy, r, sAngle, sAngle + Math.PI * 2 * prog)
                                        ctx.strokeStyle = rCol.toString()
                                        ctx.stroke()
                                    }
                                }

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    width: ringStage.ringDim - 28
                                    spacing: 2

                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        Layout.fillWidth: true
                                        horizontalAlignment: Text.AlignHCenter
                                        elide: Text.ElideRight
                                        text: TimerService.running
                                            ? (TimerService.label !== "" ? TimerService.label : "Running Timer")
                                            : page.customTimerLabel
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                        color: Theme.textMuted
                                    }

                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: TimerService.running ? TimerService.display : page.customTimerInput
                                        font.family: Theme.fontMono
                                        font.pixelSize: Math.max(26, Math.round(ringStage.ringDim * 0.20))
                                        font.weight: Font.Bold
                                        color: Theme.text
                                    }

                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        visible: TimerService.running
                                        text: TimerService.paused ? "PAUSED" : "COUNTING DOWN"
                                        font.family: Theme.fontMono
                                        font.pixelSize: 9
                                        font.weight: Font.Bold
                                        color: Theme.accent
                                    }
                                }
                            }

                            // Preset Duration Chips
                            Flow {
                                Layout.fillWidth: true
                                spacing: 6

                                Repeater {
                                    model: [
                                        { label: "1 min", str: "01:00", ms: 60000 },
                                        { label: "3 min", str: "03:00", ms: 180000 },
                                        { label: "5 min", str: "05:00", ms: 300000 },
                                        { label: "10 min", str: "10:00", ms: 600000 },
                                        { label: "15 min", str: "15:00", ms: 900000 },
                                        { label: "25m Focus", str: "25:00", ms: 1500000 },
                                        { label: "45 min", str: "45:00", ms: 2700000 },
                                        { label: "1 hour", str: "1:00:00", ms: 3600000 }
                                    ]

                                    Rectangle {
                                        required property var modelData
                                        height: 28
                                        radius: 14
                                        implicitWidth: pChipTxt.implicitWidth + 18
                                        color: page.customTimerInput === modelData.str ? Qt.alpha(Theme.accent, 0.22) : Theme.cardElevatedIn(QsWindow.window)

                                        Text {
                                            id: pChipTxt
                                            anchors.centerIn: parent
                                            text: parent.modelData.label
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                            color: Theme.text
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                page.customTimerInput = parent.modelData.str
                                                TimerService.start(parent.modelData.ms, page.customTimerLabel)
                                            }
                                        }
                                    }
                                }
                            }

                            // Custom Duration & Label Input Row + Controls (auto-wraps smoothly on narrow tiles)
                            Flow {
                                Layout.fillWidth: true
                                spacing: 8

                                Rectangle {
                                    width: 96
                                    height: 34
                                    radius: 10
                                    color: durInput.activeFocus ? Qt.tint(Theme.cardElevatedIn(QsWindow.window), Qt.alpha(Theme.accent, 0.12)) : Theme.cardElevatedIn(QsWindow.window)

                                    TextInput {
                                        id: durInput
                                        anchors.fill: parent
                                        anchors.margins: 6
                                        horizontalAlignment: TextInput.AlignHCenter
                                        verticalAlignment: TextInput.AlignVCenter
                                        text: page.customTimerInput
                                        font.family: Theme.fontMono
                                        font.pixelSize: 13
                                        font.weight: Font.Bold
                                        color: Theme.text
                                        onTextEdited: page.customTimerInput = text
                                    }
                                }

                                Rectangle {
                                    width: Math.max(120, parent.width - 230)
                                    height: 34
                                    radius: 10
                                    color: lblInput.activeFocus ? Qt.tint(Theme.cardElevatedIn(QsWindow.window), Qt.alpha(Theme.accent, 0.12)) : Theme.cardElevatedIn(QsWindow.window)

                                    TextInput {
                                        id: lblInput
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 10
                                        verticalAlignment: TextInput.AlignVCenter
                                        text: page.customTimerLabel
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        color: Theme.text
                                        onTextEdited: page.customTimerLabel = text
                                    }
                                }

                                PillButton {
                                    visible: !TimerService.running
                                    icon: "󰐊"
                                    text: "Start"
                                    active: true
                                    implicitHeight: 34
                                    onClicked: {
                                        const ms = TimerService.parse(page.customTimerInput)
                                        if (ms > 0)
                                            TimerService.start(ms, page.customTimerLabel)
                                    }
                                }

                                PillButton {
                                    visible: TimerService.running
                                    icon: TimerService.paused ? "󰐊" : "󰏤"
                                    text: TimerService.paused ? "Resume" : "Pause"
                                    active: true
                                    implicitHeight: 34
                                    onClicked: TimerService.toggle()
                                }

                                PillButton {
                                    visible: TimerService.running
                                    icon: "󰐕"
                                    text: "+1m"
                                    implicitHeight: 34
                                    onClicked: TimerService.addSeconds(60)
                                }

                                PillButton {
                                    visible: TimerService.running
                                    icon: "󰅖"
                                    text: "Cancel"
                                    implicitHeight: 34
                                    onClicked: TimerService.cancel()
                                }
                            }
                        }
                    }

                    // Collapsible Always-On-Top Overlay Customizer (docked side-by-side when wide >= 760)
                    Rectangle {
                        id: overlayDrawerCard
                        Layout.preferredWidth: 320
                        Layout.fillHeight: true
                        visible: page.showOverlayCustomizer && parent.parent.dockOverlay
                        radius: Theme.radiusLarge
                        color: Theme.cardIn(QsWindow.window)
                        border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        Flickable {
                            anchors.fill: parent
                            anchors.margins: 14
                            clip: true
                            contentWidth: width
                            contentHeight: ovCol.implicitHeight
                            boundsBehavior: Flickable.StopAtBounds

                        ColumnLayout {
                            id: ovCol
                            width: parent.width
                            spacing: 12

                            RowLayout {
                                Layout.fillWidth: true
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    Text {
                                        text: "OVERLAY CUSTOMIZER"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        font.weight: Font.Bold
                                        color: Theme.accent
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: "Floats cleanly over fullscreen apps"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        wrapMode: Text.WordWrap
                                        color: Theme.textMuted
                                    }
                                }

                                Text {
                                    text: "✕"
                                    font.pixelSize: 12
                                    color: Theme.textMuted
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: page.showOverlayCustomizer = false
                                    }
                                }
                            }

                            Text {
                                text: "STYLE"
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: Theme.textMuted
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 6

                                Repeater {
                                    model: [
                                        { id: "pill", label: "Compact Pill", icon: "󰔛" },
                                        { id: "ring", label: "Ring", icon: "󰪥" },
                                        { id: "digits", label: "Large Digits", icon: "󰎠" }
                                    ]

                                    Rectangle {
                                        required property var modelData
                                        height: 32
                                        radius: 10
                                        implicitWidth: ovStRow.implicitWidth + 18
                                        readonly property bool active: TimerService.overlayStyle === modelData.id
                                        color: active ? Theme.accent : Theme.cardElevatedIn(QsWindow.window)

                                        RowLayout {
                                            id: ovStRow
                                            anchors.centerIn: parent
                                            spacing: 5
                                            Text {
                                                text: parent.parent.modelData.icon
                                                font.family: Theme.fontMono
                                                font.pixelSize: 12
                                                color: parent.parent.active ? Theme.accentText : Theme.text
                                            }
                                            Text {
                                                text: parent.parent.modelData.label
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 11
                                                font.weight: parent.parent.active ? Font.Bold : Font.Medium
                                                color: parent.parent.active ? Theme.accentText : Theme.text
                                            }
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                TimerService.overlayStyle = parent.modelData.id
                                                TimerService.overlayEnabled = true
                                                if (!TimerService.running)
                                                    TimerService.overlayPreview = true
                                            }
                                        }
                                    }
                                }
                            }

                            Text {
                                text: "SCREEN POSITION"
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: Theme.textMuted
                            }

                            GridLayout {
                                Layout.fillWidth: true
                                columns: 2
                                rowSpacing: 6
                                columnSpacing: 6

                                Repeater {
                                    model: [
                                        { id: "top-left", label: "↖ Top Left" },
                                        { id: "top-right", label: "↗ Top Right" },
                                        { id: "bottom-left", label: "↙ Bottom Left" },
                                        { id: "bottom-right", label: "↘ Bottom Right" }
                                    ]

                                    Rectangle {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        height: 30
                                        radius: 9
                                        readonly property bool active: TimerService.overlayCorner === modelData.id
                                        color: active ? Qt.alpha(Theme.accent, 0.22) : Theme.cardElevatedIn(QsWindow.window)

                                        Text {
                                            anchors.centerIn: parent
                                            text: parent.modelData.label
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            font.weight: parent.active ? Font.Bold : Font.Medium
                                            color: parent.active ? Theme.accent : Theme.text
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: TimerService.overlayCorner = parent.modelData.id
                                        }
                                    }
                                }
                            }

                            Text {
                                text: "SCALE"
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: Theme.textMuted
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 6
                                Repeater {
                                    model: [
                                        { label: "85%", val: 0.85 },
                                        { label: "100%", val: 1.0 },
                                        { label: "120%", val: 1.2 },
                                        { label: "140%", val: 1.4 }
                                    ]
                                    Rectangle {
                                        required property var modelData
                                        width: 56
                                        height: 26
                                        radius: 8
                                        readonly property bool active: Math.abs(TimerService.overlayScale - modelData.val) < 0.05
                                        color: active ? Theme.accent : Theme.cardElevatedIn(QsWindow.window)

                                        Text {
                                            anchors.centerIn: parent
                                            text: parent.modelData.label
                                            font.family: Theme.fontMono
                                            font.pixelSize: 11
                                            font.weight: Font.Bold
                                            color: parent.active ? Theme.accentText : Theme.text
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: TimerService.overlayScale = parent.modelData.val
                                        }
                                    }
                                }
                            }

                            Text {
                                text: "BACKGROUND OPACITY"
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: Theme.textMuted
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 6
                                Repeater {
                                    model: [
                                        { label: "50%", val: 0.50 },
                                        { label: "70%", val: 0.70 },
                                        { label: "88%", val: 0.88 },
                                        { label: "100%", val: 1.0 }
                                    ]
                                    Rectangle {
                                        required property var modelData
                                        width: 56
                                        height: 26
                                        radius: 8
                                        readonly property bool active: Math.abs(TimerService.overlayOpacity - modelData.val) < 0.05
                                        color: active ? Theme.accent : Theme.cardElevatedIn(QsWindow.window)

                                        Text {
                                            anchors.centerIn: parent
                                            text: parent.modelData.label
                                            font.family: Theme.fontMono
                                            font.pixelSize: 11
                                            font.weight: Font.Bold
                                            color: parent.active ? Theme.accentText : Theme.text
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: TimerService.overlayOpacity = parent.modelData.val
                                        }
                                    }
                                }
                            }

                            Text {
                                text: "ACCENT COLOR"
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: Theme.textMuted
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 8
                                Repeater {
                                    model: [
                                        { id: "theme", color: Theme.accent },
                                        { id: "#38bdf8", color: "#38bdf8" },
                                        { id: "#22c55e", color: "#22c55e" },
                                        { id: "#f59e0b", color: "#f59e0b" },
                                        { id: "#ec4899", color: "#ec4899" },
                                        { id: "#a855f7", color: "#a855f7" }
                                    ]
                                    Rectangle {
                                        required property var modelData
                                        width: 26
                                        height: 26
                                        radius: 13
                                        color: modelData.color
                                        border.width: TimerService.overlayAccent === modelData.id ? 2 : 0
                                        border.color: "#ffffff"
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: TimerService.overlayAccent = parent.modelData.id
                                        }
                                    }
                                }
                            }
                        }
                        }
                    }
                } // RowLayout inside Timers Item

                // Narrow-mode overlay Customizer sheet
                Rectangle {
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.right: parent.right
                    width: Math.min(parent.width * 0.88, 320)
                    visible: page.showOverlayCustomizer && !parent.dockOverlay
                    z: 10
                    radius: Theme.radiusLarge
                    color: Theme.isLightIn(QsWindow.window) ? Qt.rgba(0.97, 0.98, 1.0, 0.94) : Qt.rgba(0.10, 0.12, 0.17, 0.94)
                    border.width: 1
                    border.color: Theme.cardBorderIn(QsWindow.window)

                    Flickable {
                        anchors.fill: parent
                        anchors.margins: 14
                        clip: true
                        contentWidth: width
                        contentHeight: ovNarrowCol.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds

                        ColumnLayout {
                            id: ovNarrowCol
                            width: parent.width
                            spacing: 10

                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: "OVERLAY CUSTOMIZER"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    color: Theme.accent
                                }
                                Item { Layout.fillWidth: true }
                                Text {
                                    text: "✕"
                                    font.pixelSize: 12
                                    color: Theme.textMuted
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: page.showOverlayCustomizer = false
                                    }
                                }
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 6
                                Repeater {
                                    model: [
                                        { id: "pill", label: "Compact Pill" },
                                        { id: "ring", label: "Ring" },
                                        { id: "digits", label: "Large Digits" }
                                    ]
                                    Rectangle {
                                        required property var modelData
                                        height: 30
                                        radius: 10
                                        implicitWidth: nsTxt.implicitWidth + 16
                                        readonly property bool active: TimerService.overlayStyle === modelData.id
                                        color: active ? Theme.accent : Theme.cardIn(QsWindow.window)
                                        Text {
                                            id: nsTxt
                                            anchors.centerIn: parent
                                            text: parent.modelData.label
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            color: parent.active ? Theme.accentText : Theme.text
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                TimerService.overlayStyle = parent.modelData.id
                                                TimerService.overlayEnabled = true
                                                if (!TimerService.running) TimerService.overlayPreview = true
                                            }
                                        }
                                    }
                                }
                            }

                            GridLayout {
                                Layout.fillWidth: true
                                columns: 2
                                rowSpacing: 6
                                columnSpacing: 6
                                Repeater {
                                    model: [
                                        { id: "top-left", label: "↖ Top Left" },
                                        { id: "top-right", label: "↗ Top Right" },
                                        { id: "bottom-left", label: "↙ Bottom Left" },
                                        { id: "bottom-right", label: "↘ Bottom Right" }
                                    ]
                                    Rectangle {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        height: 28
                                        radius: 8
                                        readonly property bool active: TimerService.overlayCorner === modelData.id
                                        color: active ? Qt.alpha(Theme.accent, 0.22) : Theme.cardIn(QsWindow.window)
                                        Text {
                                            anchors.centerIn: parent
                                            text: parent.modelData.label
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            color: parent.active ? Theme.accent : Theme.text
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: TimerService.overlayCorner = parent.modelData.id
                                        }
                                    }
                                }
                            }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 6
                                Repeater {
                                    model: [
                                        { label: "85%", val: 0.85 },
                                        { label: "100%", val: 1.0 },
                                        { label: "120%", val: 1.2 },
                                        { label: "140%", val: 1.4 }
                                    ]
                                    Rectangle {
                                        required property var modelData
                                        width: 52
                                        height: 26
                                        radius: 8
                                        readonly property bool active: Math.abs(TimerService.overlayScale - modelData.val) < 0.05
                                        color: active ? Theme.accent : Theme.cardIn(QsWindow.window)
                                        Text {
                                            anchors.centerIn: parent
                                            text: parent.modelData.label
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            color: parent.active ? Theme.accentText : Theme.text
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: TimerService.overlayScale = parent.modelData.val
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            } // Timers Item

                // ═════════════════════════════════════════════════════════════
                // TAB 2: WORLD CLOCKS
                // ═════════════════════════════════════════════════════════════
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: ClockService.activeTab === "world"
                    spacing: 14

                    // World Clocks Grid
                    GridView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        cellWidth: 270
                        cellHeight: 168
                        model: ClockService.worldClocksComputed

                        delegate: Item {
                            id: wcDelegate
                            required property var modelData
                            width: 258
                            height: 156

                            Rectangle {
                                anchors.fill: parent
                                radius: 18
                                color: Theme.cardIn(QsWindow.window)
                                border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                                border.color: Theme.cardBorderIn(QsWindow.window)

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: 16
                                    spacing: 12

                                    // Left: City, Offset, Digital Time
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 3

                                        RowLayout {
                                            spacing: 5
                                            Text {
                                                text: wcDelegate.modelData.isDay ? "󰖨" : "󰖔"
                                                font.family: Theme.fontMono
                                                font.pixelSize: 13
                                                color: wcDelegate.modelData.isDay ? "#f59e0b" : "#60a5fa"
                                            }
                                            Text {
                                                text: wcDelegate.modelData.diffLabel
                                                font.family: Theme.fontMono
                                                font.pixelSize: 9
                                                font.weight: Font.Bold
                                                color: Theme.textMuted
                                            }
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            text: wcDelegate.modelData.city
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 17
                                            font.weight: Font.Bold
                                            color: Theme.text
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            text: wcDelegate.modelData.country
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 11
                                            color: Theme.textMuted
                                            elide: Text.ElideRight
                                        }

                                        Item { Layout.fillHeight: true }

                                        RowLayout {
                                            spacing: 4
                                            Text {
                                                text: wcDelegate.modelData.time24
                                                font.family: Theme.fontMono
                                                font.pixelSize: 28
                                                font.weight: Font.Bold
                                                color: Theme.text
                                            }
                                            Text {
                                                Layout.alignment: Qt.AlignBottom
                                                Layout.bottomMargin: 4
                                                text: `:${wcDelegate.modelData.seconds}`
                                                font.family: Theme.fontMono
                                                font.pixelSize: 13
                                                color: Theme.accent
                                            }
                                        }
                                    }

                                    // Right: Analog Clock Dial + Remove Button
                                    ColumnLayout {
                                        spacing: 6

                                        Rectangle {
                                            Layout.alignment: Qt.AlignRight
                                            width: 20
                                            height: 20
                                            radius: 10
                                            color: "transparent"

                                            Text {
                                                anchors.centerIn: parent
                                                text: "󰅖"
                                                font.family: Theme.fontMono
                                                font.pixelSize: 11
                                                color: Theme.textMuted
                                            }

                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: ClockService.removeWorldCity(wcDelegate.modelData.city)
                                            }
                                        }

                                        Canvas {
                                            width: 72
                                            height: 72
                                            property int hr: wcDelegate.modelData.hour
                                            property int min: wcDelegate.modelData.minute
                                            property int sec: wcDelegate.modelData.second
                                            onHrChanged: requestPaint()
                                            onMinChanged: requestPaint()
                                            onSecChanged: requestPaint()

                                            onPaint: {
                                                const ctx = getContext("2d")
                                                ctx.reset()
                                                const cx = width / 2
                                                const cy = height / 2
                                                const r = 32

                                                ctx.beginPath()
                                                ctx.arc(cx, cy, r, 0, Math.PI * 2)
                                                ctx.strokeStyle = "rgba(148, 163, 184, 0.35)"
                                                ctx.lineWidth = 2
                                                ctx.stroke()

                                                // Hour hand
                                                const hAngle = (((hr % 12) + min / 60) * 30 - 90) * Math.PI / 180
                                                ctx.beginPath()
                                                ctx.moveTo(cx, cy)
                                                ctx.lineTo(cx + Math.cos(hAngle) * 17, cy + Math.sin(hAngle) * 17)
                                                ctx.strokeStyle = "#94a3b8"
                                                ctx.lineWidth = 3
                                                ctx.lineCap = "round"
                                                ctx.stroke()

                                                // Minute hand
                                                const mAngle = ((min + sec / 60) * 6 - 90) * Math.PI / 180
                                                ctx.beginPath()
                                                ctx.moveTo(cx, cy)
                                                ctx.lineTo(cx + Math.cos(mAngle) * 24, cy + Math.sin(mAngle) * 24)
                                                ctx.strokeStyle = "#cbd5e1"
                                                ctx.lineWidth = 2
                                                ctx.stroke()

                                                // Second hand
                                                const sAngle = (sec * 6 - 90) * Math.PI / 180
                                                ctx.beginPath()
                                                ctx.moveTo(cx, cy)
                                                ctx.lineTo(cx + Math.cos(sAngle) * 27, cy + Math.sin(sAngle) * 27)
                                                ctx.strokeStyle = "#38bdf8"
                                                ctx.lineWidth = 1.5
                                                ctx.stroke()
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Right Sidebar: Add World Cities
                    Rectangle {
                        Layout.preferredWidth: Math.min(230, Math.max(190, page.width * 0.25))
                        Layout.fillHeight: true
                        visible: page.width >= 720 || page.showWorldPicker
                        radius: Theme.radiusLarge
                        color: Theme.cardIn(QsWindow.window)
                        border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 14
                            spacing: 10

                            Text {
                                text: "ADD WORLD CITY"
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                color: Theme.textMuted
                            }

                            ListView {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                spacing: 6
                                model: ClockService.worldCatalog

                                delegate: Rectangle {
                                    required property var modelData
                                    width: ListView.view.width
                                    height: 38
                                    radius: 10
                                    readonly property bool pinned: ClockService.pinnedWorldCities.includes(modelData.city)
                                    color: pinned ? Qt.alpha(Theme.accent, 0.16) : Theme.cardElevatedIn(QsWindow.window)

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 10

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 0
                                            Text {
                                                text: modelData.city
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.DemiBold
                                                color: Theme.text
                                            }
                                            Text {
                                                text: modelData.country
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 9
                                                color: Theme.textMuted
                                            }
                                        }

                                        Text {
                                            text: parent.parent.pinned ? "✓ Added" : "+ Add"
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            font.weight: Font.Bold
                                            color: parent.parent.pinned ? Theme.accent : Theme.textMuted
                                        }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (parent.pinned)
                                                ClockService.removeWorldCity(parent.modelData.city)
                                            else
                                                ClockService.addWorldCity(parent.modelData.city)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ═════════════════════════════════════════════════════════════
                // TAB 3: STOPWATCH
                // ═════════════════════════════════════════════════════════════
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: ClockService.activeTab === "stopwatch"
                    spacing: 14

                    // Left: Big Stopwatch Readout & Controls
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: Theme.radiusLarge
                        color: Theme.cardIn(QsWindow.window)
                        border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 20
                            spacing: 16

                            Text {
                                text: "PRECISION MILLISECOND STOPWATCH"
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: Theme.textMuted
                            }

                            Item { Layout.fillHeight: true }

                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: ClockService.swDisplay
                                font.family: Theme.fontMono
                                font.pixelSize: 68
                                font.weight: Font.Bold
                                color: ClockService.swRunning ? Theme.accent : Theme.text
                            }

                            RowLayout {
                                Layout.alignment: Qt.AlignHCenter
                                spacing: 14

                                PillButton {
                                    icon: ClockService.swRunning ? "󰏤" : "󰐊"
                                    text: ClockService.swRunning ? "Stop" : (ClockService.swElapsedMs > 0 ? "Resume" : "Start")
                                    active: true
                                    implicitWidth: 136
                                    implicitHeight: 42
                                    onClicked: ClockService.toggleStopwatch()
                                }

                                PillButton {
                                    icon: "󰈻"
                                    text: "Lap"
                                    enabled: ClockService.swElapsedMs > 0
                                    implicitWidth: 110
                                    implicitHeight: 42
                                    onClicked: ClockService.lapStopwatch()
                                }

                                PillButton {
                                    icon: "󰑐"
                                    text: "Reset"
                                    enabled: ClockService.swElapsedMs > 0
                                    implicitWidth: 110
                                    implicitHeight: 42
                                    onClicked: ClockService.resetStopwatch()
                                }
                            }

                            Item { Layout.fillHeight: true }
                        }
                    }

                    // Right: Lap Splits Table
                    Rectangle {
                        Layout.preferredWidth: Math.min(340, Math.max(220, page.width * 0.35))
                        Layout.fillHeight: true
                        visible: ClockService.swLaps.length > 0 || page.width >= 720
                        radius: Theme.radiusLarge
                        color: Theme.cardIn(QsWindow.window)
                        border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 16
                            spacing: 10

                            Text {
                                text: `LAP SPLITS (${ClockService.swLaps.length})`
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                color: Theme.textMuted
                            }

                            ListView {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                spacing: 6
                                model: ClockService.swLaps

                                delegate: Rectangle {
                                    required property var modelData
                                    width: ListView.view.width
                                    height: 40
                                    radius: 10
                                    color: modelData.fastest ? Qt.alpha(Theme.green, 0.14)
                                        : (modelData.slowest ? Qt.alpha(Theme.red, 0.14) : Theme.cardElevatedIn(QsWindow.window))

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 12

                                        Text {
                                            text: `Lap ${modelData.lap}`
                                            font.family: Theme.fontMono
                                            font.pixelSize: 12
                                            font.weight: Font.Bold
                                            color: modelData.fastest ? Theme.green
                                                : (modelData.slowest ? Theme.red : Theme.text)
                                        }

                                        Text {
                                            visible: modelData.fastest || modelData.slowest
                                            text: modelData.fastest ? "FASTEST" : "SLOWEST"
                                            font.family: Theme.fontMono
                                            font.pixelSize: 9
                                            font.weight: Font.Bold
                                            color: modelData.fastest ? Theme.green : Theme.red
                                        }

                                        Item { Layout.fillWidth: true }

                                        Text {
                                            text: `+${modelData.splitText}`
                                            font.family: Theme.fontMono
                                            font.pixelSize: 12
                                            color: Theme.textMuted
                                        }

                                        Text {
                                            Layout.preferredWidth: 85
                                            horizontalAlignment: Text.AlignRight
                                            text: modelData.totalText
                                            font.family: Theme.fontMono
                                            font.pixelSize: 13
                                            font.weight: Font.Bold
                                            color: Theme.text
                                        }
                                    }
                                }

                                Text {
                                    anchors.centerIn: parent
                                    visible: ClockService.swLaps.length === 0
                                    text: "Press Lap while running to record split times"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                    color: Theme.textMuted
                                }
                            }
                        }
                    }
                }

                // ═════════════════════════════════════════════════════════════
                // TAB 4: CUSTOM ALARMS (WITH CUSTOM TASK TO SNOOZE / DISMISS)
                // ═════════════════════════════════════════════════════════════
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: ClockService.activeTab === "alarms"
                    spacing: 14

                    // Left: Existing Alarms List
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: Theme.radiusLarge
                        color: Theme.cardIn(QsWindow.window)
                        border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 16
                            spacing: 10

                            Text {
                                text: "CONFIGURED ALARMS"
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                color: Theme.textMuted
                            }

                            ListView {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                spacing: 10
                                model: ClockService.alarms

                                delegate: Rectangle {
                                    id: alarmCard
                                    required property var modelData
                                    width: ListView.view.width
                                    implicitHeight: 98
                                    radius: 16
                                    color: modelData.enabled ? Qt.tint(Theme.cardElevatedIn(QsWindow.window), Qt.alpha(Theme.accent, 0.08)) : Theme.cardElevatedIn(QsWindow.window)

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 14

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 4

                                            RowLayout {
                                                spacing: 10
                                                Text {
                                                    text: ClockService.formatAlarmTime(alarmCard.modelData.hour, alarmCard.modelData.minute)
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 28
                                                    font.weight: Font.Bold
                                                    color: alarmCard.modelData.enabled ? Theme.text : Theme.textMuted
                                                }
                                                Text {
                                                    text: alarmCard.modelData.label
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 14
                                                    font.weight: Font.Bold
                                                    color: Theme.text
                                                }
                                            }

                                            RowLayout {
                                                spacing: 8

                                                // Custom Snooze Task Badge
                                                Rectangle {
                                                    height: 22
                                                    radius: 11
                                                    implicitWidth: tBadgeTxt.implicitWidth + 14
                                                    color: alarmCard.modelData.taskType !== "none"
                                                        ? Qt.alpha(Theme.accent, 0.16)
                                                        : Theme.cardElevatedIn(QsWindow.window)

                                                    Text {
                                                        id: tBadgeTxt
                                                        anchors.centerIn: parent
                                                        text: `${ClockService.taskLabel(alarmCard.modelData.taskType)} (${alarmCard.modelData.taskDifficulty})`
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 10
                                                        font.weight: Font.Bold
                                                        color: alarmCard.modelData.taskType !== "none" ? Theme.accent : Theme.textMuted
                                                    }
                                                }

                                                Text {
                                                    text: `Snooze: ${alarmCard.modelData.snoozeMinutes}m`
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 10
                                                    color: Theme.textMuted
                                                }
                                            }
                                        }

                                        // Test Alarm & Challenge Now Button
                                        PillButton {
                                            icon: "󰀠"
                                            text: "Test Task"
                                            implicitHeight: 30
                                            onClicked: ClockService.triggerAlarm(alarmCard.modelData)
                                        }

                                        ToggleSwitch {
                                            checked: alarmCard.modelData.enabled
                                            onToggled: ClockService.toggleAlarm(alarmCard.modelData.id)
                                        }

                                        PillButton {
                                            icon: "󰩺"
                                            text: ""
                                            implicitWidth: 32
                                            implicitHeight: 30
                                            onClicked: ClockService.deleteAlarm(alarmCard.modelData.id)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Right: Create Custom Alarm + Task to Snooze Builder
                    Rectangle {
                        Layout.preferredWidth: Math.min(380, Math.max(290, page.width * 0.37))
                        Layout.fillHeight: true
                        visible: page.width >= 760 || page.showAlarmBuilder
                        radius: Theme.radiusLarge
                        color: Theme.cardIn(QsWindow.window)
                        border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        Flickable {
                            anchors.fill: parent
                            anchors.margins: 16
                            clip: true
                            contentWidth: width
                            contentHeight: alarmBuilderCol.implicitHeight + 12

                            ColumnLayout {
                                id: alarmBuilderCol
                                width: parent.width
                                spacing: 12

                            Text {
                                text: "NEW ALARM + CUSTOM SNOOZE TASK"
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                color: Theme.accent
                            }

                            // Time Picker Row (Hour : Minute)
                            RowLayout {
                                Layout.alignment: Qt.AlignHCenter
                                spacing: 10

                                // Hour stepper
                                RowLayout {
                                    spacing: 4
                                    PillButton {
                                        text: "−"
                                        implicitWidth: 30
                                        implicitHeight: 34
                                        onClicked: page.newAlarmHour = (page.newAlarmHour + 23) % 24
                                    }
                                    Rectangle {
                                        width: 64
                                        height: 44
                                        radius: 12
                                        color: Theme.cardElevatedIn(QsWindow.window)
                                        border.width: 1
                                        border.color: Theme.cardBorderIn(QsWindow.window)
                                        Text {
                                            anchors.centerIn: parent
                                            text: String(page.newAlarmHour).padStart(2, "0")
                                            font.family: Theme.fontMono
                                            font.pixelSize: 22
                                            font.weight: Font.Bold
                                            color: Theme.text
                                        }
                                    }
                                    PillButton {
                                        text: "+"
                                        implicitWidth: 30
                                        implicitHeight: 34
                                        onClicked: page.newAlarmHour = (page.newAlarmHour + 1) % 24
                                    }
                                }

                                Text {
                                    text: ":"
                                    font.family: Theme.fontMono
                                    font.pixelSize: 24
                                    font.weight: Font.Bold
                                    color: Theme.text
                                }

                                // Minute stepper
                                RowLayout {
                                    spacing: 4
                                    PillButton {
                                        text: "−"
                                        implicitWidth: 30
                                        implicitHeight: 34
                                        onClicked: page.newAlarmMin = (page.newAlarmMin + 55) % 60
                                    }
                                    Rectangle {
                                        width: 64
                                        height: 44
                                        radius: 12
                                        color: Theme.cardElevatedIn(QsWindow.window)
                                        border.width: 1
                                        border.color: Theme.cardBorderIn(QsWindow.window)
                                        Text {
                                            anchors.centerIn: parent
                                            text: String(page.newAlarmMin).padStart(2, "0")
                                            font.family: Theme.fontMono
                                            font.pixelSize: 22
                                            font.weight: Font.Bold
                                            color: Theme.text
                                        }
                                    }
                                    PillButton {
                                        text: "+"
                                        implicitWidth: 30
                                        implicitHeight: 34
                                        onClicked: page.newAlarmMin = (page.newAlarmMin + 5) % 60
                                    }
                                }
                            }

                            // Alarm Label Input
                            Rectangle {
                                Layout.fillWidth: true
                                height: 36
                                radius: 12
                                color: newAlarmLblInput.activeFocus ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                                border.width: 1
                                border.color: newAlarmLblInput.activeFocus ? Theme.accent : Theme.cardBorderIn(QsWindow.window)

                                TextInput {
                                    id: newAlarmLblInput
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    verticalAlignment: TextInput.AlignVCenter
                                    text: page.newAlarmLabel
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    color: Theme.text
                                    onTextEdited: page.newAlarmLabel = text
                                }
                            }

                            // Custom Task Required to Snooze / Dismiss
                            Text {
                                text: "TASK REQUIRED TO SNOOZE / DISMISS"
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: Theme.textMuted
                            }

                            GridLayout {
                                Layout.fillWidth: true
                                columns: 2
                                rowSpacing: 8
                                columnSpacing: 8

                                Repeater {
                                    model: [
                                        { id: "math", label: "🧮 Math Problem", desc: "Solve arithmetic" },
                                        { id: "typing", label: "⌨ Typing Phrase", desc: "Type focus sentence" },
                                        { id: "memory", label: "🧩 Memory Grid", desc: "Recall 3x3 pattern" },
                                        { id: "none", label: "󰒲 Standard", desc: "No task needed" }
                                    ]

                                    Rectangle {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        height: 48
                                        radius: 12
                                        readonly property bool active: page.newAlarmTask === modelData.id
                                        color: active ? Qt.alpha(Theme.accent, 0.22) : Theme.cardElevatedIn(QsWindow.window)
                                        border.width: 1
                                        border.color: active ? Theme.accent : Theme.cardBorderIn(QsWindow.window)

                                        ColumnLayout {
                                            anchors.centerIn: parent
                                            spacing: 1
                                            Text {
                                                Layout.alignment: Qt.AlignHCenter
                                                text: parent.parent.modelData.label
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 12
                                                font.weight: Font.Bold
                                                color: parent.parent.active ? Theme.accent : Theme.text
                                            }
                                            Text {
                                                Layout.alignment: Qt.AlignHCenter
                                                text: parent.parent.modelData.desc
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 9
                                                color: Theme.textMuted
                                            }
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: page.newAlarmTask = parent.modelData.id
                                        }
                                    }
                                }
                            }

                            // Task Difficulty selector
                            RowLayout {
                                Layout.fillWidth: true
                                visible: page.newAlarmTask !== "none"
                                spacing: 8

                                Text {
                                    text: "DIFFICULTY"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    color: Theme.textMuted
                                }

                                Item { Layout.fillWidth: true }

                                Repeater {
                                    model: ["easy", "medium", "hard"]

                                    Rectangle {
                                        required property string modelData
                                        width: 68
                                        height: 26
                                        radius: 8
                                        readonly property bool active: page.newAlarmDiff === modelData
                                        color: active ? Theme.accent : Theme.cardElevatedIn(QsWindow.window)
                                        border.width: active ? 0 : 1
                                        border.color: Theme.cardBorderIn(QsWindow.window)

                                        Text {
                                            anchors.centerIn: parent
                                            text: parent.modelData.toUpperCase()
                                            font.family: Theme.fontMono
                                            font.pixelSize: 10
                                            font.weight: Font.Bold
                                            color: parent.active ? Theme.accentText : Theme.text
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: page.newAlarmDiff = parent.modelData
                                        }
                                    }
                                }
                            }

                            Item { Layout.fillHeight: true }

                            // Ringtone Picker + Custom Audio File + Preview
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 6

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text {
                                        text: "RINGTONE"
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                        color: Theme.textMuted
                                    }
                                    Item { Layout.fillWidth: true }
                                    PillButton {
                                        text: "Add Audio…"
                                        icon: "󰎇"
                                        implicitHeight: 24
                                        onClicked: ringtonePicker.open()
                                    }
                                    PillButton {
                                        text: "Preview"
                                        icon: "󰐊"
                                        implicitHeight: 24
                                        onClicked: ClockService.previewSound(page.newAlarmSound)
                                    }
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Repeater {
                                        model: ClockService.allSounds()
                                        delegate: Rectangle {
                                            required property var modelData
                                            readonly property bool picked: page.newAlarmSound === modelData.path
                                            height: 26
                                            implicitWidth: sndLbl.implicitWidth + 16
                                            radius: 13
                                            color: picked ? Theme.accent : Theme.cardElevatedIn(QsWindow.window)
                                            Text {
                                                id: sndLbl
                                                anchors.centerIn: parent
                                                text: modelData.label
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 11
                                                color: picked ? Theme.accentText : Theme.text
                                            }
                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: page.newAlarmSound = modelData.path
                                            }
                                        }
                                    }
                                }
                            }

                            PillButton {
                                Layout.fillWidth: true
                                icon: "󰐕"
                                text: "Add Custom Alarm"
                                active: true
                                implicitHeight: 40
                                onClicked: {
                                    ClockService.addAlarm(
                                        page.newAlarmHour,
                                        page.newAlarmMin,
                                        page.newAlarmLabel,
                                        page.newAlarmDays,
                                        page.newAlarmSnooze,
                                        page.newAlarmTask,
                                        page.newAlarmDiff,
                                        page.newAlarmSound
                                    )
                                }
                            }
                            }
                        }
                    }
                }
            }
        }
    }
}
