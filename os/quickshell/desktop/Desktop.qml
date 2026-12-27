// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   D   E   S   K   T   O   P                                              │
// │   the layer under the windows · widgets on the wallpaper                 │
// │                                                                          │
// │   github.com/andreumassanet/impasto                                      │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets

import "../theme"
import "../services"
import "../components"

// The layer between the wallpaper and the windows: no exclusive zone, and on
// the bottom layer so any window covers it.
//
// ── ARRANGING ───────────────────────────────────────────────────────────────
//
// Arranging raises the surface to the top layer and takes the whole screen for
// input, so widgets can be moved even with windows open. A card holds every
// module; drag a widget to move it, pull its corner to resize it, click it
// for its inspector.
//
// Arranging holds the keyboard, on demand and under a focus grab as the bar
// holds it, and ends with Escape, a right-click or a click on any other
// surface. The right-click menu is a surface of its own, so opening it never
// raises the widgets.
PanelWindow {
    id: root
    CornerGuard {}

    readonly property bool editing: DesktopService.editing

    // Every board is one screen's, and nothing on it ever leaves: widgets,
    // decks and the grid are this screen's alone. The mode is held by the
    // screen it was entered from, the card is on the screen the pointer is
    // on, and the inspector and the picker are beside the widget they are
    // about, whichever screen that is on.
    readonly property string screenName: root.screen?.name ?? ""
    readonly property bool hosting: DesktopService.editingScreen === root.screenName

    // The card follows the pointer while arranging: crossing to another board
    // brings it there and takes it off this one. The desk is on `top` and
    // covers the screen for as long as the mode lasts, so this is hovered
    // wherever the pointer goes on it.
    HoverHandler {
        id: pointerOn
    }

    // Nothing in hand: the pointer runs past the seam while something is
    // being dragged, and the card changing screens under it would take the
    // drag with it.
    readonly property bool claims: root.editing && pointerOn.hovered
        && !DesktopService.inHand && DeckService.dragging === ""

    onClaimsChanged: if (root.claims) DesktopService.galleryScreen = root.screenName

    function about(key: string): bool {
        return key !== ""
            && DesktopService.nameOf(DesktopService.entryOf(key)) === root.screenName
    }


    anchors {
        top: true
        left: true
        right: true
        bottom: true
    }

    // Namespace for layer rules, e.g. `layerrule = blur, impasto-desktop`. Not
    // set by default.
    WlrLayershell.namespace: "impasto-desktop"
    // The widgets take the island's glass (`Theme.surfaceIn`).
    readonly property bool glassy: true
    readonly property string groundStyle: Theme.deskStyle

    // Raised above the windows while arranging, and only then.
    WlrLayershell.layer: root.editing ? WlrLayer.Top : WlrLayer.Bottom

    // While arranging. The grab keeps the keyboard here while the pointer is
    // elsewhere, and a click on any surface but this one and the edges' clears
    // it, which ends the mode; the compositor hands the keyboard back.
    WlrLayershell.keyboardFocus: (root.editing && root.hosting)
        || DesktopService.renamingFile !== ""
        || (DesktopService.selectedFile !== "" && DesktopService.menu === null)
        ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    HyprlandFocusGrab {
        active: root.editing && root.hosting
        // Defensive: both lists are read while the singletons are still
        // being built, and one of them is briefly undefined.
        windows: (DesktopService.windows ?? []).concat(DeckService.windows ?? [])
        onCleared: DesktopService.edit(false)
    }

    Component.onCompleted: DesktopService.publish(root.screenName, root)
    Component.onDestruction: DesktopService.publish(root.screenName, null)

    // Whether the desk has been drawn on `top` since arranging began. The
    // backdrop waits for it: shown before, it covers the widgets for as long
    // as the desk takes to draw the card.
    property bool raised: false
    property bool synced: false

    onEditingChanged: {
        root.raised = false
        root.synced = false
    }

    // A frame synchronised after the change carries the new layer; one
    // already rendering when it happened does not.
    Connections {
        target: root.editing && !root.raised ? surface.Window.window : null

        function onAfterSynchronizing(): void {
            root.synced = true
        }

        function onFrameSwapped(): void {
            if (root.synced)
                root.raised = true
        }
    }

    // The whole screen, ignoring exclusive zones, so a widget dragged into the
    // bar's area stays on this surface; the compositor sends away a pointer
    // that leaves its surface, and the drag would drop. The board inside is
    // inset by what the bar and the dock keep clear (`DesktopService.insets`).
    exclusionMode: ExclusionMode.Ignore
    exclusiveZone: 0
    color: "transparent"

    readonly property var menu: DesktopService.menu

    // ── INPUT MASK ──────────────────────────────────────────────────────────
    //
    // Full screen for right-click desktop menu — except when an interactive
    // web/HTML wallpaper is running and the user isn't editing/renaming or
    // showing a menu, in which case clicks pass through to the wallpaper.
    readonly property bool passThroughWeb: WallpaperService.isWeb(WallpaperService.currentMotion)
        && !root.editing && root.menu === null && DesktopService.renamingFile === ""
    mask: Region {
        width: root.passThroughWeb ? 0 : root.width
        height: root.passThroughWeb ? 0 : root.height
    }

    // ── BOARD ───────────────────────────────────────────────────────────────

    // Not `id: board`: the widgets take a `board` property, and an id with the
    // same name as a property in scope resolves to the property, handing each
    // widget itself. A scope, so Escape reaches it and a caption field inside
    // keeps its own.
    FocusScope {
        id: surface

        anchors.fill: parent
        focus: true

        Keys.onPressed: event => {
            if (DesktopService.renamingFile !== "")
                return
            if (root.editing) {
                if (event.key === Qt.Key_Escape) {
                    DesktopService.edit(false)
                    event.accepted = true
                }
                return
            }
            const picked = DesktopService.findDesktopFile(DesktopService.selectedFile)
            if (!picked)
                return
            if (event.key === Qt.Key_F2) {
                DesktopService.startRename(picked)
                event.accepted = true
            } else if (event.key === Qt.Key_Space) {
                DesktopService.openQuickLook(picked)
                event.accepted = true
            } else if (event.key === Qt.Key_Delete) {
                DesktopService.trashDesktopFile(picked)
                event.accepted = true
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                DesktopService.openDesktopFile(picked)
                event.accepted = true
            } else if (event.key === Qt.Key_Escape) {
                DesktopService.selectedFile = ""
                event.accepted = true
            }
        }
        anchors.topMargin: DesktopService.insets.top
        anchors.leftMargin: DesktopService.insets.left
        anchors.rightMargin: DesktopService.insets.right
        anchors.bottomMargin: DesktopService.insets.bottom

        // The grid's available area, published because the service works in
        // cells and placing from the tray needs the same answer. One entry
        // per screen: the grid is worked out from the board's own sides.
        onWidthChanged: DesktopService.setBoard(root.screenName, surface.width, surface.height)
        onHeightChanged: DesktopService.setBoard(root.screenName, surface.width, surface.height)
        Component.onCompleted: DesktopService.setBoard(root.screenName, surface.width, surface.height)

        // Anywhere on the background: leaves arranging, and a left click
        // dismisses the inspector. Declared first, so widget handlers take
        // presses before these. At rest, the right button opens the desktop
        // menu.
        TapHandler {
            acceptedButtons: Qt.RightButton
            onTapped: eventPoint => {
                if (root.editing) {
                    DesktopService.edit(false)
                    return
                }
                const point = surface.mapFromItem(null,
                    eventPoint.scenePosition.x, eventPoint.scenePosition.y)
                DesktopService.openMenu("", root.screenName, point.x, point.y)
            }
        }

        TapHandler {
            acceptedButtons: Qt.LeftButton
            onTapped: {
                DesktopService.closeMenu()
                DesktopService.renamingFile = ""
                DesktopService.selectedFile = ""
                if (root.editing)
                    DesktopService.selected = ""
            }
        }

        // Desktop files & app shortcuts (~/Desktop) on a draggable snap-to-grid canvas.
        Item {
            id: desktopFilesFlow
            readonly property var dm: DesktopService.iconMetrics
            readonly property var itemsList: DesktopService.sortedDesktopFiles
            readonly property int cellW: dm.tileW + dm.spacing
            readonly property int cellH: dm.tileH + dm.spacing
            readonly property int marginPx: Theme.desktopGutter + 8
            readonly property int gridCols: Math.max(1, Math.floor((width - marginPx * 2) / cellW))
            readonly property int gridRows: Math.max(1, Math.floor((height - marginPx * 2) / cellH))

            property string draggingPath: ""
            property int dropCol: -1
            property int dropRow: -1

            visible: !DesktopService.hidden && SettingsService.desktopIconsEnabled && !root.editing
                && (root.screenName === MonitorService.effectivePrimaryName || MonitorService.effectivePrimaryName === "")
            anchors.fill: parent
            anchors.topMargin: Theme.barReserve
            z: 0

            // Columns grow right-to-left (col 0 = rightmost edge), matching classic Atrium layout.
            function colToX(col: int): real {
                return width - marginPx - (col + 1) * cellW + dm.spacing
            }
            function rowToY(row: int): real {
                return marginPx + row * cellH
            }
            function xToCol(px: real): int {
                const raw = Math.round((width - marginPx - px - dm.tileW) / cellW)
                return Math.max(0, Math.min(gridCols - 1, raw))
            }
            function yToRow(py: real): int {
                const raw = Math.round((py - marginPx) / cellH)
                return Math.max(0, Math.min(gridRows - 1, raw))
            }

            // Live drop-cell ghost highlight while dragging an icon.
            Rectangle {
                visible: desktopFilesFlow.draggingPath !== "" && desktopFilesFlow.dropCol >= 0 && desktopFilesFlow.dropRow >= 0
                x: desktopFilesFlow.colToX(Math.max(0, desktopFilesFlow.dropCol))
                y: desktopFilesFlow.rowToY(Math.max(0, desktopFilesFlow.dropRow))
                width: desktopFilesFlow.dm.tileW
                height: desktopFilesFlow.dm.tileH
                radius: Theme.radiusMedium
                color: Qt.alpha(Theme.accent, 0.16)
                border.width: 1.5
                border.color: Qt.alpha(Theme.accent, 0.72)
                Behavior on x { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
                Behavior on y { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
            }

            Repeater {
                model: ScriptModel {
                    values: desktopFilesFlow.itemsList
                    objectProp: "path"
                }

                Rectangle {
                    id: fileTile
                    required property var modelData
                    required property int index
                    readonly property bool picked: DesktopService.selectedFile === modelData.path
                    readonly property bool renaming: DesktopService.renamingFile === modelData.path
                    readonly property int iconSz: desktopFilesFlow.dm.iconSz
                    readonly property var gridSpot: DesktopService.iconPosOf(modelData.path, index, desktopFilesFlow.gridRows)
                    readonly property real homeX: desktopFilesFlow.colToX(gridSpot.col)
                    readonly property real homeY: desktopFilesFlow.rowToY(gridSpot.row)
                    readonly property bool isDragging: tileDrag.active

                    x: homeX
                    y: homeY
                    z: isDragging ? 20 : (picked ? 5 : 1)
                    width: desktopFilesFlow.dm.tileW
                    height: desktopFilesFlow.dm.tileH
                    radius: Theme.radiusMedium
                    scale: isDragging ? 1.05 : 1.0
                    opacity: isDragging ? 0.90 : 1.0
                    color: picked || isDragging
                        ? Qt.alpha(Theme.accent, 0.26)
                        : (tileHover.hovered ? Qt.alpha(Theme.surface, 0.55) : Qt.alpha(Theme.surface, 0.16))
                    border.width: picked || isDragging ? 1.5 : 1
                    border.color: picked || isDragging ? Theme.accent : (tileHover.hovered ? Theme.border : "transparent")

                    Behavior on x { enabled: !tileDrag.active; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                    Behavior on y { enabled: !tileDrag.active; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

                    HoverHandler { id: tileHover }

                    DragHandler {
                        id: tileDrag
                        enabled: !fileTile.renaming
                        target: fileTile
                        dragThreshold: 6
                        onActiveChanged: {
                            if (active) {
                                desktopFilesFlow.draggingPath = fileTile.modelData.path
                                DesktopService.selectedFile = fileTile.modelData.path
                                DesktopService.closeMenu()
                            } else {
                                const c = desktopFilesFlow.xToCol(fileTile.x)
                                const r = desktopFilesFlow.yToRow(fileTile.y)
                                desktopFilesFlow.draggingPath = ""
                                desktopFilesFlow.dropCol = -1
                                desktopFilesFlow.dropRow = -1
                                DesktopService.setIconPosition(
                                    fileTile.modelData.path, c, r,
                                    desktopFilesFlow.gridCols, desktopFilesFlow.gridRows,
                                    desktopFilesFlow.itemsList
                                )
                                fileTile.x = Qt.binding(() => fileTile.homeX)
                                fileTile.y = Qt.binding(() => fileTile.homeY)
                            }
                        }
                        onTranslationChanged: {
                            if (active) {
                                desktopFilesFlow.dropCol = desktopFilesFlow.xToCol(fileTile.x)
                                desktopFilesFlow.dropRow = desktopFilesFlow.yToRow(fileTile.y)
                            }
                        }
                    }

                    TapHandler {
                        enabled: !fileTile.renaming
                        acceptedButtons: Qt.LeftButton
                        onTapped: {
                            DesktopService.closeMenu()
                            DesktopService.renamingFile = ""
                            DesktopService.selectedFile = fileTile.modelData.path
                            surface.forceActiveFocus()
                        }
                        onDoubleTapped: DesktopService.openDesktopFile(fileTile.modelData)
                    }

                    TapHandler {
                        enabled: !fileTile.renaming
                        acceptedButtons: Qt.RightButton
                        onTapped: eventPoint => {
                            DesktopService.renamingFile = ""
                            DesktopService.selectedFile = fileTile.modelData.path
                            const pt = surface.mapFromItem(fileTile, eventPoint.position.x, eventPoint.position.y)
                            DesktopService.openMenu("", root.screenName, pt.x, pt.y, fileTile.modelData)
                        }
                    }

                    Column {
                        anchors.centerIn: parent
                        width: parent.width - 10
                        spacing: 5

                        Item {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: fileTile.iconSz
                            height: fileTile.iconSz

                            // Live thumbnail preview for desktop image files
                            ClippingRectangle {
                                id: thumbClip
                                anchors.fill: parent
                                radius: 7
                                visible: !!fileTile.modelData.is_image && thumbImg.status === Image.Ready
                                color: Qt.alpha(Theme.surface, 0.4)
                                border.color: Qt.alpha("#ffffff", 0.28)
                                border.width: 1

                                Image {
                                    id: thumbImg
                                    anchors.fill: parent
                                    source: fileTile.modelData.is_image ? DesktopService.urlOf(fileTile.modelData.path) : ""
                                    fillMode: Image.PreserveAspectCrop
                                    cache: true
                                    asynchronous: true
                                    sourceSize.width: fileTile.iconSz * 2
                                    sourceSize.height: fileTile.iconSz * 2
                                }
                            }

                            // Direct file path icon resolved by anid-sysd (hicolor, WhiteSur, Papirus, impasto folder)
                            Image {
                                id: directIconImg
                                anchors.fill: parent
                                visible: !fileTile.modelData.is_image && status === Image.Ready
                                source: (!fileTile.modelData.is_image && (fileTile.modelData.icon_path || "") !== "")
                                    ? DesktopService.urlOf(fileTile.modelData.icon_path)
                                    : ""
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                                cache: true
                                asynchronous: true
                                sourceSize.width: fileTile.iconSz * 2
                                sourceSize.height: fileTile.iconSz * 2
                            }

                            // Theme fallback via Quickshell icon provider
                            IconImage {
                                id: fileIconImg
                                anchors.fill: parent
                                source: (!fileTile.modelData.is_image && !directIconImg.visible)
                                    ? Theme.appIcon(fileTile.modelData.icon)
                                    : ""
                                asynchronous: true
                                visible: !fileTile.modelData.is_image && !directIconImg.visible
                                    && status === Image.Ready && fileTile.modelData.icon !== ""
                            }

                            Text {
                                anchors.centerIn: parent
                                visible: !thumbClip.visible && !directIconImg.visible && !fileIconImg.visible
                                text: fileTile.modelData.kind === "dir" ? "󰉋"
                                    : (fileTile.modelData.kind === "app" ? "󰣆" : "󰈔")
                                font.family: Theme.fontMono
                                font.pixelSize: Math.round(fileTile.iconSz * 0.66)
                                color: fileTile.modelData.kind === "dir" ? Theme.accent : Theme.text
                            }
                        }

                        Text {
                            visible: !fileTile.renaming
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: fileTile.modelData.name
                            elide: Text.ElideRight
                            maximumLineCount: 2
                            wrapMode: Text.Wrap
                            font.family: Theme.fontFamily
                            font.pixelSize: desktopFilesFlow.dm.fontSz
                            font.weight: Font.Medium
                            color: "#ffffff"
                            style: Text.Outline
                            styleColor: Qt.rgba(0, 0, 0, 0.78)
                        }

                        Rectangle {
                            visible: fileTile.renaming
                            width: parent.width
                            height: 22
                            radius: 5
                            color: Qt.rgba(0.08, 0.09, 0.12, 0.94)
                            border.color: Theme.accent
                            border.width: 1.5

                            TextInput {
                                id: renameInput
                                anchors.fill: parent
                                anchors.leftMargin: 4
                                anchors.rightMargin: 4
                                verticalAlignment: TextInput.AlignVCenter
                                horizontalAlignment: TextInput.AlignHCenter
                                color: "#ffffff"
                                selectionColor: Theme.accent
                                font.family: Theme.fontFamily
                                font.pixelSize: desktopFilesFlow.dm.fontSz
                                clip: true

                                onVisibleChanged: {
                                    if (visible) {
                                        text = fileTile.modelData.name || ""
                                        forceActiveFocus()
                                        const dot = text.lastIndexOf(".")
                                        if (dot > 0 && fileTile.modelData.kind === "file")
                                            select(0, dot)
                                        else
                                            selectAll()
                                    }
                                }

                                Keys.onReturnPressed: {
                                    DesktopService.commitRename(fileTile.modelData, text)
                                    surface.forceActiveFocus()
                                }
                                Keys.onEnterPressed: {
                                    DesktopService.commitRename(fileTile.modelData, text)
                                    surface.forceActiveFocus()
                                }
                                Keys.onEscapePressed: {
                                    DesktopService.renamingFile = ""
                                    surface.forceActiveFocus()
                                }
                            }
                        }
                    }
                }
            }
        }

        // Grid lines, only while arranging; built and destroyed with the mode.
        Loader {
            anchors.fill: parent
            active: root.editing
            sourceComponent: lattice
        }

        // Landing mark: the cell the held item would drop into. Positioned
        // imperatively so it appears in place instead of animating in from
        // wherever it was last hidden; it only animates between cells.
        Rectangle {
            id: landing

            readonly property var spot: DesktopService.landing
                && DesktopService.landing.screen === root.screenName
                ? DesktopService.landing : null
            property bool showing: false

            visible: root.editing && landing.showing
            radius: Theme.desktopRadius
            color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.14)
            border.color: Theme.accent
            border.width: 2

            onSpotChanged: {
                if (!landing.spot) {
                    landing.showing = false
                    return
                }
                const shape = DesktopService.family(landing.spot.family)
                const name = root.screenName
                const x = DesktopService.offsetX(name, landing.spot.col)
                const y = DesktopService.offsetY(name, landing.spot.row)
                slide.enabled = landing.showing
                landing.x = x
                landing.y = y
                landing.width = DesktopService.offsetX(name, landing.spot.col + shape.cols) - Theme.desktopGutter - x
                landing.height = DesktopService.offsetY(name, landing.spot.row + shape.rows) - Theme.desktopGutter - y
                slide.enabled = true
                landing.showing = true
            }

            Behavior on x { id: slide; NumberAnimation { duration: Theme.durationFast; easing.type: Theme.easing } }
            Behavior on y { enabled: slide.enabled; NumberAnimation { duration: Theme.durationFast; easing.type: Theme.easing } }
            Behavior on width { enabled: slide.enabled; NumberAnimation { duration: Theme.durationFast; easing.type: Theme.easing } }
            Behavior on height { enabled: slide.enabled; NumberAnimation { duration: Theme.durationFast; easing.type: Theme.easing } }
        }

        // The spectra, under the widgets. Each runs past the board to the
        // screen's own edge.
        Repeater {
            model: ScriptModel {
                values: DesktopService.spectrumKeysOn(root.screenName)
            }

            EdgeSpectrum {
                board: surface
                screenName: root.screenName
                visible: !DesktopService.hidden
            }
        }

        // One widget per key: a Repeater given a new array rebuilds every
        // delegate. The rows change on every drop; the keys only on add and
        // remove.
        // The board with the dock's band given back, which is what the grid
        // is laid out over. The widgets sit in it, so
        // the board moving with the dock moves them not at all instead of
        // sliding them back into place.
        Item {
            id: field

            x: -DesktopService.insets.left
            width: surface.width + DesktopService.insets.left + DesktopService.insets.right
            height: surface.height + DesktopService.insets.bottom
            visible: !DesktopService.hidden

            Repeater {
                model: ScriptModel {
                    values: DesktopService.keysOn(root.screenName)
                }

                Widget {
                    board: surface
                    screenName: root.screenName
                }
            }

            // Live hot-reloading user desktop widget plugins (`~/.local/share/anidos/plugins`)
            Repeater {
                model: ScriptModel {
                    values: (root.screenName === MonitorService.effectivePrimaryName || MonitorService.effectivePrimaryName === "")
                        ? PluginService.widgetPlugins.map(p => p.id) : []
                }

                Item {
                    id: pluginWidgetShell
                    required property string modelData

                    readonly property var plugin: PluginService.findPlugin(modelData) ?? ({})
                    readonly property var pos: PluginService.widgetPosOf(plugin)

                    x: pos.x
                    y: pos.y
                    width: Math.max(120, plugin.widget?.width ?? 256)
                    height: Math.max(80, plugin.widget?.height ?? 138)
                    visible: plugin.kind === "widget"

                    DragHandler {
                        target: pluginWidgetShell
                        dragThreshold: 8
                        onActiveChanged: {
                            if (!active)
                                PluginService.setWidgetPos(pluginWidgetShell.modelData, pluginWidgetShell.x, pluginWidgetShell.y)
                        }
                    }

                    Loader {
                        id: pluginWidgetLoader
                        anchors.fill: parent
                        readonly property string revKey: pluginWidgetShell.plugin.entryUrl
                            ? `${pluginWidgetShell.plugin.entryUrl}?rev=${pluginWidgetShell.plugin.rev}` : ""

                        function syncSource(): void {
                            if (pluginWidgetLoader.revKey === "")
                                return
                            pluginWidgetLoader.setSource(pluginWidgetLoader.revKey, {
                                plugin: pluginWidgetShell.plugin,
                                pluginService: PluginService
                            })
                        }

                        onRevKeyChanged: syncSource()
                        Component.onCompleted: syncSource()
                    }
                }
            }
        }

        // The card of every module, only while arranging. Above the widgets but
        // below the one being dragged, so a widget dropped onto it is seen
        // arriving. It fills the board and places its card itself.
        Loader {
            anchors.fill: parent
            z: 1
            active: root.editing && DesktopService.galleryScreen === root.screenName
            sourceComponent: Tray { board: surface; screenName: root.screenName }
        }

        // The inspector, beside the selected widget and above everything. It
        // closes when a drag starts.
        Loader {
            anchors.fill: parent
            z: 5
            active: root.editing && DesktopService.picking === ""
                && root.about(DesktopService.selected)
            sourceComponent: Inspector { board: surface }
        }

        // A photo's picker, in the inspector's place while it is open.
        Loader {
            anchors.fill: parent
            z: 5
            active: root.editing && root.about(DesktopService.picking)
            sourceComponent: Picker { board: surface }
        }

    }

    // ── BACKDROP ────────────────────────────────────────────────────────────
    //
    // While arranging, the wallpaper under the grid: the windows on the
    // workspace go out of the way and the desk looks as it does empty.
    // Wrapped in LazyLoader so zero full-screen WlrLayer.Top surface or
    // decoded wallpaper GPU texture exists at rest when not editing widgets.
    LazyLoader {
        active: root.editing

        PanelWindow {
            id: backdropWindow
            CornerGuard {}

            screen: root.screen

            anchors {
                top: true
                left: true
                right: true
                bottom: true
            }

            WlrLayershell.namespace: "impasto-desktop-backdrop"
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0
            color: "transparent"

            // Takes no input, ever.
            mask: Region {}

            // The board's part of the screen, and the bar's band in zen, where
            // no bar covers the windows; the dock keeps its band.
            ClippingRectangle {
                id: backdropClip

                readonly property real band: SettingsService.barHidden ? DesktopService.insets.top : 0
                readonly property real bandTop: DesktopService.insets.top - band

                x: DesktopService.insets.left
                y: bandTop
                width: surface.width
                height: surface.height + band
                color: "transparent"
                visible: root.editing && root.raised && backdrop.status === Image.Ready

                // The whole screen, cropped and centred as the wallpaper daemon
                // draws it, loaded only while arranging widgets.
                Image {
                    id: backdrop

                    readonly property real ratio:
                        backdropWindow.screen ? backdropWindow.screen.devicePixelRatio : 1

                    x: -DesktopService.insets.left
                    // By id: a ClippingRectangle holds its children in an inner
                    // item, so `parent` is not this rectangle.
                    y: -backdropClip.bandTop
                    width: backdropWindow.width
                    height: backdropWindow.height
                    source: WallpaperService.currentWallpaper !== ""
                        ? DesktopService.urlOf(WallpaperService.currentWallpaper) : ""
                    sourceSize.width: backdropWindow.width * backdrop.ratio
                    sourceSize.height: backdropWindow.height * backdrop.ratio
                    fillMode: Image.PreserveAspectCrop
                    cache: false
                    asynchronous: true
                }
            }
        }
    }

    // ── MENU ────────────────────────────────────────────────────────────────
    //
    // Right-click menu. On the background: arrange, new note, wallpaper,
    // palette, settings. On a widget: Edit (opens its inspector), Remove, and
    // Open for a note.
    //
    // A surface of its own on the top layer, so the desk stays under the
    // windows while it is open: raising the desk for it drew every widget over
    // a floating window. It is the whole screen and clear, so a click anywhere
    // else closes it.
    LazyLoader {
        active: root.menu !== null && root.menu.screen === root.screenName && !root.editing

        PanelWindow {
            id: menuWindow
            CornerGuard {}

            readonly property var menu: root.menu
            readonly property var row: menu && menu.key !== "" ? DesktopService.entryOf(menu.key) : null
            readonly property bool onNote: row !== null && row.id === "notes"

            screen: root.screen

            anchors {
                top: true
                left: true
                right: true
                bottom: true
            }

            WlrLayershell.namespace: "impasto-desktop-menu"
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0
            color: "transparent"

            mask: Region {
                width: menuWindow.width
                height: menuWindow.height
            }

            TapHandler {
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onTapped: DesktopService.closeMenu()
            }

            // At the click, in the board's coordinates, kept on the board.
            PopMenu {
                x: DesktopService.insets.left + (menuWindow.menu
                    ? Math.max(Theme.desktopGutter, Math.min(
                        surface.width - Theme.desktopGutter - width, menuWindow.menu.x))
                    : 0)
                y: DesktopService.insets.top + (menuWindow.menu
                    ? Math.max(Theme.desktopGutter, Math.min(
                        surface.height - Theme.desktopGutter - height, menuWindow.menu.y))
                    : 0)

                rows: {
                    if (!menuWindow.menu)
                        return []
                    if (menuWindow.menu.file) {
                        const f = menuWindow.menu.file
                        const list = [
                            { id: "open_file", label: Tr.t("Open"), icon: "󰏌", warn: false },
                            { id: "quick_look", label: Tr.t("Quick Look"), icon: "󰈈", hint: "Space", warn: false }
                        ]
                        if (f.kind === "dir")
                            list.push({ id: "open_terminal_dir", label: Tr.t("Open Terminal Here"), icon: "", hint: "Kitty", warn: false })
                        list.push({ separator: true })
                        list.push({ id: "rename_file", label: Tr.t("Rename"), icon: "󰏫", hint: "F2", warn: false })
                        list.push({ id: "copy_path", label: Tr.t("Copy Path"), icon: "󰆏", warn: false })
                        list.push({ id: "open_folder", label: Tr.t("Open Desktop Folder"), icon: "󰉋", warn: false })
                        list.push({ separator: true })
                        list.push({ id: "trash_file", label: Tr.t("Move to Trash"), icon: "󰆴", hint: "Del", warn: true })
                        return list
                    }
                    if (menuWindow.menu.key === "") {
                        if (DesktopService.menuView === "sort") {
                            const out = [{ id: "view_back", label: Tr.t("Back"), icon: "󰅁", warn: false }, { separator: true }]
                            for (const opt of DesktopService.sortOptions) {
                                out.push({
                                    id: "sort_" + opt.id,
                                    label: Tr.t("Sort by ") + Tr.t(opt.label),
                                    icon: "󰒺",
                                    checked: (SettingsService.desktopIconSort || "kind") === opt.id,
                                    warn: false
                                })
                            }
                            return out
                        }
                        if (DesktopService.menuView === "size") {
                            const out = [{ id: "view_back", label: Tr.t("Back"), icon: "󰅁", warn: false }, { separator: true }]
                            for (const opt of DesktopService.sizeOptions) {
                                out.push({
                                    id: "size_" + opt.id,
                                    label: Tr.t(opt.label) + Tr.t(" Icons"),
                                    icon: "󰘖",
                                    checked: (SettingsService.desktopIconSize || "medium") === opt.id,
                                    warn: false
                                })
                            }
                            return out
                        }
                        return [
                            { id: "new_folder", label: Tr.t("New Folder"), icon: "󰉋", warn: false },
                            { id: "new_file", label: Tr.t("New Empty File"), icon: "󰈔", warn: false },
                            { id: "paste", label: Tr.t("Paste"), icon: "󰆒", warn: false },
                            { separator: true },
                            { id: "view_sort", label: Tr.t("Sort By"), icon: "󰒺", hint: DesktopService.sortLabel(SettingsService.desktopIconSort) + " ▸", warn: false },
                            { id: "view_size", label: Tr.t("Icon Size"), icon: "󰘖", hint: DesktopService.iconSizeLabel(SettingsService.desktopIconSize) + " ▸", warn: false },
                            { id: "arrange", label: Tr.t("Arrange & Add Widgets"), icon: "󰆾", warn: false },
                            { id: "toggle_hidden", label: SettingsService.desktopHidden ? Tr.t("Show Desktop Items") : Tr.t("Hide Desktop Items"), icon: SettingsService.desktopHidden ? "󰈈" : "󰈉", warn: false },
                            { separator: true },
                            { id: "open_terminal", label: Tr.t("Open in Terminal"), icon: "", warn: false },
                            { id: "open_folder", label: Tr.t("Open Desktop in Files"), icon: "󰉋", warn: false },
                            { id: "note", label: Tr.t("New Note"), icon: "󰎞", warn: false },
                            { separator: true },
                            { id: "wallpaper", label: Tr.t("Change Wallpaper"), icon: "󰸉", warn: false },
                            { id: "palette", label: Tr.t("Palette & Theme"), icon: "󰏘", warn: false },
                            { id: "display_settings", label: Tr.t("Display Settings"), icon: "󰍹", warn: false },
                            { id: "settings", label: Tr.t("System Settings"), icon: "󰒓", warn: false }
                        ]
                    }
                    const rows = []
                    if (menuWindow.onNote)
                        rows.push({ id: "open", label: Tr.t("Open Note"), icon: "󰏫", warn: false })
                    rows.push({ id: "edit", label: Tr.t("Edit Widget"), icon: "󰆾", warn: false })
                    rows.push({ id: "remove", label: Tr.t("Remove Widget"), icon: "󰆴", warn: true })
                    return rows
                }
                onChosen: id => {
                    if (id === "view_sort") {
                        DesktopService.menuView = "sort"
                        return
                    }
                    if (id === "view_size") {
                        DesktopService.menuView = "size"
                        return
                    }
                    if (id === "view_back") {
                        DesktopService.menuView = "main"
                        return
                    }
                    if (id.startsWith("sort_")) {
                        SettingsService.set("desktopIconSort", id.slice(5))
                        DesktopService.resetIconPositions()
                        DesktopService.closeMenu()
                        return
                    }
                    if (id.startsWith("size_")) {
                        SettingsService.set("desktopIconSize", id.slice(5))
                        DesktopService.closeMenu()
                        return
                    }
                    const menu = menuWindow.menu
                    const row = menuWindow.row
                    DesktopService.closeMenu()
                    switch (id) {
                    case "open_file":
                        DesktopService.openDesktopFile(menu.file)
                        break
                    case "quick_look":
                        DesktopService.openQuickLook(menu.file)
                        break
                    case "open_terminal_dir":
                        DesktopService.openTerminalHere(menu.file)
                        break
                    case "open_terminal":
                        DesktopService.openTerminalHere(null)
                        break
                    case "rename_file":
                        DesktopService.startRename(menu.file)
                        break
                    case "copy_path":
                        DesktopService.copyDesktopPath(menu.file)
                        break
                    case "open_folder":
                        DesktopService.openDesktopFolder()
                        break
                    case "trash_file":
                        DesktopService.trashDesktopFile(menu.file)
                        break
                    case "new_folder":
                        DesktopService.newDesktopFolder("New Folder")
                        break
                    case "new_file":
                        DesktopService.newDesktopFile("Untitled.txt")
                        break
                    case "paste":
                        DesktopService.pasteToDesktop()
                        break
                    case "toggle_hidden":
                        SettingsService.set("desktopHidden", !SettingsService.desktopHidden)
                        break
                    case "arrange":
                        DesktopService.edit(true, root.screenName)
                        break
                    case "note":
                        NotesService.create()
                        ModuleService.requestPanel("notes")
                        break
                    case "wallpaper":
                        if (OmarchyService.active)
                            OmarchyService.toggleMenu("background")
                        else
                            ModuleService.requestPanel("appearance")
                        break
                    case "palette":
                        if (OmarchyService.active)
                            OmarchyService.toggleMenu("theme")
                        else
                            ModuleService.requestPanel("palette")
                        break
                    case "display_settings":
                        DesktopService.settingsSectionRequested("monitors")
                        break
                    case "settings":
                        DesktopService.settingsRequested()
                        break
                    case "open": {
                        const note = NotesService.noteFor(row)
                        NotesService.open(note ? note.key : "")
                        ModuleService.requestPanel("notes")
                        break
                    }
                    case "edit":
                        DesktopService.edit(true, root.screenName)
                        DesktopService.selected = menu.key
                        break
                    case "remove":
                        DesktopService.remove(menu.key)
                        break
                    }
                }
            }
        }
    }

    Component {
        id: lattice

        Item {
            Repeater {
                model: DesktopService.columnsOn(root.screenName) * DesktopService.rowsOn(root.screenName)

                Rectangle {
                    id: square

                    required property int index
                    readonly property int columns: DesktopService.columnsOn(root.screenName)
                    readonly property int col: square.index % square.columns
                    readonly property int row: Math.floor(square.index / square.columns)

                    x: DesktopService.offsetX(root.screenName, square.col)
                    y: DesktopService.offsetY(root.screenName, square.row)
                    width: DesktopService.offsetX(root.screenName, square.col + 1) - Theme.desktopGutter - square.x
                    height: DesktopService.offsetY(root.screenName, square.row + 1) - Theme.desktopGutter - square.y
                    radius: Theme.radiusSmall
                    color: "transparent"
                    border.color: Theme.hairline
                    border.width: 1
                }
            }
        }
    }
}
