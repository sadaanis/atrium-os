// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   I S L A N D   R E S T                                                  │
// │   resting island · the clock and running activities                      │
// │                                                                          │
// │   github.com/andreumassanet/impasto                                      │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import Quickshell
import Quickshell.Widgets

import "../../theme"
import "../../services"
import "../../components"
import "../modules"

// The island at rest: the clock in the middle, with a recording, countdown or
// track either side while one is running (one item split across both sides,
// mark leading and figure trailing, or one item per side).
//
// A recording stops with one click here, since nothing else on screen can stop
// it; the dot squares off under the pointer to show that. A countdown or a
// track opens its detail.
Item {
    id: root

    readonly property var activities: ModuleService.activities
    readonly property bool split: root.activities.length === 1

    // A side under the pointer holds the glance off, so a click on the dot
    // never lands on a summary that opened under it.
    readonly property bool busy: leading.hovered || trailing.hovered

    // What did not fit takes a slot at the trailing end; the time keeps
    // the middle of the rest.
    readonly property int spare: ModuleService.overflow > 0 ? ModuleService.overflowWidth : 0
    readonly property int pluginPillWidth: PluginService.islandPlugins.length > 0
        ? Math.min(84, PluginService.islandPlugins.length * 26 + 8) : 0

    ClockModule {
        visible: !HermesService.islandAiActive
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: -(root.spare + root.pluginPillWidth) / 2
        width: root.activities.length > 0 ? ModuleService.clockCore : (parent.width - root.pluginPillWidth)
        height: Theme.capsuleHeight
    }

    // Live Anid Assistant AI ticker & expandable Markdown/Table widget
    Item {
        id: aiIslandSlot
        visible: HermesService.islandAiActive
        anchors.fill: parent
        anchors.leftMargin: HermesService.islandHasLongText ? 8 : 12
        anchors.rightMargin: HermesService.islandHasLongText ? 8 : 12

        readonly property real waveLevel: HermesService.daemonPhase === "listening"
            ? HermesService.daemonSttRms
            : (HermesService.daemonPhase === "speaking" ? HermesService.daemonTtsRms : 0.25)
        readonly property color phaseCol: HermesService.daemonPhase === "speaking"
            ? Theme.green
            : (HermesService.daemonPhase === "listening" ? Theme.blue : Theme.accent)

        // Compact single-line pill replacing the clock when response/TTS is brief
        Item {
            visible: !HermesService.islandHasLongText
            anchors.fill: parent

            Row {
                anchors.fill: parent
                spacing: 8

                // Reactive 5-bar STT / TTS equalizer + text click opens Assistant
                Item {
                    width: parent.width - compactControls.width - 8
                    height: parent.height

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Quickshell.execDetached(["qs", "ipc", "call", "assistant", "open"])
                    }

                    Row {
                        anchors.fill: parent
                        spacing: 8

                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            Repeater {
                                model: [0.55, 0.95, 1.0, 0.85, 0.60]
                                delegate: Rectangle {
                                    required property real modelData
                                    required property int index
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 2.5
                                    radius: 1.5
                                    color: aiIslandSlot.phaseCol
                                    height: Math.max(4, Math.min(18, 4 + 14 * modelData * (0.2 + aiIslandSlot.waveLevel)))
                                    Behavior on height { NumberAnimation { duration: 70 } }
                                }
                            }
                        }

                        Text {
                            width: Math.max(40, parent.width - 28)
                            anchors.verticalCenter: parent.verticalCenter
                            text: HermesService.islandDisplayText.replace(/\n+/g, " ")
                            elide: Text.ElideLeft
                            color: Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }
                    }
                }

                Row {
                    id: compactControls
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4
                    z: 4

                    Rectangle {
                        visible: HermesService.daemonPhase !== "idle" || HermesService.chatBusy
                        radius: 8
                        color: Qt.rgba(Theme.red.r, Theme.red.g, Theme.red.b, 0.24)
                        border.color: Qt.rgba(Theme.red.r, Theme.red.g, Theme.red.b, 0.5)
                        border.width: 1
                        implicitWidth: compactStopTxt.implicitWidth + 12
                        implicitHeight: 20
                        Text { id: compactStopTxt; anchors.centerIn: parent; text: "Stop"; color: Theme.red; font.pixelSize: 10; font.weight: Font.Bold }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: HermesService.interruptAi() }
                    }
                }
            }
        }

        // Expanded card with Prompt + Markdown + Table rendering & interactive controls
        Column {
            visible: HermesService.islandHasLongText
            anchors.fill: parent
            anchors.topMargin: 2
            anchors.bottomMargin: 4
            spacing: 6

            Item {
                width: parent.width
                height: 24
                Row {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "✦"
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        color: "#7c7ff7"
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: HermesService.daemonPhase === "speaking" ? "Atrium AI • Speaking"
                            : (HermesService.daemonPhase === "listening" ? "Atrium AI • Listening"
                            : (HermesService.daemonPhase === "thinking" ? "Atrium AI • Thinking"
                            : (HermesService.daemonPhase === "responding" ? "Atrium AI • Responding" : "Atrium AI")))
                        color: aiIslandSlot.phaseCol
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        font.weight: Font.Bold
                    }
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        Repeater {
                            model: [0.5, 0.9, 1.0, 0.8, 0.55]
                            delegate: Rectangle {
                                required property real modelData
                                anchors.verticalCenter: parent.verticalCenter
                                width: 2; radius: 1
                                color: aiIslandSlot.phaseCol
                                height: Math.max(3, Math.min(12, 3 + 10 * modelData * (0.2 + aiIslandSlot.waveLevel)))
                                Behavior on height { NumberAnimation { duration: 70 } }
                            }
                        }
                    }
                }
                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6
                    z: 4
                    Rectangle {
                        visible: HermesService.daemonPhase !== "idle" || HermesService.chatBusy
                        radius: 8
                        color: Qt.rgba(Theme.red.r, Theme.red.g, Theme.red.b, 0.24)
                        border.color: Qt.rgba(Theme.red.r, Theme.red.g, Theme.red.b, 0.5)
                        border.width: 1
                        implicitWidth: stopTxt.implicitWidth + 12
                        implicitHeight: 20
                        Text { id: stopTxt; anchors.centerIn: parent; text: "Stop"; color: Theme.red; font.pixelSize: 10; font.weight: Font.Bold }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: HermesService.interruptAi() }
                    }
                    Rectangle {
                        radius: 8
                        color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.20)
                        implicitWidth: micTxt.implicitWidth + 10
                        implicitHeight: 20
                        Text { id: micTxt; anchors.centerIn: parent; text: "󰍬"; color: Theme.accent; font.pixelSize: 11; font.weight: Font.Bold }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: HermesService.triggerIslandMic() }
                    }
                    Rectangle {
                        radius: 8
                        color: Theme.surfaceHover
                        implicitWidth: openTxt.implicitWidth + 10
                        implicitHeight: 20
                        Text { id: openTxt; anchors.centerIn: parent; text: "Open"; color: Theme.text; font.pixelSize: 10; font.weight: Font.Medium }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Quickshell.execDetached(["qs", "ipc", "call", "assistant", "open"]) }
                    }
                    Rectangle {
                        radius: 8
                        color: Theme.surfaceHover
                        implicitWidth: 20
                        implicitHeight: 20
                        Text { anchors.centerIn: parent; text: "×"; color: Theme.textMuted; font.pixelSize: 12; font.weight: Font.Bold }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (HermesService.daemonPhase !== "idle" || HermesService.chatBusy)
                                    HermesService.interruptAi()
                                else
                                    HermesService.dismissIslandAi()
                            }
                        }
                    }
                }
            }

            Flickable {
                id: islandFlick
                width: parent.width
                height: Math.max(32, parent.height - 30)
                clip: true
                interactive: true
                contentWidth: width
                contentHeight: islandContentCol.implicitHeight
                boundsBehavior: Flickable.StopAtBounds

                onContentHeightChanged: {
                    if (!dragging && contentHeight > height && (HermesService.daemonPhase === "responding" || HermesService.daemonPhase === "thinking" || HermesService.daemonPhase === "speaking" || HermesService.daemonPhase === "listening")) {
                        contentY = Math.max(0, contentHeight - height)
                    }
                }

                Column {
                    id: islandContentCol
                    width: islandFlick.width
                    spacing: 6

                    Timer {
                        id: measureDebounce
                        interval: 120
                        repeat: false
                        onTriggered: {
                            const h = Math.ceil(islandContentCol.implicitHeight)
                            if (Math.abs(h - HermesService.islandMeasuredHeight) >= 12)
                                HermesService.islandMeasuredHeight = h
                        }
                    }

                    onImplicitHeightChanged: {
                        if (HermesService.islandHasLongText)
                            measureDebounce.restart()
                    }

                    Rectangle {
                        visible: HermesService.daemonPromptText !== ""
                        width: parent.width
                        radius: 8
                        color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.12)
                        border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.28)
                        border.width: 1
                        implicitHeight: promptTextLbl.implicitHeight + 10

                        Text {
                            id: promptTextLbl
                            anchors.fill: parent
                            anchors.margins: 6
                            text: HermesService.daemonPromptText
                            color: Theme.textMuted
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            wrapMode: Text.Wrap
                        }
                    }

                    MarkdownView {
                        id: islandMd
                        visible: HermesService.islandDisplayText !== HermesService.daemonPromptText
                        width: parent.width
                        compact: true
                        markdown: HermesService.islandDisplayText
                    }
                }
            }
        }
    }

    Segment {
        id: leading

        anchors.left: parent.left
        width: ModuleService.activitySide
        height: parent.height
        visible: !HermesService.islandAiActive && root.activities.length > 0
        activityId: root.activities[0] ?? ""
        part: root.split ? "mark" : "both"
    }

    Segment {
        id: trailing

        anchors.right: parent.right
        anchors.rightMargin: root.spare + root.pluginPillWidth
        width: ModuleService.activitySide
        height: parent.height
        visible: !HermesService.islandAiActive && root.activities.length > 0
        activityId: root.split ? (root.activities[0] ?? "") : (root.activities[1] ?? "")
        part: root.split ? "figure" : "both"
    }

    // Custom Dynamic Island capsule pills registered by Atrium OS SDK plugins
    Row {
        id: pluginCapsuleStrip
        anchors.right: parent.right
        anchors.rightMargin: 8 + root.spare
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4
        visible: !HermesService.islandAiActive && PluginService.islandPlugins.length > 0

        Repeater {
            model: ScriptModel {
                values: PluginService.islandPlugins.slice(0, 3)
            }

            delegate: Rectangle {
                id: pluginPill
                required property var modelData

                width: 22
                height: 22
                radius: 11
                color: pluginPillHover.containsMouse
                    ? Qt.alpha(Theme.accent, 0.28)
                    : Qt.alpha(Theme.accent, 0.14)
                border.color: Qt.alpha(Theme.accent, 0.38)
                border.width: 1

                Text {
                    anchors.centerIn: parent
                    text: pluginPill.modelData.icon || "󱓞"
                    font.family: Theme.fontMono
                    font.pixelSize: 12
                    color: Theme.accent
                }

                MouseArea {
                    id: pluginPillHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: PluginService.openIslandPlugin(pluginPill.modelData.id)
                }
            }
        }
    }

    // How many more are running than fit; the glance lists them.
    Rectangle {
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        visible: ModuleService.overflow > 0
        width: ModuleService.overflowWidth - 6
        height: 18
        radius: height / 2
        color: Theme.surfaceIn(QsWindow.window)

        Text {
            anchors.centerIn: parent
            text: `+${ModuleService.overflow}`
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSizeLabel
            font.weight: Font.DemiBold
            color: Theme.textMutedIn(QsWindow.window)
        }
    }

    component Segment: Item {
        id: segment

        property string activityId: ""

        // "mark", "figure", or "both".
        property string part: "both"

        readonly property alias hovered: mouse.containsMouse

        readonly property var marks: ({
            recorder: recorderMark, privacy: privacyMark, timer: timerMark, media: mediaMark,
            machine: machineMark, workspace: workspaceMark
        })
        readonly property var figures: ({
            recorder: recorderFigure, privacy: privacyFigure, timer: timerFigure, media: mediaFigure,
            machine: machineFigure, workspace: workspaceFigure
        })

        // Centred on its side, except the privacy mark split across both:
        // its glyphs and the program's name each keep to their outer edge,
        // by the same margin, so the pair is symmetric about the time.
        readonly property bool hugs: segment.activityId === "privacy" && segment.part !== "both"

        Row {
            anchors.verticalCenter: parent.verticalCenter
            x: !segment.hugs ? (parent.width - width) / 2
                : segment.part === "mark" ? ModuleService.activityInset
                : parent.width - width - ModuleService.activityInset
            spacing: 7

            Loader {
                anchors.verticalCenter: parent.verticalCenter
                active: segment.part !== "figure" && segment.activityId !== ""
                visible: active
                sourceComponent: segment.marks[segment.activityId] ?? null
            }

            // Sharing the island, the privacy mark is its glyphs alone: a
            // side of two activities has no room for a program's name.
            Loader {
                anchors.verticalCenter: parent.verticalCenter
                active: segment.part !== "mark" && segment.activityId !== ""
                    && !(segment.activityId === "privacy" && segment.part === "both")
                visible: active
                sourceComponent: segment.figures[segment.activityId] ?? null
            }
        }

        // The privacy mark has nothing to open, so its sides take neither the
        // pointer nor a click: over them the island does what it does over
        // the time, the glance and then the control centre.
        MouseArea {
            id: mouse

            anchors.fill: parent
            enabled: segment.activityId !== "privacy"
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                if (segment.activityId === "recorder")
                    RecorderService.toggle()
                else if (segment.activityId === "workspace")
                    ModuleService.togglePanel("overview")
                else if (segment.activityId === "machine")
                    ModuleService.togglePanel("machines")
                else
                    ModuleService.activate(segment.activityId)
            }
        }

        // ── RECORDING ───────────────────────────────────────────────────────
        //
        // `indicatorBad`, not the palette's red: warnings do not follow the
        // palette. It breathes rather than blinks, and under the pointer it
        // stops and squares off into a stop button.
        Component {
            id: recorderMark

            Rectangle {
                width: segment.hovered ? 9 : 8
                height: width
                radius: segment.hovered ? 2 : width / 2
                color: Theme.indicatorBad

                Behavior on radius { NumberAnimation { duration: Theme.durationFast } }

                SequentialAnimation on opacity {
                    running: !segment.hovered && Theme.lively
                    loops: Animation.Infinite
                    onRunningChanged: if (!running) parent.opacity = 1
                    NumberAnimation { to: 0.4; duration: 900; easing.type: Theme.easing }
                    NumberAnimation { to: 1;   duration: 900; easing.type: Theme.easing }
                }
            }
        }

        Component {
            id: recorderFigure

            Text {
                text: RecorderService.display
                font.family: Theme.fontMono
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Font.DemiBold
                color: Theme.textIn(QsWindow.window)
            }
        }

        // ── PRIVACY ─────────────────────────────────────────────────────────
        //
        // What is in use, each in its fixed colour, and who is using it.
        Component {
            id: privacyMark

            Row {
                spacing: 6

                Repeater {
                    model: [
                        { on: PrivacyService.microphone, glyph: "󰍬", tint: Theme.privacyMicrophone },
                        { on: PrivacyService.cameraOn,   glyph: "󰄀", tint: Theme.privacyCamera },
                        { on: PrivacyService.screen,     glyph: "󰍹", tint: Theme.privacyScreen }
                    ].filter(kind => kind.on)

                    Text {
                        required property var modelData

                        text: modelData.glyph
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fontSizeRegular + 1
                        color: modelData.tint
                    }
                }
            }
        }

        Component {
            id: privacyFigure

            Text {
                width: Math.min(implicitWidth, ModuleService.privacyNameLimit,
                                ModuleService.activitySide - 2 * ModuleService.activityInset)
                text: PrivacyService.who
                elide: Text.ElideRight
                // The time's type, muted: the name is the lesser of the two.
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeRegular
                font.weight: Font.DemiBold
                color: Theme.textMutedIn(QsWindow.window)
            }
        }

        // ── COUNTDOWN ───────────────────────────────────────────────────────
        Component {
            id: timerMark

            RingIndicator {
                width: 16
                height: 16
                thickness: 2
                progress: TimerService.progress
                trackColor: Theme.indicatorDimIn(QsWindow.window)
                fillColor: TimerService.tint
            }
        }

        Component {
            id: timerFigure

            Text {
                text: TimerService.display
                font.family: Theme.fontMono
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Font.DemiBold
                color: TimerService.paused ? Theme.textMutedIn(QsWindow.window) : Theme.textIn(QsWindow.window)
            }
        }

        // ── TRACK ───────────────────────────────────────────────────────────
        //
        // The artwork, and the real spectrum: bars animated on a timer keep
        // moving through silence.
        Component {
            id: mediaMark

            ClippingRectangle {
                width: 20
                height: 20
                radius: width * Theme.pictureCorner
                // None behind a picture: a player may send its logo on transparency.
                color: art.visible ? "transparent" : Theme.surfaceHoverIn(QsWindow.window)

                Component.onCompleted: MediaService.subscribe()
                Component.onDestruction: MediaService.release()

                Image {
                    id: art
                    anchors.fill: parent
                    source: MediaService.artUrl
                    visible: source != "" && status === Image.Ready
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    sourceSize.width: 40
                    sourceSize.height: 40
                }

                Text {
                    anchors.centerIn: parent
                    visible: !art.visible
                    text: "󰎇"
                    font.family: Theme.fontMono
                    font.pixelSize: 11
                    color: Theme.indicatorIn(QsWindow.window)
                }
            }
        }

        Component {
            id: mediaFigure

            Spectrum {
                height: 14
                barWidth: 2
                minimum: 2
                active: MediaService.playing
                barColor: Theme.indicatorIn(QsWindow.window)

                Component.onCompleted: CavaService.subscribe()
                Component.onDestruction: CavaService.release()
            }
        }

        // ── A VIRTUAL MACHINE ───────────────────────────────────────────────
        //
        // The system's mark, and how long it has run; with more than one
        // running, how many.
        Component {
            id: machineMark

            Text {
                text: VmService.mark(VmService.running[0]?.os ?? "")
                font.family: Theme.fontMono
                font.pixelSize: Theme.fontSizeMedium
                color: VmService.running[0]?.paused ? Theme.textMutedIn(QsWindow.window) : Theme.textIn(QsWindow.window)
            }
        }

        Component {
            id: machineFigure

            Text {
                width: Math.min(implicitWidth, ModuleService.activitySide - 2 * ModuleService.activityInset)
                elide: Text.ElideRight
                text: VmService.running.length > 1 ? `${VmService.running.length} ${Tr.t("running")}`
                    : VmService.uptime(VmService.running[0]?.started ?? 0)
                font.family: Theme.fontMono
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Font.DemiBold
                color: Theme.textIn(QsWindow.window)
            }
        }

        // ── WORKSPACE ───────────────────────────────────────────────────────
        //
        // The one this screen shows, for a bar without the workspaces strip:
        // its number, or its name when it has one, in the privacy name's type.
        // A click opens the overview.
        Component {
            id: workspaceMark

            Text {
                text: "󰕰"
                font.family: Theme.fontMono
                font.pixelSize: Theme.fontSizeRegular + 1
                color: Theme.textMutedIn(QsWindow.window)
            }
        }

        Component {
            id: workspaceFigure

            // A new label slides in from below when the workspace is further
            // along and from above when it is back, and the old one out the
            // other way.
            Item {
                id: shown

                readonly property string screenName: QsWindow.window && QsWindow.window.screen
                    ? QsWindow.window.screen.name : ""
                readonly property int number: HyprlandService.activeOn(shown.screenName)
                    || HyprlandService.activeId
                readonly property string label: {
                    const found = HyprlandService.named.find(workspace => workspace.id === shown.number)
                    const name = found && typeof found.name === "string" ? found.name : ""
                    return name !== "" && name !== `${shown.number}` ? name
                        : `${HyprlandService.numberOn(shown.number, shown.screenName)}`
                }

                property int was: 0
                property string settled: ""
                property string leaving: ""
                property real travel: 0

                width: Math.min(Math.max(incoming.implicitWidth, outgoing.visible ? outgoing.implicitWidth : 0),
                                ModuleService.activitySide - 2 * ModuleService.activityInset)
                height: incoming.implicitHeight
                clip: true

                onNumberChanged: {
                    const forward = shown.number > shown.was
                    shown.leaving = shown.settled
                    shown.settled = shown.label
                    shown.was = shown.number
                    slide.stop()
                    shown.travel = forward ? 1 : -1
                    slide.start()
                }

                Component.onCompleted: {
                    shown.was = shown.number
                    shown.settled = shown.label
                }

                NumberAnimation {
                    id: slide

                    target: shown
                    property: "travel"
                    to: 0
                    duration: Theme.durationMedium
                    easing.type: Theme.easing
                }

                Text {
                    id: outgoing

                    visible: shown.travel !== 0
                    y: (shown.travel - Math.sign(shown.travel)) * shown.height
                    width: shown.width
                    text: shown.leaving
                    elide: Text.ElideRight
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeRegular
                    font.weight: Font.DemiBold
                    color: Theme.textMutedIn(QsWindow.window)
                }

                Text {
                    id: incoming

                    y: shown.travel * shown.height
                    width: shown.width
                    text: shown.label
                    elide: Text.ElideRight
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeRegular
                    font.weight: Font.DemiBold
                    color: Theme.textMutedIn(QsWindow.window)
                }
            }
        }
    }
}
