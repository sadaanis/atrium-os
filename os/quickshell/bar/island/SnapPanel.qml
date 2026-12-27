// ╭──────────────────────────────────────────────────────────────────────────╮
// │   A T R I U M   D R A G - T O - S N A P   L A Y O U T   P A N E L        │
// │   Windows-11-style floating window snap layouts inside Dynamic Island    │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Layouts
import Quickshell

import "../../theme"
import "../../services"

Item {
    id: root

    signal closeRequested()

    property string targetAddress: ""
    property string targetMonitor: ""

    readonly property var layouts: [
        {
            id: "halves",
            label: "50 / 50",
            zones: [
                { x: 0.0, y: 0.0, w: 0.5, h: 1.0, name: "Left Half" },
                { x: 0.5, y: 0.0, w: 0.5, h: 1.0, name: "Right Half" }
            ]
        },
        {
            id: "split60",
            label: "60 / 40",
            zones: [
                { x: 0.0, y: 0.0, w: 0.6, h: 1.0, name: "Left 60%" },
                { x: 0.6, y: 0.0, w: 0.4, h: 1.0, name: "Right 40%" }
            ]
        },
        {
            id: "quarters",
            label: "Quarters",
            zones: [
                { x: 0.0, y: 0.0, w: 0.5, h: 0.5, name: "Top Left" },
                { x: 0.5, y: 0.0, w: 0.5, h: 0.5, name: "Top Right" },
                { x: 0.0, y: 0.5, w: 0.5, h: 0.5, name: "Bottom Left" },
                { x: 0.5, y: 0.5, w: 0.5, h: 0.5, name: "Bottom Right" }
            ]
        },
        {
            id: "center",
            label: "Center",
            zones: [
                { x: 0.1, y: 0.08, w: 0.8, h: 0.84, name: "Centered 80%" }
            ]
        },
        {
            id: "full",
            label: "Maximize",
            zones: [
                { x: 0.0, y: 0.0, w: 1.0, h: 1.0, name: "Full Workarea" }
            ]
        }
    ]

    function applyZone(zone: var): void {
        const py = [
            "import json, subprocess, sys",
            "fx, fy, fw, fh = map(float, sys.argv[1:5])",
            "win = json.loads(subprocess.check_output(['hyprctl', 'activewindow', '-j'], text=True))",
            "addr = win.get('address', '')",
            "if not addr: sys.exit(0)",
            "mons = json.loads(subprocess.check_output(['hyprctl', 'monitors', '-j'], text=True))",
            "mon = next((m for m in mons if m.get('id') == win.get('monitor')), mons[0])",
            "scale = float(mon.get('scale') or 1.0)",
            "mw = mon['width'] / scale; mh = mon['height'] / scale",
            "mx = mon.get('x', 0); my = mon.get('y', 0)",
            "res = mon.get('reserved', [0, 0, 0, 0])",
            "rl, rt, rr, rb = res[0], res[1], res[2], res[3]",
            "gap = 10",
            "wx = mx + rl + gap; wy = my + rt + gap",
            "ww = max(200, mw - rl - rr - gap * 2); wh = max(160, mh - rt - rb - gap * 2)",
            "tx = int(round(wx + ww * fx)); ty = int(round(wy + wh * fy))",
            "tw = int(round(ww * fw - (gap if fw < 0.99 else 0))); th = int(round(wh * fh - (gap if fh < 0.99 else 0)))",
            "if not win.get('floating'): subprocess.run(['hyprctl', 'dispatch', 'togglefloating', f'address:{addr}'])",
            "subprocess.run(['hyprctl', 'dispatch', 'resizewindowpixel', f'exact {tw} {th},address:{addr}'])",
            "subprocess.run(['hyprctl', 'dispatch', 'movewindowpixel', f'exact {tx} {ty},address:{addr}'])"
        ].join("\n")
        Quickshell.execDetached([
            "python3", "-c", py,
            String(zone.x), String(zone.y), String(zone.w), String(zone.h)
        ])
        root.closeRequested()
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 8

        RowLayout {
            Layout.fillWidth: true

            Text {
                text: "󰕮"
                font.family: Theme.fontMono
                font.pixelSize: 13
                color: Theme.accent
            }

            Text {
                text: "Snap Floating Window"
                font.family: Theme.fontFamily
                font.pixelSize: 12
                font.weight: Font.DemiBold
                color: Theme.textIn(QsWindow.window)
            }

            Item { Layout.fillWidth: true }

            Text {
                text: "Click a zone to place"
                font.family: Theme.fontFamily
                font.pixelSize: 11
                color: Theme.textMutedIn(QsWindow.window)
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10

            Repeater {
                model: root.layouts

                ColumnLayout {
                    id: groupCol
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 4

                    Rectangle {
                        id: previewBox
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: 8
                        color: Qt.alpha(Theme.textIn(QsWindow.window), 0.05)
                        border.width: 1
                        border.color: Qt.alpha(Theme.textIn(QsWindow.window), 0.12)

                        Repeater {
                            model: groupCol.modelData.zones

                            Rectangle {
                                id: zoneRect
                                required property var modelData
                                x: 4 + modelData.x * (previewBox.width - 8)
                                y: 4 + modelData.y * (previewBox.height - 8)
                                width: Math.max(12, modelData.w * (previewBox.width - 8) - 2)
                                height: Math.max(12, modelData.h * (previewBox.height - 8) - 2)
                                radius: 4
                                color: zoneMouse.containsMouse
                                    ? Qt.alpha(Theme.accent, 0.72)
                                    : Qt.alpha(Theme.textIn(QsWindow.window), 0.16)
                                border.width: 1
                                border.color: zoneMouse.containsMouse
                                    ? Theme.accent
                                    : Qt.alpha(Theme.textIn(QsWindow.window), 0.22)
                                Behavior on color { ColorAnimation { duration: 100 } }

                                MouseArea {
                                    id: zoneMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.applyZone(zoneRect.modelData)
                                }
                            }
                        }
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: groupCol.modelData.label
                        font.family: Theme.fontFamily
                        font.pixelSize: 10
                        color: Theme.textMutedIn(QsWindow.window)
                    }
                }
            }
        }
    }
}
