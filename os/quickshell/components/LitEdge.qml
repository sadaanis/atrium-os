// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   L I T   E D G E                                                        │
// │   lightweight glass edge container (zero idle offscreen FBO overhead)    │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick

import "../theme"

// Previously allocated 2 full-size offscreen FBOs (`layer.enabled` + MultiEffect
// + ConicalGradient Shape) for every capsule on screen. Optical Fresnel edge
// lighting is now handled in a single GPU pass by `liquid_glass.frag.qsb`
// inside `GlassSheen.qml`, saving huge RAM/VRAM while looking far sharper.
Item {
    id: root

    property string style: Theme.surfaceStyle
    default property alias content: holder.data

    Item {
        id: holder
        anchors.fill: parent
    }
}
