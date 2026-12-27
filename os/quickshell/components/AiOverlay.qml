import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

import "../services"
import "../theme"

// Click-through 60fps Wayland Overlay rendering:
//  - 3D Procedural Companion (ClickyCompanion) with gaze tracking & audio-reactive GLSL shaders
//  - 60fps Animated cubic-Bezier pointer arrows (0->1 draw over 240ms + sinusoidal pulse)
//  - Feathered spotlight scrim cutouts & interactive multi-step walkthrough HUD
//  - 2nd AI demo cursor + click ripples
PanelWindow {
    id: root

    property real aiX: 960
    property real aiY: 540
    property string aiState: "idle"
    property bool cursorVisible: false

    property var shapes: []
    property string bannerText: ""
    property bool spotlightMode: false
    property var ripples: []

    // Guided interactive walkthrough state
    property var walkthroughSteps: []
    property int walkthroughStep: 0
    property bool walkthroughActive: false
    property string walkthroughTitle: ""

    // Animation state (60fps FrameAnimation runs ONLY when overlay has animated content)
    property real annotDrawProgress: 1.0
    property real animClock: 0.0
    property real targetFocusX: 960
    property real targetFocusY: 540
    property bool hasTargetFocus: false

    // Clicky 3D companion coordinates (floats smoothly beside target/cursor when no Dynamic Island/window AI UI is active)
    readonly property bool otherAiUiActive: SettingsService.islandAiWidget
        || HermesService.islandAiActive
        || HermesService.windowOpen
    readonly property bool daemonVoiceActive: !root.otherAiUiActive && (HermesService.daemonPhase === "wake"
        || HermesService.daemonPhase === "listening"
        || HermesService.daemonPhase === "thinking"
        || HermesService.daemonPhase === "speaking")
    readonly property bool companionActive: root.cursorVisible
        || root.shapes.length > 0
        || root.walkthroughActive
        || root.daemonVoiceActive
    readonly property real voiceRms: Math.max(HermesService.daemonTtsRms || 0.0, HermesService.daemonSttRms || 0.0)

    readonly property real companionAnchorX: {
        if (root.cursorVisible && root.shapes.length === 0)
            return Math.max(80, Math.min(root.width - 90, root.aiX + 68))
        if (root.hasTargetFocus) {
            const offset = root.targetFocusX > root.width * 0.55 ? -175 : 175
            return Math.max(85, Math.min(root.width - 85, root.targetFocusX + offset))
        }
        return Math.max(90, root.width - 110)
    }
    readonly property real companionAnchorY: {
        const minTop = root.bannerText !== "" ? 158 : 90
        if (root.cursorVisible && root.shapes.length === 0)
            return Math.max(minTop, Math.min(root.height - 90, root.aiY - 48))
        if (root.hasTargetFocus) {
            const offset = root.targetFocusY > root.height * 0.55 ? -135 : 145
            return Math.max(minTop, Math.min(root.height - 90, root.targetFocusY + offset))
        }
        return Math.max(95, root.height - 135)
    }

    readonly property string effectiveCompanionState: {
        if (root.daemonVoiceActive)
            return HermesService.daemonPhase
        if (root.walkthroughActive || root.shapes.length > 0)
            return "pointing"
        if (root.cursorVisible)
            return "pointing"
        return "idle"
    }

    readonly property string effectiveCompanionCaption: {
        if (HermesService.daemonPhase === "listening") return "Listening..."
        if (HermesService.daemonPhase === "thinking") return "Thinking..."
        if (HermesService.daemonPhase === "wake") return "Ready"
        return ""
    }

    readonly property bool hasOverlayContent: root.cursorVisible
        || root.shapes.length > 0
        || root.walkthroughActive
        || root.ripples.length > 0
        || root.bannerText !== ""
        || root.daemonVoiceActive

    visible: root.hasOverlayContent
    color: "transparent"

    WlrLayershell.namespace: "anidos-ai-overlay"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    // Strictly click-through so physical pointer and walkthrough targets always receive clicks
    mask: Region {}

    Behavior on aiX { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
    Behavior on aiY { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

    function _syncTargetFocus(): void {
        const list = root.shapes || []
        let pick = null
        if (root.walkthroughActive && root.walkthroughSteps.length > 0) {
            pick = root.walkthroughSteps[Math.min(root.walkthroughStep, root.walkthroughSteps.length - 1)]
        } else if (list.length > 0) {
            pick = list[0]
        }
        if (pick) {
            const px = Number(pick.x) || 0
            const py = Number(pick.y) || 0
            const pw = Number(pick.w) || 0
            const ph = Number(pick.h) || 0
            const kind = String(pick.kind || "box").toLowerCase()
            if (kind === "arrow" || kind === "line") {
                root.targetFocusX = Number(pick.to_x !== undefined ? pick.to_x : px)
                root.targetFocusY = Number(pick.to_y !== undefined ? pick.to_y : py)
            } else if (kind === "circle" || kind === "label") {
                root.targetFocusX = px
                root.targetFocusY = py
            } else {
                root.targetFocusX = px + pw / 2
                root.targetFocusY = py + ph / 2
            }
            root.hasTargetFocus = true
        } else if (root.cursorVisible) {
            root.targetFocusX = root.aiX
            root.targetFocusY = root.aiY
            root.hasTargetFocus = true
        } else {
            root.hasTargetFocus = false
        }
    }

    function _rebuildWalkthroughShapes(): void {
        if (!root.walkthroughActive || !root.walkthroughSteps || root.walkthroughSteps.length === 0) {
            root.shapes = []
            root.spotlightMode = false
            root.bannerText = ""
            root._syncTargetFocus()
            annotCanvas.requestPaint()
            return
        }
        const out = []
        for (let i = 0; i < root.walkthroughSteps.length; ++i) {
            const st = root.walkthroughSteps[i]
            const copy = Object.assign({}, st)
            copy.step = i + 1
            copy.isCurrent = (i === root.walkthroughStep)
            copy.isDone = (i < root.walkthroughStep)
            if (i < root.walkthroughStep)
                copy.color = Theme.green.toString()
            else if (i === root.walkthroughStep)
                copy.color = copy.color || Theme.accent.toString()
            else
                copy.color = "#8892b0"
            out.push(copy)
        }
        const cur = root.walkthroughSteps[Math.min(root.walkthroughStep, root.walkthroughSteps.length - 1)] || {}
        const prefix = root.walkthroughTitle ? (root.walkthroughTitle + " · ") : ""
        root.bannerText = prefix + "Step " + (root.walkthroughStep + 1) + "/" + root.walkthroughSteps.length
            + (cur.text ? (" — " + cur.text) : "")
        root.shapes = out
        root.annotDrawProgress = 0.0
        drawProgressAnim.restart()
        root._syncTargetFocus()
        annotCanvas.requestPaint()
    }

    NumberAnimation {
        id: drawProgressAnim
        target: root
        property: "annotDrawProgress"
        from: 0.0
        to: 1.0
        duration: 240
        easing.type: Easing.OutCubic
    }

    // Repaint only during the 240ms draw-on animation (0% CPU/GPU upload once settled)
    FrameAnimation {
        running: drawProgressAnim.running
        onTriggered: {
            root.animClock += frameTime
            annotCanvas.requestPaint()
        }
    }

    IpcHandler {
        target: "aiOverlay"

        function command(payload: string): string {
            try {
                const msg = JSON.parse(payload)
                const act = (msg.action || "").toLowerCase()
                if (act === "cursor") {
                    if (msg.x !== undefined) root.aiX = Number(msg.x)
                    if (msg.y !== undefined) root.aiY = Number(msg.y)
                    root.aiState = msg.state || "move"
                    root.cursorVisible = msg.visible !== false
                    root._syncTargetFocus()
                    cursorHideTimer.restart()
                    return "ok"
                }
                if (act === "ripple") {
                    const rx = msg.x !== undefined ? Number(msg.x) : root.aiX
                    const ry = msg.y !== undefined ? Number(msg.y) : root.aiY
                    const next = root.ripples.slice()
                    next.push({ id: Date.now() + Math.random(), x: rx, y: ry, button: msg.button || "click" })
                    root.ripples = next
                    return "ok"
                }
                if (act === "annotate") {
                    if ((msg.op || "draw") === "clear") {
                        root.shapes = []
                        root.bannerText = ""
                        root.spotlightMode = false
                        root.walkthroughActive = false
                        root.walkthroughSteps = []
                        annotateHideTimer.stop()
                    } else {
                        root.walkthroughActive = false
                        root.walkthroughSteps = []
                        const incoming = Array.isArray(msg.shapes) ? msg.shapes : []
                        root.shapes = (msg.op === "append") ? root.shapes.concat(incoming) : incoming
                        root.bannerText = msg.banner || ""
                        root.spotlightMode = !!msg.spotlight
                        root.annotDrawProgress = 0.0
                        drawProgressAnim.restart()
                        const dur = msg.duration_ms !== undefined ? Number(msg.duration_ms) : 20000
                        if (dur > 0) {
                            annotateHideTimer.interval = dur
                            annotateHideTimer.restart()
                        } else {
                            annotateHideTimer.stop()
                        }
                    }
                    root._syncTargetFocus()
                    annotCanvas.requestPaint()
                    return "ok"
                }
                if (act === "walkthrough") {
                    const steps = Array.isArray(msg.steps) ? msg.steps : []
                    if (steps.length === 0)
                        return "error: empty steps"
                    root.walkthroughSteps = steps
                    root.walkthroughStep = Math.max(0, Math.min(steps.length - 1, Number(msg.current_step || 0)))
                    root.walkthroughTitle = String(msg.title || "")
                    root.walkthroughActive = true
                    root.spotlightMode = msg.spotlight !== undefined ? !!msg.spotlight : true
                    const dur = msg.duration_ms !== undefined ? Number(msg.duration_ms) : 90000
                    if (dur > 0) {
                        annotateHideTimer.interval = dur
                        annotateHideTimer.restart()
                    } else {
                        annotateHideTimer.stop()
                    }
                    root._rebuildWalkthroughShapes()
                    return "ok"
                }
                if (act === "walkthrough_next") {
                    if (!root.walkthroughActive || root.walkthroughSteps.length === 0)
                        return "ignored"
                    if (root.walkthroughStep + 1 < root.walkthroughSteps.length) {
                        root.walkthroughStep += 1
                        root._rebuildWalkthroughShapes()
                        annotateHideTimer.restart()
                        return "ok"
                    } else {
                        root.walkthroughActive = false
                        root.walkthroughSteps = []
                        root.spotlightMode = false
                        root.shapes = []
                        root.bannerText = "Walkthrough complete!"
                        annotateHideTimer.interval = 2200
                        annotateHideTimer.restart()
                        root._syncTargetFocus()
                        annotCanvas.requestPaint()
                        return "completed"
                    }
                }
                if (act === "walkthrough_jump") {
                    if (!root.walkthroughActive || root.walkthroughSteps.length === 0)
                        return "ignored"
                    root.walkthroughStep = Math.max(0, Math.min(root.walkthroughSteps.length - 1, Number(msg.step || 0)))
                    root._rebuildWalkthroughShapes()
                    return "ok"
                }
                if (act === "extend") {
                    if (root.shapes.length > 0 || root.bannerText !== "" || root.walkthroughActive) {
                        const extDur = msg.duration_ms !== undefined ? Number(msg.duration_ms) : 20000
                        if (extDur > 0) {
                            annotateHideTimer.interval = extDur
                            annotateHideTimer.restart()
                        }
                    }
                    return "ok"
                }
                if (act === "clear") {
                    root.shapes = []
                    root.bannerText = ""
                    root.spotlightMode = false
                    root.walkthroughActive = false
                    root.walkthroughSteps = []
                    root.cursorVisible = false
                    annotateHideTimer.stop()
                    root._syncTargetFocus()
                    annotCanvas.requestPaint()
                    return "ok"
                }
            } catch (e) {
                return "error: " + e
            }
            return "ignored"
        }
    }

    Timer {
        id: cursorHideTimer
        interval: 4500
        repeat: false
        onTriggered: {
            root.cursorVisible = false
            root._syncTargetFocus()
        }
    }

    Timer {
        id: annotateHideTimer
        interval: 25000
        repeat: false
        onTriggered: {
            root.shapes = []
            root.bannerText = ""
            root.spotlightMode = false
            root.walkthroughActive = false
            root.walkthroughSteps = []
            root._syncTargetFocus()
            annotCanvas.requestPaint()
        }
    }

    // GPU-backed Vector Annotations + Spotlight Scrim
    Canvas {
        id: annotCanvas
        anchors.fill: parent
        visible: root.shapes.length > 0 || root.spotlightMode
        antialiasing: true
        renderTarget: Canvas.FramebufferObject

        onVisibleChanged: if (visible && width > 0 && height > 0) requestPaint()
        onWidthChanged: if (visible && width > 0 && height > 0) requestPaint()
        onHeightChanged: if (visible && width > 0 && height > 0) requestPaint()

        function _drawBezierArrow(ctx, sx, sy, tx, ty, col, prog, pulseAmp) {
            const dx = tx - sx
            const dy = ty - sy
            const dist = Math.hypot(dx, dy)
            if (dist < 4) return

            // Curved organic arc orthogonal bias so beam never looks flat/rigid
            const perpX = -dy / dist
            const perpY = dx / dist
            const bend = Math.min(72, dist * 0.22) * (dy >= 0 ? -1 : 1)
            const c1x = sx + dx * 0.30 + perpX * bend
            const c1y = sy + dy * 0.30 + perpY * bend
            const c2x = sx + dx * 0.72 + perpX * (bend * 0.5)
            const c2y = sy + dy * 0.72 + perpY * (bend * 0.5)

            // Sample cubic Bezier accurately across t in [0..prog] (fixes prog^2 truncation bug)
            const steps = 28
            const maxSteps = Math.max(2, Math.round(steps * prog))
            let ex = sx, ey = sy, prevX = sx, prevY = sy
            ctx.beginPath()
            ctx.moveTo(sx, sy)
            for (let k = 1; k <= maxSteps; ++k) {
                const t = (k / maxSteps) * prog
                const u = 1 - t
                const bx = u*u*u*sx + 3*u*u*t*c1x + 3*u*t*t*c2x + t*t*t*tx
                const by = u*u*u*sy + 3*u*u*t*c1y + 3*u*t*t*c2y + t*t*t*ty
                prevX = ex; prevY = ey
                ex = bx; ey = by
                ctx.lineTo(bx, by)
            }
            ctx.save()
            ctx.lineCap = "round"
            ctx.lineJoin = "round"
            // Subtle architectural soft edge
            ctx.globalAlpha = 0.16
            ctx.strokeStyle = col
            ctx.lineWidth = 4.5
            ctx.stroke()
            // Crisp hairline Atrium stroke
            ctx.globalAlpha = 0.94
            ctx.shadowColor = col
            ctx.shadowBlur = 4
            ctx.strokeStyle = col
            ctx.lineWidth = 1.8
            ctx.stroke()

            if (prog > 0.25) {
                const ang = Math.atan2(ey - prevY, ex - prevX)
                const head = 10.5
                ctx.beginPath()
                ctx.moveTo(ex, ey)
                ctx.lineTo(ex - head * Math.cos(ang - Math.PI / 6.5), ey - head * Math.sin(ang - Math.PI / 6.5))
                ctx.lineTo(ex - head * Math.cos(ang + Math.PI / 6.5), ey - head * Math.sin(ang + Math.PI / 6.5))
                ctx.closePath()
                ctx.fillStyle = col
                ctx.fill()
            }
            ctx.restore()
        }

        onPaint: {
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            if (width <= 0 || height <= 0)
                return

            const list = root.shapes || []
            const defCol = Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.96).toString()
            const prog = Math.max(0.05, Math.min(1.0, root.annotDrawProgress))
            const pulse = 0.5 + 0.5 * Math.sin(root.animClock * 4.8)

            // 1. Spotlight feathered cutout scrim
            if (root.spotlightMode && list.length > 0) {
                ctx.save()
                ctx.fillStyle = "rgba(4, 6, 13, 0.34)"
                ctx.fillRect(0, 0, width, height)
                ctx.globalCompositeOperation = "destination-out"
                for (let i = 0; i < list.length; ++i) {
                    const s = list[i]
                    if (!s || (root.walkthroughActive && s.isCurrent === false))
                        continue
                    const sx = Number(s.x) || 0
                    const sy = Number(s.y) || 0
                    const sw = Number(s.w) > 0 ? Number(s.w) : 140
                    const sh = Number(s.h) > 0 ? Number(s.h) : 48
                    const kind = String(s.kind || "box").toLowerCase()
                    const pad = 10
                    if (kind === "circle") {
                        const r = (Number(s.r) || Math.max(sw, sh) / 2 || 36) + pad
                        ctx.beginPath()
                        ctx.arc(sx, sy, r, 0, Math.PI * 2)
                        ctx.fill()
                    } else if (kind !== "arrow" && kind !== "line") {
                        ctx.beginPath()
                        ctx.roundedRect(Math.max(0, sx - pad), Math.max(0, sy - pad), sw + pad * 2, sh + pad * 2, 12, 12)
                        ctx.fill()
                    } else {
                        const tx = Number(s.to_x !== undefined ? s.to_x : sx + 80)
                        const ty = Number(s.to_y !== undefined ? s.to_y : sy)
                        ctx.beginPath()
                        ctx.arc(tx, ty, 52, 0, Math.PI * 2)
                        ctx.fill()
                    }
                }
                ctx.restore()
            }

            // 2. Render shapes + Clicky Bezier pointer beam to current primary target
            const clickyX = clickyCompanion.centerX
            const clickyY = clickyCompanion.centerY

            for (let i = 0; i < list.length; ++i) {
                const s = list[i]
                if (!s) continue
                const nx = Number(s.x)
                const ny = Number(s.y)
                if (!Number.isFinite(nx) || !Number.isFinite(ny))
                    continue

                const kind = String(s.kind || "box").toLowerCase()
                const col = s.color ? String(s.color) : defCol
                const isInactiveStep = root.walkthroughActive && s.isCurrent === false
                const x = Math.max(0, Math.min(width - 4, nx))
                const y = Math.max(0, Math.min(height - 4, ny))
                const w = Number.isFinite(Number(s.w)) && Number(s.w) > 0 ? Number(s.w) : 180
                const h = Number.isFinite(Number(s.h)) && Number(s.h) > 0 ? Number(s.h) : 64

                ctx.save()
                ctx.globalAlpha = isInactiveStep ? (s.isDone ? 0.42 : 0.58) : 0.96
                ctx.strokeStyle = col
                ctx.fillStyle = col
                ctx.lineWidth = isInactiveStep ? 1.2 : 1.75
                ctx.lineCap = "round"
                ctx.lineJoin = "round"
                ctx.shadowColor = col
                ctx.shadowBlur = isInactiveStep ? 2 : 5

                if (kind === "box" || kind === "rect") {
                    ctx.beginPath()
                    ctx.roundedRect(x, y, w, h, 10, 10)
                    ctx.stroke()
                    ctx.globalAlpha = isInactiveStep ? 0.03 : 0.07
                    ctx.fill()
                } else if (kind === "highlight") {
                    ctx.globalAlpha = isInactiveStep ? 0.08 : 0.14
                    ctx.beginPath()
                    ctx.roundedRect(x, y, w, h, 8, 8)
                    ctx.fill()
                    ctx.globalAlpha = isInactiveStep ? 0.55 : 0.90
                    ctx.stroke()
                } else if (kind === "circle") {
                    const rad = (Number(s.r || Math.max(w, h) / 2 || 32)) * (0.96 + prog * 0.04)
                    ctx.beginPath()
                    ctx.arc(x, y, rad, 0, Math.PI * 2)
                    ctx.stroke()
                    ctx.globalAlpha = 0.07
                    ctx.fill()
                } else if (kind === "line") {
                    const tx = Number(s.to_x !== undefined ? s.to_x : x + w)
                    const ty = Number(s.to_y !== undefined ? s.to_y : y)
                    ctx.beginPath()
                    ctx.moveTo(x, y)
                    ctx.lineTo(x + (tx - x) * prog, y + (ty - y) * prog)
                    ctx.stroke()
                } else if (kind === "arrow") {
                    const tx = Number(s.to_x !== undefined ? s.to_x : x + 120)
                    const ty = Number(s.to_y !== undefined ? s.to_y : y)
                    _drawBezierArrow(ctx, x, y, tx, ty, col, prog, pulse)
                } else if (kind === "polyline" && Array.isArray(s.points) && s.points.length >= 2) {
                    const maxIdx = Math.max(1, Math.round((s.points.length - 1) * prog))
                    ctx.beginPath()
                    ctx.moveTo(Number(s.points[0][0]), Number(s.points[0][1]))
                    for (let p = 1; p <= maxIdx; ++p) {
                        ctx.lineTo(Number(s.points[p][0]), Number(s.points[p][1]))
                    }
                    ctx.stroke()
                } else if (kind === "label") {
                    ctx.beginPath()
                    ctx.arc(x, y, 4, 0, Math.PI * 2)
                    ctx.fill()
                }

                // Draw curved Bezier beam only when explicitly requested (s.pointer === true)
                const isPrimary = (root.walkthroughActive && s.isCurrent) || (!root.walkthroughActive && i === 0)
                if (isPrimary && kind !== "arrow" && kind !== "line" && kind !== "polyline" && s.pointer === true && root.companionActive) {
                    const tx = (kind === "circle" || kind === "label") ? x : (x + w / 2)
                    const ty = (kind === "circle" || kind === "label") ? y : (y + h / 2)
                    // Aim beam toward edge of target box rather than covering label center
                    const angTo = Math.atan2(ty - clickyY, tx - clickyX)
                    const edgeX = (kind === "box" || kind === "rect" || kind === "highlight")
                        ? Math.max(x, Math.min(x + w, tx - Math.cos(angTo) * Math.min(w * 0.45, 28)))
                        : tx - Math.cos(angTo) * 26
                    const edgeY = (kind === "box" || kind === "rect" || kind === "highlight")
                        ? Math.max(y, Math.min(y + h, ty - Math.sin(angTo) * Math.min(h * 0.45, 18)))
                        : ty - Math.sin(angTo) * 26
                    _drawBezierArrow(ctx, clickyX, clickyY, edgeX, edgeY, col, prog, pulse)
                }

                // Crisp Step Pill or Caption Label
                const labelTxt = s.step !== undefined ? ("#" + s.step + (s.text ? " " + s.text : "")) : (s.text || "")
                if (labelTxt) {
                    ctx.shadowBlur = 0
                    ctx.globalAlpha = isInactiveStep ? 0.72 : 0.96
                    ctx.font = "600 13px '" + Theme.fontFamily + "'"
                    const tw = ctx.measureText(labelTxt).width
                    const radOffset = kind === "circle" ? Number(s.r || 36) : 0
                    const lx = Math.max(8, Math.min(width - tw - 24, kind === "circle" ? (x - (tw + 16) / 2) : x))
                    let ly = kind === "circle"
                        ? (y - radOffset - 32)
                        : (kind === "label" ? (y - 32) : (y - 30))
                    if (ly < 8)
                        ly = Math.min(height - 30, (kind === "circle" ? (y + radOffset + 8) : (y + h + 8)))
                    ctx.fillStyle = "#0e111b"
                    ctx.beginPath()
                    ctx.roundedRect(lx, ly, tw + 16, 24, 6, 6)
                    ctx.fill()
                    ctx.strokeStyle = col
                    ctx.lineWidth = isInactiveStep ? 1 : 1.6
                    ctx.stroke()
                    ctx.fillStyle = "#f4f6ff"
                    ctx.fillText(labelTxt, lx + 8, ly + 16)
                }
                ctx.restore()
            }
        }
    }

    // Top annotation / walkthrough banner pill — clear of Dynamic Island / top bar
    Rectangle {
        visible: root.bannerText !== ""
        anchors.top: parent.top
        anchors.topMargin: (SettingsService.barLayout === "taskbar" && SettingsService.barEdge === "bottom")
            ? 18
            : (HermesService.islandAiActive ? (HermesService.islandExpandedHeight + 62) : 64)
        anchors.horizontalCenter: parent.horizontalCenter
        radius: 14
        color: Qt.rgba(0.06, 0.07, 0.12, 0.93)
        border.color: Theme.accent
        border.width: 1.5
        implicitWidth: bannerRow.implicitWidth + 28
        implicitHeight: 38

        RowLayout {
            id: bannerRow
            anchors.centerIn: parent
            spacing: 10
            Rectangle {
                width: 9; height: 9; radius: 4.5
                color: root.walkthroughActive ? Theme.green : Theme.accent
            }
            Text {
                text: root.bannerText
                color: "#f4f6ff"
                font.family: Theme.fontFamily
                font.pixelSize: 13
                font.weight: Font.DemiBold
            }
        }
    }

    // Animated click ripples
    Repeater {
        model: root.ripples
        delegate: Item {
            id: ripItem
            required property var modelData
            x: modelData.x
            y: modelData.y

            Rectangle {
                id: ring
                anchors.centerIn: parent
                width: 10
                height: 10
                radius: width / 2
                color: "transparent"
                border.color: ripItem.modelData.button === "right_click" ? Theme.yellow : Theme.accent
                border.width: 3
                opacity: 0.95

                ParallelAnimation {
                    running: true
                    NumberAnimation { target: ring; property: "width"; from: 10; to: 58; duration: 420; easing.type: Easing.OutCubic }
                    NumberAnimation { target: ring; property: "height"; from: 10; to: 58; duration: 420; easing.type: Easing.OutCubic }
                    NumberAnimation { target: ring; property: "opacity"; from: 0.95; to: 0.0; duration: 420; easing.type: Easing.OutQuad }
                    onFinished: {
                        const filtered = root.ripples.filter(r => r.id !== ripItem.modelData.id)
                        root.ripples = filtered
                    }
                }
            }
        }
    }

    // Real-Time 3D Procedural Companion ("Clicky") floating smoothly beside annotated targets & audio
    ClickyCompanion {
        id: clickyCompanion
        active: root.companionActive
        stateName: root.effectiveCompanionState
        audioRms: root.voiceRms
        anchorX: root.companionAnchorX
        anchorY: root.companionAnchorY
        lookAtX: root.targetFocusX
        lookAtY: root.targetFocusY
        hasLookTarget: root.hasTargetFocus
        captionText: root.effectiveCompanionCaption
    }

    // Atrium AI Virtual Cursor — exact recolored twin of the user's real cursor SVG (hotspot 0.19, 0.06)
    Item {
        id: aiCursorItem
        visible: root.cursorVisible
        readonly property real cursorPx: Math.max(24, Math.min(40, SettingsService.cursorSize || 28))
        x: root.aiX - cursorPx * 0.19
        y: root.aiY - cursorPx * 0.06
        width: cursorPx
        height: cursorPx

        Image {
            anchors.fill: parent
            source: Qt.resolvedUrl("../assets/atrium-ai-cursor.svg")
            sourceSize.width: Math.round(aiCursorItem.cursorPx * 2)
            sourceSize.height: Math.round(aiCursorItem.cursorPx * 2)
            smooth: true
            mipmap: true
            cache: true
        }
    }
}
