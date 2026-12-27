pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool loading: false
    property bool busyEditing: false
    property bool infoLoading: false
    property string activePage: "gallery" // "gallery" | "global"
    property string galleryFilter: "all"  // "all" | "Photos" | "Videos" | "Camera" | "Screenshots" | "Favorites"
    property string searchQuery: ""
    property string selectedFolderPath: ""
    property var selectedPhoto: null
    property bool lightboxOpen: false
    property var currentInfo: null

    property string photosDir: ""
    property string cameraDir: ""
    property string picturesDir: ""

    property int totalGallery: 0
    property int totalPhotos: 0
    property int totalVideos: 0
    property int totalGlobal: 0
    property int totalFolders: 0

    property var galleryItems: []
    property var galleryGroups: []
    property var globalFolders: []
    property var favorites: []
    property var externalSiblings: []

    property string statusToast: ""

    signal openPhotosRequested(string photoPath)
    signal openCameraRequested()
    signal mediaEdited(string outputPath)

    readonly property string binPath: `${Quickshell.env("HOME")}/.local/bin/anid-sysd`

    readonly property var filteredGalleryGroups: {
        const q = root.searchQuery.trim().toLowerCase()
        const f = root.galleryFilter
        if (f === "all" && q === "")
            return root.galleryGroups

        const out = []
        for (let i = 0; i < root.galleryGroups.length; i++) {
            const grp = root.galleryGroups[i]
            const items = (grp.items || []).filter(it => {
                if (f === "Favorites" && !it.favorite)
                    return false
                if (f === "Photos" && it.kind !== "image")
                    return false
                if (f === "Videos" && it.kind !== "video")
                    return false
                if (f !== "all" && f !== "Favorites" && f !== "Photos" && f !== "Videos" && it.sourceTag !== f)
                    return false
                if (q !== "" && !String(it.name || "").toLowerCase().includes(q)
                    && !String(it.folderName || "").toLowerCase().includes(q)
                    && !String(it.dateLabel || "").toLowerCase().includes(q))
                    return false
                return true
            })
            if (items.length > 0) {
                out.push({
                    dateKey: grp.dateKey,
                    dateLabel: grp.dateLabel,
                    items: items
                })
            }
        }
        return out
    }

    readonly property var filteredGlobalFolders: {
        const q = root.searchQuery.trim().toLowerCase()
        if (q === "")
            return root.globalFolders
        return root.globalFolders.filter(folder => {
            if (String(folder.folderName || "").toLowerCase().includes(q))
                return true
            if (String(folder.parentHint || "").toLowerCase().includes(q))
                return true
            const items = folder.items || []
            for (let i = 0; i < items.length; i++) {
                if (String(items[i].name || "").toLowerCase().includes(q))
                    return true
            }
            return false
        })
    }

    readonly property var activeFolderObject: {
        if (!root.selectedFolderPath)
            return null
        for (let i = 0; i < root.globalFolders.length; i++) {
            if (root.globalFolders[i].folderPath === root.selectedFolderPath)
                return root.globalFolders[i]
        }
        return null
    }

    readonly property var currentLightboxList: {
        if (root.selectedPhoto && root.externalSiblings && root.externalSiblings.length > 0) {
            for (let k = 0; k < root.externalSiblings.length; k++) {
                if (root.externalSiblings[k].path === root.selectedPhoto.path)
                    return root.externalSiblings
            }
        }
        if (root.activePage === "global" && root.activeFolderObject)
            return root.activeFolderObject.items || []
        const flat = []
        const groups = root.filteredGalleryGroups
        for (let i = 0; i < groups.length; i++) {
            const items = groups[i].items || []
            for (let j = 0; j < items.length; j++)
                flat.push(items[j])
        }
        return flat.length > 0 ? flat : root.galleryItems
    }

    function showToast(msg: string): void {
        root.statusToast = msg
        toastTimer.restart()
    }

    Timer {
        id: toastTimer
        interval: 2800
        onTriggered: root.statusToast = ""
    }

    Connections {
        target: CameraService
        function onLastSavedChanged() {
            if (CameraService.lastSaved !== "")
                root.refresh()
        }
    }

    function refresh(): void {
        if (scanProc.running)
            return
        root.loading = true
        scanProc.exec([root.binPath, "media", "scan"])
    }

    function openInPhotos(photoPath: string): void {
        if (photoPath !== "") {
            let found = null
            const clean = photoPath.startsWith("file://") ? decodeURIComponent(photoPath.slice(7)) : photoPath
            for (let i = 0; i < root.galleryItems.length; i++) {
                if (root.galleryItems[i].path === clean) {
                    found = root.galleryItems[i]
                    break
                }
            }
            if (found) {
                root.selectPhoto(found)
            } else {
                openFileProc.exec([root.binPath, "media", "open-file", photoPath])
            }
        }
        root.refresh()
        root.openPhotosRequested(photoPath)
    }

    function selectPhoto(item): void {
        root.selectedPhoto = item
        root.lightboxOpen = item !== null
        root.currentInfo = null
        if (item && item.path)
            root.loadInfo(item.path)
    }

    function loadInfo(path: string): void {
        if (!path)
            return
        if (infoProc.running)
            infoProc.running = false
        root.infoLoading = true
        infoProc.exec([root.binPath, "media", "info", path])
    }

    function stepLightbox(delta: int): void {
        if (!root.selectedPhoto)
            return
        const list = root.currentLightboxList
        if (!list || list.length === 0)
            return
        let idx = -1
        for (let i = 0; i < list.length; i++) {
            if (list[i].path === root.selectedPhoto.path) {
                idx = i
                break
            }
        }
        if (idx < 0)
            return
        const nextIdx = (idx + delta + list.length) % list.length
        root.selectPhoto(list[nextIdx])
    }

    function toggleFavorite(path: string): void {
        if (!path || actionProc.running)
            return
        actionProc.pendingAction = "favorite"
        actionProc.exec([root.binPath, "media", "toggle-favorite", path])
    }

    function deletePhoto(path: string): void {
        if (!path || actionProc.running)
            return
        if (root.selectedPhoto && root.selectedPhoto.path === path) {
            root.stepLightbox(1)
            if (root.selectedPhoto && root.selectedPhoto.path === path) {
                root.lightboxOpen = false
                root.selectedPhoto = null
            }
        }
        actionProc.pendingAction = "delete"
        actionProc.exec([root.binPath, "media", "delete", path])
    }

    function copyPhoto(path: string): void {
        if (!path || actionProc.running)
            return
        actionProc.pendingAction = "copy"
        actionProc.exec([root.binPath, "media", "copy", path])
    }

    function copyPath(path: string): void {
        if (!path) return
        Quickshell.execDetached(["wl-copy", path])
        root.showToast("Path copied to clipboard")
    }

    function revealInFiles(path: string): void {
        if (!path) return
        const idx = path.lastIndexOf("/")
        const dir = idx > 0 ? path.slice(0, idx) : path
        Quickshell.execDetached(["xdg-open", dir])
    }

    function setAsWallpaper(path: string): void {
        if (!path)
            return
        WallpaperService.setWallpaper(path)
        root.showToast("Set as desktop wallpaper")
    }

    function editImage(path: string, ops: var): void {
        if (!path || editProc.running)
            return
        root.busyEditing = true
        editProc.pendingKind = "image"
        editProc.exec([root.binPath, "media", "edit-image", path, JSON.stringify(ops)])
    }

    function editVideo(path: string, ops: var): void {
        if (!path || editProc.running)
            return
        root.busyEditing = true
        editProc.pendingKind = "video"
        editProc.exec([root.binPath, "media", "edit-video", path, JSON.stringify(ops)])
    }

    Process {
        id: scanProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.loading = false
                try {
                    const data = JSON.parse(text.trim())
                    if (data && data.ok) {
                        root.photosDir = data.photosDir || ""
                        root.cameraDir = data.cameraDir || ""
                        root.picturesDir = data.picturesDir || ""
                        root.totalGallery = data.totalGallery || 0
                        root.totalPhotos = data.totalPhotos || 0
                        root.totalVideos = data.totalVideos || 0
                        root.totalGlobal = data.totalGlobal || 0
                        root.totalFolders = data.totalFolders || 0
                        root.favorites = data.favorites || []
                        root.galleryItems = data.gallery || []
                        root.galleryGroups = data.galleryGroups || []
                        root.globalFolders = data.globalFolders || []

                        if (root.selectedPhoto) {
                            for (let i = 0; i < root.galleryItems.length; i++) {
                                if (root.galleryItems[i].path === root.selectedPhoto.path) {
                                    root.selectedPhoto = root.galleryItems[i]
                                    break
                                }
                            }
                        }
                        // Async parallel background thumbnail generation for BOTH images & videos
                        root.queueMissingThumbs()
                    }
                } catch (e) {
                    console.warn("PhotosService scan parse error:", e)
                }
            }
        }
        onExited: root.loading = false
    }

    function queueMissingThumbs(): void {
        if (thumbsBatchProc.running) return
        const missing = []
        for (let i = 0; i < root.galleryItems.length && missing.length < 24; i++) {
            const it = root.galleryItems[i]
            if (!it || !it.path) continue
            const tu = String(it.thumbUrl || "")
            const isCached = tu.indexOf("/media-thumbs/") >= 0 || tu.indexOf("/anid-media-thumbs/") >= 0 || tu.indexOf("/atrium/media-thumbs/") >= 0
            if (tu === "" || (!isCached && tu === it.url))
                missing.push(it.path)
        }
        if (missing.length > 0) {
            thumbsBatchProc.exec([root.binPath, "media", "thumbs-batch"].concat(missing))
        }
    }

    Process {
        id: thumbsBatchProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text.trim())
                    if (!data || !data.ok || !data.thumbs) return
                    const map = data.thumbs
                    let changed = false
                    const nextItems = (root.galleryItems || []).map(it => {
                        if (it && map[it.path] && it.thumbUrl !== map[it.path]) {
                            changed = true
                            return Object.assign({}, it, { thumbUrl: map[it.path] })
                        }
                        return it
                    })
                    if (changed) {
                        root.galleryItems = nextItems
                        root.galleryGroups = (root.galleryGroups || []).map(g => {
                            const items = (g.items || []).map(it => (it && map[it.path]) ? Object.assign({}, it, { thumbUrl: map[it.path] }) : it)
                            return Object.assign({}, g, { items: items })
                        })
                        root.globalFolders = (root.globalFolders || []).map(f => {
                            const cover = (f && f.coverPath && map[f.coverPath]) ? map[f.coverPath] : (f ? f.coverUrl : "")
                            const items = (f.items || []).map(it => (it && map[it.path]) ? Object.assign({}, it, { thumbUrl: map[it.path] }) : it)
                            return Object.assign({}, f, { coverUrl: cover, items: items })
                        })
                        Qt.callLater(root.queueMissingThumbs)
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: openFileProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text.trim())
                    if (data && data.ok && data.item) {
                        root.externalSiblings = Array.isArray(data.siblings) ? data.siblings : [data.item]
                        root.selectPhoto(data.item)
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: infoProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.infoLoading = false
                try {
                    const data = JSON.parse(text.trim())
                    if (data && data.ok)
                        root.currentInfo = data
                } catch (e) {}
            }
        }
        onExited: root.infoLoading = false
    }

    Process {
        id: editProc
        property string pendingKind: "image"
        stdout: StdioCollector {
            onStreamFinished: {
                root.busyEditing = false
                try {
                    const res = JSON.parse(text.trim())
                    if (res && res.ok && res.output) {
                        root.showToast(editProc.pendingKind === "video" ? "Exported edited video" : "Saved edited photo")
                        root.mediaEdited(res.output)
                        root.openInPhotos(res.output)
                    } else {
                        root.showToast("Edit failed: " + (res ? res.error : "unknown error"))
                    }
                } catch (e) {
                    root.showToast("Edit failed")
                }
            }
        }
        onExited: root.busyEditing = false
    }

    Process {
        id: actionProc
        property string pendingAction: ""
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const res = JSON.parse(text.trim())
                    if (res && res.ok) {
                        if (actionProc.pendingAction === "favorite") {
                            root.showToast(res.favorite ? "Added to Favorites" : "Removed from Favorites")
                            root.refresh()
                        } else if (actionProc.pendingAction === "delete") {
                            root.showToast("Moved to Trash")
                            root.refresh()
                        } else if (actionProc.pendingAction === "copy") {
                            root.showToast("Copied to clipboard")
                        }
                    }
                } catch (e) {}
            }
        }
    }

    Component.onCompleted: root.refresh()
}
