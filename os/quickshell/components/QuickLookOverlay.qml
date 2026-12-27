// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   Q U I C K   L O O K   O V E R L A Y                                    │
// │   instant spacebar file preview card · media, images, text, and data     │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtMultimedia
import Quickshell
import Quickshell.Io

import "../theme"
import "../services"

FloatingWindow {
    id: root

    title: "Quick Look"
    implicitWidth: 920
    implicitHeight: 640

    color: "transparent"
    visible: root.shown

    property bool shown: false
    property string currentPath: ""
    property var info: ({})
    property bool loading: false

    function show(filePath: string): void {
        if (!filePath) return
        root.currentPath = filePath
        root.loading = true
        infoReader.command = [Quickshell.shellPath("scripts/quicklook_info.py"), filePath]
        infoReader.running = true
        root.shown = true
    }

    function close(): void {
        root.shown = false
        if (mediaPlayer.playbackState === MediaPlayer.PlayingState) {
            mediaPlayer.stop()
        }
        mediaPlayer.source = ""
        root.currentPath = ""
        root.info = {}
        if (typeof root.releaseResources === "function") {
            root.releaseResources()
        }
    }

    function toggle(filePath: string): void {
        if (root.shown && root.currentPath === filePath) {
            root.close()
        } else {
            root.show(filePath)
        }
    }

    onVisibleChanged: {
        if (!root.visible && root.shown) {
            root.close()
        }
    }

    readonly property Process infoReader: Process {
        stdout: StdioCollector {
            onStreamFinished: {
                root.loading = false
                if (!text || text.trim() === "") return
                try {
                    root.info = JSON.parse(text)
                    if (root.info.category === "video" || root.info.category === "audio") {
                        mediaPlayer.source = "file://" + root.info.path
                        mediaPlayer.play()
                    }
                } catch (e) {
                    console.warn("QuickLook JSON parse error:", e)
                }
            }
        }
    }

    MediaPlayer {
        id: mediaPlayer
        audioOutput: AudioOutput { id: audioOutput; volume: 0.85 }
        videoOutput: root.info.category === "video" ? videoOutput : null
    }

    // Outer card container
    Rectangle {
        anchors.fill: parent
        radius: Theme.windowFrameRadius
        color: Qt.rgba(0.08, 0.09, 0.11, 0.94)
        border.color: Theme.border
        border.width: Theme.compositorBorderSize > 0 ? 0 : 1
        clip: true

        // Keyboard navigation: Escape or Space closes
        Item {
            focus: true
            anchors.fill: parent
            Keys.onEscapePressed: root.close()
            Keys.onSpacePressed: root.close()
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            // ── HEADER BAR ──────────────────────────────────────────────────
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 56
                color: Qt.rgba(0.12, 0.13, 0.16, 0.96)
                border.color: Theme.border
                border.width: 0

                Rectangle {
                    anchors.bottom: parent.bottom
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: 1
                    color: Theme.border
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 18
                    anchors.rightMargin: 18
                    spacing: 12

                    // Category Icon Pill
                    Rectangle {
                        Layout.preferredWidth: 32
                        Layout.preferredHeight: 32
                        radius: 8
                        color: Qt.alpha(Theme.accent, 0.18)
                        border.color: Qt.alpha(Theme.accent, 0.4)
                        border.width: 1

                        Text {
                            anchors.centerIn: parent
                            text: {
                                const cat = root.info.category || "binary"
                                if (cat === "image") return "󰋩"
                                if (cat === "video") return "󰕼"
                                if (cat === "audio") return "󰎆"
                                if (cat === "text") return "󰈙"
                                if (cat === "pdf") return "󰈦"
                                if (cat === "archive") return "󰛫"
                                return "󰈔"
                            }
                            font.family: Theme.fontFamily
                            font.pixelSize: 16
                            color: Theme.accent
                        }
                    }

                    // Title & Metadata
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        Text {
                            text: root.info.name || "Quick Look"
                            font.family: Theme.fontFamily
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            color: Theme.text
                            elide: Text.ElideMiddle
                            Layout.fillWidth: true
                        }

                        Text {
                            text: {
                                if (root.loading) return "Loading metadata…"
                                const parts = []
                                if (root.info.size) parts.push(root.info.size)
                                if (root.info.dimensions) parts.push(root.info.dimensions)
                                if (root.info.lines) parts.push(`${root.info.lines} lines`)
                                if (root.info.modified) parts.push(root.info.modified)
                                return parts.join("  •  ")
                            }
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            color: Theme.muted
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }

                    // Open With Default App Button
                    Rectangle {
                        Layout.preferredHeight: 32
                        implicitWidth: openRow.implicitWidth + 24
                        radius: 8
                        color: openMouse.containsMouse ? Qt.alpha(Theme.accent, 0.25) : Qt.alpha(Theme.accent, 0.12)
                        border.color: Qt.alpha(Theme.accent, 0.45)
                        border.width: 1

                        RowLayout {
                            id: openRow
                            anchors.centerIn: parent
                            spacing: 6

                            Text {
                                text: "󰁯"
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                color: Theme.accent
                            }

                            Text {
                                text: root.info.app_name ? `Open in ${root.info.app_name}` : "Open"
                                font.family: Theme.fontFamily
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                color: Theme.accent
                            }
                        }

                        MouseArea {
                            id: openMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (root.info.path) {
                                    const p = Qt.createQmlObject('import Quickshell.Io; Process {}', root)
                                    p.command = ["xdg-open", root.info.path]
                                    p.exited.connect(() => p.destroy())
                                    p.running = true
                                    root.close()
                                }
                            }
                        }
                    }

                    // Close Button (✕)
                    Rectangle {
                        Layout.preferredWidth: 32
                        Layout.preferredHeight: 32
                        radius: 8
                        color: closeMouse.containsMouse ? Qt.rgba(1, 0.3, 0.3, 0.22) : Qt.rgba(1, 1, 1, 0.06)
                        border.color: closeMouse.containsMouse ? Qt.rgba(1, 0.3, 0.3, 0.45) : Theme.border
                        border.width: 1

                        Text {
                            anchors.centerIn: parent
                            text: "✕"
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            font.weight: Font.Bold
                            color: closeMouse.containsMouse ? "#ff6b6b" : Theme.muted
                        }

                        MouseArea {
                            id: closeMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.close()
                        }
                    }
                }
            }

            // ── BODY CONTENT ────────────────────────────────────────────────
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                // Loading Spinner
                Item {
                    anchors.centerIn: parent
                    visible: root.loading

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 12

                        Text {
                            text: "󰑮"
                            font.family: Theme.fontFamily
                            font.pixelSize: 32
                            color: Theme.accent
                            Layout.alignment: Qt.AlignHCenter
                            RotationAnimation on rotation {
                                from: 0; to: 360; duration: 1000; loops: Animation.Infinite
                            }
                        }

                        Text {
                            text: "Opening Quick Look…"
                            font.family: Theme.fontFamily
                            font.pixelSize: 13
                            color: Theme.muted
                            Layout.alignment: Qt.AlignHCenter
                        }
                    }
                }

                // 1. IMAGE PREVIEW
                Item {
                    anchors.fill: parent
                    anchors.margins: 16
                    visible: !root.loading && root.info.category === "image"

                    Image {
                        id: previewImage
                        anchors.fill: parent
                        fillMode: Image.PreserveAspectFit
                        source: root.info.path ? "file://" + root.info.path : ""
                        sourceSize.width: 1600
                        sourceSize.height: 1600
                        cache: false
                        smooth: true
                        asynchronous: true
                    }
                }

                // 2. VIDEO PREVIEW
                Item {
                    anchors.fill: parent
                    visible: !root.loading && root.info.category === "video"

                    VideoOutput {
                        id: videoOutput
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: videoControls.top
                        anchors.margins: 12
                        fillMode: VideoOutput.PreserveAspectFit
                    }

                    Rectangle {
                        id: videoControls
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: 52
                        color: Qt.rgba(0.1, 0.11, 0.14, 0.95)
                        border.color: Theme.border
                        border.width: 1

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 16
                            anchors.rightMargin: 16
                            spacing: 12

                            // Play/Pause
                            Rectangle {
                                Layout.preferredWidth: 32
                                Layout.preferredHeight: 32
                                radius: 8
                                color: Qt.alpha(Theme.accent, 0.2)
                                Text {
                                    anchors.centerIn: parent
                                    text: mediaPlayer.playbackState === MediaPlayer.PlayingState ? "󰏤" : "󰐊"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 16
                                    color: Theme.accent
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (mediaPlayer.playbackState === MediaPlayer.PlayingState)
                                            mediaPlayer.pause()
                                        else
                                            mediaPlayer.play()
                                    }
                                }
                            }

                            // Scrub Slider
                            Slider {
                                Layout.fillWidth: true
                                from: 0
                                to: Math.max(1, mediaPlayer.duration)
                                value: mediaPlayer.position
                                onMoved: mediaPlayer.position = value
                            }

                            // Time Display
                            Text {
                                function formatTime(ms) {
                                    const s = Math.floor(ms / 1000)
                                    const m = Math.floor(s / 60)
                                    const sec = s % 60
                                    return `${m}:${sec < 10 ? '0' : ''}${sec}`
                                }
                                text: `${formatTime(mediaPlayer.position)} / ${formatTime(mediaPlayer.duration)}`
                                font.family: Theme.fontFamilyMono
                                font.pixelSize: 12
                                color: Theme.muted
                            }
                        }
                    }
                }

                // 3. AUDIO PREVIEW
                Item {
                    anchors.fill: parent
                    visible: !root.loading && root.info.category === "audio"

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 24
                        width: 480

                        // Audio Vinyl/Disc Icon
                        Rectangle {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: 120
                            Layout.preferredHeight: 120
                            radius: 60
                            color: Qt.alpha(Theme.accent, 0.15)
                            border.color: Theme.accent
                            border.width: 2

                            Text {
                                anchors.centerIn: parent
                                text: "󰎆"
                                font.family: Theme.fontFamily
                                font.pixelSize: 48
                                color: Theme.accent
                            }

                            RotationAnimation on rotation {
                                running: mediaPlayer.playbackState === MediaPlayer.PlayingState
                                from: 0; to: 360; duration: 4000; loops: Animation.Infinite
                            }
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: root.info.name || ""
                            font.family: Theme.fontFamily
                            font.pixelSize: 16
                            font.weight: Font.DemiBold
                            color: Theme.text
                        }

                        // Audio Controls
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            Rectangle {
                                Layout.preferredWidth: 36
                                Layout.preferredHeight: 36
                                radius: 8
                                color: Qt.alpha(Theme.accent, 0.2)
                                Text {
                                    anchors.centerIn: parent
                                    text: mediaPlayer.playbackState === MediaPlayer.PlayingState ? "󰏤" : "󰐊"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 18
                                    color: Theme.accent
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (mediaPlayer.playbackState === MediaPlayer.PlayingState)
                                            mediaPlayer.pause()
                                        else
                                            mediaPlayer.play()
                                    }
                                }
                            }

                            Slider {
                                Layout.fillWidth: true
                                from: 0
                                to: Math.max(1, mediaPlayer.duration)
                                value: mediaPlayer.position
                                onMoved: mediaPlayer.position = value
                            }
                        }
                    }
                }

                // 4. TEXT / CODE PREVIEW
                Item {
                    anchors.fill: parent
                    visible: !root.loading && root.info.category === "text"

                    Flickable {
                        id: textFlickable
                        anchors.fill: parent
                        anchors.margins: 14
                        contentWidth: codeText.paintedWidth + 60
                        contentHeight: codeText.paintedHeight + 20
                        clip: true

                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                        ScrollBar.horizontal: ScrollBar { policy: ScrollBar.AsNeeded }

                        TextEdit {
                            id: codeText
                            readOnly: true
                            selectByMouse: true
                            text: root.info.content || ""
                            font.family: Theme.fontFamilyMono
                            font.pixelSize: 12
                            color: Theme.text
                            wrapMode: TextEdit.NoWrap
                            renderType: Text.QtRendering
                        }
                    }
                }

                // 5. GENERIC / BINARY / PDF / ARCHIVE CARD
                Item {
                    anchors.fill: parent
                    visible: !root.loading && (root.info.category === "binary" || root.info.category === "pdf" || root.info.category === "archive")

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 16
                        width: 380

                        Rectangle {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: 84
                            Layout.preferredHeight: 84
                            radius: 16
                            color: Qt.alpha(Theme.accent, 0.15)
                            border.color: Qt.alpha(Theme.accent, 0.35)
                            border.width: 1

                            Text {
                                anchors.centerIn: parent
                                text: root.info.category === "pdf" ? "󰈦" : (root.info.category === "archive" ? "󰛫" : "󰈔")
                                font.family: Theme.fontFamily
                                font.pixelSize: 40
                                color: Theme.accent
                            }
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: root.info.name || ""
                            font.family: Theme.fontFamily
                            font.pixelSize: 16
                            font.weight: Font.DemiBold
                            color: Theme.text
                            elide: Text.ElideMiddle
                            Layout.maximumWidth: 360
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: `${root.info.mime || "application/octet-stream"} • ${root.info.size || ""}`
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            color: Theme.muted
                        }
                    }
                }
            }
        }
    }
}
