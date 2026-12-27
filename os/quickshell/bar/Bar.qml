// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   B A R                                                                  │
// │   the bar · the island and its two sides, in three styles                │
// │                                                                          │
// │   github.com/andreumassanet/impasto                                      │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland

import "../theme"
import "../services"
import "./widgets"
import "./modules"
import "./island"
import "./island/controls"
import "../components"
import "../dock"

// The island in the middle and the two sides (`SettingsService.barZone`), in
// one of three styles:
//
//   grouped   the sides sit against the island and move aside as it grows
//   spread    the sides sit at the screen edges and hold still
//   island    everything in one capsule; the band morphs into whatever the
//             island opens
//
// Every detail opens in the island. The window is full-screen and never
// resizes; the input mask covers the bar and the island, and a focus grab
// closes the island on any click outside it.
//
// ── ONE PER SCREEN, ONE LIVE ────────────────────────────────────────────────
//
// There is one of these on every screen and exactly one of them is `live`:
// the screen being worked on. The live bar opens panels, holds the keyboard
// and shows whatever arrives; the rest are the same bar with the island at
// rest, which is what the other screens were already drawing. So the island
// crossing screens is a flag changing hands — nothing is built, nothing is
// torn down, and what is under the pointer is always the one that answers it.
PanelWindow {
    id: root
    CornerGuard {}

    // Named for the blur behind it (`windowrules.lua`), which shows only
    // through a ground that is not solid.
    WlrLayershell.namespace: "impasto-bar"
    // A request for root rises over a full-screen window, which covers the
    // top layer; the bar goes back down once it is answered.
    WlrLayershell.layer: island.state.openPanel === "auth" && island.expanded
        ? WlrLayer.Overlay : WlrLayer.Top
    // What is drawn here takes the island's glass (`Theme.surfaceIn`).
    readonly property bool isBar: true
    readonly property bool glassy: true
    readonly property string groundStyle: Theme.surfaceStyle
    readonly property bool bottomTaskbar: SettingsService.barLayout === "taskbar"
    readonly property bool taskbarOnBottom: SettingsService.barEdge !== "top"
    readonly property bool taskbarFloatingIsland: root.bottomTaskbar
        && (island.expanded || island.state.layer !== island.state.layerModules || HermesService.islandAiActive)

    readonly property alias island: island

    // Whether this is the screen being worked on (`shell.qml`). Everything
    // below that touches state the whole shell shares is gated on it, because
    // every screen runs a copy of this file.
    required property bool live

    // Whether this one is drawn at all. The surface is on every screen
    // either way and the reserve is `BarReserve`'s, which never moves, so a
    // desk set to one bar costs no window a re-tile when a hand crosses.
    readonly property bool painted: root.live || SettingsService.barEverywhere

    // The compositor's focus follows the pointer, so by the time anything here
    // is clicked this screen is already the live one. Said outright for the
    // case that is not a journey across the screen: a pointer warped onto the
    // bar, or a compositor not set to follow it.
    signal claimed()

    // Distance from the screen edge to the ends. Matches the compositor's
    // outer gap so the bar lines up with tiled windows.
    readonly property int edgeMargin: SettingsService.barSideMargin

    readonly property string style: SettingsService.barStyle
    readonly property bool spread: root.style === "spread"
    // The bezel is one capsule too, spanning the top edge.
    readonly property bool unified: root.style === "island" || root.style === "bezel"
    // The sides on the wallpaper, without capsules; not in one capsule, whose
    // band is the sides' ground.
    readonly property bool bare: !root.unified && SettingsService.barSides === "bare"
    readonly property bool grouped: !root.spread && !root.unified

    // The bezel: the band is the top of the screen's frame, out to both
    // edges, with the screen's corners curving under its ends. It never
    // moves: what the island shows drops out of its middle.
    readonly property bool edgeToEdge: root.style === "bezel"

    readonly property bool holding: island.expanded

    // Maximum panel width. Spread, the sides stay put, so a panel gets the room
    // between them, unless it is wider than that: then they hide as grouped
    // sides do and it gets the whole bar, like everywhere else. A narrow
    // screen with a full bar would otherwise cut a panel's columns off.
    readonly property int roomBetween: root.width - 2 * (root.edgeMargin
        + Math.max(leftZone.width, rightZone.width) + Theme.capsuleSpacing)
    readonly property bool crowded: root.spread && island.expanded
        && island.panelSize.width > root.roomBetween
    readonly property int panelRoom: root.spread && !root.crowded
        ? root.roomBetween : root.width - 2 * root.edgeMargin

    // Computed rather than read from `island.x`, which comes from an anchor
    // resolved during layout and would lag a frame behind the width.
    readonly property real islandLeft: (root.width - island.width) / 2
    readonly property real islandRight: root.islandLeft + island.width

    // ── ONE CAPSULE ─────────────────────────────────────────────────────────
    //
    // A band a capsule tall, with the sides at its ends and the island in the
    // middle. When the island shows anything beyond the clock, the band morphs
    // into it and the sides are clipped by its closing ends.

    // Inset of each side from the band's edge, clear of the curve.
    readonly property int hostedInset: 12

    // The same at both ends, so the clock stays centred on the screen.
    readonly property real hostedSlot: root.unified
        ? root.hostedInset + Math.max(leftZone.width, rightZone.width) + Theme.capsuleSpacing * 2
        : 0

    readonly property bool islandAiExpanded: island.active && HermesService.islandAiExpanded
    readonly property bool islandAiGlow: SettingsService.islandAiWidget && (HermesService.islandGlowActive || HermesService.islandAiActive)
    // Glow wraps ENTIRE top bar when combined (one-capsule island without bezel or taskbar);
    // for all other layouts (grouped, spread, notch, bezel, windows taskbar) it wraps ONLY pill/notch.
    readonly property bool glowWholeBar: root.unified && !root.edgeToEdge && !root.bottomTaskbar
    readonly property color aiGlowColor: HermesService.daemonPhase === "speaking"
        ? Theme.green
        : (HermesService.daemonPhase === "listening" ? Theme.blue : Theme.accent)
    readonly property real aiAudioLevel: HermesService.daemonPhase === "listening"
        ? HermesService.daemonSttRms
        : (HermesService.daemonPhase === "speaking" ? HermesService.daemonTtsRms : 0.25)

    // The island's width inside the band, animated on the island's clock so
    // the band widens with it. An OSD or compact AI ticker widens symmetrically
    // without overlapping sides.
    property real restWidth: (island.state.layer === island.state.layerOsd || (HermesService.islandAiActive && !HermesService.islandHasLongText))
        ? Math.max(ModuleService.restWidth, island.size.width)
        : ModuleService.restWidth

    Behavior on restWidth {
        NumberAnimation { duration: Theme.durationMorph; easing.type: Theme.easing }
    }

    // The band at rest: the island's rest width plus a slot for each side.
    readonly property real bodyWidth: {
        if (!root.unified)
            return island.width
        if (root.edgeToEdge)
            return root.width - 2 * root.edgeMargin
        return root.restWidth + 2 * root.hostedSlot
    }

    readonly property real bandRow: Theme.capsuleHeight + island.notchPad

    // The island is showing more than the clock: a panel, a detail, the
    // glance, an expanded AI card/table, or a notification. An OSD fits cleanly
    // in the band without taking over.
    readonly property bool islandTaken: island.expanded
        || root.islandAiExpanded
        || island.state.layer === island.state.layerSummary
        || island.state.layer === island.state.layerNotification
        || root.zen
    readonly property real bodyX: root.edgeToEdge
        ? root.edgeMargin : (root.width - root.bodyWidth) / 2

    // 0 at rest, 1 once the island has taken over the band. Animated on the
    // island's clock and curve so the two land together.
    property real bandInto: root.unified && root.islandTaken ? 1 : 0

    Behavior on bandInto {
        enabled: island.animated
        NumberAnimation { duration: Theme.durationMorph; easing.type: Theme.easing }
    }

    // Interpolates from the rest width to the island's animated width as
    // `bandInto` goes from 0 to 1. Both run on the same curve, so this is one
    // morph with no clock of its own. The max() stops a spring curve's
    // overshoot from making the band narrower than the island.
    readonly property real bandWidth: root.edgeToEdge
        ? root.width
        : root.bandInto === 0 && !root.islandTaken
            ? root.bodyWidth
            : island.width + (root.bodyWidth - root.restWidth) * Math.max(0, 1 - root.bandInto)
    readonly property real bandX: (root.width - root.bandWidth) / 2

    // Attached (notch mode), only the island reaches the screen edge; the
    // sides stay capsules, centred on `laneY`.
    readonly property int islandTopMargin: SettingsService.notched ? 0 : Theme.barTopMargin

    // How far the glass's light from the top reaches down the notch
    // (`GlassSheen`), for the fillets that carry it on.
    readonly property real notchSheen: Theme.glass && !island.paper ? Theme.glassSheenDepth : 0

    // The line everything on the bar is centred on. Attached, the island
    // reaches the screen edge, so its centre is half a margin higher and the
    // sides move up to match.
    readonly property real laneY: SettingsService.notched
        ? Theme.barTopMargin / 2 : Theme.barTopMargin

    readonly property int collapsedHeight: Theme.barBand

    // Grouped, the sides make room for a module detail but hide for a panel.
    // In one capsule they hide whenever the island takes the band, and spread
    // only for a panel too wide to fit between them.
    readonly property bool sidesAway: root.edgeToEdge
        ? root.islandTaken && island.width / 2 > root.width / 2 - root.bodyX - root.hostedSlot
        : root.unified
        ? root.islandTaken
        : root.crowded
            || (island.expanded && root.grouped && island.state.openPanel !== "module")
            || (root.islandAiExpanded && root.grouped)

    anchors {
        top: true
        left: true
        right: true
    }

    // ── SURFACE ─────────────────────────────────────────────────────────────
    //
    // The layer surface is full-screen and never resizes: resizing it on every
    // animation frame makes the bar jitter, because the compositor applies the
    // new size a frame before or after the matching buffer. Input is handled by
    // the mask, which is cheap to change per frame.
    implicitHeight: root.screen.height

    // Input region: the bar's band, plus the island's shape (the band's, in
    // one capsule) with 12 px below it so the bottom edge still counts. The
    // whole screen only while the control centre is being arranged, since
    // blocks are dragged out of the tray card, which moves. Outside clicks are
    // left to the focus grab, so windows under an open panel stay usable.
    readonly property real shapeLeft: root.unified && !root.edgeToEdge
        ? Math.min(root.bandX, root.islandLeft) : root.islandLeft
    readonly property real shapeRight: root.unified && !root.edgeToEdge
        ? Math.max(root.bandX + root.bandWidth, root.islandRight) : root.islandRight
    readonly property bool wholeScreen: root.holding && ControlsService.editing

    // No input at all while desktop widgets are being arranged: dragging one
    // over the bar would move the pointer to this surface, and the desktop
    // would drop the widget. None either where nothing is painted.
    readonly property bool inert: DesktopService.editing || !root.painted || root.away

    // Zen (`barHidden`): the bar waits above the screen and the island comes
    // down only for what it has to show — a panel, a notification, a
    // transient — with the sides left up there. Disabled in bottom taskbar mode.
    readonly property bool zen: SettingsService.barHidden
    readonly property bool called: island.state.layer !== island.state.layerModules
        && island.state.layer !== island.state.layerSummary
    readonly property bool away: root.zen && !root.called

    property var taskbarMenuItem: null
    property real taskbarMenuCenterX: 0

    mask: Region {
        width: root.wholeScreen ? root.width : 0
        height: root.wholeScreen ? root.height : 0
        regions: root.wholeScreen ? [] : [leftRegion, islandRegion, rightRegion, winPreviewRegion, winTaskbarMenuRegion]
    }

    Region {
        id: leftRegion
        x: root.bottomTaskbar ? 0 : (leftZone.x + sides.x)
        y: root.bottomTaskbar ? (root.taskbarOnBottom ? (root.height - Theme.taskbarHeight) : 0) : 0
        width: root.bottomTaskbar
            ? (root.inert ? 0 : root.width)
            : ((root.inert || root.zen || root.sidesAway || !leftZone.visible) ? 0 : leftZone.width)
        height: root.bottomTaskbar
            ? ((root.inert || SettingsService.barHidden) ? 0 : Theme.taskbarHeight)
            : ((root.inert || root.zen || root.sidesAway || !leftZone.visible) ? 0 : Math.max(leftZone.height, root.collapsedHeight))
    }

    Region {
        id: winPreviewRegion
        x: winPreview.shown ? winPreview.x : 0
        y: winPreview.shown ? winPreview.y : 0
        width: (root.bottomTaskbar && !root.inert && winPreview.shown) ? winPreview.width : 0
        height: (root.bottomTaskbar && !root.inert && winPreview.shown) ? winPreview.height : 0
    }

    Region {
        id: winTaskbarMenuRegion
        x: winTaskbarMenu.active ? winTaskbarMenu.x : 0
        y: winTaskbarMenu.active ? winTaskbarMenu.y : 0
        width: (root.bottomTaskbar && !root.inert && winTaskbarMenu.active) ? winTaskbarMenu.width : 0
        height: (root.bottomTaskbar && !root.inert && winTaskbarMenu.active) ? winTaskbarMenu.height : 0
    }

    Region {
        id: islandRegion
        x: root.bottomTaskbar ? island.x : root.shapeLeft
        y: root.bottomTaskbar ? island.y : 0
        width: root.inert ? 0 : (root.bottomTaskbar ? island.width : Math.max(0, root.shapeRight - root.shapeLeft))
        height: root.inert ? 0 : (root.bottomTaskbar ? (island.height + 12) : (root.islandTopMargin + island.height + 12))
    }

    Region {
        id: rightRegion
        x: rightZone.x + sides.x
        y: 0
        width: (root.bottomTaskbar || root.inert || root.zen || root.sidesAway || !rightZone.visible) ? 0 : rightZone.width
        height: (root.bottomTaskbar || root.inert || root.zen || root.sidesAway || !rightZone.visible) ? 0 : Math.max(rightZone.height, root.collapsedHeight)
    }

    // The reserve is `BarReserve.qml`'s, one strip per screen that outlives
    // every bar, so a window holds still while the island changes screens.
    // Ignoring zones is what keeps the bar against the edge: a surface that
    // reserves nothing is pushed below whatever else reserved.
    exclusionMode: ExclusionMode.Ignore
    exclusiveZone: 0
    color: "transparent"

    // ── FOCUS ───────────────────────────────────────────────────────────────
    //
    // On-demand keyboard focus plus a Hyprland focus grab while the island is
    // open. The grab keeps the keyboard here when the pointer crosses a window
    // (with `follow_mouse`, on-demand focus alone loses it), and a click on any
    // other surface clears it, which closes the island. The compositor
    // restores focus when the grab ends. Both stand down while the capture
    // surface is up, so an open panel waits under it instead of closing, and
    // while the session is locked, where a grab would keep the keyboard from
    // the other screens' lock.
    readonly property bool holdsKeyboard: root.live && island.expanded
        && !CaptureService.active && !LockService.locked

    WlrLayershell.keyboardFocus: root.holdsKeyboard
        ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    HyprlandFocusGrab {
        active: root.holdsKeyboard || (root.live && root.taskbarMenuItem !== null && !CaptureService.active && !LockService.locked)
        windows: [root]
        onCleared: {
            root.taskbarMenuItem = null
            root.dismiss()
        }
    }

    onBottomTaskbarChanged: if (!root.bottomTaskbar) root.taskbarMenuItem = null

    HoverHandler {
        onHoveredChanged: if (hovered) root.claimed()
    }

    // ── OPENING A DETAIL ────────────────────────────────────────────────────
    //
    // Every activation on the bar comes through here
    // (`ModuleService.activate`). Clicking the open module again closes it; any
    // other replaces it.
    function activate(id: string): void {
        if (ModuleService.openId === id) {
            root.dismiss()
            return
        }

        // Always in the island, whatever the style or screen.
        ModuleService.openHost = "island"
        ModuleService.openId = id
        island.open("module")
    }

    function dismiss(): void {
        if (island.expanded)
            island.close()
        ModuleService.close()
    }

    // Every bar hears these; only the live one answers, since the panel opens
    // in its island.
    Connections {
        target: ModuleService
        enabled: root.live

        function onActivationRequested(id: string): void {
            root.activate(id)
        }

        // Bar buttons for panels (launcher, overview) toggle them.
        function onPanelToggled(panel: string): void {
            island.toggle(panel)
        }

        // The service closed the detail, e.g. the player went away.
        function onOpenIdChanged(): void {
            if (ModuleService.openId === "" && island.state.openPanel === "module")
                island.close()
        }
    }

    // Lets a bar button stay lit while its panel is open. One writer: the
    // live bar, since two bars binding the same property is a conflict.
    Binding {
        target: ModuleService
        property: "shownPanel"
        value: island.state.openPanel
        when: root.live
    }

    Connections {
        target: island.state

        // The island left the detail (Escape, a click outside, another panel).
        function onOpenPanelChanged(): void {
            if (island.state.openPanel !== "module" && ModuleService.openHost === "island")
                ModuleService.close()
        }
    }

    // Clicks on the bar outside the open island or menu close them. The bar is
    // inside the focus grab, so the grab never sees them.
    MouseArea {
        anchors.fill: parent
        enabled: root.holding || root.taskbarMenuItem !== null
        onClicked: {
            root.taskbarMenuItem = null
            root.dismiss()
        }
    }

    // ── THE FACE ────────────────────────────────────────────────────────────
    //
    // Everything this bar draws. The surface stays on every screen whatever
    // `barEverywhere` says, so the reserve never moves and no window is ever
    // re-tiled by a hand crossing; what the setting decides is only whether
    // this is painted. Nothing is built or torn down either way.
    Item {
        id: face

        width: parent.width
        height: parent.height
        y: root.away ? -2 * root.collapsedHeight : 0
        visible: root.painted || face.opacity > 0
        opacity: root.painted ? 1 : 0

        Behavior on opacity {
            NumberAnimation { duration: Theme.durationFast; easing.type: Theme.easing }
        }

        Behavior on y {
            NumberAnimation { duration: Theme.durationMedium; easing.type: Theme.easing }
        }

        // ── SHADOW ──────────────────────────────────────────────────────────────
        //
        // The window shadow's numbers, on its own setting (`barShadow`). The
        // band, the island and the notch fillets touch, so they share one
        // flattened layer; separate shadows would draw a seam where they
        // overlap. The side capsules cast their own (`BarZone`).
        //
        // Cast from a copy of the shapes: layering the real bar would re-blur the
        // full-screen surface every time the clock or the spectrum repaints.
        //
        // The copy is grown by `Theme.shadowBarSpread` and blurred. MultiEffect's
        // `shadowEnabled` would also draw the source, showing the enlarged copy as
        // a black rim. `layer.effect` rather than a hidden `source` item, which
        // does not work inside a Repeater.
        Loader {
            anchors.fill: parent
            active: Theme.barShadowShown && !root.bottomTaskbar && root.width > 0 && root.height > 0
            sourceComponent: shadowBody
        }

        Component {
            id: shadowBody

            // Under a ground that lets the screen through, the shapes are cut
            // out of their shadow, so it falls outside them and does not show
            // through.
            Item {
                layer.enabled: !Theme.solid
                layer.effect: MultiEffect {
                    maskEnabled: true
                    maskInverted: true
                    maskSource: cutout
                    maskThresholdMin: 0.5
                    maskSpreadAtMin: 1
                }

                Item {
                    id: cutout

                    anchors.fill: parent
                    visible: false
                    layer.enabled: !Theme.solid

                    Rectangle {
                        x: band.x
                        y: SettingsService.notched ? 0 : band.y
                        width: band.width
                        height: band.y + band.height - y
                        radius: band.radius
                        topLeftRadius: band.topLeftRadius
                        topRightRadius: band.topRightRadius
                        // Not `visible`: inside the hidden source it reads false
                        // and the band is left out of the mask.
                        opacity: root.unified && !root.edgeToEdge ? 1 : 0
                    }

                    // Attached, the shadow runs up to the screen's edge, so the
                    // cut does too while the island slides up into the notch.
                    Rectangle {
                        x: root.islandLeft
                        y: SettingsService.notched ? 0 : island.y
                        width: island.width
                        height: island.y + island.height - y
                        radius: island.radius
                        topLeftRadius: SettingsService.notched ? 0 : island.topLeftRadius
                        topRightRadius: SettingsService.notched ? 0 : island.topRightRadius
                        opacity: root.edgeToEdge ? 0 : 1
                    }

                    // The bezel cuts its whole silhouette out, corners and drop.
                    BezelShape {
                        width: root.width
                        height: root.height
                        opacity: root.edgeToEdge ? 1 : 0
                        bandHeight: band.height
                        corner: bezelEdge.corner
                        dropLeft: drop.x
                        dropRight: drop.x + drop.width
                        dropDepth: drop.visible ? drop.depth : 0
                        dropRadius: island.radius
                        color: "black"
                    }

                    Repeater {
                        model: [notchLeft, notchRight]

                        NotchFillet {
                            required property var modelData

                            x: modelData.x
                            y: modelData.y
                            width: modelData.width
                            height: modelData.height
                            opacity: modelData.visible && !root.edgeToEdge ? 1 : 0
                            mirrored: modelData.mirrored
                            color: "black"
                        }
                    }
                }

                Item {
                    id: caster

                    // Attached, the layer runs above the screen by the blur's reach and
                    // the shapes run up into it, so the blur reads the notch as going on
                    // past the edge and the shadow keeps its weight up to the top.
                    anchors.fill: parent
                    anchors.topMargin: -caster.pad
                    opacity: Theme.shadowOpacity

                    layer.enabled: true
                    layer.effect: MultiEffect {
                        blurEnabled: true
                        blur: 1
                        blurMax: Theme.shadowBarRange - Theme.shadowBarSpread
                    }

                    readonly property int spread: Theme.shadowBarSpread
                    readonly property int pad: SettingsService.notched ? Theme.shadowBarRange : 0

                    Rectangle {
                        x: band.x - caster.spread
                        y: band.y - caster.spread
                        width: band.width + 2 * caster.spread
                        height: band.height + 2 * caster.spread + caster.pad
                        radius: band.radius + caster.spread
                        topLeftRadius: band.topLeftRadius > 0 ? band.topLeftRadius + caster.spread : 0
                        topRightRadius: band.topRightRadius > 0 ? band.topRightRadius + caster.spread : 0
                        visible: body.visible && !root.edgeToEdge
                        color: Theme.shadowColor
                    }

                    Rectangle {
                        x: root.islandLeft - caster.spread
                        y: island.y - caster.spread
                        width: island.width + 2 * caster.spread
                        height: island.height + 2 * caster.spread + caster.pad
                        radius: island.radius + caster.spread
                        topLeftRadius: island.topLeftRadius > 0 ? island.topLeftRadius + caster.spread : 0
                        topRightRadius: island.topRightRadius > 0 ? island.topRightRadius + caster.spread : 0
                        visible: !root.edgeToEdge
                        color: Theme.shadowColor
                    }

                    // The bezel casts from its whole silhouette, moved down by
                    // the spread: its top and sides are the screen's edges.
                    BezelShape {
                        y: caster.pad + caster.spread
                        width: root.width
                        height: root.height
                        visible: root.edgeToEdge && body.visible
                        bandHeight: band.height
                        corner: bezelEdge.corner
                        dropLeft: drop.x
                        dropRight: drop.x + drop.width
                        dropDepth: drop.visible ? drop.depth : 0
                        dropRadius: island.radius
                        color: Theme.shadowColor
                    }

                    // The fillets grown by the spread as the rectangles are: the same
                    // centre, a radius short by the spread, and a strip for the top
                    // edge moved up by it. Past the tip the strip runs on along the
                    // edge and fades out, or the shadow down the curve stops square
                    // where the curve meets the edge.
                    Repeater {
                        model: [notchLeft, notchRight]

                        Item {
                            required property var modelData

                            x: modelData.x
                            y: caster.pad + modelData.y
                            width: modelData.width
                            height: modelData.height
                            visible: modelData.visible && !root.edgeToEdge
                            opacity: modelData.opacity

                            // Solid only: along the edge of the screen a
                            // see-through notch would show it as a stain.
                            Rectangle {
                                y: -caster.pad
                                visible: Theme.solid
                                width: parent.width
                                height: caster.pad + caster.spread
                                color: Theme.shadowColor
                            }

                            Rectangle {
                                id: tail

                                readonly property bool mirrored: parent.modelData.mirrored

                                x: mirrored ? -width : parent.width
                                y: -caster.pad
                                visible: Theme.solid
                                width: parent.width * 2
                                height: caster.pad + caster.spread
                                gradient: Gradient {
                                    orientation: Gradient.Horizontal
                                    GradientStop { position: 0; color: tail.mirrored ? "transparent" : Theme.shadowColor }
                                    GradientStop { position: 1; color: tail.mirrored ? Theme.shadowColor : "transparent" }
                                }
                            }

                            NotchFillet {
                                x: parent.modelData.mirrored ? 0 : caster.spread
                                y: caster.spread
                                width: Math.max(0, parent.width - caster.spread)
                                height: Math.max(0, parent.height - caster.spread)
                                mirrored: parent.modelData.mirrored
                                color: Theme.shadowColor
                            }
                        }
                    }

                }
            }
        }

        // ── BAND ────────────────────────────────────────────────────────────────
        //
        // Two shapes of the same black: the band, and the island on top of it.
        // Neither has an outline, which would draw the seam between them.
        Item {
            id: body

            anchors.fill: parent
            visible: !root.bottomTaskbar && root.unified

            // Grows with the island; at rest both share height and radius.
            Rectangle {
                id: band

                x: root.bandX
                y: root.islandTopMargin
                width: root.bandWidth
                height: root.edgeToEdge ? root.bandRow : Math.max(root.bandRow, island.height)
                radius: island.radius
                topLeftRadius: SettingsService.notched ? 0 : band.radius
                topRightRadius: SettingsService.notched ? 0 : band.radius
                // Edge to edge, the screen's corners round it off below, so
                // its own ends come in square and round as it draws in.
                bottomLeftRadius: root.edgeToEdge ? 0 : band.radius
                bottomRightRadius: root.edgeToEdge ? 0 : band.radius
                color: island.surfaceColor

                Behavior on color { ColorAnimation { duration: Theme.durationFast } }

                // The band is the ground here, so it carries the glass.
                GlassSheen {
                    shape: band
                    visible: Theme.glass && !island.paper
                    edges: !SettingsService.notched
                }

                // Clicking the band opens the island; right-click opens bar menu.
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: mouse => {
                        if (mouse.button === Qt.RightButton) {
                            barContextMenu.menuX = mouse.x
                            barContextMenu.menuY = band.y + band.height + 6
                            barContextMenu.visible = true
                        } else {
                            barContextMenu.visible = false
                            island.open("controls")
                        }
                    }
                }
            }

            // Drag-to-Snap drop zone: moving a floating window into the top-center
            // Dynamic Island reveals Windows-11-style floating snap layouts.
            Item {
                id: snapDropZone
                x: Math.max(0, root.islandLeft - 36)
                y: 0
                width: Math.max(200, island.width + 72)
                height: 18
                z: 20

                property double lastTopMoveMs: 0

                function activeWindowFloating(): bool {
                    const addr = HyprlandService.focusedAddress
                    if (!addr) return false
                    const list = HyprlandService.clients || []
                    const hit = list.find(c => c && c.address === addr)
                    return !!(hit && hit.floating)
                }

                HoverHandler {
                    id: snapZoneHover
                    onHoveredChanged: {
                        if (hovered) {
                            const nearRecent = (Date.now() - snapDropZone.lastTopMoveMs) < 900
                            if (snapDropZone.activeWindowFloating() && nearRecent) {
                                island.open("snap")
                            }
                        }
                    }
                }

                Connections {
                    target: Hyprland
                    function onRawEvent(event): void {
                        if (!event) return
                        const n = String(event.name || "")
                        if (n === "movewindowv2" || n === "changefloatingmode" || n === "windowtitlev2") {
                            snapDropZone.lastTopMoveMs = Date.now()
                            if (snapZoneHover.hovered && snapDropZone.activeWindowFloating())
                                island.open("snap")
                        }
                    }
                }
            }

            PopupWindow {
                id: barContextMenu
                property real menuX: 0
                property real menuY: 46
                visible: false
                color: "transparent"
                implicitWidth: 210
                implicitHeight: barCtxCol.implicitHeight + 12
                anchor.window: root
                anchor.rect.x: Math.max(8, Math.min(root.width - implicitWidth - 8, Math.round(barContextMenu.menuX - implicitWidth / 2)))
                anchor.rect.y: Math.round(barContextMenu.menuY)

                Rectangle {
                    anchors.fill: parent
                    radius: Theme.radiusMedium
                    color: Theme.island
                    border.width: 1
                    border.color: Theme.border

                    Column {
                        id: barCtxCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 6
                        spacing: 2

                        Repeater {
                            model: [
                                { id: "aichat", label: "Open Atrium AI", icon: "󰚩" },
                                { id: "controls", label: "Control Center", icon: "󰒓" },
                                { id: "snap", label: "Snap Window Layouts", icon: "󰕮" },
                                { id: "appearance", label: "Appearance & Wallpaper", icon: "󰸉" },
                                { id: "edit", label: "Edit Bar Controls", icon: "󰏫" },
                                { id: "settings", label: "Bar Settings", icon: "󰍜" }
                            ]
                            delegate: Rectangle {
                                id: ctxRow
                                required property var modelData
                                width: barCtxCol.width
                                height: 30
                                radius: 6
                                color: ctxMouse.containsMouse ? Theme.surfaceHover : "transparent"

                                Row {
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: parent.left
                                    anchors.leftMargin: 10
                                    spacing: 9

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: ctxRow.modelData.icon
                                        font.family: Theme.fontMono
                                        font.pixelSize: 13
                                        color: Theme.accent
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: ctxRow.modelData.label
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 12
                                        color: Theme.text
                                    }
                                }

                                MouseArea {
                                    id: ctxMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        barContextMenu.visible = false
                                        switch (ctxRow.modelData.id) {
                                        case "aichat": island.open("aichat"); break
                                        case "controls": island.open("controls"); break
                                        case "snap": island.open("snap"); break
                                        case "appearance": island.open("appearance"); break
                                        case "edit":
                                            island.open("controls")
                                            ControlsService.edit(true)
                                            break
                                        case "settings":
                                            root.settingsRequested()
                                            break
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // The screen's top corners, under the band's ends, when the screen
            // is rounded.
            Repeater {
                model: root.edgeToEdge && SettingsService.screenCorners ? [0, 90] : []

                ScreenCorner {
                    required property int modelData

                    x: modelData === 0 ? band.x : band.x + band.width - width
                    y: band.y + band.height
                    turn: modelData
                    color: island.surfaceColor
                }
            }

            // Edge to edge, the part of the island below the band, in the
            // band's ground, and the two fillets joining it to the band.
            // Starts under the band, not behind it, so a see-through ground is
            // not laid twice. Its curves, and the fillets', never run deeper
            // than the drop itself: a few pixels out of the band is a few
            // pixels of flat edge, not two bumps.
            Rectangle {
                id: drop

                readonly property real depth: island.y + island.height - (band.y + band.height)

                visible: root.edgeToEdge && drop.depth > 0
                x: root.islandLeft
                y: band.y + band.height
                width: island.width
                height: drop.depth
                radius: Math.min(island.radius, drop.depth)
                topLeftRadius: 0
                topRightRadius: 0
                color: band.color
            }

            Repeater {
                model: drop.visible ? [true, false] : []

                NotchFillet {
                    required property bool modelData

                    width: Math.min(Theme.radiusNotch * 2, drop.depth)
                    height: width
                    x: modelData ? drop.x - width : drop.x + drop.width
                    y: drop.y
                    mirrored: modelData
                    color: band.color
                }
            }
        }

        // ── WINDOWS TASKBAR (BOTTOM) ────────────────────────────────────────
        //
        // Full-width bottom taskbar when `desktopPreset === "windows"`:
        // left widgets at the far left, right widgets at the far right, centered
        // launcher + apps, and immediately to the apps' left (across a vertical
        // separator) sits the resting Dynamic Island slot.
        Rectangle {
            id: winTaskbar

            property string previewKey: ""
            readonly property var previewItem: winTaskbar.previewKey !== ""
                ? (DockService.items.find(i => i.key === winTaskbar.previewKey) ?? null)
                : null
            property real previewCenterX: 0
            property bool anyTileHovered: false

            readonly property Timer previewHideTimer: Timer {
                interval: 160
                onTriggered: {
                    if (!winTaskbar.anyTileHovered && !winPreview.hovered)
                        winTaskbar.previewKey = ""
                }
            }

            visible: root.bottomTaskbar && !SettingsService.barHidden
            z: 1
            x: 0
            y: root.taskbarOnBottom ? (root.height - height) : 0
            width: root.width
            height: Theme.taskbarHeight
            color: Theme.dockStyle === "transparent"
                ? "transparent"
                : Qt.alpha(Theme.islandGround, Math.max(0.25, Math.min(1.0, SettingsService.dockOpacity / 100.0)))

            readonly property real centerGroupWidth: ModuleService.restWidth + 25 + winAppsRow.width
            readonly property real minCenterX: winLeftZone.x + winLeftZone.width + 16
            readonly property real maxCenterX: Math.max(
                winTaskbar.minCenterX,
                winRightZone.x - winTaskbar.centerGroupWidth - 16)
            readonly property real centerGroupX: SettingsService.dockAlignment === "start"
                ? winTaskbar.minCenterX
                : Math.max(
                    winTaskbar.minCenterX,
                    Math.min((winTaskbar.width - winTaskbar.centerGroupWidth) / 2, winTaskbar.maxCenterX))
            readonly property real timeX: winTaskbar.centerGroupX
            readonly property real timeY: winTaskbar.y + (height - island.height) / 2

            GlassSheen {
                shape: winTaskbar
                visible: Theme.glass && !island.paper && Theme.dockStyle !== "transparent"
            }

            // 1px taskbar hairline border along the inner screen edge.
            Rectangle {
                visible: Theme.dockStyle !== "transparent"
                anchors.left: parent.left
                anchors.right: parent.right
                y: root.taskbarOnBottom ? 0 : parent.height - 1
                height: 1
                color: Theme.islandRim
            }

            BarZone {
                id: winLeftZone

                visible: root.bottomTaskbar && !SettingsService.barHidden
                anchors.left: parent.left
                anchors.leftMargin: root.edgeMargin
                anchors.verticalCenter: parent.verticalCenter
                entries: SettingsService.barItems("left")
                chromeless: true
            }

            // Resting Dynamic Island time slot & hover/click bridge when expanded.
            Item {
                id: winTimeSlot

                x: winTaskbar.timeX
                y: (parent.height - height) / 2
                width: ModuleService.restWidth
                height: Theme.capsuleHeight

                HoverHandler {
                    id: winTimeHover
                }

                TapHandler {
                    onTapped: island.toggle("controls")
                }

                // Subtle ghost readout while the real Dynamic Island is expanded above.
                Rectangle {
                    anchors.fill: parent
                    radius: height / 2
                    visible: root.taskbarFloatingIsland
                    color: winTimeHover.hovered
                        ? Theme.surfaceHoverIn(root) : Theme.surfaceIn(root)

                    ClockModule {
                        anchors.centerIn: parent
                        opacity: 0.72
                    }
                }
            }

            Rectangle {
                id: winDivider

                x: winTaskbar.centerGroupX + ModuleService.restWidth + 12
                anchors.verticalCenter: parent.verticalCenter
                width: 1
                height: 24
                color: Theme.hairlineIn(root)
            }

            Row {
                id: winAppsRow

                x: winTaskbar.centerGroupX + ModuleService.restWidth + 25
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4

                HoverHandler {
                    id: winAppsHover
                    onHoveredChanged: {
                        if (!hovered) {
                            winTaskbar.anyTileHovered = false
                            winTaskbar.previewHideTimer.restart()
                        }
                    }
                }

                // Windows Start Launcher button (respects Dock Launcher toggle)
                Rectangle {
                    id: winStartBtn

                    visible: DockService.hasLauncher
                    width: Math.max(28, Math.min(48, SettingsService.dockIconSize)) + 2
                    height: Math.max(28, Math.min(48, SettingsService.dockIconSize))
                    radius: Theme.radiusSmall
                    color: (island.expanded && island.state.openPanel === "launcher") || winStartMouse.containsMouse
                        ? Theme.surfaceHoverIn(root) : "transparent"

                    Behavior on color { ColorAnimation { duration: Theme.durationFast } }

                    Grid {
                        anchors.centerIn: parent
                        columns: 2
                        spacing: 2

                        Repeater {
                            model: 4
                            Rectangle {
                                width: 10
                                height: 10
                                radius: 2
                                color: Theme.accent
                            }
                        }
                    }

                    MouseArea {
                        id: winStartMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: island.toggle("launcher")
                    }
                }

                Repeater {
                    model: ScriptModel {
                        values: DockService.items
                        objectProp: "key"
                    }

                    Item {
                        id: taskTile

                        required property var modelData

                        readonly property string iconSource: taskTile.modelData.icon
                            ? Theme.appIcon(taskTile.modelData.icon) : ""

                        width: Math.max(28, Math.min(48, SettingsService.dockIconSize)) + 2
                        height: Math.max(28, Math.min(48, SettingsService.dockIconSize))

                        Rectangle {
                            anchors.fill: parent
                            radius: Theme.radiusSmall
                            color: taskTile.modelData.active
                                ? Theme.surfaceHoverIn(root)
                                : (taskMouse.containsMouse ? Theme.surfaceIn(root) : "transparent")

                            Behavior on color { ColorAnimation { duration: Theme.durationFast } }

                            Image {
                                id: taskIcon
                                anchors.centerIn: parent
                                anchors.verticalCenterOffset: -2
                                width: Math.max(22, Math.min(36, Math.round(SettingsService.dockIconSize * 0.78)))
                                height: width
                                source: taskTile.iconSource
                                sourceSize: Qt.size(68, 68)
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                                asynchronous: true
                                visible: taskTile.iconSource !== "" && status === Image.Ready
                            }

                            Text {
                                anchors.centerIn: parent
                                visible: !taskIcon.visible
                                text: "󰀻"
                                font.family: Theme.fontMono
                                font.pixelSize: 16
                                color: Theme.textMutedIn(root)
                            }
                        }

                        // Running / active bottom pill indicator (Windows 11 style)
                        Rectangle {
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 1
                            anchors.horizontalCenter: parent.horizontalCenter
                            visible: taskTile.modelData.running
                            width: taskTile.modelData.active ? 16 : 6
                            height: 3
                            radius: 1.5
                            color: taskTile.modelData.active
                                ? Theme.accent : Theme.textMutedIn(root)

                            Behavior on width { NumberAnimation { duration: Theme.durationFast } }
                        }

                        MouseArea {
                            id: taskMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                            cursorShape: Qt.PointingHandCursor
                            onEntered: {
                                if (SettingsService.dockWindowPreview && taskTile.modelData.running
                                        && taskTile.modelData.windows && taskTile.modelData.windows.length > 0) {
                                    winTaskbar.anyTileHovered = true
                                    winTaskbar.previewKey = taskTile.modelData.key
                                    winTaskbar.previewCenterX = winAppsRow.x + taskTile.x + taskTile.width / 2
                                    winTaskbar.previewHideTimer.stop()
                                } else {
                                    winTaskbar.anyTileHovered = false
                                    winTaskbar.previewHideTimer.restart()
                                }
                            }
                            onExited: {
                                winTaskbar.anyTileHovered = false
                                winTaskbar.previewHideTimer.restart()
                            }
                            onClicked: mouse => {
                                winTaskbar.previewKey = ""
                                if (mouse.button === Qt.RightButton) {
                                    root.taskbarMenuCenterX = winAppsRow.x + taskTile.x + taskTile.width / 2
                                    root.taskbarMenuItem = (root.taskbarMenuItem && root.taskbarMenuItem.key === taskTile.modelData.key)
                                        ? null : taskTile.modelData
                                    return
                                }
                                root.taskbarMenuItem = null
                                if (mouse.button === Qt.MiddleButton)
                                    DockService.launch(taskTile.modelData)
                                else
                                    DockService.activate(taskTile.modelData)
                            }
                        }
                    }
                }
            }

            BarZone {
                id: winRightZone

                visible: root.bottomTaskbar && !SettingsService.barHidden
                anchors.right: parent.right
                anchors.rightMargin: root.edgeMargin
                anchors.verticalCenter: parent.verticalCenter
                entries: SettingsService.barItems("right")
                chromeless: true
            }
        }

        WindowPreviewPopup {
            id: winPreview

            z: 6
            shown: root.visible && root.painted && root.bottomTaskbar
                && !SettingsService.barHidden
                && SettingsService.dockWindowPreview
                && !island.expanded
                && root.taskbarMenuItem === null
                && winTaskbar.previewItem !== null
                && (winTaskbar.previewItem.windows?.length ?? 0) > 0
            clients: winTaskbar.previewItem ? (winTaskbar.previewItem.windows ?? []) : []
            appName: winTaskbar.previewItem ? (winTaskbar.previewItem.name ?? "") : ""
            x: Math.max(root.edgeMargin, Math.min(root.width - width - root.edgeMargin, winTaskbar.previewCenterX - width / 2))
            y: root.taskbarOnBottom
                ? (winTaskbar.y - height - 8)
                : (winTaskbar.y + winTaskbar.height + 8)

            onHoveredChanged: {
                if (!hovered && !winTaskbar.anyTileHovered)
                    winTaskbar.previewHideTimer.restart()
                else if (hovered)
                    winTaskbar.previewHideTimer.stop()
            }
            onWindowActivated: winTaskbar.previewKey = ""
        }

        Loader {
            id: winTaskbarMenu

            active: root.bottomTaskbar && !island.expanded && root.taskbarMenuItem !== null
            z: 8
            x: Math.max(root.edgeMargin, Math.min(root.width - width - root.edgeMargin, root.taskbarMenuCenterX - width / 2))
            y: root.taskbarOnBottom
                ? (winTaskbar.y - height - 8)
                : (winTaskbar.y + winTaskbar.height + 8)

            sourceComponent: DockMenu {
                item: root.taskbarMenuItem
                style: Theme.surfaceStyle
                onClosed: root.taskbarMenuItem = null
            }
        }

        DynamicIsland {
            id: island

            z: 4
            active: root.live
            hosted: !root.bottomTaskbar && root.unified
            bottomAligned: root.bottomTaskbar && root.taskbarOnBottom
            suppressAiRim: root.glowWholeBar || (!root.bottomTaskbar && SettingsService.notched && !root.edgeToEdge)
            externalHover: false
            roomForPanel: root.bottomTaskbar ? (root.width - 2 * root.edgeMargin) : root.panelRoom
            x: root.bottomTaskbar
                ? (root.taskbarFloatingIsland ? (root.width - island.width) / 2 : winTaskbar.timeX)
                : (root.width - island.width) / 2
            y: root.bottomTaskbar
                ? (root.taskbarFloatingIsland
                    ? (root.taskbarOnBottom
                        ? (root.height - Theme.taskbarHeight - 10 - island.height)
                        : (Theme.taskbarHeight + 10))
                    : winTaskbar.timeY)
                : (SettingsService.waybarEnabled ? 34 : root.islandTopMargin)
            // Edge to edge, out of the band only as far as it drops.
            bottomLeftRadius: !root.bottomTaskbar && root.edgeToEdge
                ? Math.max(0, Math.min(island.radius, drop.depth)) : island.radius
            bottomRightRadius: !root.bottomTaskbar && root.edgeToEdge
                ? Math.max(0, Math.min(island.radius, drop.depth)) : island.radius

            Behavior on y {
                enabled: island.animated && !root.bottomTaskbar
                NumberAnimation { duration: Theme.durationMedium; easing.type: Theme.easing }
            }
        }

        // The island's hairline, drawn round the band once it takes the island's
        // shape. Above both, since the opaque island covers the band's own edge.
        // None at rest and none in paper mode.
        Rectangle {
            id: outline

            x: band.x
            y: band.y
            width: band.width
            height: band.height
            radius: band.radius
            topLeftRadius: band.topLeftRadius
            topRightRadius: band.topRightRadius
            visible: !root.bottomTaskbar && root.unified && !island.paper && !SettingsService.notched
            color: "transparent"
            border.width: 1
            border.color: root.islandTaken ? Theme.islandRim : "transparent"

            Behavior on border.color { ColorAnimation { duration: Theme.durationMedium } }
        }

        // Animated theme-colored AI glow around the ENTIRE combined top bar (`anid` / One-Island).
        Item {
            id: wholeBarAiGlow
            z: 7
            visible: root.glowWholeBar && root.islandAiGlow && !SettingsService.notched && !island.paper
            property real pulse: 0.65
            SequentialAnimation on pulse {
                running: wholeBarAiGlow.visible
                loops: Animation.Infinite
                NumberAnimation { from: 0.45; to: 0.88; duration: 1100; easing.type: Easing.InOutSine }
                NumberAnimation { from: 0.88; to: 0.45; duration: 1100; easing.type: Easing.InOutSine }
            }

            // Refined Atrium architectural hairline highlight (replaces chunky neon border)
            Rectangle {
                x: band.x
                y: band.y
                width: band.width
                height: band.height
                radius: band.radius
                topLeftRadius: band.topLeftRadius
                topRightRadius: band.topRightRadius
                color: Qt.rgba(root.aiGlowColor.r, root.aiGlowColor.g, root.aiGlowColor.b, 0.035 * wholeBarAiGlow.pulse)
                border.width: 1.25
                border.color: Qt.rgba(root.aiGlowColor.r, root.aiGlowColor.g, root.aiGlowColor.b, Math.min(0.88, 0.60 * wholeBarAiGlow.pulse + root.aiAudioLevel * 0.22))
            }
        }

        // The control centre's tray card while its grid is being arranged. On this
        // surface so blocks can be dragged from it onto the island; it fills the
        // surface and starts under the island.
        Item {
            id: overlay

            anchors.fill: parent
            z: 3

            // Beside the island when the screen has room on both sides for
            // the card's widest block: two cards of one size on the left, the
            // grid's size over the top row, and the card of blocks on the
            // right, each side as tall as the island at its largest, whatever
            // size it is now. Measured
            // against the panel's declared size, not the island's, which is
            // still opening. Otherwise the size and the blocks stack under it.
            readonly property real side: (overlay.width - ControlsService.panelWidth) / 2
                - 2 * Theme.desktopGutter
            readonly property bool aside: blocks.item !== null && overlay.side >= blocks.item.narrowest
            readonly property real tall: ControlsService.tallestPanel
            readonly property real cardWidth: blocks.item ? blocks.item.card.width : 0
            // The cards' top: the island's, but never flush with the screen
            // edge when the island is attached, which the card of blocks
            // cannot be either.
            readonly property real cardsTop: Math.max(root.islandTopMargin, Theme.desktopGutter)
            // Half the island each, unless the top row's editor needs more.
            readonly property real half: Math.max((overlay.tall - Theme.desktopGutter) / 2,
                sideCards.item ? sideCards.item.need : 0)

            // Under the island, when there is no room beside it.
            Loader {
                id: arranging

                x: (parent.width - width) / 2
                y: root.islandTopMargin + island.height + Theme.desktopGutter
                active: root.live && ControlsService.editing && !overlay.aside
                sourceComponent: GridSize {}
            }

            Loader {
                id: sideCards

                x: (overlay.width - ControlsService.panelWidth) / 2
                    - Theme.desktopGutter - overlay.cardWidth
                y: overlay.cardsTop
                active: root.live && ControlsService.editing && overlay.aside
                sourceComponent: Column {
                    readonly property real need: topRow.implicitHeight + 2 * Theme.panelPadding

                    spacing: Theme.desktopGutter

                    // The figure over the miniature, filling the card.
                    Rectangle {
                        width: overlay.cardWidth
                        height: overlay.half
                        radius: Theme.radiusLarge
                        color: Theme.island
                        border.color: Theme.borderIn(QsWindow.window)
                        border.width: 1

                        GridSize {
                            anchors.fill: parent
                            anchors.margins: Theme.panelPadding
                            bare: true
                            filling: true
                        }
                    }

                    // The top row's buttons, arranged as on the settings page.
                    Rectangle {
                        width: overlay.cardWidth
                        height: overlay.half
                        radius: Theme.radiusLarge
                        color: Theme.island
                        border.color: Theme.borderIn(QsWindow.window)
                        border.width: 1

                        TopRowEditor {
                            id: topRow

                            x: Theme.panelPadding
                            y: Theme.panelPadding
                            width: parent.width - 2 * Theme.panelPadding
                            fillTo: parent.height - 2 * Theme.panelPadding
                        }
                    }
                }
            }

            Loader {
                id: blocks

                anchors.fill: parent
                active: root.live && ControlsService.editing
                sourceComponent: ControlsTray {
                    host: overlay
                    homeLeft: overlay.aside
                        ? (overlay.width + ControlsService.panelWidth) / 2 + Theme.desktopGutter : -1
                    room: overlay.side
                    tall: 2 * overlay.half + Theme.desktopGutter
                    homeTop: overlay.aside ? overlay.cardsTop
                        : arranging.y + arranging.height + Theme.desktopGutter
                }
            }
        }

        // Notch fillets flaring from the island's edges out to the screen edge.
        // In one capsule they follow whichever edge is further out, the band's or
        // the island's, since a spring curve can push the island past the band.
        NotchFillet {
            id: notchLeft

            x: (root.unified ? Math.min(root.bandX, root.islandLeft) : root.islandLeft) - width
            anchors.top: parent.top
            visible: !root.bottomTaskbar && SettingsService.notched
            mirrored: true
            color: island.surfaceColor
            sheenReach: root.notchSheen
        }

        NotchFillet {
            id: notchRight

            x: root.unified ? Math.max(root.bandX + root.bandWidth, root.islandRight) : root.islandRight
            anchors.top: parent.top
            visible: !root.bottomTaskbar && SettingsService.notched
            color: island.surfaceColor
            sheenReach: root.notchSheen
        }

        // On glass, attached, the island and its fillets are one pane: the
        // light from the top runs on into the fillets, and the thick edge
        // follows the outline below rather than the island's own rectangle.
        // Its light falls as the sheen's does, from one side on liquid, over
        // the whole pane fillets and all.
        LitEdge {
            id: notchEdge

            readonly property real fillet: Theme.radiusNotch * 2
            readonly property real shapeHeight: root.unified ? band.height : island.height

            x: root.shapeLeft - notchEdge.fillet
            width: root.shapeRight - root.shapeLeft + 2 * notchEdge.fillet
            height: notchEdge.shapeHeight
            // Edge to edge, the band is the bezel's own edge and the island
            // drops out of it with no outline to trace.
            visible: !root.bottomTaskbar && SettingsService.notched && !island.paper && !root.edgeToEdge

            Repeater {
                model: Theme.glass ? [[1, 1], [2, 0.6], [3, 0.35], [4, 0.15]] : []

                NotchOutline {
                    required property var modelData

                    inset: modelData[0]
                    shapeLeft: notchEdge.fillet
                    shapeRight: notchEdge.width - notchEdge.fillet
                    shapeHeight: notchEdge.shapeHeight
                    radius: island.radius
                    color: Qt.rgba(1, 1, 1, Theme.edgeOf(Theme.surfaceStyle) * modelData[1])
                }
            }

            // Attached, the hairline runs down the fillets and round the shape,
            // and not along the screen edge. In one capsule only while the
            // island has the band, or when AI glow wraps the notch/combined bar.
            NotchOutline {
                shapeLeft: notchEdge.fillet
                shapeRight: notchEdge.width - notchEdge.fillet
                shapeHeight: notchEdge.shapeHeight
                radius: island.radius
                color: root.islandAiGlow
                    ? root.aiGlowColor
                    : (!root.unified || root.islandTaken
                        ? (notchEdge.lit ? Qt.rgba(1, 1, 1, Theme.litRim) : Theme.islandRim)
                        : "transparent")

                Behavior on color { ColorAnimation { duration: Theme.durationMedium } }
            }

            NotchOutline {
                visible: root.islandAiGlow
                inset: 1
                shapeLeft: notchEdge.fillet
                shapeRight: notchEdge.width - notchEdge.fillet
                shapeHeight: notchEdge.shapeHeight
                radius: island.radius
                color: Qt.rgba(root.aiGlowColor.r, root.aiGlowColor.g, root.aiGlowColor.b, 0.72)
            }
        }

        // The bezel's edge, on glass: one rim and thick edge round the band's
        // underside, the screen's corners and whatever drops out of it, lit
        // as one pane — from one side on liquid, which falls on its two ends.
        LitEdge {
            id: bezelEdge

            readonly property real corner: SettingsService.screenCorners ? Theme.screenRadius : 0

            width: root.width
            height: band.height + Math.max(bezelEdge.corner, drop.visible ? drop.depth : 0)
            visible: !root.bottomTaskbar && root.edgeToEdge && Theme.glass && !island.paper

            Repeater {
                model: [[0, 1], [1, 1], [2, 0.6], [3, 0.35], [4, 0.15]]

                BezelOutline {
                    required property var modelData

                    inset: modelData[0]
                    bandHeight: band.height
                    corner: bezelEdge.corner
                    dropLeft: drop.x
                    dropRight: drop.x + drop.width
                    dropDepth: drop.visible ? drop.depth : 0
                    dropRadius: island.radius
                    color: modelData[0] === 0
                        ? (bezelEdge.lit ? Qt.rgba(1, 1, 1, Theme.litRim) : Theme.islandRim)
                        : Qt.rgba(1, 1, 1, Theme.edgeOf(Theme.surfaceStyle) * modelData[1])
                }
            }
        }

        component BareShadow: MultiEffect {
            shadowEnabled: true
            blurMax: Theme.barShadowReach
            shadowBlur: 1
            shadowVerticalOffset: 1
            shadowColor: Theme.barShadow
        }

        // ── SIDES ───────────────────────────────────────────────────────────────
        //
        // Grouped, the sides are anchored to the island's animated edges, so they
        // move aside on its clock with nothing else to animate. Spread, they stay
        // in the corners. In one capsule they are the band's ends; while it morphs
        // they are clipped by it and fade out faster than it closes.
        Item {
            id: sides

            readonly property bool cropped: root.unified && root.bandInto > 0

            x: sides.cropped ? band.x : 0
            y: 0
            width: sides.cropped ? band.width : root.width
            height: root.height
            clip: sides.cropped
            opacity: root.bottomTaskbar || root.zen ? 0 : 1
            visible: !root.bottomTaskbar && opacity > 0

            Behavior on opacity {
                NumberAnimation { duration: Theme.durationFast; easing.type: Theme.easing }
            }

            // On the wallpaper, the sides are cast twice: the shadow's own
            // shadow is what makes a thin dark edge dense enough to hold white
            // off a light picture, which one blurred copy of a small glyph is
            // not.
            layer.enabled: root.bare
            layer.effect: BareShadow {}

            BarZone {
                id: leftZone

                entries: SettingsService.barItems("left")
                chromeless: root.unified || root.bare
                overWallpaper: root.bare

                layer.enabled: root.bare
                layer.effect: BareShadow {}
                x: (root.unified ? root.bodyX + root.hostedInset
                    : root.spread ? root.edgeMargin
                    : root.islandLeft - Theme.capsuleSpacing - leftZone.width) - sides.x
                y: root.laneY
                opacity: root.sidesAway ? 0 : 1
                visible: opacity > 0

                Behavior on opacity {
                    NumberAnimation {
                        duration: root.unified && root.sidesAway ? Theme.durationFast : Theme.durationMedium
                        easing.type: Theme.easing
                    }
                }
            }

            BarZone {
                id: rightZone

                entries: SettingsService.barItems("right")
                chromeless: root.unified || root.bare
                overWallpaper: root.bare

                layer.enabled: root.bare
                layer.effect: BareShadow {}
                x: (root.unified ? root.bodyX + root.bodyWidth - root.hostedInset - rightZone.width
                    : root.spread ? root.width - root.edgeMargin - rightZone.width
                    : root.islandRight + Theme.capsuleSpacing) - sides.x
                y: root.laneY
                opacity: root.sidesAway ? 0 : 1
                visible: opacity > 0

                Behavior on opacity {
                    NumberAnimation {
                        duration: root.unified && root.sidesAway ? Theme.durationFast : Theme.durationMedium
                        easing.type: Theme.easing
                    }
                }
            }
        }
    }
}
