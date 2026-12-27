// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   A N N O T A T E   S C R E E N   O V E R L A Y                          │
// │   real-time canvas annotation, presentation tools and AI visual markers  │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Layouts
import Quickshell

import "../theme"
import "../services"

PanelWindow {
    id: root

    property bool active: false
    visible: active

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    color: "transparent"

    property color drawColor: "#00e5ff" // Electric Cyan
    property real lineWidth: 3.5
    property var strokes: []
    property var currentStroke: []

    function clear(): void {
        root.strokes = []
        root.currentStroke = []
        canvas.requestPaint()
    }

    function close(): void {
        root.active = false
        root.clear()
    }

    // Top Floating Toolbar
    Rectangle {
        id: toolbar
        anchors.top: parent.top
        anchors.topMargin: 24
        anchors.horizontalCenter: parent.horizontalCenter
        implicitWidth: toolbarLayout.implicitWidth + 24
        implicitHeight: 44
        radius: 22
        color: Qt.rgba(0.1, 0.12, 0.16, 0.95)
        border.color: Theme.border
        border.width: 1
        clip: true

        RowLayout {
            id: toolbarLayout
            anchors.centerIn: parent
            spacing: 8

            Text {
                text: "󰽉"
                font.family: Theme.fontFamily
                font.pixelSize: 16
                color: Theme.accent
            }

            Text {
                text: "Annotate"
                font.family: Theme.fontFamily
                font.pixelSize: 12
                font.weight: Font.DemiBold
                color: Theme.text
            }

            Rectangle { width: 1; height: 18; color: Theme.border }

            // Colors
            Repeater {
                model: ["#00e5ff", "#ed8796", "#a6da95", "#eed49f", "#ffffff"]
                delegate: Rectangle {
                    required property string modelData
                    width: 20
                    height: 20
                    radius: 10
                    color: modelData
                    border.color: root.drawColor === modelData ? "#ffffff" : "transparent"
                    border.width: 2

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.drawColor = parent.modelData
                    }
                }
            }

            Rectangle { width: 1; height: 18; color: Theme.border }

            // Clear Button
            Rectangle {
                width: 28
                height: 28
                radius: 14
                color: clearMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.15) : "transparent"
                Text {
                    anchors.centerIn: parent
                    text: "󰃢"
                    font.family: Theme.fontFamily
                    font.pixelSize: 14
                    color: Theme.text
                }
                MouseArea {
                    id: clearMouse
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.clear()
                }
            }

            // Close Button
            Rectangle {
                width: 28
                height: 28
                radius: 14
                color: closeMouse.containsMouse ? Qt.rgba(1, 0.3, 0.3, 0.3) : "transparent"
                Text {
                    anchors.centerIn: parent
                    text: "✕"
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    color: closeMouse.containsMouse ? "#ff6b6b" : Theme.textMuted
                }
                MouseArea {
                    id: closeMouse
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.close()
                }
            }
        }
    }

    // Interactive Drawing Canvas
    Canvas {
        id: canvas
        anchors.fill: parent

        onPaint: {
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)

            for (const stroke of root.strokes) {
                if (stroke.points.length < 2) continue
                ctx.strokeStyle = stroke.color
                ctx.lineWidth = stroke.width
                ctx.lineCap = "round"
                ctx.lineJoin = "round"
                ctx.beginPath()
                ctx.moveTo(stroke.points[0].x, stroke.points[0].y)
                for (let i = 1; i < stroke.points.length; i++) {
                    ctx.lineTo(stroke.points[i].x, stroke.points[i].y)
                }
                ctx.stroke()
            }

            if (root.currentStroke.length >= 2) {
                ctx.strokeStyle = root.drawColor
                ctx.lineWidth = root.lineWidth
                ctx.lineCap = "round"
                ctx.lineJoin = "round"
                ctx.beginPath()
                ctx.moveTo(root.currentStroke[0].x, root.currentStroke[0].y)
                for (let i = 1; i < root.currentStroke.length; i++) {
                    ctx.lineTo(root.currentStroke[i].x, root.currentStroke[i].y)
                }
                ctx.stroke()
            }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.CrossCursor

            onPressed: mouse => {
                root.currentStroke = [{ x: mouse.x, y: mouse.y }]
            }

            onPositionChanged: mouse => {
                if (pressed) {
                    root.currentStroke.push({ x: mouse.x, y: mouse.y })
                    canvas.requestPaint()
                }
            }

            onReleased: {
                if (root.currentStroke.length >= 2) {
                    root.strokes.push({
                        color: root.drawColor,
                        width: root.lineWidth,
                        points: root.currentStroke
                    })
                }
                root.currentStroke = []
                canvas.requestPaint()
            }
        }
    }
}
