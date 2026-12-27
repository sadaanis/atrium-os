// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   I S L A N D   S U M M A R Y                                            │
// │   hover summary · one face, and a strip for the rest                     │
// │                                                                          │
// │   github.com/andreumassanet/impasto                                      │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Widgets

import "../../theme"
import "../../services"
import "../../components"
import "../../dock"

// The glance is always one face: a square at the near end, what it is beside
// it with its controls, and the time large at the far end with the day and
// the date under it. The face is the running thing with the most to press
// (`ModuleService.glanceFace`); everything else running is a chip on a strip
// under it. With nothing running the weather is the face, and without the
// weather five days of the week. The square is a slot, not a box: a cover fills
// it, and every other mark is drawn to fill it on the black.
//
// The square, the controls and the chips are the only things on it to
// press; a click anywhere else is the control centre.
Item {
    id: root

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    Component.onCompleted: LyricsService.subscribe()
    Component.onDestruction: LyricsService.release()

    readonly property string face: ModuleService.glanceFace
    readonly property var locale: Qt.locale(SettingsService.language)
    readonly property int margin: ModuleService.glanceMargin
    readonly property int dockOffset: ModuleService.summaryDockHeight
    readonly property int square: ModuleService.glanceFaceHeight - 2 * root.margin

    // What is in use, each in its fixed colour, as the island marks it.
    readonly property var privacyMarks: [
        { on: PrivacyService.microphone, glyph: "󰍬", tint: Theme.privacyMicrophone },
        { on: PrivacyService.cameraOn,   glyph: "󰄀", tint: Theme.privacyCamera },
        { on: PrivacyService.screen,     glyph: "󰍹", tint: Theme.privacyScreen }
    ].filter(mark => mark.on)
    // The first machine running, and what it is doing.
    readonly property var machine: VmService.running[0] ?? null
    readonly property string machineState: !root.machine ? ""
        : root.machine.paused ? Tr.t("Paused")
        : [Tr.t("Running"), VmService.uptime(root.machine.started),
           VmService.running.length > 1 ? `${VmService.running.length} ${Tr.t("running")}` : ""]
            .filter(part => part !== "").join(" · ")

    readonly property string privacyName: Tr.t(PrivacyService.microphone ? "Microphone"
        : PrivacyService.cameraOn ? "Camera" : "Screen")

    // The line being sung, once the lyrics have a first one; a gap between
    // verses is a note rather than the artist coming back.
    readonly property bool singing: LyricsService.available && LyricsService.synced
        && LyricsService.current >= 0
    readonly property string lyric: root.singing
        ? (LyricsService.currentText !== "" ? LyricsService.currentText : "♪") : ""

    // What a mark does at rest, for the square and the chips alike: the
    // take stops, the machine opens its panel, the rest open their detail
    // — the music's opens out round its lyrics when it has them.
    function press(id: string): void {
        if (id === "recorder")
            RecorderService.stop()
        else if (id === "machine")
            ModuleService.togglePanel("machines")
        else
            ModuleService.activate(id)
    }

    function title(id: string): string {
        switch (id) {
        case "media":
            return MediaService.title || MediaService.identity
        case "timer":
            return TimerService.label || Tr.t("Timer")
        case "recorder":
            return Tr.t("Recording")
        case "machine":
            return root.machine?.title ?? ""
        case "privacy":
            return root.privacyName
        case "weather":
            return [`${WeatherService.temperature}°`, WeatherService.description]
                .filter(part => part !== "").join(" · ")
        }
        return ""
    }

    function value(id: string): string {
        switch (id) {
        case "media":
            return MediaService.artist
        case "timer":
            return TimerService.display
        case "recorder":
            return `${Tr.t(RecorderService.subject)} · ${RecorderService.display}`
        case "machine":
            return root.machineState
        case "privacy":
            return PrivacyService.who
        case "weather":
            return [WeatherService.place, `${WeatherService.high}° / ${WeatherService.low}°`]
                .filter(part => part !== "").join(" · ")
        }
        return ""
    }

    // ── ANID TOP APP DOCK ───────────────────────────────────────────────────
    //
    // Shown on hover in AnidOS mode at the top of the summary card; the time
    // and glance face move down to make room for it.
    Item {
        id: summaryDock

        visible: ModuleService.summaryHasDock
        x: root.margin
        y: root.margin - 4
        width: root.width - 2 * root.margin
        height: 58

        readonly property var dockApps: DockService.items

        Row {
            anchors.verticalCenter: parent.verticalCenter
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(parent.width, 46 + 8 + (summaryDock.dockApps.length > 0 ? 9 : 0) + summaryDockRow.width)
            spacing: 8

            Rectangle {
                id: dockLauncherBtn

                anchors.verticalCenter: parent.verticalCenter
                width: 44
                height: 44
                radius: Theme.radiusSmall
                color: dockLauncherMouse.containsMouse
                    ? Theme.surfaceHoverIn(QsWindow.window) : Theme.surfaceIn(QsWindow.window)

                Behavior on color { ColorAnimation { duration: Theme.durationFast } }

                Text {
                    anchors.centerIn: parent
                    text: "󰀻"
                    font.family: Theme.fontMono
                    font.pixelSize: 21
                    color: Theme.textIn(QsWindow.window)
                }

                MouseArea {
                    id: dockLauncherMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: ModuleService.togglePanel("launcher")
                }
            }

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                visible: summaryDock.dockApps.length > 0
                width: 1
                height: 22
                color: Theme.hairlineIn(QsWindow.window)
            }

            Flickable {
                id: dockFlick

                visible: summaryDock.dockApps.length > 0
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, Math.min(summaryDockRow.width, summaryDock.width - 64))
                height: 54
                contentWidth: summaryDockRow.width
                contentHeight: 54
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.HorizontalFlick

                WheelHandler {
                    onWheel: event => {
                        const delta = event.angleDelta.y !== 0 ? event.angleDelta.y : event.angleDelta.x
                        const maxX = Math.max(0, dockFlick.contentWidth - dockFlick.width)
                        dockFlick.contentX = Math.max(0, Math.min(maxX, dockFlick.contentX - delta * 0.5))
                        event.accepted = true
                    }
                }

                Row {
                    id: summaryDockRow
                    height: 54
                    spacing: 2

                    Repeater {
                        model: summaryDock.dockApps

                        Item {
                            id: dockTile

                            required property var modelData

                            readonly property string iconSource: modelData.icon
                                ? Theme.appIcon(modelData.icon) : ""

                            width: 44
                            height: 54

                            Rectangle {
                                anchors.centerIn: parent
                                anchors.verticalCenterOffset: -2
                                width: 42
                                height: 42
                                radius: Theme.radiusSmall
                                color: dockTileMouse.containsMouse
                                    ? Theme.surfaceHoverIn(QsWindow.window) : "transparent"
                                scale: dockTileMouse.containsMouse ? 1.12 : 1.0

                                Behavior on scale { NumberAnimation { duration: Theme.durationFast; easing.type: Theme.easing } }
                                Behavior on color { ColorAnimation { duration: Theme.durationFast } }

                                Image {
                                    id: appPic
                                    anchors.centerIn: parent
                                    width: 34
                                    height: 34
                                    source: dockTile.iconSource
                                    sourceSize: Qt.size(68, 68)
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true
                                    asynchronous: true
                                    visible: dockTile.iconSource !== "" && status === Image.Ready
                                }

                                Text {
                                    anchors.centerIn: parent
                                    visible: !appPic.visible
                                    text: "󰀻"
                                    font.family: Theme.fontMono
                                    font.pixelSize: 20
                                    color: Theme.textMutedIn(QsWindow.window)
                                }
                            }

                            Rectangle {
                                anchors.bottom: parent.bottom
                                anchors.horizontalCenter: parent.horizontalCenter
                                visible: dockTile.modelData.running
                                width: dockTile.modelData.active ? 10 : 4
                                height: 3
                                radius: 1.5
                                color: dockTile.modelData.active
                                    ? Theme.accent : Theme.textMutedIn(QsWindow.window)
                            }

                            MouseArea {
                                id: dockTileMouse
                                anchors.fill: parent
                                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: mouse => {
                                    if (mouse.button === Qt.RightButton) {
                                        const pt = dockTile.mapToItem(root, dockTile.width / 2, dockTile.height + 6)
                                        root.openDockMenu(dockTile.modelData, pt.x, pt.y)
                                    } else if (mouse.button === Qt.MiddleButton) {
                                        DockService.launch(dockTile.modelData)
                                    } else {
                                        DockService.activate(dockTile.modelData)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.bottomMargin: -5
            height: 1
            color: Theme.hairlineIn(QsWindow.window)
        }
    }

    // ── FACE ────────────────────────────────────────────────────────────────

    Item {
        id: slot

        x: root.margin
        y: root.dockOffset + root.margin
        width: root.square
        height: root.square
        visible: root.face !== "clock"

        MouseArea {
            anchors.fill: parent
            enabled: root.face !== "privacy"
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: root.press(root.face)
        }

        // Drawn once loaded: a parent hidden on its own `visible` would never
        // show the picture that decides it.
        readonly property bool cover: mediaCover.ready

        CoverArt {
            id: mediaCover

            anchors.fill: parent
            visible: root.face === "media" && slot.cover
        }

        Glyph {
            visible: root.face === "media" && !slot.cover
            text: "󰎇"
            font.pixelSize: Math.round(slot.width * 0.78)
        }

        RingIndicator {
            anchors.fill: parent
            anchors.margins: 6
            visible: root.face === "timer"
            thickness: 10
            progress: TimerService.progress
            trackColor: Theme.indicatorDimIn(QsWindow.window)
            fillColor: TimerService.tint
        }

        // The dot, and a faint ring round it for the room it would fill.
        Rectangle {
            anchors.centerIn: parent
            visible: root.face === "recorder"
            width: Math.round(slot.width * 0.86)
            height: width
            radius: width / 2
            color: "transparent"
            border.width: 3
            border.color: Theme.indicatorBad
            opacity: 0.35
        }

        Rectangle {
            anchors.centerIn: parent
            visible: root.face === "recorder"
            width: Math.round(slot.width * 0.5)
            height: width
            radius: width / 2
            color: Theme.indicatorBad
        }

        Glyph {
            visible: root.face === "machine"
            text: VmService.mark(root.machine?.os ?? "")
            font.pixelSize: Math.round(slot.width * 0.82)
        }

        Glyph {
            visible: root.face === "weather"
            text: WeatherService.glyph
            font.pixelSize: Math.round(slot.width * 0.86)
            color: weatherArt.shown ? "transparent" : Theme.text

            WeatherArt {
                id: weatherArt

                name: WeatherService.icon
            }
        }

        Row {
            anchors.centerIn: parent
            visible: root.face === "privacy"
            spacing: 4

            Repeater {
                model: root.privacyMarks

                Text {
                    required property var modelData

                    text: modelData.glyph
                    font.family: Theme.fontMono
                    font.pixelSize: Math.round(slot.width
                        * (root.privacyMarks.length > 2 ? 0.34 : root.privacyMarks.length > 1 ? 0.48 : 0.72))
                    color: modelData.tint
                }
            }
        }
    }

    Column {
        anchors.left: slot.right
        anchors.leftMargin: 16
        anchors.right: time.left
        anchors.rightMargin: 28
        anchors.verticalCenter: slot.verticalCenter
        visible: root.face !== "clock"
        spacing: 4

        Text {
            width: parent.width
            text: root.title(root.face)
            elide: Text.ElideRight
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSizeMedium
            font.weight: Font.Bold
            color: Theme.textIn(QsWindow.window)
        }

        // Under the music's title, the line being sung once there is one.
        Text {
            id: line

            width: parent.width
            visible: text !== ""
            text: root.lyric !== "" ? root.lyric : root.value(root.face)
            elide: Text.ElideRight
            wrapMode: root.lyric !== "" ? Text.Wrap : Text.NoWrap
            maximumLineCount: 2
            font.family: root.face === "timer" ? Theme.fontMono : Theme.fontFamily
            font.pixelSize: Theme.fontSizeRegular
            color: root.lyric !== "" ? Theme.textIn(QsWindow.window) : Theme.textMutedIn(QsWindow.window)

            onTextChanged: {
                if (root.lyric !== "")
                    turn.restart()
            }

            NumberAnimation {
                id: turn
                target: line
                property: "opacity"
                from: 0
                to: 1
                duration: Theme.durationMedium
                easing.type: Theme.easing
            }
        }

        Item {
            width: 1
            height: 10
            visible: controls.visible
        }

        Row {
            id: controls

            visible: ["media", "timer", "machine", "recorder"].includes(root.face)
            spacing: 8

            Control {
                visible: root.face === "media"
                glyph: "󰒮"
                size: 17
                live: MediaService.canPrevious
                onPressed: MediaService.previous()
            }

            Control {
                visible: root.face === "media"
                glyph: MediaService.playing ? "󰏤" : "󰐊"
                size: 22
                live: MediaService.canToggle
                onPressed: MediaService.toggle()
            }

            Control {
                visible: root.face === "media"
                glyph: "󰒭"
                size: 17
                live: MediaService.canNext
                onPressed: MediaService.next()
            }

            Control {
                visible: root.face === "timer"
                glyph: "󰑐"
                size: 17
                onPressed: TimerService.restart()
            }

            Control {
                visible: root.face === "timer"
                glyph: TimerService.paused ? "󰐊" : "󰏤"
                size: 22
                onPressed: TimerService.toggle()
            }

            Control {
                visible: root.face === "timer"
                glyph: "󰅖"
                size: 17
                onPressed: TimerService.cancel()
            }

            Control {
                visible: root.face === "machine"
                glyph: "󰍹"
                size: 17
                onPressed: VmService.open(root.machine?.name ?? "")
            }

            Control {
                visible: root.face === "machine"
                glyph: root.machine?.paused ? "󰐊" : "󰏤"
                size: 22
                onPressed: root.machine?.paused ? VmService.resume(root.machine.name)
                                                : VmService.pause(root.machine?.name ?? "")
            }

            Control {
                visible: root.face === "machine"
                glyph: "󰐥"
                size: 17
                onPressed: VmService.stop(root.machine?.name ?? "")
            }

            Control {
                visible: root.face === "recorder"
                glyph: "󰓛"
                size: 22
                onPressed: RecorderService.stop()
            }
        }
    }

    // The same block, in the same place, in every face; beside the five days
    // the time alone, since they say the date.
    Clock {
        id: time

        dated: root.face !== "clock"
        x: root.width - width - root.margin - 4
        anchors.verticalCenter: slot.verticalCenter
    }

    // Nothing running and no weather: five days where the square and its
    // words would be, today in the middle, its short name over its date and
    // lit, the others a letter over a date, dim.
    // Spread from the face's margin to the time, so the first day's ink
    // starts as far from the edge as the time's ends; and set a little low,
    // since the figures have no descenders and the box's room is below them.
    Row {
        id: week

        readonly property real used: {
            let total = 0
            for (const child of week.children)
                total += child.width
            return total
        }

        anchors.left: parent.left
        anchors.leftMargin: root.margin + 4
        anchors.right: time.left
        anchors.rightMargin: 28
        anchors.verticalCenter: slot.verticalCenter
        anchors.verticalCenterOffset: 3
        spacing: Math.max(0, (week.width - week.used) / 4)
        visible: root.face === "clock"

        Repeater {
            model: 5

            Column {
                id: day

                required property int index

                readonly property date date: {
                    const shown = new Date(clock.date)
                    shown.setDate(shown.getDate() + day.index - 2)
                    return shown
                }
                readonly property bool today: day.index === 2
                readonly property string name: root.locale.toString(day.date, "ddd")
                    .replace(".", "").toUpperCase()

                spacing: 4

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: day.today ? day.name : day.name.charAt(0)
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Font.Bold
                    color: day.today ? Theme.accent : Theme.textMutedIn(QsWindow.window)
                    opacity: day.today ? 1 : 0.7
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: day.date.getDate()
                    font.family: Theme.fontFamily
                    font.pixelSize: day.today ? 34 : 22
                    font.weight: day.today ? Font.Black : Font.DemiBold
                    color: day.today ? Theme.textIn(QsWindow.window) : Theme.textMutedIn(QsWindow.window)
                    opacity: day.today ? 1 : 0.55
                }
            }
        }
    }

    // ── STRIP ───────────────────────────────────────────────────────────────

    // Everything else running, one chip each: the island's mark, the name
    // and a reading. A chip does what that thing's mark does at rest.
    Row {
        x: root.margin + 4
        y: root.dockOffset + ModuleService.glanceFaceHeight - root.margin + 14
        height: 24
        spacing: 22

        Repeater {
            model: ModuleService.glanceStrip

            Item {
                id: chip

                required property string modelData

                width: content.width
                height: 24

                MouseArea {
                    anchors.fill: parent
                    enabled: chip.modelData !== "privacy"
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: root.press(chip.modelData)
                }

                Row {
                    id: content

                    height: 24
                    spacing: 8

                    Item {
                        anchors.verticalCenter: parent.verticalCenter
                        width: chip.modelData === "privacy" ? privacyChip.width : 24
                        height: 24

                        Rectangle {
                            anchors.centerIn: parent
                            visible: chip.modelData === "recorder"
                            width: 10
                            height: 10
                            radius: 5
                            color: Theme.indicatorBad
                        }

                        Row {
                            id: privacyChip

                            anchors.centerIn: parent
                            visible: chip.modelData === "privacy"
                            spacing: 2

                            Repeater {
                                model: root.privacyMarks

                                Text {
                                    required property var modelData

                                    text: modelData.glyph
                                    font.family: Theme.fontMono
                                    font.pixelSize: Theme.fontSizeMedium
                                    color: modelData.tint
                                }
                            }
                        }

                        RingIndicator {
                            anchors.centerIn: parent
                            visible: chip.modelData === "timer"
                            width: 16
                            height: 16
                            thickness: 2
                            progress: TimerService.progress
                            trackColor: Theme.indicatorDimIn(QsWindow.window)
                            fillColor: TimerService.tint
                        }

                        Text {
                            anchors.centerIn: parent
                            visible: chip.modelData === "machine"
                            text: VmService.mark(root.machine?.os ?? "")
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.fontSizeMedium
                            color: Theme.textIn(QsWindow.window)
                        }
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, 150)
                        elide: Text.ElideRight
                        text: root.title(chip.modelData)
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeRegular
                        font.weight: Font.DemiBold
                        color: Theme.textIn(QsWindow.window)
                    }

                    // Three or more, the readings that are words give way.
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: ModuleService.glanceStrip.length < 3
                            || chip.modelData === "recorder" || chip.modelData === "timer"
                        width: Math.min(implicitWidth, 110)
                        elide: Text.ElideRight
                        text: chip.modelData === "recorder" ? RecorderService.display
                            : root.value(chip.modelData)
                        font.family: chip.modelData === "recorder" || chip.modelData === "timer"
                            ? Theme.fontMono : Theme.fontFamily
                        font.pixelSize: Theme.fontSizeRegular
                        color: Theme.textMutedIn(QsWindow.window)
                    }
                }
            }
        }
    }

    // ── PIECES ──────────────────────────────────────────────────────────────

    // A mark drawn in the square at the size it is given.
    component Glyph: Text {
        anchors.centerIn: parent
        font.family: Theme.fontMono
        color: Theme.textIn(QsWindow.window)
    }

    // The time in the heaviest weight, the day and the date under it in
    // capitals.
    component Clock: Column {
        id: face

        // Off beside the five days, which already say the day and the date.
        property bool dated: true

        // Its own width, since its lines hang from its right edge.
        width: Math.max(hour.implicitWidth, face.dated ? weekday.implicitWidth : 0,
                        face.dated ? date.implicitWidth : 0)
        spacing: -6

        Text {
            id: hour
            anchors.right: parent.right
            text: Tr.date(clock.date, SettingsService.clockFormat)
            font.family: Theme.fontFamily
            font.pixelSize: 62
            font.weight: Font.Black
            color: Theme.textIn(QsWindow.window)
        }

        Text {
            id: weekday
            visible: face.dated
            anchors.right: parent.right
            text: root.locale.toString(clock.date, "dddd").toUpperCase()
            font.family: Theme.fontFamily
            font.pixelSize: 20
            font.weight: Font.Black
            color: Theme.textIn(QsWindow.window)
        }

        Text {
            id: date
            visible: face.dated
            anchors.right: parent.right
            text: root.locale.toString(clock.date, "d MMMM").toUpperCase()
            font.family: Theme.fontFamily
            font.pixelSize: 15
            font.weight: Font.Black
            color: Theme.textMutedIn(QsWindow.window)
        }
    }

    // A player control: its glyph, lit under the pointer.
    property var _menuItem: null
    property real _menuX: 0
    property real _menuY: 0

    function openDockMenu(entry: var, px: real, py: real): void {
        root._menuItem = entry
        root._menuX = px
        root._menuY = py
        dockCtxPopup.visible = true
    }

    PopupWindow {
        id: dockCtxPopup
        visible: false
        color: "transparent"
        implicitWidth: dockCtxMenu.implicitWidth + 8
        implicitHeight: dockCtxMenu.implicitHeight + 8
        anchor.window: QsWindow.window
        anchor.rect.x: {
            const p = root.mapToItem(null, root._menuX, root._menuY)
            return Math.max(4, Math.round(p.x - implicitWidth / 2))
        }
        anchor.rect.y: {
            const p = root.mapToItem(null, root._menuX, root._menuY)
            return Math.max(4, Math.round(p.y))
        }

        DockMenu {
            id: dockCtxMenu
            x: 4
            y: 4
            item: root._menuItem ?? ({ id: "", name: "", windows: [], running: false, pinned: false, active: false })
            onClosed: dockCtxPopup.visible = false
        }
    }

    component Control: Item {
        id: control

        property string glyph: ""
        property int size: 20
        property bool live: true
        signal pressed()

        width: control.size + 16
        height: width
        opacity: control.live ? 1 : 0.35

        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: Theme.surfaceHoverIn(QsWindow.window)
            opacity: mouse.containsMouse && control.live ? 1 : 0

            Behavior on opacity { NumberAnimation { duration: Theme.durationFast } }
        }

        Text {
            anchors.centerIn: parent
            text: control.glyph
            font.family: Theme.fontMono
            font.pixelSize: control.size
            color: Theme.textIn(QsWindow.window)
        }

        MouseArea {
            id: mouse

            anchors.fill: parent
            enabled: control.live
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: control.pressed()
        }
    }
}
