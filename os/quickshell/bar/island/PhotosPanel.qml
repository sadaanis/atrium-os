import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets

import "../../components"
import "../../services"
import "../../theme"

ColumnLayout {
    id: root

    signal closed()

    implicitWidth: 560
    implicitHeight: 330
    spacing: 10

    Component.onCompleted: PhotosService.refresh()

    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        Text {
            text: "󰉏"
            font.family: Theme.fontMono
            font.pixelSize: 16
            color: Theme.accent
        }

        Text {
            text: Tr.t("Recent Photos & Captures")
            font.family: Theme.fontFamily
            font.pixelSize: 14
            font.weight: Font.Bold
            color: Theme.textIn(QsWindow.window)
        }

        Text {
            text: `· ${PhotosService.totalGallery} in Gallery · ${PhotosService.totalFolders} System Folders`
            font.family: Theme.fontFamily
            font.pixelSize: 11
            color: Theme.textMutedIn(QsWindow.window)
        }

        Item { Layout.fillWidth: true }

        PillButton {
            icon: "󰄀"
            text: Tr.t("Camera")
            implicitHeight: 26
            onClicked: {
                Quickshell.execDetached(["qs", "ipc", "call", "app", "open", "camera"])
                root.closed()
            }
        }

        PillButton {
            icon: "󰉏"
            text: Tr.t("Open Photos")
            active: true
            implicitHeight: 26
            onClicked: {
                Quickshell.execDetached(["qs", "ipc", "call", "app", "open", "photos"])
                root.closed()
            }
        }
    }

    GridView {
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        cellWidth: 134
        cellHeight: 120
        model: PhotosService.galleryItems.slice(0, 8)

        delegate: Item {
            required property var modelData
            width: 126
            height: 112

            ClippingRectangle {
                anchors.fill: parent
                radius: 12
                color: Theme.surfaceIn(QsWindow.window)
                border.width: pHover.containsMouse ? 2 : 1
                border.color: pHover.containsMouse ? Theme.accent : Theme.borderIn(QsWindow.window)

                Image {
                    anchors.fill: parent
                    source: modelData.url
                    fillMode: Image.PreserveAspectCrop
                    sourceSize.width: 240
                    sourceSize.height: 240
                    asynchronous: true
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 28
                    visible: pHover.containsMouse
                    color: Qt.alpha("#000000", 0.72)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 6
                        anchors.rightMargin: 6

                        Text {
                            Layout.fillWidth: true
                            text: modelData.timeLabel
                            font.family: Theme.fontMono
                            font.pixelSize: 9
                            color: "#ffffff"
                            elide: Text.ElideRight
                        }

                        Text {
                            text: "󰆏"
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                            color: "#ffffff"
                            MouseArea {
                                anchors.fill: parent
                                onClicked: PhotosService.copyPhoto(modelData.path)
                            }
                        }
                    }
                }

                MouseArea {
                    id: pHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        PhotosService.selectPhoto(modelData)
                        Quickshell.execDetached(["qs", "ipc", "call", "app", "open", "photos"])
                        root.closed()
                    }
                }
            }
        }
    }
}
