// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   S Q U A R I F I E D   T R E E M A P                                    │
// │   GPU-native squarified treemap for Disk, RAM & CPU usage                │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import "../theme"

Item {
    id: root

    // Array of { name, value, subtitle, path, isDir, regenerable, pid, raw }
    property var items: []
    property string mode: "disk" // "disk" | "ram" | "cpu"
    property var stagedPaths: []

    signal itemClicked(var entry)
    signal itemSecondaryClicked(var entry)

    readonly property var palette: [
        "#3b82f6", "#6366f1", "#0ea5e9", "#14b8a6",
        "#8b5cf6", "#ec4899", "#f59e0b", "#10b981",
        "#06b6d4", "#a855f7", "#ef4444", "#84cc16"
    ]

    function formatValue(v: real): string {
        if (root.mode === "cpu")
            return `${v.toFixed(1)}%`
        if (v >= 1073741824)
            return `${(v / 1073741824).toFixed(2)} GB`
        if (v >= 1048576)
            return `${(v / 1048576).toFixed(1)} MB`
        if (v >= 1024)
            return `${(v / 1024).toFixed(0)} KB`
        return `${Math.round(v)} B`
    }

    // Squarified treemap layout (Bruls, Huizing, van Wijk)
    readonly property var layoutTiles: {
        const list = (root.items || []).filter(it => Number(it.value || 0) > 0)
        const W = root.width
        const H = root.height
        if (list.length === 0 || W < 16 || H < 16)
            return []

        const sorted = list.slice().sort((a, b) => Number(b.value) - Number(a.value)).slice(0, 36)
        let total = 0
        for (let i = 0; i < sorted.length; i++)
            total += Number(sorted[i].value)
        if (total <= 0)
            return []

        const areaTotal = W * H
        const areas = sorted.map((it, idx) => ({
            entry: it,
            idx: idx,
            area: (Number(it.value) / total) * areaTotal
        }))

        const rects = []
        let rx = 0, ry = 0, rw = W, rh = H
        let i = 0

        function worst(row, side) {
            if (row.length === 0 || side <= 0) return Infinity
            let s = 0, mx = 0, mn = Infinity
            for (let k = 0; k < row.length; k++) {
                const a = row[k].area
                s += a
                if (a > mx) mx = a
                if (a < mn) mn = a
            }
            if (mn <= 0) return Infinity
            const s2 = s * s
            const w2 = side * side
            return Math.max((w2 * mx) / s2, s2 / (w2 * mn))
        }

        while (i < areas.length && rw > 2 && rh > 2) {
            const horiz = rw >= rh
            const side = horiz ? rh : rw
            const row = [areas[i]]
            i += 1
            while (i < areas.length) {
                const nextRow = row.concat([areas[i]])
                if (worst(nextRow, side) <= worst(row, side)) {
                    row.push(areas[i])
                    i += 1
                } else {
                    break
                }
            }
            let rowSum = 0
            for (let k = 0; k < row.length; k++) rowSum += row[k].area
            const thickness = side > 0 ? (rowSum / side) : 0
            let pos = 0
            for (let k = 0; k < row.length; k++) {
                const len = thickness > 0 ? (row[k].area / thickness) : 0
                const tx = horiz ? rx : (rx + pos)
                const ty = horiz ? (ry + pos) : ry
                const tw = horiz ? thickness : len
                const th = horiz ? len : thickness
                rects.push({
                    x: tx,
                    y: ty,
                    w: Math.max(0, tw),
                    h: Math.max(0, th),
                    idx: row[k].idx,
                    entry: row[k].entry,
                    pct: (Number(row[k].entry.value) / total) * 100
                })
                pos += len
            }
            if (horiz) {
                rx += thickness
                rw = Math.max(0, rw - thickness)
            } else {
                ry += thickness
                rh = Math.max(0, rh - thickness)
            }
        }
        return rects
    }

    Repeater {
        model: root.layoutTiles

        Item {
            id: tileWrap
            required property var modelData
            x: modelData.x
            y: modelData.y
            width: modelData.w
            height: modelData.h

            readonly property var entry: modelData.entry
            readonly property bool isStaged: entry.path && root.stagedPaths.indexOf(entry.path) >= 0
            readonly property color baseCol: entry.regenerable
                ? "#f59e0b"
                : root.palette[modelData.idx % root.palette.length]

            Rectangle {
                anchors.fill: parent
                anchors.margins: 2
                radius: Math.min(8, Math.min(width, height) * 0.22)
                color: tileMouse.containsMouse
                    ? Qt.lighter(Qt.alpha(tileWrap.baseCol, tileWrap.isStaged ? 0.55 : 0.36), 1.18)
                    : Qt.alpha(tileWrap.baseCol, tileWrap.isStaged ? 0.45 : 0.24)
                border.width: tileWrap.isStaged ? 2 : 1
                border.color: tileWrap.isStaged ? Theme.red : Qt.alpha(tileWrap.baseCol, tileMouse.containsMouse ? 0.95 : 0.55)
                clip: true

                Column {
                    anchors.fill: parent
                    anchors.margins: 6
                    spacing: 2
                    visible: parent.width > 54 && parent.height > 30

                    Text {
                        width: parent.width
                        text: (tileWrap.entry.isDir ? "󰉋 " : "") + (tileWrap.entry.name || "")
                        color: Theme.text
                        font.family: Theme.fontFamily
                        font.pixelSize: parent.width > 120 ? 12 : 10
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }

                    Text {
                        width: parent.width
                        visible: parent.height > 44
                        text: root.formatValue(Number(tileWrap.entry.value || 0))
                            + (tileWrap.entry.regenerable ? " · Cache" : "")
                        color: Theme.textMuted
                        font.family: Theme.fontMono
                        font.pixelSize: 10
                        elide: Text.ElideRight
                    }
                }

                MouseArea {
                    id: tileMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: mouse => {
                        if (mouse.button === Qt.RightButton)
                            root.itemSecondaryClicked(tileWrap.entry)
                        else
                            root.itemClicked(tileWrap.entry)
                    }
                }
            }
        }
    }
}
