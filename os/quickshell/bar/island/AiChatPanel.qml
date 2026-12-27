// ╭──────────────────────────────────────────────────────────────────────────╮
// │   A T R I U M   I S L A N D   A I   C H A T   P A N E L                  │
// │   Compact streaming AI chat widget inside the expanded Dynamic Island    │
// ╰──────────────────────────────────────────────────────────────────────────╯

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell

import "../../theme"
import "../../services"
import "../../components"

Item {
    id: root

    signal closeRequested()
    signal popOutRequested()

    readonly property var messages: HermesService.chatMessages || []

    function submit(): void {
        const txt = inputField.text.trim()
        if (!txt || HermesService.chatBusy)
            return
        inputField.text = ""
        HermesService.sendMessage(txt)
    }

    Component.onCompleted: Qt.callLater(() => inputField.forceActiveFocus())

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        // ── Header ──────────────────────────────────────────────────────────
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Rectangle {
                Layout.preferredWidth: 26
                Layout.preferredHeight: 26
                radius: 8
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Theme.accent }
                    GradientStop { position: 1.0; color: Qt.darker(Theme.accent, 1.35) }
                }

                Text {
                    anchors.centerIn: parent
                    text: "󰚩"
                    font.family: Theme.fontMono
                    font.pixelSize: 14
                    color: "#ffffff"
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                Text {
                    text: "Atrium AI"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSmall + 1
                    font.weight: Font.Bold
                    color: Theme.textIn(QsWindow.window)
                }

                Text {
                    text: HermesService.chatBusy
                        ? (HermesService.chatStatusText || "Thinking…")
                        : (HermesService.llmAlias || (HermesService.llmIsLocal ? "Local Model" : "Cloud Model"))
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                    color: Theme.textMutedIn(QsWindow.window)
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }

            // 1-click Screen Eye toggle (auto-attaches fast screenshot)
            Rectangle {
                Layout.preferredHeight: 26
                Layout.preferredWidth: eyeRow.implicitWidth + 14
                radius: 8
                color: HermesService.autoVision
                    ? Qt.alpha(Theme.accent, 0.22)
                    : Qt.alpha(Theme.textIn(QsWindow.window), 0.08)
                border.width: 1
                border.color: HermesService.autoVision
                    ? Qt.alpha(Theme.accent, 0.65)
                    : Qt.alpha(Theme.textIn(QsWindow.window), 0.14)

                Row {
                    id: eyeRow
                    anchors.centerIn: parent
                    spacing: 4

                    Text {
                        text: HermesService.autoVision ? "󰈈" : "󰈉"
                        font.family: Theme.fontMono
                        font.pixelSize: 12
                        color: HermesService.autoVision ? Theme.accent : Theme.textMutedIn(QsWindow.window)
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                        text: "Eye"
                        font.family: Theme.fontFamily
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                        color: HermesService.autoVision ? Theme.accent : Theme.textMutedIn(QsWindow.window)
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: HermesService.autoVision = !HermesService.autoVision
                }
            }

            // Clear button
            Rectangle {
                Layout.preferredWidth: 26
                Layout.preferredHeight: 26
                radius: 8
                color: clearMouse.containsMouse ? Qt.alpha(Theme.textIn(QsWindow.window), 0.14) : Qt.alpha(Theme.textIn(QsWindow.window), 0.07)

                Text {
                    anchors.centerIn: parent
                    text: "󰩺"
                    font.family: Theme.fontMono
                    font.pixelSize: 13
                    color: Theme.textMutedIn(QsWindow.window)
                }

                MouseArea {
                    id: clearMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: HermesService.newChat()
                }
            }

            // Pop-out to full Assistant window
            Rectangle {
                Layout.preferredWidth: 26
                Layout.preferredHeight: 26
                radius: 8
                color: popMouse.containsMouse ? Qt.alpha(Theme.textIn(QsWindow.window), 0.14) : Qt.alpha(Theme.textIn(QsWindow.window), 0.07)

                Text {
                    anchors.centerIn: parent
                    text: "󰏌"
                    font.family: Theme.fontMono
                    font.pixelSize: 13
                    color: Theme.textIn(QsWindow.window)
                }

                MouseArea {
                    id: popMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.closeRequested()
                        Quickshell.execDetached(["anidos-app", "assistant"])
                    }
                }
            }
        }

        // ── Divider ─────────────────────────────────────────────────────────
        Rectangle {
            Layout.fillWidth: true
            height: 1
            color: Theme.hairlineIn(QsWindow.window)
        }

        // ── Messages ────────────────────────────────────────────────────────
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Column {
                anchors.centerIn: parent
                spacing: 8
                visible: root.messages.length === 0

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "󰚩"
                    font.family: Theme.fontMono
                    font.pixelSize: 28
                    color: Qt.alpha(Theme.accent, 0.7)
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "Ask Atrium anything — apps, screen, reminders, Spotify, web"
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    color: Theme.textMutedIn(QsWindow.window)
                }

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 6

                    Repeater {
                        model: ["What's on my screen?", "Remind me in 10m", "Dark mode"]
                        delegate: Rectangle {
                            required property string modelData
                            height: 26
                            width: chipLbl.implicitWidth + 16
                            radius: 13
                            color: Qt.alpha(Theme.textIn(QsWindow.window), 0.08)
                            border.width: 1
                            border.color: Qt.alpha(Theme.textIn(QsWindow.window), 0.14)

                            Text {
                                id: chipLbl
                                anchors.centerIn: parent
                                text: modelData
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                color: Theme.textIn(QsWindow.window)
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: HermesService.sendMessage(modelData)
                            }
                        }
                    }
                }
            }

            ListView {
                id: msgList
                anchors.fill: parent
                visible: root.messages.length > 0
                clip: true
                spacing: 8
                model: root.messages
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                onCountChanged: Qt.callLater(() => msgList.positionViewAtEnd())

                delegate: Item {
                    id: msgWrap
                    required property var modelData
                    readonly property bool isUser: modelData.role === "user"
                    width: msgList.width
                    height: bubble.implicitHeight

                    Rectangle {
                        id: bubble
                        width: Math.min(msgWrap.width * 0.86, Math.max(84, msgText.implicitWidth + 24))
                        implicitHeight: msgCol.implicitHeight + 16
                        anchors.right: msgWrap.isUser ? parent.right : undefined
                        anchors.left: msgWrap.isUser ? undefined : parent.left
                        radius: 12
                        color: msgWrap.isUser
                            ? Qt.alpha(Theme.accent, 0.24)
                            : Qt.alpha(Theme.textIn(QsWindow.window), 0.08)
                        border.width: 1
                        border.color: msgWrap.isUser
                            ? Qt.alpha(Theme.accent, 0.45)
                            : Qt.alpha(Theme.textIn(QsWindow.window), 0.10)

                        Column {
                            id: msgCol
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 4

                            Text {
                                id: msgText
                                width: Math.min(msgWrap.width * 0.86 - 24, implicitWidth)
                                text: msgWrap.modelData.content || (msgWrap.isUser ? "" : (HermesService.chatBusy ? "…" : ""))
                                wrapMode: Text.Wrap
                                font.family: Theme.fontFamily
                                font.pixelSize: 13
                                lineHeight: 1.35
                                color: Theme.textIn(QsWindow.window)
                            }
                        }
                    }
                }
            }
        }

        // ── Composer ────────────────────────────────────────────────────────
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(96, Math.max(44, inputField.contentHeight + 20))
            radius: 12
            color: Qt.alpha(Theme.textIn(QsWindow.window), 0.08)
            border.width: 1
            border.color: inputField.activeFocus ? Theme.accent : Qt.alpha(Theme.textIn(QsWindow.window), 0.14)

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 8
                spacing: 8

                TextEdit {
                    id: inputField
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    color: Theme.textIn(QsWindow.window)
                    selectionColor: Theme.accent
                    font.family: Theme.fontFamily
                    font.pixelSize: 13
                    wrapMode: TextEdit.Wrap

                    Text {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        visible: !inputField.text
                        text: HermesService.autoVision ? "Ask Atrium (auto-screen ON)…" : "Ask Atrium…"
                        font.family: Theme.fontFamily
                        font.pixelSize: 13
                        color: Theme.textMutedIn(QsWindow.window)
                    }

                    Keys.onPressed: event => {
                        if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                                && !(event.modifiers & Qt.ShiftModifier)) {
                            event.accepted = true
                            root.submit()
                        } else if (event.key === Qt.Key_Escape) {
                            event.accepted = true
                            root.closeRequested()
                        }
                    }
                }

                // Voice Mic button
                Rectangle {
                    Layout.preferredWidth: 30
                    Layout.preferredHeight: 30
                    radius: 9
                    color: HermesService.daemonPhase === "listening"
                        ? Theme.accent
                        : Qt.alpha(Theme.textIn(QsWindow.window), 0.10)

                    Text {
                        anchors.centerIn: parent
                        text: "󰍬"
                        font.family: Theme.fontMono
                        font.pixelSize: 14
                        color: HermesService.daemonPhase === "listening" ? "#ffffff" : Theme.textIn(QsWindow.window)
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: HermesService.triggerIslandMic()
                    }
                }

                // Send / Stop button
                Rectangle {
                    Layout.preferredWidth: 30
                    Layout.preferredHeight: 30
                    radius: 9
                    color: HermesService.chatBusy ? Theme.red : Theme.accent

                    Text {
                        anchors.centerIn: parent
                        text: HermesService.chatBusy ? "󰓛" : "󰁞"
                        font.family: Theme.fontMono
                        font.pixelSize: 14
                        color: "#ffffff"
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (HermesService.chatBusy)
                                HermesService.interruptAi()
                            else
                                root.submit()
                        }
                    }
                }
            }
        }
    }
}
