import QtQuick
import QtQuick.Layouts

import "../theme"

// Lightweight native Markdown + Table renderer for Anid chat bubbles & Dynamic Island.
Column {
    id: root

    property string markdown: ""
    property bool compact: false
    property color textColor: Theme.text
    property color mutedColor: Theme.textMuted
    property int fontSize: root.compact ? 12 : Theme.fontSizeSmall

    spacing: root.compact ? 4 : 8

    function _escHtml(s: string): string {
        return String(s || "")
            .replace(/&/g, "&amp;")
            .replace(/</g, "&lt;")
            .replace(/>/g, "&gt;")
    }

    function _inlineHtml(raw: string): string {
        let s = root._escHtml(raw)
        // Inline code `code`
        s = s.replace(/`([^`]+)`/g, "<code style=\"background-color:rgba(125,160,255,0.18); color:" + Theme.accent + "; padding:1px 4px;\">$1</code>")
        // Bold **text** or __text__
        s = s.replace(/\*\*([^*]+)\*\*/g, "<b>$1</b>")
        s = s.replace(/__([^_]+)__/g, "<b>$1</b>")
        // Italic *text*
        s = s.replace(/\*([^*\n]+)\*/g, "<i>$1</i>")
        // Strikethrough ~~text~~
        s = s.replace(/~~([^~]+)~~/g, "<s>$1</s>")
        // Markdown links [label](url)
        s = s.replace(/\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)/g, "<a href=\"$2\" style=\"color:" + Theme.accent + "; text-decoration:underline;\">$1</a>")
        return s
    }

    function _splitTableRow(line: string): var {
        let trimmed = line.trim()
        if (trimmed.startsWith("|")) trimmed = trimmed.slice(1)
        if (trimmed.endsWith("|")) trimmed = trimmed.slice(0, -1)
        return trimmed.split("|").map(c => c.trim())
    }

    function _isTableSep(line: string): bool {
        return /^\|?(\s*:?-{2,}:?\s*\|)+\s*:?-{2,}:?\s*\|?$/.test(line.trim())
    }

    readonly property var blocks: {
        const src = String(root.markdown || "").replace(/\r\n/g, "\n")
        if (!src.trim()) return []
        const lines = src.split("\n")
        const out = []
        let i = 0

        while (i < lines.length) {
            const line = lines[i]
            const trimmed = line.trim()

            if (!trimmed) {
                i += 1
                continue
            }

            // Fenced code block
            if (trimmed.startsWith("```")) {
                const lang = trimmed.slice(3).trim()
                i += 1
                const codeLines = []
                while (i < lines.length && !lines[i].trim().startsWith("```")) {
                    codeLines.push(lines[i])
                    i += 1
                }
                if (i < lines.length) i += 1
                out.push({ type: "code", lang: lang, text: codeLines.join("\n") })
                continue
            }

            // Markdown table: | header | ... \n | --- | ...
            if (trimmed.includes("|") && i + 1 < lines.length && root._isTableSep(lines[i + 1])) {
                const headers = root._splitTableRow(trimmed)
                i += 2
                const rows = []
                while (i < lines.length && lines[i].trim().includes("|") && !lines[i].trim().startsWith("```")) {
                    rows.push(root._splitTableRow(lines[i]))
                    i += 1
                }
                out.push({ type: "table", headers: headers, rows: rows })
                continue
            }

            // Headings # .. ###
            const hm = trimmed.match(/^(#{1,4})\s+(.+)$/)
            if (hm) {
                out.push({ type: "heading", level: hm[1].length, text: hm[2] })
                i += 1
                continue
            }

            // Horizontal rule
            if (/^([-*_]){3,}$/.test(trimmed)) {
                out.push({ type: "hr" })
                i += 1
                continue
            }

            // Blockquote
            if (trimmed.startsWith(">")) {
                const qLines = []
                while (i < lines.length && lines[i].trim().startsWith(">")) {
                    qLines.push(lines[i].trim().replace(/^>\s?/, ""))
                    i += 1
                }
                out.push({ type: "quote", text: qLines.join("\n") })
                continue
            }

            // Bullet or numbered list
            const lm = trimmed.match(/^([-*+•]|\d+[.)])\s+(.+)$/)
            if (lm) {
                const items = []
                while (i < lines.length) {
                    const cur = lines[i].trim()
                    const m2 = cur.match(/^([-*+•]|\d+[.)])\s+(.+)$/)
                    if (!m2) break
                    items.push({ bullet: m2[1].match(/^\d/) ? m2[1] : "•", text: m2[2] })
                    i += 1
                }
                out.push({ type: "list", items: items })
                continue
            }

            // Regular paragraph
            const pLines = [line]
            i += 1
            while (i < lines.length) {
                const nxt = lines[i].trim()
                if (!nxt || nxt.startsWith("```") || /^(#{1,4})\s+/.test(nxt) || nxt.startsWith(">")
                    || /^([-*+•]|\d+[.)])\s+/.test(nxt) || (nxt.includes("|") && i + 1 < lines.length && root._isTableSep(lines[i + 1]))) {
                    break
                }
                pLines.push(lines[i])
                i += 1
            }
            out.push({ type: "para", text: pLines.join("\n") })
        }
        return out
    }

    Repeater {
        model: root.blocks
        delegate: Item {
            id: blockHolder
            required property var modelData
            width: root.width
            implicitHeight: blockLoader.item ? blockLoader.item.implicitHeight : 0

            Loader {
                id: blockLoader
                width: parent.width
                sourceComponent: {
                    switch (blockHolder.modelData.type) {
                    case "heading": return compHeading
                    case "code": return compCode
                    case "table": return compTable
                    case "quote": return compQuote
                    case "list": return compList
                    case "hr": return compHr
                    default: return compPara
                    }
                }
                onLoaded: if (item) item.block = blockHolder.modelData
            }
        }
    }

    Component {
        id: compHeading
        Text {
            property var block: ({})
            width: parent ? parent.width : 0
            text: root._inlineHtml(block.text || "")
            textFormat: Text.RichText
            wrapMode: Text.Wrap
            color: root.textColor
            font.family: Theme.fontFamily
            font.weight: Font.Bold
            font.pixelSize: Math.max(root.fontSize + 1, root.fontSize + (5 - (block.level || 2)))
            onLinkActivated: link => Qt.openUrlExternally(link)
        }
    }

    Component {
        id: compPara
        Text {
            property var block: ({})
            width: parent ? parent.width : 0
            text: root._inlineHtml(block.text || "").replace(/\n/g, "<br/>")
            textFormat: Text.RichText
            wrapMode: Text.Wrap
            lineHeight: 1.32
            color: root.textColor
            font.family: Theme.fontFamily
            font.pixelSize: root.fontSize
            onLinkActivated: link => Qt.openUrlExternally(link)
        }
    }

    Component {
        id: compQuote
        RowLayout {
            property var block: ({})
            width: parent ? parent.width : 0
            spacing: 8
            Rectangle {
                width: 3
                Layout.fillHeight: true
                radius: 2
                color: Theme.accent
            }
            Text {
                Layout.fillWidth: true
                text: root._inlineHtml(block.text || "").replace(/\n/g, "<br/>")
                textFormat: Text.RichText
                wrapMode: Text.Wrap
                color: root.mutedColor
                font.family: Theme.fontFamily
                font.pixelSize: root.fontSize
            }
        }
    }

    Component {
        id: compList
        Column {
            property var block: ({})
            width: parent ? parent.width : 0
            spacing: root.compact ? 2 : 4
            Repeater {
                model: block.items || []
                delegate: RowLayout {
                    required property var modelData
                    width: parent.width
                    spacing: 6
                    Text {
                        text: modelData.bullet || "•"
                        color: Theme.accent
                        font.family: Theme.fontFamily
                        font.pixelSize: root.fontSize
                        font.weight: Font.Bold
                        Layout.alignment: Qt.AlignTop
                    }
                    Text {
                        Layout.fillWidth: true
                        text: root._inlineHtml(modelData.text || "")
                        textFormat: Text.RichText
                        wrapMode: Text.Wrap
                        color: root.textColor
                        font.family: Theme.fontFamily
                        font.pixelSize: root.fontSize
                        onLinkActivated: link => Qt.openUrlExternally(link)
                    }
                }
            }
        }
    }

    Component {
        id: compHr
        Rectangle {
            property var block: ({})
            width: parent ? parent.width : 0
            height: 1
            color: Theme.border
        }
    }

    Component {
        id: compCode
        Rectangle {
            property var block: ({})
            width: parent ? parent.width : 0
            radius: 10
            color: Qt.rgba(0.05, 0.06, 0.10, 0.92)
            border.color: Theme.border
            border.width: 1
            implicitHeight: codeCol.implicitHeight + 16

            ColumnLayout {
                id: codeCol
                anchors.fill: parent
                anchors.margins: 8
                spacing: 4
                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: (block.lang || "code").toUpperCase()
                        color: Theme.accent
                        font.family: Theme.fontMono
                        font.pixelSize: 10
                        font.weight: Font.Bold
                    }
                    Item { Layout.fillWidth: true }
                    Rectangle {
                        radius: 6
                        color: Theme.surfaceHover
                        implicitWidth: cpTxt.implicitWidth + 12
                        implicitHeight: 20
                        Text {
                            id: cpTxt
                            anchors.centerIn: parent
                            text: cpMa.copied ? "Copied" : "Copy"
                            color: cpMa.copied ? Theme.green : Theme.textMuted
                            font.family: Theme.fontFamily
                            font.pixelSize: 10
                        }
                        MouseArea {
                            id: cpMa
                            property bool copied: false
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Quickshell.execDetached(["wl-copy", block.text || ""])
                                copied = true
                                cpTimer.restart()
                            }
                            Timer {
                                id: cpTimer
                                interval: 1400
                                onTriggered: cpMa.copied = false
                            }
                        }
                    }
                }
                TextEdit {
                    Layout.fillWidth: true
                    readOnly: true
                    selectByMouse: true
                    wrapMode: TextEdit.Wrap
                    text: block.text || ""
                    color: "#e6ecff"
                    font.family: Theme.fontMono
                    font.pixelSize: Math.max(10, root.fontSize - 1)
                }
            }
        }
    }

    Component {
        id: compTable
        Rectangle {
            id: tblBox
            property var block: ({ headers: [], rows: [] })
            readonly property int colCount: Math.max(1, (block.headers || []).length)
            width: parent ? parent.width : 0
            radius: 10
            color: Qt.rgba(Theme.surface.r, Theme.surface.g, Theme.surface.b, 0.72)
            border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.45)
            border.width: 1
            clip: true
            implicitHeight: tblCol.implicitHeight

            Column {
                id: tblCol
                width: parent.width

                // Header row
                Rectangle {
                    width: parent.width
                    height: hdrRow.implicitHeight + (root.compact ? 8 : 12)
                    color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.18)

                    Row {
                        id: hdrRow
                        width: parent.width
                        anchors.verticalCenter: parent.verticalCenter
                        Repeater {
                            model: tblBox.block.headers || []
                            delegate: Item {
                                required property var modelData
                                required property int index
                                width: Math.floor(tblBox.width / tblBox.colCount)
                                implicitHeight: hdrTxt.implicitHeight + 4
                                Text {
                                    id: hdrTxt
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.margins: root.compact ? 4 : 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: root._inlineHtml(String(modelData || ""))
                                    textFormat: Text.RichText
                                    wrapMode: Text.Wrap
                                    color: root.textColor
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Math.max(10, root.fontSize - 1)
                                    font.weight: Font.Bold
                                }
                            }
                        }
                    }
                }

                // Data rows
                Repeater {
                    model: tblBox.block.rows || []
                    delegate: Rectangle {
                        id: dataRowRect
                        required property var modelData
                        required property int index
                        width: tblCol.width
                        height: rowCells.implicitHeight + (root.compact ? 8 : 10)
                        color: index % 2 === 1 ? Qt.rgba(1, 1, 1, 0.04) : "transparent"

                        Rectangle {
                            anchors.top: parent.top
                            width: parent.width
                            height: 1
                            color: Qt.rgba(Theme.border.r, Theme.border.g, Theme.border.b, 0.5)
                        }

                        Row {
                            id: rowCells
                            width: parent.width
                            anchors.verticalCenter: parent.verticalCenter
                            Repeater {
                                model: tblBox.colCount
                                delegate: Item {
                                    required property int index
                                    width: Math.floor(tblBox.width / tblBox.colCount)
                                    implicitHeight: cellTxt.implicitHeight + 2
                                    Text {
                                        id: cellTxt
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.margins: root.compact ? 4 : 8
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: root._inlineHtml(String((dataRowRect.modelData && dataRowRect.modelData[index]) || ""))
                                        textFormat: Text.RichText
                                        wrapMode: Text.Wrap
                                        color: root.textColor
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Math.max(10, root.fontSize - 1)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
