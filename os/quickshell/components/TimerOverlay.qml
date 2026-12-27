import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland

import "../services"
import "../theme"

PanelWindow {
    id: root

    readonly property bool activeOverlay: TimerService.overlayEnabled
        && (TimerService.running || TimerService.overlayPreview)

    visible: root.activeOverlay
    color: "transparent"

    WlrLayershell.namespace: "anidos-timer-overlay"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore

    anchors {
        top: TimerService.overlayCorner.startsWith("top")
        bottom: TimerService.overlayCorner.startsWith("bottom")
        left: TimerService.overlayCorner.endsWith("left")
        right: TimerService.overlayCorner.endsWith("right")
    }

    margins {
        top: TimerService.overlayCorner.startsWith("top") ? 58 : 0
        bottom: TimerService.overlayCorner.startsWith("bottom") ? 28 : 0
        left: TimerService.overlayCorner.endsWith("left") ? 28 : 0
        right: TimerService.overlayCorner.endsWith("right") ? 28 : 0
    }

    readonly property real s: TimerService.overlayScale
    readonly property color accentCol: TimerService.resolvedOverlayColor
    readonly property string timeStr: TimerService.running ? TimerService.display : "05:00"
    readonly property real prog: TimerService.running ? TimerService.progress : 0.72
    readonly property string lblStr: TimerService.running
        ? (TimerService.label !== "" ? TimerService.label : "Timer")
        : "Overlay Preview"

    implicitWidth: {
        if (TimerService.overlayStyle === "ring")
            return Math.round(176 * root.s)
        if (TimerService.overlayStyle === "digits")
            return Math.round(250 * root.s)
        return Math.round(284 * root.s)
    }

    implicitHeight: {
        if (TimerService.overlayStyle === "ring")
            return Math.round(186 * root.s)
        if (TimerService.overlayStyle === "digits")
            return Math.round(104 * root.s)
        return Math.round(92 * root.s)
    }

    Item {
        anchors.fill: parent
        scale: root.s
        transformOrigin: Item.Center

        // ── STYLE 1: COMPACT PILL OVERLAY ───────────────────────────────────
        Rectangle {
            anchors.centerIn: parent
            width: 268
            height: 78
            visible: TimerService.overlayStyle === "pill"
            radius: 22
            color: Qt.alpha("#0b0e17", TimerService.overlayOpacity)
            border.width: 1.5
            border.color: Qt.alpha(root.accentCol, 0.75)

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Rectangle {
                        width: 32
                        height: 32
                        radius: 10
                        color: Qt.alpha(root.accentCol, 0.22)

                        Text {
                            anchors.centerIn: parent
                            text: TimerService.paused ? "󰏤" : "󰔛"
                            font.family: Theme.fontMono
                            font.pixelSize: 16
                            color: root.accentCol
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        Text {
                            Layout.fillWidth: true
                            text: root.lblStr
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: "#a8b3c8"
                            elide: Text.ElideRight
                        }

                        Text {
                            text: root.timeStr
                            font.family: Theme.fontMono
                            font.pixelSize: 22
                            font.weight: Font.Bold
                            color: "#ffffff"
                        }
                    }

                    // Quick Action Buttons (Pause/Resume, +1m, Hide)
                    RowLayout {
                        spacing: 4

                        Rectangle {
                            width: 26
                            height: 26
                            radius: 13
                            visible: TimerService.running
                            color: Qt.alpha("#ffffff", 0.14)

                            Text {
                                anchors.centerIn: parent
                                text: TimerService.paused ? "󰐊" : "󰏤"
                                font.family: Theme.fontMono
                                font.pixelSize: 12
                                color: "#ffffff"
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: TimerService.toggle()
                            }
                        }

                        Rectangle {
                            width: 32
                            height: 26
                            radius: 13
                            visible: TimerService.running
                            color: Qt.alpha(root.accentCol, 0.24)

                            Text {
                                anchors.centerIn: parent
                                text: "+1m"
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                color: "#ffffff"
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: TimerService.addSeconds(60)
                            }
                        }

                        Rectangle {
                            width: 24
                            height: 24
                            radius: 12
                            color: Qt.alpha("#ffffff", 0.10)

                            Text {
                                anchors.centerIn: parent
                                text: "󰅖"
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                color: "#cbd5e1"
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    TimerService.overlayPreview = false
                                    TimerService.overlayEnabled = false
                                }
                            }
                        }
                    }
                }

                // Smooth Progress Bar
                Rectangle {
                    Layout.fillWidth: true
                    height: 5
                    radius: 2.5
                    color: Qt.alpha("#ffffff", 0.14)

                    Rectangle {
                        width: parent.width * root.prog
                        height: parent.height
                        radius: 2.5
                        color: root.accentCol
                        Behavior on width { NumberAnimation { duration: 220 } }
                    }
                }
            }
        }

        // ── STYLE 2: CIRCULAR PROGRESS RING OVERLAY ─────────────────────────
        Rectangle {
            anchors.centerIn: parent
            width: 156
            height: 164
            visible: TimerService.overlayStyle === "ring"
            radius: 26
            color: Qt.alpha("#0b0e17", TimerService.overlayOpacity)
            border.width: 1.5
            border.color: Qt.alpha(root.accentCol, 0.7)

            Canvas {
                id: ringCanvas
                anchors.centerIn: parent
                anchors.verticalCenterOffset: -6
                width: 118
                height: 118

                property real progress: root.prog
                property color ringColor: root.accentCol
                onProgressChanged: requestPaint()
                onRingColorChanged: requestPaint()

                onPaint: {
                    const ctx = getContext("2d")
                    ctx.reset()
                    const cx = width / 2
                    const cy = height / 2
                    const r = 49
                    ctx.lineWidth = 7
                    ctx.lineCap = "round"

                    ctx.beginPath()
                    ctx.arc(cx, cy, r, 0, Math.PI * 2)
                    ctx.strokeStyle = "rgba(255, 255, 255, 0.14)"
                    ctx.stroke()

                    ctx.beginPath()
                    const startAngle = -Math.PI / 2
                    const endAngle = startAngle + (Math.PI * 2 * progress)
                    ctx.arc(cx, cy, r, startAngle, endAngle)
                    ctx.strokeStyle = ringColor.toString()
                    ctx.stroke()
                }
            }

            ColumnLayout {
                anchors.centerIn: ringCanvas
                spacing: 1

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: root.timeStr
                    font.family: Theme.fontMono
                    font.pixelSize: 20
                    font.weight: Font.Bold
                    color: "#ffffff"
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: root.lblStr
                    font.family: Theme.fontFamily
                    font.pixelSize: 9
                    color: "#a8b3c8"
                }
            }

            RowLayout {
                anchors.bottom: parent.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottomMargin: 8
                spacing: 8

                Text {
                    visible: TimerService.running
                    text: TimerService.paused ? "󰐊 Resume" : "󰏤 Pause"
                    font.family: Theme.fontFamily
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    color: root.accentCol
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: TimerService.toggle()
                    }
                }

                Text {
                    text: "󰅖"
                    font.family: Theme.fontMono
                    font.pixelSize: 11
                    color: "#94a3b8"
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            TimerService.overlayPreview = false
                            TimerService.overlayEnabled = false
                        }
                    }
                }
            }
        }

        // ── STYLE 3: LARGE MINIMAL DIGITS HUD OVERLAY ───────────────────────
        Rectangle {
            anchors.centerIn: parent
            width: 232
            height: 88
            visible: TimerService.overlayStyle === "digits"
            radius: 20
            color: Qt.alpha("#07090e", TimerService.overlayOpacity * 0.85)
            border.width: 1
            border.color: Qt.alpha(root.accentCol, 0.55)

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 10
                spacing: 2

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: `󰔛 ${root.lblStr.toUpperCase()}`
                        font.family: Theme.fontFamily
                        font.pixelSize: 9
                        font.weight: Font.Bold
                        color: root.accentCol
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: "󰅖"
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                        color: "#94a3b8"
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                TimerService.overlayPreview = false
                                TimerService.overlayEnabled = false
                            }
                        }
                    }
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: root.timeStr
                    font.family: Theme.fontMono
                    font.pixelSize: 36
                    font.weight: Font.Bold
                    color: "#ffffff"
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 3
                    radius: 1.5
                    color: Qt.alpha("#ffffff", 0.14)

                    Rectangle {
                        width: parent.width * root.prog
                        height: parent.height
                        radius: 1.5
                        color: root.accentCol
                    }
                }
            }
        }
    }
}
