pragma ComponentBehavior: Bound

import QtQuick
import Quickshell

import "../services"

// Hosts open standalone plugin app FloatingWindows powered by PluginService.
Variants {
    id: root

    model: PluginService.openAppIds

    AppWindowFrame {
        id: winFrame
        required property string modelData

        readonly property var plugin: PluginService.findPlugin(modelData) ?? ({})
        property bool _hasShown: false

        title: plugin.name || modelData
        implicitWidth: Math.max(420, plugin.window?.width ?? 780)
        implicitHeight: Math.max(320, plugin.window?.height ?? 540)

        Component.onCompleted: Qt.callLater(() => { winFrame.shown = true })

        onVisibleChanged: {
            if (visible) {
                winFrame._hasShown = true
            } else if (winFrame._hasShown) {
                winFrame._hasShown = false
                Qt.callLater(() => PluginService.closeApp(winFrame.modelData))
            }
        }

        contentComponent: Component {
            Item {
                anchors.fill: parent

                Loader {
                    id: pluginAppLoader
                    anchors.fill: parent

                    readonly property string revKey: winFrame.plugin.entryUrl
                        ? `${winFrame.plugin.entryUrl}?rev=${winFrame.plugin.rev}` : ""

                    function syncSource(): void {
                        if (pluginAppLoader.revKey === "")
                            return
                        pluginAppLoader.setSource(pluginAppLoader.revKey, {
                            plugin: winFrame.plugin,
                            pluginService: PluginService
                        })
                    }

                    onRevKeyChanged: syncSource()
                    Component.onCompleted: syncSource()
                }
            }
        }
    }
}
