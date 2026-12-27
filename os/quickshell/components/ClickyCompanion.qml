// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   A T R I U M   A S S I S T A N T   I N D I C A T O R                    │
// │   minimalist architectural glass & live waveform pill (zero cartoon orb) │
// │                                                                          │
// │   Atrium OS                                                              │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Layouts

import "../theme"

Item {
    id: root

    property bool active: false
    property string stateName: "idle" // idle | wake | listening | thinking | responding | speaking | pointing
    property real audioRms: 0.0
    property real anchorX: 160
    property real anchorY: 160
    property real lookAtX: 960
    property real lookAtY: 540
    property bool hasLookTarget: false
    property string captionText: ""

    property real animTime: 0.0

    readonly property bool isThinking: stateName === "thinking"
    readonly property bool isListening: stateName === "listening" || stateName === "wake"
    readonly property bool isSpeaking: stateName === "speaking" || stateName === "responding" || stateName === "pointing"

    readonly property real centerX: x + width / 2
    readonly property real centerY: y + height / 2
    readonly property real clampedRms: Math.min(1.0, root.audioRms * 1.8)

    width: pill.implicitWidth
    height: pill.implicitHeight
    visible: active || opacity > 0.01
    opacity: active ? 1.0 : 0.0

    x: anchorX - width / 2
    y: anchorY - height / 2

    Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
    Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
    Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

    FrameAnimation {
        running: root.active
        onTriggered: root.animTime += Math.min(0.05, frameTime)
    }

    // Sleek Atrium frosted glass capsule matching Dynamic Island geometry
    Rectangle {
        id: pill
        implicitWidth: row.implicitWidth + 24
        implicitHeight: 36
        radius: 18
        color: Qt.rgba(0.05, 0.07, 0.12, 0.90)
        border.width: 1
        border.color: root.isThinking
            ? Qt.alpha("#6228df", 0.65)
            : (root.isListening ? Qt.alpha("#01d2fb", 0.72) : Qt.alpha("#0b80ea", 0.55))

        Behavior on border.color { ColorAnimation { duration: 180 } }

        // Subtle top glass sheen hairline
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            anchors.topMargin: 1
            height: 1
            radius: 0.5
            color: Qt.alpha("#ffffff", 0.14)
        }

        RowLayout {
            id: row
            anchors.centerIn: parent
            spacing: 10

            // Minimal geometric Atrium status dot / subtle ring
            Item {
                width: 12
                height: 12

                Rectangle {
                    anchors.centerIn: parent
                    width: 12
                    height: 12
                    radius: 6
                    color: "transparent"
                    border.width: 1.2
                    border.color: root.isThinking ? "#6228df" : "#01d2fb"
                    opacity: 0.35 + 0.35 * Math.sin(root.animTime * 3.2)
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: 6
                    height: 6
                    radius: 3
                    color: root.isThinking ? "#8b5cf6" : (root.isListening ? "#01d2fb" : "#0b80ea")
                }
            }

            // 5-bar ultra-clean live acoustic / thinking equalizer
            Row {
                spacing: 2.5
                Layout.alignment: Qt.AlignVCenter

                Repeater {
                    model: 5
                    delegate: Rectangle {
                        required property int index
                        width: 2.5
                        radius: 1.25
                        anchors.verticalCenter: parent.verticalCenter
                        readonly property real phase: root.animTime * (root.isThinking ? 5.2 : 7.5) + index * 0.95
                        readonly property real wave: 0.5 + 0.5 * Math.sin(phase)
                        readonly property real env: index === 2 ? 1.0 : (index === 1 || index === 3 ? 0.78 : 0.52)
                        height: root.isListening || root.isSpeaking
                            ? Math.max(4, Math.min(18, 4 + (root.clampedRms * 12 + wave * 4) * env))
                            : (root.isThinking ? (4 + wave * 9 * env) : (4 + wave * 3 * env))
                        color: index < 2 ? "#01d2fb" : (index === 2 ? "#0b80ea" : "#6228df")
                    }
                }
            }

            Text {
                visible: root.captionText !== ""
                text: root.captionText
                color: "#eef2ff"
                font.family: Theme.fontFamily
                font.pixelSize: 11
                font.weight: Font.Medium
                elide: Text.ElideRight
                Layout.maximumWidth: 160
            }
        }
    }
}
