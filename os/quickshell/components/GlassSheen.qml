// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   G L A S S   S H E E N                                                  │
// │   GPU-accelerated Liquid Glass optical bevel, Fresnel rim & caustics     │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick

import "../theme"
import "../services"

// Renders a single-pass GPU rounded-rect Liquid Glass shader (`liquid_glass.frag.qsb`)
// with Fresnel specular bevels, pointer-reactive caustics, and chromatic edge
// dispersion. Animations run ONLY while hovered so idle Hyprland VFR stays at 0 FPS.
Item {
    id: root

    required property Item shape
    property bool edges: true
    property string style: Theme.surfaceStyle

    anchors.fill: parent
    visible: Theme.seeThrough(root.style)

    readonly property bool isLiquid: Theme.litOf(root.style)
    readonly property real shapeRadius: root.shape ? Number(root.shape.radius || 0) : 0
    readonly property bool hovered: hoverSensor.hovered

    property real hoverAmount: root.hovered ? 1.0 : 0.0
    Behavior on hoverAmount {
        NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
    }

    property point mouseNorm: Qt.point(0.28, 0.22)
    property real shaderTime: 0.0

    HoverHandler {
        id: hoverSensor
        enabled: root.isLiquid && root.visible
        acceptedDevices: PointerDevice.AllDevices
        onPointChanged: {
            if (root.width > 1 && root.height > 1) {
                root.mouseNorm = Qt.point(
                    Math.max(0, Math.min(1, point.position.x / root.width)),
                    Math.max(0, Math.min(1, point.position.y / root.height))
                )
            }
        }
    }

    FrameAnimation {
        running: root.isLiquid && root.visible && root.hoverAmount > 0.01 && SettingsService.animationsEnabled
        onTriggered: root.shaderTime += frameTime
    }

    // Real single-pass GPU Liquid Glass optical bevel & chromatic dispersion
    ShaderEffect {
        id: liquidShader
        anchors.fill: parent
        visible: root.isLiquid && root.edges && root.width > 2 && root.height > 2
        fragmentShader: Qt.resolvedUrl("../shaders/liquid_glass.frag.qsb")

        property vector2d uSize: Qt.vector2d(Math.max(2, width), Math.max(2, height))
        property real uRadius: root.shapeRadius
        property vector2d uMouse: Qt.vector2d(root.mouseNorm.x, root.mouseNorm.y)
        property real uHover: root.hoverAmount
        property real uTime: root.shaderTime
        property real uDark: Theme.barLight ? 0.0 : 1.0
        property color uTint: Theme.barLight ? Qt.rgba(0.95, 0.97, 1.0, 1.0) : Qt.rgba(0.76, 0.88, 1.0, 1.0)
        property color uAccent: Theme.accent
    }

    // Ultra-clean frosted glass sheen fallback for non-liquid "glass" mode
    Rectangle {
        id: plainSheen
        anchors.fill: parent
        visible: !root.isLiquid
        radius: root.shapeRadius
        topLeftRadius: root.shape ? root.shape.topLeftRadius : radius
        topRightRadius: root.shape ? root.shape.topRightRadius : radius
        bottomLeftRadius: root.shape ? root.shape.bottomLeftRadius : radius
        bottomRightRadius: root.shape ? root.shape.bottomRightRadius : radius
        readonly property real span: Theme.glassSheenDepth / Math.max(1, height)
        readonly property color topSheen: Theme.sheenOf(root.style)

        gradient: Gradient {
            GradientStop { position: 0.0; color: plainSheen.topSheen }
            GradientStop {
                position: Math.min(1, plainSheen.span)
                color: Qt.rgba(1, 1, 1, plainSheen.topSheen.a * Math.max(0, 1 - 1 / Math.max(0.01, plainSheen.span)))
            }
            GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.0) }
        }
    }

    // Crisp 1px optical rim when plain frosted glass is selected
    Rectangle {
        anchors.fill: parent
        visible: !root.isLiquid && root.edges
        color: "transparent"
        border.width: 1
        border.color: Theme.barLight ? Qt.rgba(1, 1, 1, 0.42) : Qt.rgba(1, 1, 1, 0.10)
        radius: root.shapeRadius
        topLeftRadius: root.shape ? root.shape.topLeftRadius : radius
        topRightRadius: root.shape ? root.shape.topRightRadius : radius
        bottomLeftRadius: root.shape ? root.shape.bottomLeftRadius : radius
        bottomRightRadius: root.shape ? root.shape.bottomRightRadius : radius
    }
}
