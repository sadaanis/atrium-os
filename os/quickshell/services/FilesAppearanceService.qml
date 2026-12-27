// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   F I L E S   A P P E A R A N C E   S E R V I C E                        │
// │   nautilus file manager custom styling, background colors & images       │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string script: Quickshell.shellPath("scripts/theme_manager.py")

    property string mode: "system"
    property string color: "#12161f"
    property string sidebarColor: "#181e2b"
    property string imagePath: ""
    property string imageScale: "cover"
    property int imageDim: 45
    property bool textShadow: true

    property bool busy: false

    readonly property var presets: [
        { label: "OLED Black",    color: "#000000", sidebar: "#080808" },
        { label: "Dark Slate",    color: "#12161f", sidebar: "#181e2b" },
        { label: "Midnight",      color: "#090d16", sidebar: "#0d1320" },
        { label: "Charcoal",      color: "#1a1a1a", sidebar: "#222222" },
        { label: "Deep Emerald",  color: "#0a1811", sidebar: "#0e2017" },
        { label: "Deep Crimson",  color: "#180a0e", sidebar: "#220e14" },
        { label: "Light Slate",   color: "#f1f5f9", sidebar: "#e2e8f0" },
        { label: "Soft White",    color: "#ffffff", sidebar: "#f8fafc" }
    ]

    readonly property Process reader: Process {
        command: [root.script, "get-files-appearance"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                if (!text || text.trim() === "")
                    return
                try {
                    const data = JSON.parse(text)
                    if (data.mode !== undefined) root.mode = data.mode
                    if (data.color !== undefined) root.color = data.color
                    if (data.sidebar_color !== undefined) root.sidebarColor = data.sidebar_color
                    if (data.image_path !== undefined) root.imagePath = data.image_path
                    if (data.image_scale !== undefined) root.imageScale = data.image_scale
                    if (data.image_dim !== undefined) root.imageDim = data.image_dim
                    if (data.text_shadow !== undefined) root.textShadow = data.text_shadow
                } catch (e) {
                    console.warn("Cannot parse files appearance config:", e)
                }
            }
        }
    }

    readonly property Process applier: Process {
        onExited: root.busy = false
    }

    readonly property Process picker: Process {
        command: [
            "zenity", "--file-selection",
            "--title=Choose Background Image for Files",
            "--file-filter=Images (*.jpg, *.png, *.webp) | *.jpg *.jpeg *.png *.webp *.bmp *.JPG *.PNG *.WEBP",
            "--file-filter=All Files | *"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                if (text && text.trim() !== "") {
                    root.imagePath = text.trim()
                    root.mode = "image"
                    root.apply()
                }
            }
        }
    }

    function refresh(): void {
        if (!root.reader.running)
            root.reader.running = true
    }

    function pickImage(): void {
        if (!root.picker.running)
            root.picker.running = true
    }

    function apply(): void {
        root.busy = true
        const state = {
            "mode": root.mode,
            "color": root.color,
            "sidebar_color": root.sidebarColor,
            "image_path": root.imagePath,
            "image_scale": root.imageScale,
            "image_dim": root.imageDim,
            "text_shadow": root.textShadow
        }
        applier.command = [root.script, "apply-files-appearance", JSON.stringify(state)]
        applier.running = true
    }

    function reset(): void {
        root.mode = "system"
        root.apply()
    }

    Component.onCompleted: root.refresh()
}
