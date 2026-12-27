// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   A S C I I   V O R T E X   V I E W                                      │
// │   animated AnidOS geometric Braille vortex driven by Rust `anid-ascii`   │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import Quickshell.Io

import "../theme"

Item {
    id: root

    property bool running: visible
    property int cols: 32
    property bool compact: false
    property int intervalMs: 110
    property color tint: Theme.accent
    property int pixelSize: 11

    property real _phase: 0.0
    property string _frameText: ""

    implicitWidth: artText.implicitWidth
    implicitHeight: artText.implicitHeight

    Timer {
        interval: root.intervalMs
        repeat: true
        running: root.running && root.visible
        triggeredOnStart: true
        onTriggered: {
            if (frameProc.running)
                return
            root._phase = (root._phase + 0.14) % 62.8318
            const args = ["anid-ascii", "--frame", root._phase.toFixed(2), "--width", String(root.cols), "--plain"]
            if (root.compact)
                args.push("--compact")
            frameProc.command = args
            frameProc.running = true
        }
    }

    Process {
        id: frameProc
        stdout: StdioCollector {
            onStreamFinished: {
                if (text && text.length > 0)
                    root._frameText = text
            }
        }
    }

    Text {
        id: artText
        anchors.centerIn: parent
        text: root._frameText
        font.family: Theme.fontMono
        font.pixelSize: root.pixelSize
        lineHeight: 0.92
        color: root.tint
        horizontalAlignment: Text.AlignHCenter
    }
}
