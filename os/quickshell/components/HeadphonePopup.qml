// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   H E A D P H O N E   P O P U P                                          │
// │   animated proximity / lid-open & connection card for earbuds/headphones │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland

import "../theme"
import "../services"

PanelWindow {
    id: root

    signal openBudslinkRequested()

    property bool showing: BudslinkService.popupVisible
    visible: showing || card.opacity > 0.01

    anchors {
        left: true
        right: true
        top: true
        bottom: true
    }

    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "anidos-headphone-popup"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    mask: Region {
        item: root.showing ? card : emptyMask
    }

    Item {
        id: emptyMask
        width: 0
        height: 0
    }

    // Floating animation phase
    property real floatPhase: 0
    NumberAnimation on floatPhase {
        running: root.visible
        loops: Animation.Infinite
        from: 0
        to: Math.PI * 2
        duration: 3200
    }

    Rectangle {
        id: card
        width: 310
        height: 368
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.showing ? 96 : 48

        radius: 26
        color: Theme.surface
        border.width: 1
        border.color: Qt.alpha(Theme.text, 0.14)

        opacity: root.showing ? 1.0 : 0.0
        scale: root.showing ? 1.0 : 0.88
        transformOrigin: Item.Bottom

        Behavior on opacity {
            NumberAnimation { duration: 260; easing.type: Easing.OutCubic }
        }
        Behavior on scale {
            NumberAnimation { duration: 340; easing.type: Easing.OutBack; easing.overshoot: 1.15 }
        }
        Behavior on anchors.bottomMargin {
            NumberAnimation { duration: 340; easing.type: Easing.OutBack; easing.overshoot: 1.05 }
        }

        // Subtle inner top highlight
        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            radius: parent.radius - 1
            color: "transparent"
            border.width: 1
            border.color: Qt.alpha("#ffffff", 0.07)
        }

        // Close button (top-right)
        Rectangle {
            id: closeBtn
            width: 28
            height: 28
            radius: 14
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: 12
            anchors.rightMargin: 12
            color: closeMouse.containsMouse ? Qt.alpha(Theme.text, 0.12) : "transparent"
            z: 10

            Text {
                anchors.centerIn: parent
                text: "✕"
                font.family: Theme.fontFamily
                font.pixelSize: 14
                font.weight: Font.DemiBold
                color: Theme.textMuted
            }

            MouseArea {
                id: closeMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: BudslinkService.dismissPopup()
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.topMargin: 24
            anchors.bottomMargin: 20
            anchors.leftMargin: 22
            anchors.rightMargin: 22
            spacing: 10

            // 1. Device Title
            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: BudslinkService.popupDeviceName || BudslinkService.deviceName || "Wireless Headphones"
                font.family: Theme.fontFamily
                font.pixelSize: 20
                font.weight: Font.DemiBold
                color: Theme.text
                elide: Text.ElideRight
            }

            // 2. Center 3D-styled Headphone / AirPods Graphic with floating motion
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 158

                Canvas {
                    id: illustrationCanvas
                    width: 168
                    height: 154
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: Math.sin(root.floatPhase) * 4.5

                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.reset()
                        ctx.save()

                        var w = width
                        var h = height
                        var cx = w / 2
                        var cy = h / 2

                        // Soft ambient glow behind the headphones
                        var glow = ctx.createRadialGradient(cx, cy, 10, cx, cy, 72)
                        glow.addColorStop(0, "rgba(120, 160, 255, 0.16)")
                        glow.addColorStop(1, "rgba(120, 160, 255, 0.0)")
                        ctx.fillStyle = glow
                        ctx.beginPath()
                        ctx.arc(cx, cy, 72, 0, Math.PI * 2)
                        ctx.fill()

                        // Draw studio headphones illustration (matching reference card)
                        // Outer headband arch
                        ctx.lineWidth = 14
                        ctx.lineCap = "round"
                        var bandGrad = ctx.createLinearGradient(cx - 52, cy - 60, cx + 52, cy)
                        bandGrad.addColorStop(0, "#3a3d45")
                        bandGrad.addColorStop(0.5, "#555965")
                        bandGrad.addColorStop(1, "#2a2d34")
                        ctx.strokeStyle = bandGrad
                        ctx.beginPath()
                        ctx.arc(cx, cy + 2, 50, Math.PI * 1.08, Math.PI * 1.92, false)
                        ctx.stroke()

                        // Warm inner headband cushion arch
                        ctx.lineWidth = 6
                        var innerGrad = ctx.createLinearGradient(cx - 42, cy - 50, cx + 42, cy - 50)
                        innerGrad.addColorStop(0, "#d8c3a5")
                        innerGrad.addColorStop(0.5, "#f3e3cb")
                        innerGrad.addColorStop(1, "#c7b193")
                        ctx.strokeStyle = innerGrad
                        ctx.beginPath()
                        ctx.arc(cx, cy + 4, 44, Math.PI * 1.13, Math.PI * 1.87, false)
                        ctx.stroke()

                        // Left yoke stem
                        ctx.lineWidth = 4.5
                        ctx.strokeStyle = "#3a3d45"
                        ctx.beginPath()
                        ctx.moveTo(cx - 48, cy - 10)
                        ctx.lineTo(cx - 43, cy + 16)
                        ctx.stroke()

                        // Right yoke stem
                        ctx.beginPath()
                        ctx.moveTo(cx + 48, cy - 10)
                        ctx.lineTo(cx + 43, cy + 16)
                        ctx.stroke()

                        // Gold metallic trim rings on headband hinges
                        ctx.fillStyle = "#d4af37"
                        ctx.fillRect(cx - 54, cy - 11, 11, 4.5)
                        ctx.fillRect(cx + 43, cy - 11, 11, 4.5)

                        // Left ear cup (using scale + arc for QML Context2D)
                        ctx.save()
                        ctx.translate(cx - 34, cy + 24)
                        ctx.rotate(-0.22)
                        ctx.scale(0.72, 1.0)
                        var cupGradL = ctx.createLinearGradient(-30, -30, 30, 30)
                        cupGradL.addColorStop(0, "#4e535e")
                        cupGradL.addColorStop(0.6, "#2c2f37")
                        cupGradL.addColorStop(1, "#1c1e24")
                        ctx.fillStyle = cupGradL
                        ctx.beginPath()
                        ctx.arc(0, 0, 30, 0, Math.PI * 2)
                        ctx.fill()

                        // Left ear cushion
                        var cushGradL = ctx.createLinearGradient(-15, -26, 25, 26)
                        cushGradL.addColorStop(0, "#2f323b")
                        cushGradL.addColorStop(1, "#15171c")
                        ctx.fillStyle = cushGradL
                        ctx.beginPath()
                        ctx.arc(9, 0, 25, 0, Math.PI * 2)
                        ctx.fill()

                        // Inner acoustic mesh
                        ctx.fillStyle = "#0e1014"
                        ctx.beginPath()
                        ctx.arc(13, 0, 14, 0, Math.PI * 2)
                        ctx.fill()
                        ctx.restore()

                        // Right ear cup (foreground angled)
                        ctx.save()
                        ctx.translate(cx + 30, cy + 24)
                        ctx.rotate(0.20)
                        ctx.scale(0.76, 1.0)

                        // Back cushion rim of right cup
                        ctx.fillStyle = "#191b20"
                        ctx.beginPath()
                        ctx.arc(-7, 0, 30, 0, Math.PI * 2)
                        ctx.fill()

                        // Outer shell of right cup
                        var cupGradR = ctx.createLinearGradient(-32, -32, 32, 32)
                        cupGradR.addColorStop(0, "#575c68")
                        cupGradR.addColorStop(0.5, "#32363f")
                        cupGradR.addColorStop(1, "#1d1f25")
                        ctx.fillStyle = cupGradR
                        ctx.beginPath()
                        ctx.arc(3, 0, 31, 0, Math.PI * 2)
                        ctx.fill()

                        // Gold accent ring & emblem on right ear cup
                        ctx.strokeStyle = "#d4af37"
                        ctx.lineWidth = 2.0
                        ctx.beginPath()
                        ctx.arc(6, 0, 21, 0, Math.PI * 2)
                        ctx.stroke()

                        ctx.strokeStyle = "#d4af37"
                        ctx.lineWidth = 2.6
                        ctx.beginPath()
                        ctx.arc(6, 2, 5.5, 0, Math.PI * 2)
                        ctx.stroke()
                        ctx.fillStyle = "#d4af37"
                        ctx.fillRect(0.0, -11, 2.8, 13)
                        ctx.restore()

                        ctx.restore()
                    }
                }
            }

            // 3. Battery Indicator Pill + Percentage
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4

                // Battery icon with green fill and charging bolt
                Item {
                    Layout.alignment: Qt.AlignHCenter
                    width: 34
                    height: 17

                    Rectangle {
                        id: batBody
                        width: 30
                        height: 16
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        radius: 4
                        color: "transparent"
                        border.width: 1.5
                        border.color: Qt.alpha(Theme.text, 0.55)

                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            anchors.margins: 2.5
                            radius: 2
                            readonly property int pct: BudslinkService.primaryBattery >= 0 ? BudslinkService.primaryBattery : 100
                            width: Math.max(4, (parent.width - 5) * (pct / 100.0))
                            color: pct > 20 ? "#38d46a" : Theme.red
                        }

                        Text {
                            visible: BudslinkService.anyCharging
                            anchors.centerIn: parent
                            text: "⚡"
                            font.pixelSize: 10
                            color: "#ffffff"
                        }
                    }

                    Rectangle {
                        width: 3
                        height: 7
                        radius: 1.5
                        anchors.left: batBody.right
                        anchors.leftMargin: 1
                        anchors.verticalCenter: batBody.verticalCenter
                        color: Qt.alpha(Theme.text, 0.55)
                    }
                }

                // Primary Battery Percentage Text
                Text {
                    Layout.alignment: Qt.AlignHCenter
                    text: BudslinkService.primaryBattery >= 0 ? `${BudslinkService.primaryBattery}%` : (BudslinkService.isConnected ? "Connected" : "Ready to Connect")
                    font.family: Theme.fontFamily
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                    color: Theme.text
                }

                // Detailed L / R / Case breakdown when available
                Text {
                    visible: BudslinkService.batteryLeft >= 0 || BudslinkService.batteryRight >= 0 || BudslinkService.batteryCase >= 0
                    Layout.alignment: Qt.AlignHCenter
                    text: {
                        let parts = []
                        if (BudslinkService.batteryLeft >= 0)
                            parts.push(`L ${BudslinkService.batteryLeft}%${BudslinkService.leftCharging ? "⚡" : ""}`)
                        if (BudslinkService.batteryRight >= 0)
                            parts.push(`R ${BudslinkService.batteryRight}%${BudslinkService.rightCharging ? "⚡" : ""}`)
                        if (BudslinkService.batteryCase >= 0)
                            parts.push(`Case ${BudslinkService.batteryCase}%${BudslinkService.caseCharging ? "⚡" : ""}`)
                        return parts.join("  ·  ")
                    }
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    color: Theme.textMuted
                }
            }

            Item { Layout.fillHeight: true }

            // 4. Bottom Action Button ("Connect" or "Open BudsLink")
            Rectangle {
                id: actionBtn
                Layout.fillWidth: true
                Layout.preferredHeight: 42
                radius: 11
                color: actionMouse.containsMouse ? Theme.surfaceHover : Qt.alpha(Theme.text, 0.07)
                border.width: 1
                border.color: Qt.alpha(Theme.text, 0.14)

                Text {
                    anchors.centerIn: parent
                    text: BudslinkService.isConnected ? "Done" : "Connect"
                    font.family: Theme.fontFamily
                    font.pixelSize: 15
                    font.weight: Font.Medium
                    color: Theme.text
                }

                MouseArea {
                    id: actionMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (!BudslinkService.isConnected && BudslinkService.popupDeviceAddress !== "") {
                            BluetoothService.connect(BudslinkService.popupDeviceAddress)
                        } else {
                            root.openBudslinkRequested()
                        }
                        BudslinkService.dismissPopup()
                    }
                }
            }
        }
    }
}
