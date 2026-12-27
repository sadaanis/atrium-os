// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   C L O C K   M O D U L E                                                │
// │   clock · the island's resting face                                      │
// │                                                                          │
// │   github.com/andreumassanet/impasto                                      │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import Quickshell

import "../../theme"
import "../../services"

// The time, optionally with the date. It has no chip or layout slot: it is
// what the island shows at rest.
Item {
    id: root

    implicitWidth: holder.implicitWidth
    implicitHeight: Theme.capsuleHeight

    // Tick every second only when seconds are shown.
    SystemClock {
        id: clock
        precision: SettingsService.clockShowsSeconds
            ? SystemClock.Seconds : SystemClock.Minutes
    }

    // Seconds are appended to the chosen format so the two settings stay
    // independent.
    readonly property string format: SettingsService.clockShowsSeconds
        ? SettingsService.clockFormat.replace("mm", "mm:ss")
        : SettingsService.clockFormat

    Loader {
        id: holder
        anchors.fill: parent
        sourceComponent: detail
    }

    Component {
        id: detail

        Item {
            Row {
                anchors.centerIn: parent
                spacing: 7

                // Subtle purple-blue gradient 4-point star when Anid wakeword is armed
                Canvas {
                    id: wakeStar
                    visible: HermesService.daemonRunning && HermesService.wakewordEnabled && !HermesService.islandAiActive
                    anchors.verticalCenter: parent.verticalCenter
                    width: 13
                    height: 13
                    antialiasing: true
                    opacity: 0.90

                    onVisibleChanged: if (visible) requestPaint()
                    onPaint: {
                        const ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        const cx = width / 2
                        const cy = height / 2
                        const rOut = width * 0.48
                        const rIn = width * 0.16
                        const grad = ctx.createLinearGradient(0, 0, width, height)
                        grad.addColorStop(0.0, "#a855f7")
                        grad.addColorStop(0.55, "#6366f1")
                        grad.addColorStop(1.0, "#38bdf8")
                        ctx.fillStyle = grad
                        ctx.beginPath()
                        ctx.moveTo(cx, cy - rOut)
                        ctx.quadraticCurveTo(cx + rIn * 0.55, cy - rIn * 0.55, cx + rOut, cy)
                        ctx.quadraticCurveTo(cx + rIn * 0.55, cy + rIn * 0.55, cx, cy + rOut)
                        ctx.quadraticCurveTo(cx - rIn * 0.55, cy + rIn * 0.55, cx - rOut, cy)
                        ctx.quadraticCurveTo(cx - rIn * 0.55, cy - rIn * 0.55, cx, cy - rOut)
                        ctx.closePath()
                        ctx.fill()
                    }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Tr.date(clock.date, root.format)
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeRegular
                    font.weight: Font.DemiBold
                    color: Theme.textIn(QsWindow.window)
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: SettingsService.clockShowsDate
                    text: Tr.date(clock.date, "ddd d MMM")
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.textMutedIn(QsWindow.window)
                }
            }
        }
    }
}
