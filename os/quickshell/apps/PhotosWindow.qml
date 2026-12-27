import QtQuick
import QtQuick.Layouts
import QtMultimedia
import Quickshell
import Quickshell.Widgets

import "../components"
import "../components/ui"
import "../services"
import "../theme"

AppWindowFrame {
    id: root

    title: "Photos"
    implicitWidth: 1080
    implicitHeight: 700

    signal openCameraAppRequested()

    onShownChanged: {
        if (shown)
            PhotosService.refresh()
    }

    contentComponent: Component {
        Item {
            id: page
            anchors.fill: parent
            focus: true

            property int thumbSize: 168
            property real zoomLevel: 1.0
            property real panX: 0.0
            property real panY: 0.0
            property bool infoOpen: false
            property bool editorOpen: false

            // Photo Editor live state
            property real edBrightness: 0
            property real edContrast: 0
            property real edSaturation: 0
            property real edWarmth: 0
            property real edSharpness: 0
            property real edVignette: 0
            property real edStraighten: 0
            property int edRotation: 0
            property bool edFlipH: false
            property bool edFlipV: false
            property string edPreset: "none"
            property string edCropAspect: "none"
            // Interactive Free Crop (normalized 0..1 relative to painted image)
            property real edCropX: 0.0
            property real edCropY: 0.0
            property real edCropW: 1.0
            property real edCropH: 1.0
            property bool edCropMode: false
            property string edTab: "crop" // "crop" | "adjust" | "filters" | "markup"
            // Immersive auto-hide viewer chrome (photos & videos)
            property bool chromeVisible: true
            property string edMarkupTool: "none" // "none" | "pen" | "highlight" | "redact"
            property string edMarkupColor: "#01d2fb"
            property var edStrokes: []

            // Video Editor & Player live state
            property real vidTrimStart: 0
            property real vidTrimEnd: 0
            property int vidRotation: 0
            property bool vidMute: false
            property bool vidLoop: false
            property real vidSpeed: 1.0
            property string vidFormat: "mp4"
            property string vidResolution: "original"
            property string vidQuality: "high"

            readonly property bool isVideo: PhotosService.selectedPhoto && PhotosService.selectedPhoto.kind === "video"
            readonly property bool isGif: Boolean(PhotosService.selectedPhoto && /\.(gif|apng)$/i.test(String(PhotosService.selectedPhoto.path || "")))
            property bool gifPlaying: true
            property bool viewerFullscreen: false

            function toggleFullscreen(): void {
                page.viewerFullscreen = !page.viewerFullscreen
                Quickshell.execDetached(["hyprctl", "dispatch", "fullscreen", "1"])
            }

            function resetView(): void {
                page.zoomLevel = 1.0
                page.panX = 0.0
                page.panY = 0.0
            }

            function resetEditor(): void {
                page.edBrightness = 0
                page.edContrast = 0
                page.edSaturation = 0
                page.edWarmth = 0
                page.edSharpness = 0
                page.edVignette = 0
                page.edStraighten = 0
                page.edRotation = 0
                page.edFlipH = false
                page.edFlipV = false
                page.edPreset = "none"
                page.edCropAspect = "none"
                page.edCropX = 0.0
                page.edCropY = 0.0
                page.edCropW = 1.0
                page.edCropH = 1.0
                page.edCropMode = false
                page.edMarkupTool = "none"
                page.edStrokes = []
                page.vidTrimStart = 0
                page.vidTrimEnd = 0
                page.vidRotation = 0
                page.vidMute = false
                page.vidLoop = false
                page.vidSpeed = 1.0
                page.vidFormat = "mp4"
                page.vidResolution = "original"
                page.vidQuality = "high"
            }

            function zoomAt(factor: real, focalX: real, focalY: real, viewW: real, viewH: real): void {
                const oldZ = page.zoomLevel
                const newZ = Math.max(0.5, Math.min(8.0, oldZ * factor))
                if (Math.abs(newZ - oldZ) < 0.0001)
                    return
                if (newZ <= 1.02) {
                    page.zoomLevel = newZ
                    page.panX = 0
                    page.panY = 0
                    return
                }
                const cx = focalX - viewW * 0.5
                const cy = focalY - viewH * 0.5
                const ratio = newZ / oldZ
                page.panX = cx - (cx - page.panX) * ratio
                page.panY = cy - (cy - page.panY) * ratio
                page.zoomLevel = newZ
            }

            function formatMs(ms: real): string {
                const s = Math.max(0, Math.floor(ms / 1000))
                const m = Math.floor(s / 60)
                const sec = s % 60
                return `${m}:${sec < 10 ? "0" : ""}${sec}`
            }

            Connections {
                target: PhotosService
                function onSelectedPhotoChanged(): void {
                    page.resetView()
                    page.resetEditor()
                }
            }

            Keys.onPressed: event => {
                if (!PhotosService.lightboxOpen) {
                    if (event.key === Qt.Key_Escape && PhotosService.activePage === "global" && PhotosService.selectedFolderPath !== "") {
                        PhotosService.selectedFolderPath = ""
                        event.accepted = true
                    }
                    return
                }
                if (event.key === Qt.Key_Escape) {
                    if (page.editorOpen) {
                        page.editorOpen = false
                    } else if (page.infoOpen) {
                        page.infoOpen = false
                    } else {
                        PhotosService.lightboxOpen = false
                        page.resetView()
                    }
                    event.accepted = true
                } else if (event.key === Qt.Key_Left) {
                    PhotosService.stepLightbox(-1)
                    event.accepted = true
                } else if (event.key === Qt.Key_Right) {
                    PhotosService.stepLightbox(1)
                    event.accepted = true
                } else if (event.key === Qt.Key_0) {
                    page.resetView()
                    event.accepted = true
                } else if (event.key === Qt.Key_I) {
                    page.infoOpen = !page.infoOpen
                    if (page.infoOpen) page.editorOpen = false
                    event.accepted = true
                } else if (event.key === Qt.Key_E) {
                    page.editorOpen = !page.editorOpen
                    if (page.editorOpen) page.infoOpen = false
                    event.accepted = true
                } else if (event.key === Qt.Key_F || event.key === Qt.Key_F11) {
                    page.toggleFullscreen()
                    event.accepted = true
                } else if (event.key === Qt.Key_Space && page.isGif) {
                    page.gifPlaying = !page.gifPlaying
                    event.accepted = true
                } else if (event.key === Qt.Key_Space && page.isVideo) {
                    if (videoPlayer.playbackState === MediaPlayer.PlayingState)
                        videoPlayer.pause()
                    else
                        videoPlayer.play()
                    event.accepted = true
                } else if (event.key === Qt.Key_Comma && page.isVideo) {
                    videoPlayer.pause()
                    videoPlayer.position = Math.max(0, videoPlayer.position - 40)
                    event.accepted = true
                } else if (event.key === Qt.Key_Period && page.isVideo) {
                    videoPlayer.pause()
                    videoPlayer.position = Math.min(videoPlayer.duration, videoPlayer.position + 40)
                    event.accepted = true
                }
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 10

                // ── COMPACT TOOLBAR ─────────────────────────────────────────
                AnidCompactBar {
                    leading: [
                        Rectangle {
                            height: 32
                            radius: 16
                            color: Theme.cardIn(QsWindow.window)
                            border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                            border.color: Theme.cardBorderIn(QsWindow.window)
                            implicitWidth: pageTabsRow.implicitWidth + 6

                            RowLayout {
                                id: pageTabsRow
                                anchors.centerIn: parent
                                spacing: 2

                                Repeater {
                                    model: [
                                        { id: "gallery", label: page.width < 640 ? "Library" : "Library (By Date)", icon: "󰉏", badge: PhotosService.totalGallery },
                                        { id: "global", label: page.width < 640 ? "Folders" : "Albums & Folders", icon: "󰉋", badge: PhotosService.totalFolders }
                                    ]

                                    Rectangle {
                                        required property var modelData
                                        height: 26
                                        radius: 13
                                        implicitWidth: tabInner.implicitWidth + 16
                                        readonly property bool active: PhotosService.activePage === modelData.id
                                        color: active ? Theme.accent : (tabHov.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : "transparent")
                                        Behavior on color { ColorAnimation { duration: Theme.durationFast } }

                                        RowLayout {
                                            id: tabInner
                                            anchors.centerIn: parent
                                            spacing: 5

                                            Text {
                                                text: parent.parent.modelData.icon
                                                font.family: Theme.fontMono
                                                font.pixelSize: 12
                                                color: parent.parent.active ? Theme.accentText : Theme.textIn(QsWindow.window)
                                            }
                                            Text {
                                                text: parent.parent.modelData.label
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 11
                                                font.weight: parent.parent.active ? Font.Bold : Font.Medium
                                                color: parent.parent.active ? Theme.accentText : Theme.textIn(QsWindow.window)
                                            }
                                            Rectangle {
                                                height: 16
                                                radius: 8
                                                implicitWidth: Math.max(16, cntTxt.implicitWidth + 8)
                                                color: parent.parent.active ? Qt.alpha("#000000", 0.22) : Qt.alpha(Theme.textIn(QsWindow.window), 0.08)

                                                Text {
                                                    id: cntTxt
                                                    anchors.centerIn: parent
                                                    text: String(parent.parent.parent.modelData.badge)
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 9
                                                    font.weight: Font.Bold
                                                    color: parent.parent.parent.active ? Theme.accentText : Theme.textMutedIn(QsWindow.window)
                                                }
                                            }
                                        }

                                        MouseArea {
                                            id: tabHov
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                PhotosService.activePage = parent.modelData.id
                                                PhotosService.lightboxOpen = false
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    ]

                    // Search box
                    Rectangle {
                        width: page.width < 680 ? 140 : 210
                        height: 32
                        radius: 16
                        color: searchInput.activeFocus ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                        border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 8
                            spacing: 6

                            Text {
                                text: "󰍉"
                                font.family: Theme.fontMono
                                font.pixelSize: 13
                                color: searchInput.activeFocus ? Theme.accent : Theme.textMutedIn(QsWindow.window)
                            }

                            TextInput {
                                id: searchInput
                                Layout.fillWidth: true
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                color: Theme.textIn(QsWindow.window)
                                clip: true
                                onTextChanged: PhotosService.searchQuery = text

                                Text {
                                    anchors.fill: parent
                                    visible: !parent.text && !parent.activeFocus
                                    text: "Search photos & videos…"
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 11
                                    color: Theme.textMutedIn(QsWindow.window)
                                }
                            }

                            Text {
                                visible: searchInput.text !== ""
                                text: "󰅖"
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                color: Theme.textMutedIn(QsWindow.window)

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: searchInput.text = ""
                                }
                            }
                        }
                    }

                    PillButton {
                        icon: "󰄀"
                        text: page.width < 560 ? "" : "Camera"
                        active: true
                        implicitHeight: 32
                        onClicked: root.openCameraAppRequested()
                    }
                }

                // ── SUB-BAR: FILTER PILLS / BREADCRUMB ──────────────────────
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    RowLayout {
                        visible: PhotosService.activePage === "gallery"
                        spacing: 6

                        Repeater {
                            model: [
                                { id: "all", label: "All", icon: "󰉏" },
                                { id: "Photos", label: "Photos", icon: "󰋩" },
                                { id: "Videos", label: "Videos", icon: "󰕧" },
                                { id: "Camera", label: "Camera", icon: "󰄀" },
                                { id: "Screenshots", label: "Screenshots", icon: "󰹑" },
                                { id: "Favorites", label: "Favorites", icon: "♥" }
                            ]

                            Rectangle {
                                required property var modelData
                                height: 28
                                radius: 14
                                implicitWidth: fRow.implicitWidth + 18
                                readonly property bool selected: PhotosService.galleryFilter === modelData.id
                                color: selected ? Qt.alpha(Theme.accent, 0.2) : (fHov.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window))
                                Behavior on color { ColorAnimation { duration: Theme.durationFast } }

                                RowLayout {
                                    id: fRow
                                    anchors.centerIn: parent
                                    spacing: 5
                                    Text {
                                        text: parent.parent.modelData.icon
                                        font.family: Theme.fontMono
                                        font.pixelSize: 12
                                        color: parent.parent.selected ? Theme.accent : Theme.textMutedIn(QsWindow.window)
                                    }
                                    Text {
                                        text: parent.parent.modelData.label
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 11
                                        font.weight: parent.parent.selected ? Font.Bold : Font.Medium
                                        color: parent.parent.selected ? Theme.accent : Theme.textIn(QsWindow.window)
                                    }
                                }

                                MouseArea {
                                    id: fHov
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: PhotosService.galleryFilter = parent.modelData.id
                                }
                            }
                        }
                    }

                    RowLayout {
                        visible: PhotosService.activePage === "global"
                        spacing: 8

                        Rectangle {
                            visible: PhotosService.selectedFolderPath !== ""
                            height: 28
                            radius: 14
                            implicitWidth: backRow.implicitWidth + 20
                            color: Qt.alpha(Theme.accent, 0.18)

                            RowLayout {
                                id: backRow
                                anchors.centerIn: parent
                                spacing: 6
                                Text { text: "󰁍"; font.family: Theme.fontMono; font.pixelSize: 13; color: Theme.accent }
                                Text { text: "All Folders"; font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.Bold; color: Theme.accent }
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: PhotosService.selectedFolderPath = ""
                            }
                        }

                        Text {
                            text: PhotosService.activeFolderObject
                                ? `󰉋 ${PhotosService.activeFolderObject.folderName} (${PhotosService.activeFolderObject.parentHint} · ${PhotosService.activeFolderObject.count} items)`
                                : "Organized by folder across your entire system"
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            font.weight: PhotosService.activeFolderObject ? Font.DemiBold : Font.Normal
                            color: PhotosService.activeFolderObject ? Theme.textIn(QsWindow.window) : Theme.textMutedIn(QsWindow.window)
                        }
                    }

                    Item { Layout.fillWidth: true }

                    RowLayout {
                        spacing: 6
                        Repeater {
                            model: [
                                { label: "S", size: 128 },
                                { label: "M", size: 168 },
                                { label: "L", size: 224 }
                            ]
                            Rectangle {
                                required property var modelData
                                width: 26
                                height: 24
                                radius: 8
                                color: page.thumbSize === modelData.size ? Theme.accent : Theme.cardIn(QsWindow.window)
                                Text {
                                    anchors.centerIn: parent
                                    text: parent.modelData.label
                                    font.family: Theme.fontMono
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    color: page.thumbSize === parent.modelData.size ? Theme.accentText : Theme.textIn(QsWindow.window)
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: page.thumbSize = parent.modelData.size
                                }
                            }
                        }

                        PillButton {
                            icon: "󰑐"
                            text: ""
                            implicitWidth: 30
                            implicitHeight: 26
                            onClicked: PhotosService.refresh()
                        }
                    }
                }

                // ── MAIN CONTENT AREA ───────────────────────────────────────
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    // PAGE 1: DATE GALLERY
                    Flickable {
                        id: galleryFlick
                        anchors.fill: parent
                        visible: PhotosService.activePage === "gallery"
                        contentWidth: width
                        contentHeight: galleryCol.implicitHeight + 24
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        ColumnLayout {
                            id: galleryCol
                            width: galleryFlick.width
                            spacing: 20

                            Repeater {
                                model: PhotosService.filteredGalleryGroups

                                ColumnLayout {
                                    id: dateGroupDelegate
                                    required property var modelData
                                    Layout.fillWidth: true
                                    spacing: 10

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 10

                                        Text {
                                            text: dateGroupDelegate.modelData.dateLabel
                                            font.family: Theme.fontFamily
                                            font.pixelSize: 14
                                            font.weight: Font.Bold
                                            color: Theme.textIn(QsWindow.window)
                                        }
                                        Rectangle {
                                            height: 20
                                            radius: 10
                                            implicitWidth: grpCnt.implicitWidth + 12
                                            color: Theme.cardIn(QsWindow.window)
                                            Text {
                                                id: grpCnt
                                                anchors.centerIn: parent
                                                text: `${(dateGroupDelegate.modelData.items || []).length}`
                                                font.family: Theme.fontMono
                                                font.pixelSize: 10
                                                color: Theme.textMutedIn(QsWindow.window)
                                            }
                                        }
                                        Rectangle {
                                            Layout.fillWidth: true
                                            height: 1
                                            color: Qt.alpha(Theme.textIn(QsWindow.window), 0.08)
                                        }
                                    }

                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 10

                                        Repeater {
                                            model: dateGroupDelegate.modelData.items || []

                                            Item {
                                                required property var modelData
                                                width: page.thumbSize
                                                height: page.thumbSize

                                                ClippingRectangle {
                                                    anchors.fill: parent
                                                    radius: 14
                                                    color: Theme.cardIn(QsWindow.window)

                                                    Image {
                                                        anchors.fill: parent
                                                        source: modelData.thumbUrl || modelData.url
                                                        fillMode: Image.PreserveAspectCrop
                                                        sourceSize.width: page.thumbSize * 2
                                                        sourceSize.height: page.thumbSize * 2
                                                        cache: true
                                                        asynchronous: true
                                                    }

                                                    // Video play badge
                                                    Rectangle {
                                                        visible: modelData.kind === "video"
                                                        anchors.top: parent.top
                                                        anchors.right: parent.right
                                                        anchors.margins: 8
                                                        height: 22
                                                        radius: 11
                                                        implicitWidth: vidBadgeRow.implicitWidth + 12
                                                        color: Qt.alpha("#06080f", 0.78)
                                                        RowLayout {
                                                            id: vidBadgeRow
                                                            anchors.centerIn: parent
                                                            spacing: 4
                                                            Text { text: "▶"; font.pixelSize: 9; color: "#ffffff" }
                                                            Text { text: "VIDEO"; font.family: Theme.fontMono; font.pixelSize: 9; font.weight: Font.Bold; color: "#ffffff" }
                                                        }
                                                    }

                                                    // Subtle favorite heart only (no hover timestamp overlay)
                                                    Text {
                                                        visible: Boolean(modelData.favorite)
                                                        anchors.right: parent.right
                                                        anchors.bottom: parent.bottom
                                                        anchors.margins: 8
                                                        text: "♥"
                                                        font.pixelSize: 13
                                                        color: Theme.red
                                                        style: Text.Outline
                                                        styleColor: Qt.alpha("#000000", 0.55)
                                                    }

                                                    MouseArea {
                                                        id: photoHover
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: PhotosService.selectPhoto(modelData)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 280
                                visible: PhotosService.filteredGalleryGroups.length === 0
                                radius: Theme.radiusLarge
                                color: Theme.cardIn(QsWindow.window)
                                border.width: 1
                                border.color: Theme.cardBorderIn(QsWindow.window)

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: 10
                                    Text { Layout.alignment: Qt.AlignHCenter; text: "󰉏"; font.family: Theme.fontMono; font.pixelSize: 40; color: Theme.textMutedIn(QsWindow.window) }
                                    Text { Layout.alignment: Qt.AlignHCenter; text: "No media matches this filter"; font.family: Theme.fontFamily; font.pixelSize: 15; font.weight: Font.DemiBold; color: Theme.textIn(QsWindow.window) }
                                    PillButton { Layout.alignment: Qt.AlignHCenter; icon: "󰄀"; text: "Open Camera"; active: true; onClicked: root.openCameraAppRequested() }
                                }
                            }
                        }
                    }

                    // PAGE 2A: FOLDERS GRID
                    GridView {
                        id: foldersGrid
                        anchors.fill: parent
                        visible: PhotosService.activePage === "global" && PhotosService.selectedFolderPath === ""
                        clip: true
                        cellWidth: 266
                        cellHeight: 236
                        model: PhotosService.filteredGlobalFolders

                        delegate: Item {
                            id: folderCardDelegate
                            required property var modelData
                            width: 254
                            height: 224

                            Rectangle {
                                anchors.fill: parent
                                radius: 16
                                color: folderMouse.containsMouse ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                                border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                                border.color: Theme.cardBorderIn(QsWindow.window)
                                Behavior on color { ColorAnimation { duration: Theme.durationFast } }

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 8

                                    ClippingRectangle {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        radius: 12
                                        color: Qt.alpha(Theme.textIn(QsWindow.window), 0.06)

                                        GridLayout {
                                            anchors.fill: parent
                                            columns: (folderCardDelegate.modelData.covers || []).length > 1 ? 2 : 1
                                            rowSpacing: 2
                                            columnSpacing: 2

                                            Repeater {
                                                model: folderCardDelegate.modelData.covers || []
                                                ClippingRectangle {
                                                    required property string modelData
                                                    Layout.fillWidth: true
                                                    Layout.fillHeight: true
                                                    radius: 4
                                                    color: Theme.cardIn(QsWindow.window)
                                                    Image {
                                                        anchors.fill: parent
                                                        source: modelData
                                                        fillMode: Image.PreserveAspectCrop
                                                        sourceSize.width: 200
                                                        sourceSize.height: 200
                                                        cache: true
                                                        asynchronous: true
                                                    }
                                                }
                                            }
                                        }

                                        Rectangle {
                                            anchors.right: parent.right
                                            anchors.bottom: parent.bottom
                                            anchors.margins: 8
                                            height: 22
                                            radius: 11
                                            implicitWidth: fCountText.implicitWidth + 14
                                            color: Qt.alpha("#000000", 0.72)
                                            Text {
                                                id: fCountText
                                                anchors.centerIn: parent
                                                text: `${folderCardDelegate.modelData.count} items`
                                                font.family: Theme.fontMono
                                                font.pixelSize: 10
                                                font.weight: Font.Bold
                                                color: "#ffffff"
                                            }
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Text { text: "󰉋"; font.family: Theme.fontMono; font.pixelSize: 16; color: Theme.accent }
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text { Layout.fillWidth: true; text: folderCardDelegate.modelData.folderName; font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.Bold; color: Theme.textIn(QsWindow.window); elide: Text.ElideRight }
                                            Text { Layout.fillWidth: true; text: folderCardDelegate.modelData.parentHint; font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.textMutedIn(QsWindow.window); elide: Text.ElideMiddle }
                                        }
                                    }
                                }

                                MouseArea {
                                    id: folderMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: PhotosService.selectedFolderPath = folderCardDelegate.modelData.folderPath
                                }
                            }
                        }
                    }

                    // PAGE 2B: INSIDE SELECTED FOLDER
                    GridView {
                        id: singleFolderPhotosGrid
                        anchors.fill: parent
                        visible: PhotosService.activePage === "global" && PhotosService.selectedFolderPath !== ""
                        clip: true
                        cellWidth: page.thumbSize + 10
                        cellHeight: page.thumbSize + 10
                        model: PhotosService.activeFolderObject ? (PhotosService.activeFolderObject.items || []) : []

                        delegate: Item {
                            required property var modelData
                            width: page.thumbSize
                            height: page.thumbSize

                            ClippingRectangle {
                                anchors.fill: parent
                                radius: 14
                                color: Theme.cardIn(QsWindow.window)

                                Image {
                                    anchors.fill: parent
                                    source: modelData.thumbUrl || modelData.url
                                    fillMode: Image.PreserveAspectCrop
                                    sourceSize.width: page.thumbSize * 2
                                    sourceSize.height: page.thumbSize * 2
                                    cache: true
                                    asynchronous: true
                                }

                                Rectangle {
                                    visible: modelData.kind === "video"
                                    anchors.top: parent.top
                                    anchors.right: parent.right
                                    anchors.margins: 8
                                    height: 20
                                    radius: 10
                                    implicitWidth: 46
                                    color: Qt.alpha("#06080f", 0.78)
                                    Text { anchors.centerIn: parent; text: "▶ VID"; font.family: Theme.fontMono; font.pixelSize: 9; font.weight: Font.Bold; color: "#ffffff" }
                                }

                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    height: 30
                                    color: Qt.alpha("#000000", 0.65)
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.margins: 8
                                        text: modelData.name
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 10
                                        color: "#ffffff"
                                        elide: Text.ElideMiddle
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: PhotosService.selectPhoto(modelData)
                                }
                            }
                        }
                    }

                    // ── PRO STUDIO LIGHTBOX (IMAGE + VIDEO + INFO + EDITOR) ──
                    Rectangle {
                        id: lightbox
                        anchors.fill: parent
                        visible: PhotosService.lightboxOpen && PhotosService.selectedPhoto !== null
                        radius: Theme.radiusLarge
                        color: Qt.alpha("#07090f", 0.97)
                        z: 20

                        onVisibleChanged: {
                            if (!visible) {
                                videoPlayer.stop()
                                idleHideTimer.stop()
                            } else {
                                page.chromeVisible = true
                                idleHideTimer.restart()
                            }
                        }

                        Timer {
                            id: idleHideTimer
                            interval: 2500
                            onTriggered: {
                                if (!page.editorOpen && !page.infoOpen)
                                    page.chromeVisible = false
                            }
                        }

                        HoverHandler {
                            onPointChanged: {
                                if (!page.chromeVisible) page.chromeVisible = true
                                idleHideTimer.restart()
                            }
                        }

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 14
                            spacing: 10

                            // Top Studio Toolbar (auto-hides on idle or single click)
                            RowLayout {
                                id: lightboxTopBar
                                Layout.fillWidth: true
                                spacing: 8
                                visible: opacity > 0.01
                                opacity: (page.chromeVisible || page.editorOpen || page.infoOpen) ? 1.0 : 0.0
                                Behavior on opacity { NumberAnimation { duration: 180 } }

                                PillButton { darkSurface: true;
                                    icon: "󰁍"
                                    text: "Library"
                                    implicitHeight: 32
                                    onClicked: {
                                        videoPlayer.stop()
                                        PhotosService.lightboxOpen = false
                                        page.infoOpen = false
                                        page.editorOpen = false
                                        page.resetView()
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    Text {
                                        text: PhotosService.selectedPhoto ? PhotosService.selectedPhoto.name : ""
                                        font.family: Theme.fontFamily
                                        font.pixelSize: 13
                                        font.weight: Font.Bold
                                        color: "#ffffff"
                                        elide: Text.ElideMiddle
                                    }
                                    Text {
                                        text: PhotosService.selectedPhoto
                                            ? `${PhotosService.selectedPhoto.dateLabel} · ${PhotosService.selectedPhoto.timeLabel} · ${PhotosService.selectedPhoto.sizeHuman}` + (PhotosService.currentInfo && PhotosService.currentInfo.width > 0 ? ` · ${PhotosService.currentInfo.width}×${PhotosService.currentInfo.height}` : "")
                                            : ""
                                        font.family: Theme.fontMono
                                        font.pixelSize: 10
                                        color: "#9aa4b8"
                                        elide: Text.ElideMiddle
                                    }
                                }

                                // Smooth zoom controls (images)
                                RowLayout {
                                    visible: !page.isVideo
                                    spacing: 4
                                    PillButton { darkSurface: true;
                                        icon: "󰍴"
                                        text: ""
                                        implicitWidth: 30
                                        implicitHeight: 30
                                        onClicked: page.zoomAt(0.8, stage.width * 0.5, stage.height * 0.5, stage.width, stage.height)
                                    }
                                    Rectangle {
                                        height: 30
                                        radius: 15
                                        implicitWidth: 52
                                        color: Qt.alpha("#ffffff", 0.08)
                                        Text {
                                            anchors.centerIn: parent
                                            text: `${Math.round(page.zoomLevel * 100)}%`
                                            font.family: Theme.fontMono
                                            font.pixelSize: 11
                                            color: "#ffffff"
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: page.resetView()
                                        }
                                    }
                                    PillButton { darkSurface: true;
                                        icon: "󰐕"
                                        text: ""
                                        implicitWidth: 30
                                        implicitHeight: 30
                                        onClicked: page.zoomAt(1.25, stage.width * 0.5, stage.height * 0.5, stage.width, stage.height)
                                    }
                                }

                                PillButton { darkSurface: true;
                                    icon: "󰏫"
                                    text: "Edit"
                                    active: page.editorOpen
                                    implicitHeight: 32
                                    onClicked: {
                                        page.editorOpen = !page.editorOpen
                                        if (page.editorOpen) page.infoOpen = false
                                    }
                                }

                                PillButton { darkSurface: true;
                                    icon: "󰋼"
                                    text: "Info"
                                    active: page.infoOpen
                                    implicitHeight: 32
                                    onClicked: {
                                        page.infoOpen = !page.infoOpen
                                        if (page.infoOpen) page.editorOpen = false
                                    }
                                }

                                PillButton { darkSurface: true;
                                    icon: (PhotosService.selectedPhoto && PhotosService.selectedPhoto.favorite) ? "♥" : "♡"
                                    text: ""
                                    active: PhotosService.selectedPhoto && PhotosService.selectedPhoto.favorite
                                    implicitWidth: 34
                                    implicitHeight: 32
                                    onClicked: if (PhotosService.selectedPhoto) PhotosService.toggleFavorite(PhotosService.selectedPhoto.path)
                                }

                                PillButton { darkSurface: true;
                                    icon: "󰆏"
                                    text: ""
                                    implicitWidth: 34
                                    implicitHeight: 32
                                    onClicked: if (PhotosService.selectedPhoto) PhotosService.copyPhoto(PhotosService.selectedPhoto.path)
                                }

                                PillButton { darkSurface: true;
                                    visible: !page.isVideo
                                    icon: "󰸉"
                                    text: "Wallpaper"
                                    implicitHeight: 32
                                    onClicked: if (PhotosService.selectedPhoto) PhotosService.setAsWallpaper(PhotosService.selectedPhoto.path)
                                }

                                PillButton { darkSurface: true;
                                    icon: page.viewerFullscreen ? "󰊓" : "󰊔"
                                    text: ""
                                    active: page.viewerFullscreen
                                    implicitWidth: 34
                                    implicitHeight: 32
                                    onClicked: page.toggleFullscreen()
                                }

                                PillButton { darkSurface: true;
                                    icon: "󰩺"
                                    text: ""
                                    implicitWidth: 34
                                    implicitHeight: 32
                                    onClicked: if (PhotosService.selectedPhoto) PhotosService.deletePhoto(PhotosService.selectedPhoto.path)
                                }
                            }

                            // Stage + Optional Right Drawer (Info or Editor)
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 12

                                // MEDIA STAGE
                                Rectangle {
                                    id: stage
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    radius: 14
                                    color: "#05070c"
                                    clip: true

                                    // ── IMAGE CANVAS WITH SMOOTH FOCAL ZOOM & PAN ──
                                    Item {
                                        id: imageViewport
                                        anchors.fill: parent
                                        visible: !page.isVideo

                                        // Animated GIF playback layer (native frame-rate animation with play/pause)
                                        AnimatedImage {
                                            id: gifViewer
                                            anchors.centerIn: parent
                                            width: parent.width
                                            height: parent.height
                                            visible: page.isGif
                                            source: (page.isGif && PhotosService.selectedPhoto) ? PhotosService.selectedPhoto.url : ""
                                            playing: page.gifPlaying && lightbox.visible
                                            fillMode: Image.PreserveAspectFit
                                            smooth: true
                                            z: 3
                                            transform: [
                                                Scale {
                                                    origin.x: gifViewer.width * 0.5
                                                    origin.y: gifViewer.height * 0.5
                                                    xScale: page.zoomLevel * (page.edFlipH ? -1 : 1)
                                                    yScale: page.zoomLevel * (page.edFlipV ? -1 : 1)
                                                },
                                                Translate {
                                                    x: page.panX
                                                    y: page.panY
                                                }
                                            ]
                                        }

                                        // Subtle GIF Play/Pause pill badge
                                        Rectangle {
                                            visible: page.isGif && (page.chromeVisible || !page.gifPlaying)
                                            anchors.bottom: parent.bottom
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            anchors.bottomMargin: 16
                                            height: 30
                                            implicitWidth: gifLbl.implicitWidth + 24
                                            radius: 15
                                            color: Qt.alpha("#0b0f1a", 0.85)
                                            border.width: 1
                                            border.color: Qt.alpha("#ffffff", 0.16)
                                            z: 9
                                            Text {
                                                id: gifLbl
                                                anchors.centerIn: parent
                                                text: page.gifPlaying ? "⏸  GIF Playing" : "▶  GIF Paused"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 11
                                                font.weight: Font.DemiBold
                                                color: "#f4f6fb"
                                            }
                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: page.gifPlaying = !page.gifPlaying
                                            }
                                        }

                                        Image {
                                            id: lightboxImage
                                            anchors.centerIn: parent
                                            width: parent.width
                                            height: parent.height
                                            visible: !page.isGif
                                            source: (!page.isVideo && !page.isGif && PhotosService.selectedPhoto) ? PhotosService.selectedPhoto.url : ""
                                            sourceSize.width: 2560
                                            sourceSize.height: 2560
                                            cache: true
                                            fillMode: Image.PreserveAspectFit
                                            asynchronous: true
                                            smooth: true
                                            mipmap: true
                                            rotation: page.edRotation + page.edStraighten

                                            transform: [
                                                Scale {
                                                    origin.x: lightboxImage.width * 0.5
                                                    origin.y: lightboxImage.height * 0.5
                                                    xScale: page.zoomLevel * (page.edFlipH ? -1 : 1)
                                                    yScale: page.zoomLevel * (page.edFlipV ? -1 : 1)
                                                    Behavior on xScale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
                                                    Behavior on yScale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
                                                },
                                                Translate {
                                                    x: page.panX
                                                    y: page.panY
                                                    Behavior on x { enabled: !imgDrag.active; NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                                                    Behavior on y { enabled: !imgDrag.active; NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                                                }
                                            ]
                                        }

                                        // Interactive Markup Overlay (Pen / Highlighter / Redact) — shares exact image transform!
                                        Canvas {
                                            id: markupCanvas
                                            anchors.centerIn: parent
                                            width: lightboxImage.paintedWidth > 0 ? lightboxImage.paintedWidth : parent.width
                                            height: lightboxImage.paintedHeight > 0 ? lightboxImage.paintedHeight : parent.height
                                            rotation: lightboxImage.rotation
                                            visible: page.editorOpen && (page.edStrokes.length > 0 || page.edMarkupTool !== "none")
                                            z: 4
                                            transform: [
                                                Scale {
                                                    origin.x: markupCanvas.width * 0.5
                                                    origin.y: markupCanvas.height * 0.5
                                                    xScale: page.zoomLevel * (page.edFlipH ? -1 : 1)
                                                    yScale: page.zoomLevel * (page.edFlipV ? -1 : 1)
                                                },
                                                Translate {
                                                    x: page.panX
                                                    y: page.panY
                                                }
                                            ]

                                            property var liveStroke: null

                                            Connections {
                                                target: page
                                                function onEdStrokesChanged() { markupCanvas.requestPaint() }
                                            }

                                            onPaint: {
                                                const ctx = getContext("2d")
                                                ctx.clearRect(0, 0, width, height)
                                                const all = markupCanvas.liveStroke
                                                    ? page.edStrokes.concat([markupCanvas.liveStroke])
                                                    : page.edStrokes
                                                for (let i = 0; i < all.length; i++) {
                                                    const st = all[i]
                                                    const pts = st.points || []
                                                    if (pts.length < 2) continue
                                                    if (st.tool === "redact") {
                                                        let minX = width, minY = height, maxX = 0, maxY = 0
                                                        for (let j = 0; j < pts.length; j++) {
                                                            const x = pts[j][0] * width
                                                            const y = pts[j][1] * height
                                                            minX = Math.min(minX, x); minY = Math.min(minY, y)
                                                            maxX = Math.max(maxX, x); maxY = Math.max(maxY, y)
                                                        }
                                                        ctx.fillStyle = "#090d16"
                                                        ctx.fillRect(minX - 6, minY - 6, (maxX - minX) + 12, (maxY - minY) + 12)
                                                    } else {
                                                        ctx.beginPath()
                                                        ctx.lineCap = "round"
                                                        ctx.lineJoin = "round"
                                                        ctx.strokeStyle = st.tool === "highlight" ? Qt.alpha(st.color || "#fbbf24", 0.42) : (st.color || "#01d2fb")
                                                        ctx.lineWidth = st.tool === "highlight" ? 14 : (st.width || 4)
                                                        ctx.moveTo(pts[0][0] * width, pts[0][1] * height)
                                                        for (let j = 1; j < pts.length; j++)
                                                            ctx.lineTo(pts[j][0] * width, pts[j][1] * height)
                                                        ctx.stroke()
                                                    }
                                                }
                                            }

                                            MouseArea {
                                                id: markupMouse
                                                anchors.fill: parent
                                                enabled: page.editorOpen && page.edMarkupTool !== "none"
                                                preventStealing: true
                                                cursorShape: Qt.CrossCursor
                                                onPressed: mouse => {
                                                    if (markupCanvas.width <= 0 || markupCanvas.height <= 0) return
                                                    const nx = Math.max(0, Math.min(1, mouse.x / markupCanvas.width))
                                                    const ny = Math.max(0, Math.min(1, mouse.y / markupCanvas.height))
                                                    markupCanvas.liveStroke = {
                                                        tool: page.edMarkupTool,
                                                        color: page.edMarkupTool === "highlight" ? "#fbbf24" : page.edMarkupColor,
                                                        width: 5,
                                                        points: [[nx, ny]]
                                                    }
                                                    markupCanvas.requestPaint()
                                                }
                                                onPositionChanged: mouse => {
                                                    if (!pressed || !markupCanvas.liveStroke) return
                                                    const nx = Math.max(0, Math.min(1, mouse.x / markupCanvas.width))
                                                    const ny = Math.max(0, Math.min(1, mouse.y / markupCanvas.height))
                                                    markupCanvas.liveStroke.points.push([nx, ny])
                                                    markupCanvas.requestPaint()
                                                }
                                                onReleased: {
                                                    if (markupCanvas.liveStroke && markupCanvas.liveStroke.points.length >= 2) {
                                                        page.edStrokes = page.edStrokes.concat([markupCanvas.liveStroke])
                                                    }
                                                    markupCanvas.liveStroke = null
                                                    markupCanvas.requestPaint()
                                                }
                                                onCanceled: {
                                                    if (markupCanvas.liveStroke && markupCanvas.liveStroke.points.length >= 2) {
                                                        page.edStrokes = page.edStrokes.concat([markupCanvas.liveStroke])
                                                    }
                                                    markupCanvas.liveStroke = null
                                                    markupCanvas.requestPaint()
                                                }
                                            }
                                        }

                                        // Real-time GPU ShaderEffect preview for Brightness/Contrast/Saturation/Warmth/Vignette/Presets
                                        ShaderEffect {
                                            id: photoEditShader
                                            anchors.fill: lightboxImage
                                            rotation: lightboxImage.rotation
                                            transform: lightboxImage.transform
                                            visible: page.editorOpen && !page.isVideo && (
                                                page.edPreset !== "none"
                                                || Math.abs(page.edBrightness) > 0.5
                                                || Math.abs(page.edContrast) > 0.5
                                                || Math.abs(page.edSaturation) > 0.5
                                                || Math.abs(page.edWarmth) > 0.5
                                                || page.edVignette > 0.5
                                            )
                                            z: 2
                                            property variant source: ShaderEffectSource {
                                                sourceItem: lightboxImage
                                                hideSource: photoEditShader.visible
                                            }
                                            property real brightness: page.edBrightness / 100.0
                                            property real contrast: page.edContrast / 100.0
                                            property real saturation: page.edSaturation / 100.0
                                            property real warmth: page.edWarmth / 100.0
                                            property real vignette: page.edVignette / 100.0
                                            property real preset: {
                                                const p = page.edPreset
                                                if (p === "vivid") return 1.0
                                                if (p === "matte") return 2.0
                                                if (p === "film") return 3.0
                                                if (p === "mono") return 4.0
                                                if (p === "warm") return 5.0
                                                if (p === "cool") return 6.0
                                                return 0.0
                                            }
                                            fragmentShader: Qt.resolvedUrl("../shaders/photo_edit.frag.qsb")
                                        }

                                        WheelHandler {
                                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                                            onWheel: event => {
                                                const step = event.angleDelta.y > 0 ? 1.18 : (1.0 / 1.18)
                                                page.zoomAt(step, event.x, event.y, stage.width, stage.height)
                                                event.accepted = true
                                            }
                                        }

                                        PinchHandler {
                                            target: null
                                            onActiveScaleChanged: {
                                                if (active)
                                                    page.zoomLevel = Math.max(0.5, Math.min(8.0, page.zoomLevel * Math.pow(activeScale, 0.15)))
                                            }
                                        }

                                        DragHandler {
                                            id: imgDrag
                                            enabled: !(page.editorOpen && page.edMarkupTool !== "none")
                                            target: null
                                            property real startPanX: 0
                                            property real startPanY: 0
                                            onActiveChanged: {
                                                if (active) {
                                                    startPanX = page.panX
                                                    startPanY = page.panY
                                                }
                                            }
                                            onTranslationChanged: {
                                                if (active && page.zoomLevel > 1.01) {
                                                    page.panX = startPanX + translation.x
                                                    page.panY = startPanY + translation.y
                                                }
                                            }
                                        }

                                        TapHandler {
                                            onSingleTapped: {
                                                page.chromeVisible = !page.chromeVisible
                                                if (page.chromeVisible) idleHideTimer.restart()
                                                else idleHideTimer.stop()
                                            }
                                            onDoubleTapped: eventPoint => {
                                                if (page.zoomLevel > 1.05) {
                                                    page.resetView()
                                                } else {
                                                    page.zoomAt(2.4, eventPoint.position.x, eventPoint.position.y, stage.width, stage.height)
                                                }
                                            }
                                        }

                                        // Interactive Free Crop Overlay (active when Crop mode is toggled on in Editor)
                                        Item {
                                            id: cropOverlay
                                            visible: page.editorOpen && page.edCropMode && !page.isVideo && lightboxImage.paintedWidth > 0
                                            z: 8
                                            x: lightboxImage.x + (lightboxImage.width - lightboxImage.paintedWidth) * 0.5
                                            y: lightboxImage.y + (lightboxImage.height - lightboxImage.paintedHeight) * 0.5
                                            width: lightboxImage.paintedWidth
                                            height: lightboxImage.paintedHeight

                                            readonly property real rx: page.edCropX * width
                                            readonly property real ry: page.edCropY * height
                                            readonly property real rw: page.edCropW * width
                                            readonly property real rh: page.edCropH * height

                                            // Darkened outside scrim (4 strips)
                                            Rectangle { x: 0; y: 0; width: parent.width; height: cropOverlay.ry; color: Qt.alpha("#000000", 0.55) }
                                            Rectangle { x: 0; y: cropOverlay.ry + cropOverlay.rh; width: parent.width; height: parent.height - (cropOverlay.ry + cropOverlay.rh); color: Qt.alpha("#000000", 0.55) }
                                            Rectangle { x: 0; y: cropOverlay.ry; width: cropOverlay.rx; height: cropOverlay.rh; color: Qt.alpha("#000000", 0.55) }
                                            Rectangle { x: cropOverlay.rx + cropOverlay.rw; y: cropOverlay.ry; width: parent.width - (cropOverlay.rx + cropOverlay.rw); height: cropOverlay.rh; color: Qt.alpha("#000000", 0.55) }

                                            // Crop frame + rule-of-thirds + drag-to-move
                                            Rectangle {
                                                id: cropFrame
                                                x: cropOverlay.rx
                                                y: cropOverlay.ry
                                                width: cropOverlay.rw
                                                height: cropOverlay.rh
                                                color: "transparent"
                                                border.width: 2
                                                border.color: "#ffffff"

                                                Rectangle { x: parent.width / 3; y: 0; width: 1; height: parent.height; color: Qt.alpha("#ffffff", 0.35) }
                                                Rectangle { x: parent.width * 2 / 3; y: 0; width: 1; height: parent.height; color: Qt.alpha("#ffffff", 0.35) }
                                                Rectangle { x: 0; y: parent.height / 3; width: parent.width; height: 1; color: Qt.alpha("#ffffff", 0.35) }
                                                Rectangle { x: 0; y: parent.height * 2 / 3; width: parent.width; height: 1; color: Qt.alpha("#ffffff", 0.35) }

                                                MouseArea {
                                                    anchors.fill: parent
                                                    anchors.margins: 12
                                                    cursorShape: Qt.SizeAllCursor
                                                    property real sx: 0
                                                    property real sy: 0
                                                    property real ox: 0
                                                    property real oy: 0
                                                    onPressed: m => { sx = m.x; sy = m.y; ox = page.edCropX; oy = page.edCropY }
                                                    onPositionChanged: m => {
                                                        if (!pressed) return
                                                        const nx = Math.max(0, Math.min(1 - page.edCropW, ox + (m.x - sx) / cropOverlay.width))
                                                        const ny = Math.max(0, Math.min(1 - page.edCropH, oy + (m.y - sy) / cropOverlay.height))
                                                        page.edCropX = nx
                                                        page.edCropY = ny
                                                    }
                                                }

                                                // Top-left handle
                                                Rectangle {
                                                    width: 16; height: 16; radius: 8; color: "#ffffff"; border.width: 2; border.color: Theme.accent
                                                    x: -8; y: -8
                                                    MouseArea {
                                                        anchors.fill: parent; cursorShape: Qt.SizeFDiagCursor
                                                        onPositionChanged: m => {
                                                            if (!pressed) return
                                                            const p = mapToItem(cropOverlay, m.x, m.y)
                                                            const nx = Math.max(0, Math.min(page.edCropX + page.edCropW - 0.08, p.x / cropOverlay.width))
                                                            const ny = Math.max(0, Math.min(page.edCropY + page.edCropH - 0.08, p.y / cropOverlay.height))
                                                            page.edCropW = page.edCropX + page.edCropW - nx
                                                            page.edCropH = page.edCropY + page.edCropH - ny
                                                            page.edCropX = nx
                                                            page.edCropY = ny
                                                        }
                                                    }
                                                }
                                                // Bottom-right handle
                                                Rectangle {
                                                    width: 16; height: 16; radius: 8; color: "#ffffff"; border.width: 2; border.color: Theme.accent
                                                    x: parent.width - 8; y: parent.height - 8
                                                    MouseArea {
                                                        anchors.fill: parent; cursorShape: Qt.SizeFDiagCursor
                                                        onPositionChanged: m => {
                                                            if (!pressed) return
                                                            const p = mapToItem(cropOverlay, m.x, m.y)
                                                            page.edCropW = Math.max(0.08, Math.min(1 - page.edCropX, p.x / cropOverlay.width - page.edCropX))
                                                            page.edCropH = Math.max(0.08, Math.min(1 - page.edCropY, p.y / cropOverlay.height - page.edCropY))
                                                        }
                                                    }
                                                }
                                                // Top-right handle
                                                Rectangle {
                                                    width: 16; height: 16; radius: 8; color: "#ffffff"; border.width: 2; border.color: Theme.accent
                                                    x: parent.width - 8; y: -8
                                                    MouseArea {
                                                        anchors.fill: parent; cursorShape: Qt.SizeBDiagCursor
                                                        onPositionChanged: m => {
                                                            if (!pressed) return
                                                            const p = mapToItem(cropOverlay, m.x, m.y)
                                                            const ny = Math.max(0, Math.min(page.edCropY + page.edCropH - 0.08, p.y / cropOverlay.height))
                                                            page.edCropW = Math.max(0.08, Math.min(1 - page.edCropX, p.x / cropOverlay.width - page.edCropX))
                                                            page.edCropH = page.edCropY + page.edCropH - ny
                                                            page.edCropY = ny
                                                        }
                                                    }
                                                }
                                                // Bottom-left handle
                                                Rectangle {
                                                    width: 16; height: 16; radius: 8; color: "#ffffff"; border.width: 2; border.color: Theme.accent
                                                    x: -8; y: parent.height - 8
                                                    MouseArea {
                                                        anchors.fill: parent; cursorShape: Qt.SizeBDiagCursor
                                                        onPositionChanged: m => {
                                                            if (!pressed) return
                                                            const p = mapToItem(cropOverlay, m.x, m.y)
                                                            const nx = Math.max(0, Math.min(page.edCropX + page.edCropW - 0.08, p.x / cropOverlay.width))
                                                            page.edCropW = page.edCropX + page.edCropW - nx
                                                            page.edCropX = nx
                                                            page.edCropH = Math.max(0.08, Math.min(1 - page.edCropY, p.y / cropOverlay.height - page.edCropY))
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // ── NATIVE VIDEO PLAYER (QtMultimedia) ──
                                    Item {
                                        anchors.fill: parent
                                        visible: page.isVideo

                                        MediaPlayer {
                                            id: videoPlayer
                                            source: (lightbox.visible && page.isVideo && PhotosService.selectedPhoto) ? PhotosService.selectedPhoto.url : ""
                                            playbackRate: page.vidSpeed
                                            loops: page.vidLoop ? MediaPlayer.Infinite : 1
                                            videoOutput: videoOut
                                            audioOutput: AudioOutput {
                                                id: videoAudio
                                                muted: page.vidMute
                                                volume: 0.9
                                            }
                                            onSourceChanged: {
                                                if (source.toString() !== "")
                                                    play()
                                            }
                                            onDurationChanged: {
                                                if (duration > 0 && page.vidTrimEnd <= 0)
                                                    page.vidTrimEnd = duration / 1000.0
                                            }
                                        }

                                        VideoOutput {
                                            id: videoOut
                                            anchors.fill: parent
                                            fillMode: VideoOutput.PreserveAspectFit
                                            rotation: page.vidRotation
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            anchors.bottomMargin: page.chromeVisible ? 58 : 0
                                            onClicked: {
                                                page.chromeVisible = !page.chromeVisible
                                                if (page.chromeVisible) idleHideTimer.restart()
                                                else idleHideTimer.stop()
                                            }
                                        }

                                        // Floating Video Controls Bar (auto-hides on idle or click)
                                        Rectangle {
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.bottom: parent.bottom
                                            anchors.margins: 12
                                            height: 46
                                            radius: 14
                                            visible: opacity > 0.01
                                            opacity: (page.chromeVisible || page.editorOpen || page.infoOpen) ? 1.0 : 0.0
                                            Behavior on opacity { NumberAnimation { duration: 180 } }
                                            color: Qt.alpha("#0b0f1a", 0.86)
                                            border.width: 1
                                            border.color: Qt.alpha("#ffffff", 0.12)

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.leftMargin: 12
                                                anchors.rightMargin: 12
                                                spacing: 10

                                                Rectangle {
                                                    width: 30; height: 30; radius: 15
                                                    color: Theme.accent
                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: videoPlayer.playbackState === MediaPlayer.PlayingState ? "⏸" : "▶"
                                                        font.pixelSize: 13
                                                        color: Theme.accentText
                                                    }
                                                    MouseArea {
                                                        anchors.fill: parent
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: videoPlayer.playbackState === MediaPlayer.PlayingState ? videoPlayer.pause() : videoPlayer.play()
                                                    }
                                                }

                                                Text {
                                                    text: page.formatMs(videoPlayer.position)
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 11
                                                    color: "#ffffff"
                                                }

                                                // Seek bar
                                                Item {
                                                    Layout.fillWidth: true
                                                    height: 24
                                                    Rectangle {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        width: parent.width
                                                        height: 5
                                                        radius: 3
                                                        color: Qt.alpha("#ffffff", 0.2)
                                                        Rectangle {
                                                            height: parent.height
                                                            radius: 3
                                                            width: videoPlayer.duration > 0 ? parent.width * (videoPlayer.position / videoPlayer.duration) : 0
                                                            color: Theme.accent
                                                        }
                                                    }
                                                    MouseArea {
                                                        anchors.fill: parent
                                                        cursorShape: Qt.PointingHandCursor
                                                        onPressed: mouse => {
                                                            if (videoPlayer.duration > 0)
                                                                videoPlayer.position = Math.max(0, Math.min(videoPlayer.duration, (mouse.x / width) * videoPlayer.duration))
                                                        }
                                                        onPositionChanged: mouse => {
                                                            if (pressed && videoPlayer.duration > 0)
                                                                videoPlayer.position = Math.max(0, Math.min(videoPlayer.duration, (mouse.x / width) * videoPlayer.duration))
                                                        }
                                                    }
                                                }

                                                Text {
                                                    text: page.formatMs(videoPlayer.duration)
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 11
                                                    color: "#9aa4b8"
                                                }

                                                // Speed cycle (0.5x / 1x / 1.5x / 2x)
                                                Rectangle {
                                                    implicitWidth: 38; height: 28; radius: 14
                                                    color: page.vidSpeed !== 1.0 ? Qt.alpha(Theme.accent, 0.25) : Qt.alpha("#ffffff", 0.1)
                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: `${page.vidSpeed}x`
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 10
                                                        font.weight: Font.Bold
                                                        color: page.vidSpeed !== 1.0 ? Theme.accent : "#ffffff"
                                                    }
                                                    MouseArea {
                                                        anchors.fill: parent
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: {
                                                            const rates = [0.5, 1.0, 1.5, 2.0]
                                                            const idx = rates.indexOf(page.vidSpeed)
                                                            page.vidSpeed = rates[(idx + 1) % rates.length]
                                                        }
                                                    }
                                                }

                                                // MKV Multi-Track Audio Selector
                                                Rectangle {
                                                    visible: videoPlayer.audioTracks && videoPlayer.audioTracks.length > 1
                                                    implicitWidth: audLbl.implicitWidth + 14
                                                    height: 28; radius: 14
                                                    color: Qt.alpha("#ffffff", 0.12)
                                                    Text {
                                                        id: audLbl
                                                        anchors.centerIn: parent
                                                        text: `󰕾 A${(videoPlayer.activeAudioTrack >= 0 ? videoPlayer.activeAudioTrack + 1 : 0)}/${videoPlayer.audioTracks ? videoPlayer.audioTracks.length : 0}`
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 10
                                                        color: "#ffffff"
                                                    }
                                                    MouseArea {
                                                        anchors.fill: parent
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: {
                                                            const n = videoPlayer.audioTracks ? videoPlayer.audioTracks.length : 0
                                                            if (n > 0)
                                                                videoPlayer.activeAudioTrack = (videoPlayer.activeAudioTrack + 1) % n
                                                        }
                                                    }
                                                }

                                                // MKV Multi-Track Subtitle Selector (cycles through tracks + Off)
                                                Rectangle {
                                                    visible: videoPlayer.subtitleTracks && videoPlayer.subtitleTracks.length > 0
                                                    implicitWidth: subLbl.implicitWidth + 14
                                                    height: 28; radius: 14
                                                    color: videoPlayer.activeSubtitleTrack >= 0 ? Qt.alpha(Theme.accent, 0.28) : Qt.alpha("#ffffff", 0.12)
                                                    Text {
                                                        id: subLbl
                                                        anchors.centerIn: parent
                                                        text: videoPlayer.activeSubtitleTrack >= 0
                                                            ? `󰨖 CC ${videoPlayer.activeSubtitleTrack + 1}/${videoPlayer.subtitleTracks ? videoPlayer.subtitleTracks.length : 0}`
                                                            : "󰨖 CC Off"
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 10
                                                        color: videoPlayer.activeSubtitleTrack >= 0 ? Theme.accent : "#cbd5e1"
                                                    }
                                                    MouseArea {
                                                        anchors.fill: parent
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: {
                                                            const n = videoPlayer.subtitleTracks ? videoPlayer.subtitleTracks.length : 0
                                                            if (n > 0) {
                                                                const cur = videoPlayer.activeSubtitleTrack
                                                                videoPlayer.activeSubtitleTrack = (cur + 1 >= n) ? -1 : cur + 1
                                                            }
                                                        }
                                                    }
                                                }

                                                // Loop toggle
                                                Rectangle {
                                                    width: 28; height: 28; radius: 14
                                                    color: page.vidLoop ? Qt.alpha(Theme.accent, 0.25) : Qt.alpha("#ffffff", 0.1)
                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: "󰑖"
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 13
                                                        color: page.vidLoop ? Theme.accent : "#ffffff"
                                                    }
                                                    MouseArea {
                                                        anchors.fill: parent
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: page.vidLoop = !page.vidLoop
                                                    }
                                                }

                                                Rectangle {
                                                    width: 30; height: 30; radius: 15
                                                    color: Qt.alpha("#ffffff", 0.1)
                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: videoAudio.muted ? "󰖁" : "󰕾"
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 14
                                                        color: "#ffffff"
                                                    }
                                                    MouseArea {
                                                        anchors.fill: parent
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: page.vidMute = !page.vidMute
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // Prev / Next buttons (auto-hide with viewer chrome)
                                    Rectangle {
                                        visible: opacity > 0.01
                                        opacity: (page.chromeVisible || page.editorOpen || page.infoOpen) ? 1.0 : 0.0
                                        Behavior on opacity { NumberAnimation { duration: 180 } }
                                        anchors.left: parent.left
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.leftMargin: 12
                                        width: 40; height: 40; radius: 20
                                        color: Qt.alpha("#ffffff", prevArea.containsMouse ? 0.24 : 0.10)
                                        Text { anchors.centerIn: parent; text: "󰅁"; font.family: Theme.fontMono; font.pixelSize: 20; color: "#ffffff" }
                                        MouseArea {
                                            id: prevArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: PhotosService.stepLightbox(-1)
                                        }
                                    }

                                    Rectangle {
                                        visible: opacity > 0.01
                                        opacity: (page.chromeVisible || page.editorOpen || page.infoOpen) ? 1.0 : 0.0
                                        Behavior on opacity { NumberAnimation { duration: 180 } }
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.rightMargin: 12
                                        width: 40; height: 40; radius: 20
                                        color: Qt.alpha("#ffffff", nextArea.containsMouse ? 0.24 : 0.10)
                                        Text { anchors.centerIn: parent; text: "󰅂"; font.family: Theme.fontMono; font.pixelSize: 20; color: "#ffffff" }
                                        MouseArea {
                                            id: nextArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: PhotosService.stepLightbox(1)
                                        }
                                    }
                                }

                                // ── SLIDE-OUT INFO INSPECTOR DRAWER ──
                                Rectangle {
                                    visible: page.infoOpen
                                    Layout.preferredWidth: 280
                                    Layout.fillHeight: true
                                    radius: 14
                                    color: Qt.alpha("#111624", 0.94)
                                    border.width: 1
                                    border.color: Qt.alpha("#ffffff", 0.1)

                                    Flickable {
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        contentWidth: width
                                        contentHeight: infoCol.implicitHeight
                                        clip: true

                                        ColumnLayout {
                                            id: infoCol
                                            width: parent.width
                                            spacing: 10

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Text { text: "Media Inspector"; font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.Bold; color: "#ffffff" }
                                                Item { Layout.fillWidth: true }
                                                Text {
                                                    text: "󰅖"
                                                    font.family: Theme.fontMono
                                                    font.pixelSize: 13
                                                    color: "#9aa4b8"
                                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: page.infoOpen = false }
                                                }
                                            }

                                            Rectangle { Layout.fillWidth: true; height: 1; color: Qt.alpha("#ffffff", 0.08) }

                                            Text {
                                                visible: PhotosService.infoLoading
                                                text: "Reading metadata…"
                                                font.family: Theme.fontFamily
                                                font.pixelSize: 11
                                                color: "#9aa4b8"
                                            }

                                            Repeater {
                                                model: (PhotosService.currentInfo && PhotosService.currentInfo.fields) ? PhotosService.currentInfo.fields : []
                                                ColumnLayout {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    spacing: 2
                                                    Text {
                                                        text: modelData.label
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 10
                                                        font.weight: Font.DemiBold
                                                        color: "#8e9bb3"
                                                    }
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: modelData.value
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 11
                                                        color: "#eef2ff"
                                                        wrapMode: Text.WrapAnywhere
                                                    }
                                                }
                                            }

                                            Rectangle { Layout.fillWidth: true; height: 1; color: Qt.alpha("#ffffff", 0.08) }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                spacing: 6
                                                PillButton { darkSurface: true;
                                                    Layout.fillWidth: true
                                                    icon: "󰆏"
                                                    text: "Copy Path"
                                                    implicitHeight: 28
                                                    onClicked: {
                                                        if (PhotosService.selectedPhoto)
                                                            PhotosService.copyPath(PhotosService.selectedPhoto.path)
                                                    }
                                                }
                                                PillButton { darkSurface: true;
                                                    Layout.fillWidth: true
                                                    icon: "󰉋"
                                                    text: "Reveal"
                                                    implicitHeight: 28
                                                    onClicked: {
                                                        if (PhotosService.selectedPhoto)
                                                            PhotosService.revealInFiles(PhotosService.selectedPhoto.path)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // ── SLIDE-OUT PHOTO & VIDEO EDITOR DRAWER ──
                                Rectangle {
                                    visible: page.editorOpen
                                    Layout.preferredWidth: 300
                                    Layout.fillHeight: true
                                    radius: 14
                                    color: Qt.alpha("#111624", 0.94)
                                    border.width: 1
                                    border.color: Qt.alpha("#ffffff", 0.1)

                                    Flickable {
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        contentWidth: width
                                        contentHeight: edCol.implicitHeight
                                        clip: true

                                        ColumnLayout {
                                            id: edCol
                                            width: parent.width
                                            spacing: 12

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Text { text: page.isVideo ? "Video Editor" : "Photo Editor"; font.family: Theme.fontFamily; font.pixelSize: 13; font.weight: Font.Bold; color: "#ffffff" }
                                                Item { Layout.fillWidth: true }
                                                PillButton { darkSurface: true; text: "Reset"; implicitHeight: 24; onClicked: page.resetEditor() }
                                            }

                                            Rectangle { Layout.fillWidth: true; height: 1; color: Qt.alpha("#ffffff", 0.08) }

                                            // ── IMAGE EDITOR CONTROLS ──
                                            ColumnLayout {
                                                visible: !page.isVideo
                                                Layout.fillWidth: true
                                                spacing: 12

                                                Text { text: "Transform"; font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.Bold; color: "#9aa4b8" }
                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 6
                                                    PillButton { darkSurface: true; Layout.fillWidth: true; icon: "󰑙"; text: "-90°"; implicitHeight: 30; onClicked: page.edRotation = (page.edRotation + 270) % 360 }
                                                    PillButton { darkSurface: true; Layout.fillWidth: true; icon: "󰑛"; text: "+90°"; implicitHeight: 30; onClicked: page.edRotation = (page.edRotation + 90) % 360 }
                                                    PillButton { darkSurface: true; Layout.fillWidth: true; text: "Flip H"; active: page.edFlipH; implicitHeight: 30; onClicked: page.edFlipH = !page.edFlipH }
                                                    PillButton { darkSurface: true; Layout.fillWidth: true; text: "Flip V"; active: page.edFlipV; implicitHeight: 30; onClicked: page.edFlipV = !page.edFlipV }
                                                }

                                                Text { text: "Crop (Drag Box & Aspect)"; font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.Bold; color: "#c2cad9" }
                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 5
                                                    Repeater {
                                                        model: [
                                                            { id: "free", label: "Free Crop" },
                                                            { id: "16:9", label: "16:9" },
                                                            { id: "4:3", label: "4:3" },
                                                            { id: "1:1", label: "1:1" },
                                                            { id: "9:16", label: "9:16" }
                                                        ]
                                                        PillButton {
                                                            required property var modelData
                                                            Layout.fillWidth: true
                                                            darkSurface: true
                                                            text: modelData.label
                                                            active: modelData.id === "free" ? page.edCropMode : (page.edCropAspect === modelData.id)
                                                            implicitHeight: 26
                                                            onClicked: {
                                                                if (modelData.id === "free") {
                                                                    page.edCropMode = !page.edCropMode
                                                                    page.edCropAspect = "none"
                                                                    if (page.edCropMode) {
                                                                        page.edCropX = 0.08; page.edCropY = 0.08; page.edCropW = 0.84; page.edCropH = 0.84
                                                                    }
                                                                } else {
                                                                    page.edCropAspect = modelData.id
                                                                    page.edCropMode = false
                                                                }
                                                            }
                                                        }
                                                    }
                                                }

                                                Text { text: "Light, Color & Geometry"; font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.Bold; color: "#9aa4b8" }

                                                Repeater {
                                                    model: [
                                                        { key: "straighten", label: "Straighten (°)", val: page.edStraighten, min: -45, max: 45 },
                                                        { key: "brightness", label: "Exposure", val: page.edBrightness, min: -40, max: 40 },
                                                        { key: "contrast", label: "Contrast", val: page.edContrast, min: -40, max: 40 },
                                                        { key: "saturation", label: "Saturation", val: page.edSaturation, min: -80, max: 80 },
                                                        { key: "warmth", label: "Warmth", val: page.edWarmth, min: -50, max: 50 },
                                                        { key: "sharpness", label: "Sharpness", val: page.edSharpness, min: 0, max: 100 },
                                                        { key: "vignette", label: "Vignette", val: page.edVignette, min: 0, max: 100 }
                                                    ]
                                                    ColumnLayout {
                                                        required property var modelData
                                                        Layout.fillWidth: true
                                                        spacing: 4
                                                        RowLayout {
                                                            Layout.fillWidth: true
                                                            Text { text: modelData.label; font.family: Theme.fontFamily; font.pixelSize: 11; color: "#e6ecff" }
                                                            Item { Layout.fillWidth: true }
                                                            Text { text: `${Math.round(modelData.val)}`; font.family: Theme.fontMono; font.pixelSize: 10; color: Theme.accent }
                                                        }
                                                        Item {
                                                            Layout.fillWidth: true
                                                            height: 22
                                                            Rectangle {
                                                                anchors.verticalCenter: parent.verticalCenter
                                                                width: parent.width; height: 5; radius: 3
                                                                color: Qt.alpha("#ffffff", 0.16)
                                                                Rectangle {
                                                                    height: parent.height; radius: 3
                                                                    width: parent.width * ((modelData.val - modelData.min) / (modelData.max - modelData.min))
                                                                    color: Theme.accent
                                                                }
                                                            }
                                                            MouseArea {
                                                                anchors.fill: parent
                                                                cursorShape: Qt.PointingHandCursor
                                                                function applyX(mx: real): void {
                                                                    const t = Math.max(0, Math.min(1, mx / width))
                                                                    const v = Math.round(modelData.min + t * (modelData.max - modelData.min))
                                                                    if (modelData.key === "straighten") page.edStraighten = v
                                                                    else if (modelData.key === "brightness") page.edBrightness = v
                                                                    else if (modelData.key === "contrast") page.edContrast = v
                                                                    else if (modelData.key === "saturation") page.edSaturation = v
                                                                    else if (modelData.key === "warmth") page.edWarmth = v
                                                                    else if (modelData.key === "sharpness") page.edSharpness = v
                                                                    else if (modelData.key === "vignette") page.edVignette = v
                                                                }
                                                                onPressed: mouse => applyX(mouse.x)
                                                                onPositionChanged: mouse => { if (pressed) applyX(mouse.x) }
                                                            }
                                                        }
                                                    }
                                                }

                                                Text { text: "Markup (Draw on Photo)"; font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.Bold; color: "#9aa4b8" }
                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 5
                                                    Repeater {
                                                        model: [
                                                            { id: "none", label: "Off" },
                                                            { id: "pen", label: "Pen" },
                                                            { id: "highlight", label: "Mark" },
                                                            { id: "redact", label: "Redact" }
                                                        ]
                                                        PillButton { darkSurface: true;
                                                            required property var modelData
                                                            Layout.fillWidth: true
                                                            text: modelData.label
                                                            active: page.edMarkupTool === modelData.id
                                                            implicitHeight: 26
                                                            onClicked: page.edMarkupTool = modelData.id
                                                        }
                                                    }
                                                }
                                                RowLayout {
                                                    visible: page.edStrokes.length > 0
                                                    Layout.fillWidth: true
                                                    spacing: 6
                                                    PillButton { darkSurface: true;
                                                        Layout.fillWidth: true
                                                        text: `Undo (${page.edStrokes.length})`
                                                        implicitHeight: 26
                                                        onClicked: page.edStrokes = page.edStrokes.slice(0, -1)
                                                    }
                                                    PillButton { darkSurface: true;
                                                        Layout.fillWidth: true
                                                        text: "Clear Markup"
                                                        implicitHeight: 26
                                                        onClicked: page.edStrokes = []
                                                    }
                                                }

                                                Text { text: "Film Presets"; font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.Bold; color: "#9aa4b8" }
                                                GridLayout {
                                                    Layout.fillWidth: true
                                                    columns: 3
                                                    rowSpacing: 6
                                                    columnSpacing: 6
                                                    Repeater {
                                                        model: [
                                                            { id: "none", label: "Original" },
                                                            { id: "vivid", label: "Vivid" },
                                                            { id: "matte", label: "Matte" },
                                                            { id: "mono", label: "Noir" },
                                                            { id: "warm", label: "Warm" },
                                                            { id: "cool", label: "Cool" },
                                                            { id: "film", label: "Film" }
                                                        ]
                                                        PillButton { darkSurface: true;
                                                            required property var modelData
                                                            Layout.fillWidth: true
                                                            text: modelData.label
                                                            active: page.edPreset === modelData.id
                                                            implicitHeight: 28
                                                            onClicked: page.edPreset = modelData.id
                                                        }
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    PillButton { darkSurface: true;
                                                        Layout.fillWidth: true
                                                        icon: "󰆓"
                                                        text: PhotosService.busyEditing ? "Saving…" : "Save Copy"
                                                        active: true
                                                        implicitHeight: 34
                                                        onClicked: {
                                                            if (!PhotosService.selectedPhoto || PhotosService.busyEditing) return
                                                            PhotosService.editImage(PhotosService.selectedPhoto.path, {
                                                                brightness: page.edBrightness,
                                                                contrast: page.edContrast,
                                                                saturation: page.edSaturation,
                                                                warmth: page.edWarmth,
                                                                sharpness: page.edSharpness,
                                                                vignette: page.edVignette,
                                                                straighten: page.edStraighten,
                                                                rotation: page.edRotation,
                                                                flipH: page.edFlipH,
                                                                flipV: page.edFlipV,
                                                                preset: page.edPreset,
                                                                cropAspect: page.edCropAspect,
                                                                cropRect: page.edCropMode ? { x: page.edCropX, y: page.edCropY, w: page.edCropW, h: page.edCropH } : null,
                                                                strokes: page.edStrokes,
                                                                overwrite: false
                                                            })
                                                        }
                                                    }
                                                    PillButton { darkSurface: true;
                                                        Layout.fillWidth: true
                                                        text: "Overwrite"
                                                        implicitHeight: 34
                                                        onClicked: {
                                                            if (!PhotosService.selectedPhoto || PhotosService.busyEditing) return
                                                            PhotosService.editImage(PhotosService.selectedPhoto.path, {
                                                                brightness: page.edBrightness,
                                                                contrast: page.edContrast,
                                                                saturation: page.edSaturation,
                                                                warmth: page.edWarmth,
                                                                sharpness: page.edSharpness,
                                                                vignette: page.edVignette,
                                                                straighten: page.edStraighten,
                                                                rotation: page.edRotation,
                                                                flipH: page.edFlipH,
                                                                flipV: page.edFlipV,
                                                                preset: page.edPreset,
                                                                cropAspect: page.edCropAspect,
                                                                cropRect: page.edCropMode ? { x: page.edCropX, y: page.edCropY, w: page.edCropW, h: page.edCropH } : null,
                                                                strokes: page.edStrokes,
                                                                overwrite: true
                                                            })
                                                        }
                                                    }
                                                }
                                            }

                                            // ── VIDEO EDITOR CONTROLS ──
                                            ColumnLayout {
                                                visible: page.isVideo
                                                Layout.fillWidth: true
                                                spacing: 12

                                                Text { text: "Trim Range"; font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.Bold; color: "#9aa4b8" }
                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 6
                                                    PillButton { darkSurface: true;
                                                        Layout.fillWidth: true
                                                        text: `In: ${page.formatMs(page.vidTrimStart * 1000)}`
                                                        implicitHeight: 30
                                                        onClicked: page.vidTrimStart = Math.max(0, videoPlayer.position / 1000.0)
                                                    }
                                                    PillButton { darkSurface: true;
                                                        Layout.fillWidth: true
                                                        text: `Out: ${page.formatMs(page.vidTrimEnd * 1000)}`
                                                        implicitHeight: 30
                                                        onClicked: page.vidTrimEnd = Math.max(page.vidTrimStart + 0.5, videoPlayer.position / 1000.0)
                                                    }
                                                }
                                                Text {
                                                    text: "Scrub the video playhead and tap In / Out to set trim points."
                                                    font.family: Theme.fontFamily
                                                    font.pixelSize: 10
                                                    color: "#8e9bb3"
                                                    wrapMode: Text.WordWrap
                                                    Layout.fillWidth: true
                                                }

                                                Text { text: "Rotate & Audio"; font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.Bold; color: "#9aa4b8" }
                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 6
                                                    PillButton { darkSurface: true; Layout.fillWidth: true; icon: "󰑛"; text: `Rotate (${page.vidRotation}°)`; implicitHeight: 30; onClicked: page.vidRotation = (page.vidRotation + 90) % 360 }
                                                    PillButton { darkSurface: true; Layout.fillWidth: true; icon: page.vidMute ? "󰖁" : "󰕾"; text: page.vidMute ? "Muted" : "Audio On"; active: page.vidMute; implicitHeight: 30; onClicked: page.vidMute = !page.vidMute }
                                                }

                                                Text { text: "Resolution & Compression"; font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.Bold; color: "#9aa4b8" }
                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 6
                                                    Repeater {
                                                        model: [
                                                            { id: "original", label: "Orig" },
                                                            { id: "1080p", label: "1080p" },
                                                            { id: "720p", label: "720p" }
                                                        ]
                                                        PillButton { darkSurface: true;
                                                            required property var modelData
                                                            Layout.fillWidth: true
                                                            text: modelData.label
                                                            active: page.vidResolution === modelData.id
                                                            implicitHeight: 26
                                                            onClicked: page.vidResolution = modelData.id
                                                        }
                                                    }
                                                }
                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 6
                                                    Repeater {
                                                        model: [
                                                            { id: "high", label: "High" },
                                                            { id: "balanced", label: "Balanced" },
                                                            { id: "small", label: "Small" }
                                                        ]
                                                        PillButton { darkSurface: true;
                                                            required property var modelData
                                                            Layout.fillWidth: true
                                                            text: modelData.label
                                                            active: page.vidQuality === modelData.id
                                                            implicitHeight: 26
                                                            onClicked: page.vidQuality = modelData.id
                                                        }
                                                    }
                                                }

                                                Text { text: "Export Format"; font.family: Theme.fontFamily; font.pixelSize: 11; font.weight: Font.Bold; color: "#9aa4b8" }
                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 5
                                                    Repeater {
                                                        model: [
                                                            { id: "mp4", label: "MP4" },
                                                            { id: "webm", label: "WebM" },
                                                            { id: "gif", label: "GIF" },
                                                            { id: "m4a", label: "Audio" }
                                                        ]
                                                        PillButton { darkSurface: true;
                                                            required property var modelData
                                                            Layout.fillWidth: true
                                                            text: modelData.label
                                                            active: page.vidFormat === modelData.id
                                                            implicitHeight: 28
                                                            onClicked: page.vidFormat = modelData.id
                                                        }
                                                    }
                                                }

                                                PillButton { darkSurface: true;
                                                    Layout.fillWidth: true
                                                    icon: "󰆓"
                                                    text: PhotosService.busyEditing ? "Exporting…" : `Export ${page.vidFormat.toUpperCase()}`
                                                    active: true
                                                    implicitHeight: 36
                                                    onClicked: {
                                                        if (!PhotosService.selectedPhoto || PhotosService.busyEditing) return
                                                        PhotosService.editVideo(PhotosService.selectedPhoto.path, {
                                                            trimStart: page.vidTrimStart,
                                                            trimEnd: page.vidTrimEnd,
                                                            rotation: page.vidRotation,
                                                            mute: page.vidMute,
                                                            resolution: page.vidResolution,
                                                            quality: page.vidQuality,
                                                            format: page.vidFormat
                                                        })
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Toast Banner
                    Rectangle {
                        anchors.bottom: parent.bottom
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottomMargin: 16
                        visible: PhotosService.statusToast !== ""
                        height: 34
                        radius: 17
                        color: Qt.alpha("#0b0d14", 0.92)
                        border.width: 1
                        border.color: Qt.alpha(Theme.accent, 0.35)
                        implicitWidth: toastLabel.implicitWidth + 28
                        z: 30

                        Text {
                            id: toastLabel
                            anchors.centerIn: parent
                            text: PhotosService.statusToast
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: "#ffffff"
                        }
                    }
                }
            }
        }
    }
}
