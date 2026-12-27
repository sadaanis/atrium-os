// ╭──────────────────────────────────────────────────────────────────────────╮
// │                                                                          │
// │   N O T E S   &   T A S K S   W I N D O W                                │
// │   unified standalone Notes (Super+S) + To-Do Board (Super+K) app         │
// │                                                                          │
// │   AnidOS                                                                 │
// │                                                                          │
// ╰──────────────────────────────────────────────────────────────────────────╯

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

import "../theme"
import "../services"
import "../components"
import "../components/ui"

AppWindowFrame {
    id: root

    title: "Notes & Tasks"
    implicitWidth: 940
    implicitHeight: 640

    property string mode: "split" // "split" | "notes" | "board" | "list"
    property string selectedNoteKey: ""
    property string selectedTaskKey: ""
    property string externalFilePath: ""
    property string externalFileText: ""
    property bool externalFileDirty: false
    property string mdViewMode: "edit" // "edit" | "split" | "preview"

    function openOn(targetMode = "split", itemKey = ""): void {
        if (targetMode && (targetMode.startsWith("/") || targetMode.startsWith("~/"))) {
            itemKey = targetMode
            targetMode = "notes"
        }
        if (targetMode && ["split", "notes", "board", "list"].indexOf(targetMode) >= 0)
            root.mode = targetMode
        if (itemKey && (itemKey.startsWith("/") || itemKey.startsWith("~/"))) {
            const resolved = itemKey.startsWith("~/")
                ? `${Quickshell.env("HOME")}/${itemKey.slice(2)}`
                : itemKey
            root.externalFilePath = resolved
            root.externalFileDirty = false
            root.mdViewMode = resolved.toLowerCase().endsWith(".md") ? "split" : "edit"
            externalFileView.path = ""
            externalFileView.path = resolved
            root.mode = "notes"
        } else if (itemKey) {
            root.externalFilePath = ""
            if (NotesService.entry(itemKey))
                root.selectedNoteKey = itemKey
            else if (TasksService.entry(itemKey))
                root.selectedTaskKey = itemKey
        }
        root.open()
    }

    function saveExternalFile(): void {
        if (root.externalFilePath === "")
            return
        externalFileView.setText(root.externalFileText)
        root.externalFileDirty = false
    }

    FileView {
        id: externalFileView
        watchChanges: false
        onLoaded: {
            root.externalFileText = text()
            root.externalFileDirty = false
        }
    }

    contentComponent: Item {
        id: app

        property string query: ""
        property bool showArchived: false
        property bool settingsOpen: false
        property bool notesDrawerOpen: false
        property string narrowTab: "notes"
        property string newTaskDraft: ""
        readonly property bool canSplit: root.width >= 760
        readonly property string effectiveMode: (root.mode === "split" && !app.canSplit) ? app.narrowTab : root.mode

        readonly property string term: app.query.trim().toLowerCase()
        readonly property string noteFontFamily: {
            const f = SettingsService.notesFontFamily
            if (f === "hand") return Theme.fontSignature
            if (f === "mono") return Theme.fontMono
            if (f === "serif") return "DejaVu Serif"
            return Theme.fontFamily
        }
        readonly property int noteFontSize: Math.max(14, Math.min(28, SettingsService.notesFontSize || 17))
        readonly property string noteDefaultTint: SettingsService.notesDefaultTint || "yellow"
        readonly property real splitRatio: Math.max(0.24, Math.min(0.76, SettingsService.notesSplitRatio || 0.45))
        readonly property var quickTaskInfo: TasksService.analyzeInput(app.newTaskDraft)

        function escHtml(s: string): string {
            return (s || "")
                .replace(/&/g, "&amp;")
                .replace(/</g, "&lt;")
                .replace(/>/g, "&gt;")
                .replace(/ /g, "&#160;")
        }

        readonly property var noteList: {
            const base = app.showArchived
                ? NotesService.live.concat(NotesService.archived)
                : NotesService.live
            if (app.term === "")
                return base
            return base.filter(n =>
                (n.title || "").toLowerCase().includes(app.term)
                || (n.text || "").toLowerCase().includes(app.term)
            )
        }

        readonly property var currentNote: {
            const explicit = NotesService.entry(root.selectedNoteKey)
            if (explicit)
                return explicit
            return app.noteList[0] ?? null
        }

        readonly property var currentTask: TasksService.entry(root.selectedTaskKey)

        Component.onCompleted: {
            if (!root.selectedNoteKey && NotesService.newest)
                root.selectedNoteKey = NotesService.newest.key
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 10

            // ── COMPACT TOOLBAR ─────────────────────────────────────────────

            AnidCompactBar {
                leading: [
                    IconButton {
                        visible: (app.effectiveMode === "notes" || app.effectiveMode === "split") && root.width < 880
                        icon: "󰍜"
                        iconSize: 13
                        implicitWidth: 30
                        implicitHeight: 30
                        active: app.notesDrawerOpen
                        onClicked: app.notesDrawerOpen = !app.notesDrawerOpen
                    },
                    Rectangle {
                        Layout.preferredWidth: root.width < 600 ? 78 : (root.width < 720 ? 120 : 186)
                        Layout.minimumWidth: 64
                        height: 30
                        clip: true
                        radius: Theme.radiusSmall
                        color: searchInput.activeFocus ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                        border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 6
                            spacing: 5

                            Text {
                                text: "󰍉"
                                font.family: Theme.fontMono
                                font.pixelSize: 12
                                color: searchInput.activeFocus ? Theme.accent : Theme.textMuted
                            }

                            TextInput {
                                id: searchInput
                                Layout.fillWidth: true
                                verticalAlignment: TextInput.AlignVCenter
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                color: Theme.text
                                text: app.query
                                onTextEdited: app.query = text
                                Keys.onEscapePressed: { text = ""; app.query = "" }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: searchInput.text === ""
                                    text: Tr.t("Search…")
                                    font: searchInput.font
                                    color: Theme.textMuted
                                }
                            }
                        }
                    },
                    SegmentedControl {
                        options: app.canSplit
                            ? [
                                { id: "split", label: Tr.t("Split") },
                                { id: "notes", label: Tr.t("Notes") },
                                { id: "board", label: Tr.t("Board") },
                                { id: "list",  label: Tr.t("List") }
                              ]
                            : [
                                { id: "notes", label: Tr.t("Notes") },
                                { id: "list",  label: Tr.t("Tasks") }
                              ]
                        current: !app.canSplit && app.effectiveMode === "board" ? "list" : app.effectiveMode
                        onSelected: id => {
                            if (!app.canSplit && root.mode === "split")
                                app.narrowTab = id
                            else
                                root.mode = id
                        }
                    }
                ]

                PillButton {
                    text: root.width < 660 ? "" : Tr.t("Note")
                    icon: "󰐕"
                    active: true
                    horizontalPadding: root.width < 660 ? 8 : 14
                    implicitHeight: 30
                    onClicked: {
                        const k = NotesService.add("New Note", "", app.noteDefaultTint)
                        root.selectedNoteKey = k
                        if (!app.canSplit)
                            app.narrowTab = "notes"
                        else if (root.mode === "board" || root.mode === "list")
                            root.mode = "split"
                    }
                }

                IconButton {
                    icon: "󰒓"
                    iconSize: 14
                    implicitWidth: 30
                    implicitHeight: 30
                    active: app.settingsOpen
                    onClicked: app.settingsOpen = !app.settingsOpen
                }
            }

            // ── IN-APP SETTINGS DRAWER ─────────────────────────────────────
            Rectangle {
                visible: app.settingsOpen
                Layout.fillWidth: true
                implicitHeight: settingsCol.implicitHeight + 24
                radius: Theme.radiusLarge
                color: Theme.cardIn(QsWindow.window)
                border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                border.color: Theme.cardBorderIn(QsWindow.window)

                ColumnLayout {
                    id: settingsCol
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Text {
                            text: "󰒓  " + Tr.t("Notes & To-Do Settings")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            font.weight: Font.Bold
                            color: Theme.text
                        }

                        Item { Layout.fillWidth: true }

                        PillButton {
                            visible: root.mode === "split"
                            text: Tr.t("Reset Split")
                            icon: "󰑙"
                            onClicked: SettingsService.set("notesSplitRatio", 0.45)
                        }

                        IconButton {
                            icon: "󰅖"
                            iconSize: 13
                            implicitWidth: 26
                            implicitHeight: 26
                            onClicked: app.settingsOpen = false
                        }
                    }

                    Flow {
                        Layout.fillWidth: true
                        spacing: 16

                        RowLayout {
                            spacing: 8
                            Text {
                                text: Tr.t("Note font")
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.textMuted
                            }
                            SegmentedControl {
                                options: [
                                    { id: "sans", label: Tr.t("Sans") },
                                    { id: "hand", label: Tr.t("Script") },
                                    { id: "mono", label: Tr.t("Mono") },
                                    { id: "serif", label: Tr.t("Serif") }
                                ]
                                current: SettingsService.notesFontFamily || "sans"
                                onSelected: id => SettingsService.set("notesFontFamily", id)
                            }
                        }

                        RowLayout {
                            spacing: 8
                            Text {
                                text: Tr.t("Font size")
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.textMuted
                            }
                            SegmentedControl {
                                options: [
                                    { id: "13", label: "S" },
                                    { id: "15", label: "M" },
                                    { id: "18", label: "L" },
                                    { id: "21", label: "XL" }
                                ]
                                current: String(app.noteFontSize)
                                onSelected: id => SettingsService.set("notesFontSize", parseInt(id, 10) || 15)
                            }
                        }

                        RowLayout {
                            spacing: 6
                            Text {
                                text: Tr.t("Default tint")
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.textMuted
                            }
                            Repeater {
                                model: ["yellow", "accent", "green", "blue", "red"]
                                delegate: Rectangle {
                                    required property string modelData
                                    width: 20
                                    height: 20
                                    radius: 10
                                    color: NotesService.tintColor(modelData)
                                    border.color: app.noteDefaultTint === modelData ? Theme.text : "transparent"
                                    border.width: app.noteDefaultTint === modelData ? 2 : 0
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: SettingsService.set("notesDefaultTint", parent.modelData)
                                    }
                                }
                            }
                        }

                        RowLayout {
                            spacing: 8
                            Text {
                                text: Tr.t("Show archived")
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.textMuted
                            }
                            ToggleSwitch {
                                checked: app.showArchived
                                onToggled: val => app.showArchived = val
                            }
                        }
                    }
                }
            }

            // ── MAIN WORKSPACE ──────────────────────────────────────────────

            RowLayout {
                id: mainSplit
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: root.width < 1050 ? 6 : 8
                readonly property real availableSplitWidth: Math.max(
                    540,
                    mainSplit.width - (root.mode === "split" ? (mainSplit.spacing * 2 + splitHandle.width) : 0)
                )

                // ── LEFT: STICKY NOTES (Super+S) ────────────────────────────
                RowLayout {
                    visible: app.effectiveMode === "split" || app.effectiveMode === "notes"
                    Layout.fillHeight: true
                    Layout.fillWidth: app.effectiveMode === "notes"
                    Layout.preferredWidth: app.effectiveMode === "notes"
                        ? mainSplit.width
                        : Math.max(220, Math.round(mainSplit.availableSplitWidth * app.splitRatio))
                    Layout.minimumWidth: 0
                    Layout.maximumWidth: app.effectiveMode === "notes"
                        ? mainSplit.width
                        : Math.max(280, Math.round(mainSplit.availableSplitWidth * 0.76))
                    spacing: root.width < 1050 ? 8 : 10

                    // Notes Deck List (collapses below 880px behind toggle button)
                    Rectangle {
                        visible: root.width >= 880 || app.notesDrawerOpen
                        Layout.preferredWidth: app.effectiveMode === "notes" ? 240 : 176
                        Layout.minimumWidth: 140
                        Layout.maximumWidth: 260
                        Layout.fillHeight: true
                        clip: true
                        radius: Theme.radiusLarge
                        color: Theme.sidebarIn(QsWindow.window)
                        border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 8

                            RowLayout {
                                Layout.fillWidth: true

                                Text {
                                    text: Tr.t("NOTES")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeLabel
                                    font.weight: Font.DemiBold
                                    font.letterSpacing: 0.7
                                    color: Theme.textMuted
                                }

                                Item { Layout.fillWidth: true }

                                PillButton {
                                    text: app.showArchived ? Tr.t("Hide Archived") : Tr.t("Archived")
                                    active: app.showArchived
                                    implicitHeight: 22
                                    horizontalPadding: 8
                                    onClicked: app.showArchived = !app.showArchived
                                }
                            }

                            ListView {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                spacing: 6
                                model: app.noteList

                                delegate: Rectangle {
                                    id: noteCard
                                    required property var modelData
                                    readonly property bool selected: app.currentNote && app.currentNote.key === modelData.key

                                    width: ListView.view.width
                                    height: 64
                                    radius: Theme.radiusMedium
                                    color: selected
                                        ? Qt.alpha(NotesService.tintColor(modelData.tint), 0.20)
                                        : (noteMouse.containsMouse ? Theme.surfaceHoverIn(QsWindow.window) : "transparent")
                                    opacity: modelData.archived ? 0.55 : 1

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.margins: 9
                                        spacing: 8

                                        Rectangle {
                                            width: 8
                                            height: 8
                                            radius: 4
                                            Layout.alignment: Qt.AlignTop
                                            Layout.topMargin: 4
                                            color: NotesService.tintColor(modelData.tint)
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2

                                            Text {
                                                Layout.fillWidth: true
                                                text: NotesService.titleOf(modelData)
                                                elide: Text.ElideRight
                                                font.family: Theme.fontFamily
                                                font.pixelSize: Theme.fontSizeSmall
                                                font.weight: Font.DemiBold
                                                color: Theme.text
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                text: (modelData.text || "").replace(/\n+/g, " ") || Tr.t("Empty note")
                                                elide: Text.ElideRight
                                                font.family: Theme.fontFamily
                                                font.pixelSize: Theme.fontSizeLabel
                                                color: Theme.textMuted
                                            }
                                        }
                                    }

                                    MouseArea {
                                        id: noteMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.selectedNoteKey = noteCard.modelData.key
                                    }
                                }
                            }
                        }
                    }

                    // Active Note Editor
                    Rectangle {
                        id: editorCard
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 0
                        Layout.minimumWidth: 190
                        clip: true
                        radius: Theme.radiusLarge
                        color: app.currentNote
                            ? Qt.tint(Theme.cardIn(QsWindow.window), Qt.alpha(NotesService.tintColor(app.currentNote.tint), 0.08))
                            : Theme.cardIn(QsWindow.window)
                        border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: editorCard.width < 290 ? 10 : 14
                            spacing: 10
                            visible: app.currentNote !== null || root.externalFilePath !== ""

                            // Tint & actions row
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: editorCard.width < 290 ? 4 : 6

                                Repeater {
                                    model: NotesService.tints

                                    Rectangle {
                                        required property string modelData
                                        readonly property bool active: app.currentNote && app.currentNote.tint === modelData
                                        width: editorCard.width < 290 ? 14 : 18
                                        height: editorCard.width < 290 ? 14 : 18
                                        radius: editorCard.width < 290 ? 7 : 9
                                        color: NotesService.tintColor(modelData)
                                        border.color: Theme.text
                                        border.width: active ? 2 : 0

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: if (app.currentNote) NotesService.setTint(app.currentNote.key, modelData)
                                        }
                                    }
                                }

                                Item { Layout.fillWidth: true }

                                Text {
                                    text: app.currentNote ? NotesService.ageOf(app.currentNote.edited) : ""
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeLabel
                                    color: Theme.textMuted
                                }

                                PillButton {
                                    text: editorCard.width < 340 ? "" : (app.currentNote && app.currentNote.archived ? Tr.t("Restore") : Tr.t("Archive"))
                                    icon: "󰀼"
                                    implicitHeight: 26
                                    horizontalPadding: editorCard.width < 340 ? 9 : 12
                                    onClicked: if (app.currentNote) NotesService.archive(app.currentNote.key, !app.currentNote.archived)
                                }

                                PillButton {
                                    text: editorCard.width < 340 ? "" : Tr.t("Delete")
                                    icon: "󰆴"
                                    implicitHeight: 26
                                    horizontalPadding: editorCard.width < 340 ? 9 : 12
                                    onClicked: {
                                        if (!app.currentNote) return
                                        const k = app.currentNote.key
                                        NotesService.remove(k)
                                        root.selectedNoteKey = NotesService.newest ? NotesService.newest.key : ""
                                    }
                                }
                            }

                            TextInput {
                                Layout.fillWidth: true
                                font.family: app.noteFontFamily
                                font.pixelSize: Math.max(16, app.noteFontSize + 3)
                                font.weight: Font.Bold
                                color: Theme.text
                                selectByMouse: true
                                readOnly: root.externalFilePath !== ""
                                text: root.externalFilePath !== ""
                                    ? (root.externalFilePath.split("/").pop() + (root.externalFileDirty ? " •" : ""))
                                    : (app.currentNote ? app.currentNote.title : "")
                                onTextEdited: if (root.externalFilePath === "" && app.currentNote) NotesService.update(app.currentNote.key, { title: text })

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: parent.text === ""
                                    text: Tr.t("Note title…")
                                    font: parent.font
                                    color: Theme.textMuted
                                }
                            }

                            // Markdown View Mode Toolbar (Edit / Split / Preview) + File Save
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                SegmentedControl {
                                    options: [
                                        { id: "edit",    label: Tr.t("Edit") },
                                        { id: "split",   label: Tr.t("Split") },
                                        { id: "preview", label: Tr.t("Preview") }
                                    ]
                                    current: root.mdViewMode
                                    onSelected: id => root.mdViewMode = id
                                }

                                Text {
                                    visible: root.externalFilePath !== ""
                                    Layout.fillWidth: true
                                    elide: Text.ElideMiddle
                                    text: root.externalFilePath
                                    font.family: Theme.fontMono
                                    font.pixelSize: 10
                                    color: Theme.textMuted
                                }

                                Item { visible: root.externalFilePath === ""; Layout.fillWidth: true }

                                PillButton {
                                    visible: root.externalFilePath !== ""
                                    text: root.externalFileDirty ? Tr.t("Save") : Tr.t("Saved")
                                    icon: "󰆓"
                                    active: root.externalFileDirty
                                    implicitHeight: 26
                                    minWidth: 78
                                    onClicked: root.saveExternalFile()
                                }

                                PillButton {
                                    visible: root.externalFilePath !== ""
                                    text: Tr.t("Close File")
                                    implicitHeight: 26
                                    minWidth: 84
                                    onClicked: {
                                        root.externalFilePath = ""
                                        root.externalFileText = ""
                                        root.externalFileDirty = false
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                height: 1
                                color: Theme.borderIn(QsWindow.window)
                            }

                            // Compact Markdown formatting toolbar (Bold, Italic, H1, H2, Code, List, Check, Divider)
                            RowLayout {
                                Layout.fillWidth: true
                                visible: root.mdViewMode !== "preview"
                                spacing: 4

                                function wrapSel(prefix: string, suffix: string): void {
                                    const s = noteBodyEdit.selectionStart
                                    const e = noteBodyEdit.selectionEnd
                                    const body = noteBodyEdit.text
                                    const picked = body.slice(s, e)
                                    const rep = `${prefix}${picked}${suffix}`
                                    noteBodyEdit.remove(s, e)
                                    noteBodyEdit.insert(s, rep)
                                    noteBodyEdit.cursorPosition = s + prefix.length + picked.length
                                    noteBodyEdit.forceActiveFocus()
                                }

                                Repeater {
                                    model: [
                                        { lbl: "H1", p: "# ", s: "" },
                                        { lbl: "H2", p: "## ", s: "" },
                                        { lbl: "B",  p: "**", s: "**" },
                                        { lbl: "I",  p: "*", s: "*" },
                                        { lbl: "<>", p: "`", s: "`" },
                                        { lbl: "• ", p: "- ", s: "" },
                                        { lbl: "☐",  p: "- [ ] ", s: "" },
                                        { lbl: "Link", p: "[", s: "](https://)" },
                                        { lbl: "—",  p: "\n---\n", s: "" }
                                    ]
                                    delegate: Rectangle {
                                        required property var modelData
                                        Layout.preferredHeight: 26
                                        Layout.preferredWidth: Math.max(28, fmtTxt.implicitWidth + 12)
                                        radius: 6
                                        color: fmtMouse.containsMouse ? Theme.surfaceHoverIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                                        Text {
                                            id: fmtTxt
                                            anchors.centerIn: parent
                                            text: modelData.lbl
                                            font.family: Theme.fontMono
                                            font.pixelSize: 12
                                            font.weight: modelData.lbl === "B" ? Font.Bold : Font.Medium
                                            color: Theme.text
                                        }
                                        MouseArea {
                                            id: fmtMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: parent.parent.wrapSel(modelData.p, modelData.s)
                                        }
                                    }
                                }
                                Item { Layout.fillWidth: true }
                                Text {
                                    text: `${noteBodyEdit.text.trim() ? noteBodyEdit.text.trim().split(/\s+/).length : 0} words · ${noteBodyEdit.text.length} chars`
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                    color: Theme.textMuted
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 12

                                Timer {
                                    id: noteSaveDebounce
                                    interval: 250
                                    property string pendingKey: ""
                                    property string pendingText: ""
                                    onTriggered: {
                                        if (pendingKey !== "")
                                            NotesService.update(pendingKey, { text: pendingText })
                                    }
                                }

                                Timer {
                                    id: mdPreviewDebounce
                                    interval: 180
                                    onTriggered: mdPreview.markdown = noteBodyEdit.text
                                }

                                Flickable {
                                    visible: root.mdViewMode !== "preview"
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    clip: true
                                    contentWidth: width
                                    contentHeight: Math.max(height, noteBodyEdit.implicitHeight + 20)

                                    TextEdit {
                                        id: noteBodyEdit
                                        width: parent.width
                                        height: Math.max(parent.height, implicitHeight)
                                        wrapMode: TextEdit.Wrap
                                        selectByMouse: true
                                        font.family: root.externalFilePath !== "" ? Theme.fontMono : app.noteFontFamily
                                        font.pixelSize: app.noteFontSize
                                        color: Theme.text
                                        selectionColor: Theme.accent
                                        selectedTextColor: Theme.accentText
                                        text: root.externalFilePath !== ""
                                            ? root.externalFileText
                                            : (app.currentNote ? app.currentNote.text : "")
                                        Keys.onPressed: event => {
                                            if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_S && root.externalFilePath !== "") {
                                                root.saveExternalFile()
                                                event.accepted = true
                                            } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_B) {
                                                const s = selectionStart, e = selectionEnd, sel = text.slice(s, e)
                                                remove(s, e); insert(s, `**${sel}**`); cursorPosition = s + 2 + sel.length
                                                event.accepted = true
                                            } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_I) {
                                                const s = selectionStart, e = selectionEnd, sel = text.slice(s, e)
                                                remove(s, e); insert(s, `*${sel}*`); cursorPosition = s + 1 + sel.length
                                                event.accepted = true
                                            } else if (event.key === Qt.Key_Tab) {
                                                insert(cursorPosition, "  ")
                                                event.accepted = true
                                            }
                                        }
                                        onTextChanged: {
                                            if (root.externalFilePath !== "") {
                                                if (text !== root.externalFileText && activeFocus) {
                                                    root.externalFileText = text
                                                    root.externalFileDirty = true
                                                    mdPreviewDebounce.restart()
                                                }
                                            } else if (app.currentNote && text !== app.currentNote.text && activeFocus) {
                                                noteSaveDebounce.pendingKey = app.currentNote.key
                                                noteSaveDebounce.pendingText = text
                                                noteSaveDebounce.restart()
                                                mdPreviewDebounce.restart()
                                            }
                                        }

                                        Text {
                                            visible: noteBodyEdit.text === ""
                                            text: Tr.t("Write your note or Markdown here…")
                                            font: noteBodyEdit.font
                                            color: Theme.textMuted
                                        }
                                    }
                                }

                                Rectangle {
                                    visible: root.mdViewMode === "split"
                                    Layout.fillHeight: true
                                    width: 1
                                    color: Theme.borderIn(QsWindow.window)
                                }

                                Flickable {
                                    visible: root.mdViewMode !== "edit"
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    clip: true
                                    contentWidth: width
                                    contentHeight: Math.max(height, mdPreview.implicitHeight + 20)

                                    MarkdownView {
                                        id: mdPreview
                                        width: parent.width
                                        fontSize: app.noteFontSize
                                        markdown: root.externalFilePath !== ""
                                            ? root.externalFileText
                                            : (app.currentNote ? app.currentNote.text : "")
                                    }
                                }
                            }
                        }

                        Text {
                            anchors.centerIn: parent
                            visible: app.currentNote === null && root.externalFilePath === ""
                            text: Tr.t("Select or create a note")
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeMedium
                            color: Theme.textMuted
                        }
                    }
                }

                // ── DRAGGABLE SPLITTER HANDLE ───────────────────────────────
                Rectangle {
                    id: splitHandle
                    visible: app.effectiveMode === "split" && app.canSplit
                    Layout.fillHeight: true
                    implicitWidth: 10
                    radius: 5
                    color: splitMouse.containsMouse || splitMouse.pressed
                        ? Qt.alpha(Theme.accent, 0.22)
                        : "transparent"

                    Rectangle {
                        anchors.centerIn: parent
                        width: 3
                        height: 44
                        radius: 1.5
                        color: splitMouse.containsMouse || splitMouse.pressed
                            ? Theme.accent
                            : Theme.borderIn(QsWindow.window)
                    }

                    MouseArea {
                        id: splitMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.SplitHCursor
                        property real startSceneX: 0
                        property real startRatio: 0.45
                        onPressed: mouse => {
                            startSceneX = mapToItem(mainSplit, mouse.x, mouse.y).x
                            startRatio = app.splitRatio
                        }
                        onPositionChanged: mouse => {
                            if (!pressed) return
                            const curX = mapToItem(mainSplit, mouse.x, mouse.y).x
                            const avail = Math.max(300, mainSplit.availableSplitWidth)
                            const next = Math.max(0.24, Math.min(0.76, startRatio + (curX - startSceneX) / avail))
                            SettingsService.set("notesSplitRatio", Math.round(next * 1000) / 1000)
                        }
                    }
                }

                // ── RIGHT: TO-DO BOARD & TASK LIST (Super+K) ────────────────
                ColumnLayout {
                    id: tasksPane
                    visible: app.effectiveMode === "split" || app.effectiveMode === "board" || app.effectiveMode === "list"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 0
                    Layout.minimumWidth: 0
                    spacing: 10

                    // Quick add task bar
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 42
                        clip: true
                        radius: Theme.radiusLarge
                        color: taskQuickInput.activeFocus ? Theme.cardElevatedIn(QsWindow.window) : Theme.cardIn(QsWindow.window)
                        border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: root.width < 1050 ? 10 : 12
                            anchors.rightMargin: 8
                            spacing: root.width < 1050 ? 6 : 8

                            Text {
                                text: "󰄲"
                                font.family: Theme.fontMono
                                font.pixelSize: 16
                                color: Theme.accent
                            }

                            Item {
                                id: taskInputClip
                                Layout.fillWidth: true
                                Layout.minimumWidth: 60
                                implicitHeight: 28
                                clip: true

                                readonly property var info: app.quickTaskInfo
                                readonly property bool isCommitted: info.hasAt && !!info.committed && info.rawToken.length > 0
                                readonly property bool stripAt: isCommitted && info.valid
                                readonly property string prefixText: isCommitted ? app.newTaskDraft.slice(0, info.atIndex) : app.newTaskDraft
                                readonly property string tokenText: isCommitted
                                    ? (stripAt ? info.rawToken : app.newTaskDraft.slice(info.atIndex, info.tokenEnd))
                                    : ""
                                readonly property string suffixText: isCommitted ? app.newTaskDraft.slice(info.tokenEnd) : ""

                                readonly property int curPos: taskQuickInput.cursorPosition
                                readonly property string curPrefix: {
                                    if (!isCommitted) return app.newTaskDraft.slice(0, curPos)
                                    return app.newTaskDraft.slice(0, Math.min(curPos, info.atIndex))
                                }
                                readonly property string curToken: {
                                    if (!isCommitted || curPos <= info.atIndex) return ""
                                    return app.newTaskDraft.slice(stripAt ? info.atIndex + 1 : info.atIndex, Math.min(curPos, info.tokenEnd))
                                }
                                readonly property string curSuffix: {
                                    if (!isCommitted || curPos <= info.tokenEnd) return ""
                                    return app.newTaskDraft.slice(info.tokenEnd, curPos)
                                }

                                TextMetrics {
                                    id: tmPrefix
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeSmall
                                    text: taskInputClip.curPrefix
                                }
                                TextMetrics {
                                    id: tmToken
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeSmall
                                    font.weight: Font.Bold
                                    text: taskInputClip.curToken
                                }
                                TextMetrics {
                                    id: tmSuffix
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeSmall
                                    text: taskInputClip.curSuffix
                                }

                                readonly property real caretX: tmPrefix.advanceWidth + tmToken.advanceWidth + tmSuffix.advanceWidth
                                property real scrollX: 0

                                function updateScroll(): void {
                                    const maxW = Math.max(40, width - 6)
                                    if (caretX - scrollX > maxW)
                                        scrollX = caretX - maxW
                                    else if (caretX - scrollX < 0)
                                        scrollX = Math.max(0, caretX)
                                }

                                onCaretXChanged: updateScroll()
                                onWidthChanged: updateScroll()

                                Text {
                                    id: styledTaskOverlay
                                    x: -taskInputClip.scrollX
                                    anchors.verticalCenter: parent.verticalCenter
                                    textFormat: Text.RichText
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.text
                                    text: {
                                        if (!taskInputClip.isCommitted)
                                            return app.escHtml(app.newTaskDraft)
                                        const tokenColor = taskInputClip.info.valid ? Theme.accent : Theme.red
                                        return app.escHtml(taskInputClip.prefixText)
                                            + `<span style="color:${tokenColor};font-weight:700;">${app.escHtml(taskInputClip.tokenText)}</span>`
                                            + app.escHtml(taskInputClip.suffixText)
                                    }
                                }

                                Rectangle {
                                    id: customCaret
                                    visible: taskQuickInput.activeFocus
                                    x: Math.round(taskInputClip.caretX - taskInputClip.scrollX)
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 1.5
                                    height: 16
                                    color: Theme.text
                                    SequentialAnimation on opacity {
                                        running: customCaret.visible
                                        loops: Animation.Infinite
                                        NumberAnimation { to: 0; duration: 500 }
                                        NumberAnimation { to: 1; duration: 500 }
                                    }
                                    onXChanged: opacity = 1
                                }

                                TextInput {
                                    id: taskQuickInput
                                    anchors.fill: parent
                                    clip: true
                                    verticalAlignment: TextInput.AlignVCenter
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: "transparent"
                                    selectionColor: Qt.alpha(Theme.accent, 0.25)
                                    selectedTextColor: "transparent"
                                    cursorDelegate: Item {}
                                    text: app.newTaskDraft
                                    onTextEdited: app.newTaskDraft = text
                                    onAccepted: addTaskBtn.addNow()

                                    Text {
                                        width: parent.width
                                        elide: Text.ElideRight
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: taskQuickInput.text === ""
                                        text: Tr.t("Add a task (e.g. '@tomorrow', '@" + TasksService.dateFormatHint.toLowerCase() + "')…")
                                        font: taskQuickInput.font
                                        color: Theme.textMuted
                                    }
                                }
                            }

                            Rectangle {
                                visible: app.quickTaskInfo.hasAt && !!app.quickTaskInfo.committed && app.quickTaskInfo.valid
                                implicitWidth: dateHintTxt.implicitWidth + 14
                                implicitHeight: 24
                                radius: 12
                                color: Qt.alpha(Theme.accent, 0.14)

                                Text {
                                    id: dateHintTxt
                                    anchors.centerIn: parent
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    color: Theme.accent
                                    text: TasksService.dueLabel(app.quickTaskInfo.due)
                                }
                            }

                            PillButton {
                                id: addTaskBtn
                                text: Tr.t("Add")
                                icon: "󰐕"
                                active: true
                                function addNow(): void {
                                    const raw = app.newTaskDraft.trim()
                                    if (!raw) return
                                    const split = TasksService.split(raw)
                                    const k = TasksService.add(split.text || raw, split.due, "todo", "")
                                    app.newTaskDraft = ""
                                    root.selectedTaskKey = k
                                }
                                onClicked: addNow()
                            }
                        }
                    }

                    // Kanban 3-lane Board View (switches automatically to compact List when tasksPane < 520px so lanes never squeeze!)
                    RowLayout {
                        visible: app.effectiveMode !== "list" && tasksPane.width >= 520
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 10

                        Repeater {
                            model: TasksService.states

                            Rectangle {
                                id: laneBox
                                required property var modelData
                                readonly property var laneItems: {
                                    const items = TasksService.inState(modelData.id)
                                    if (app.term === "") return items
                                    return items.filter(t =>
                                        (t.text || "").toLowerCase().includes(app.term)
                                        || (t.body || "").toLowerCase().includes(app.term)
                                    )
                                }

                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: Theme.radiusLarge
                                color: Theme.cardIn(QsWindow.window)
                                border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                                border.color: Theme.cardBorderIn(QsWindow.window)

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 12
                                    spacing: 8

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 6

                                        Text {
                                            text: laneBox.modelData.icon
                                            font.family: Theme.fontMono
                                            font.pixelSize: 13
                                            color: Theme.accent
                                        }

                                        Text {
                                            text: Tr.t(laneBox.modelData.label)
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fontSizeSmall
                                            font.weight: Font.DemiBold
                                            color: Theme.text
                                        }

                                        Item { Layout.fillWidth: true }

                                        Text {
                                            text: String(laneBox.laneItems.length)
                                            font.family: Theme.fontMono
                                            font.pixelSize: Theme.fontSizeLabel
                                            color: Theme.textMuted
                                        }
                                    }

                                    ListView {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        clip: true
                                        spacing: 6
                                        model: laneBox.laneItems

                                        delegate: Rectangle {
                                            id: tCard
                                            required property var modelData
                                            readonly property bool sel: root.selectedTaskKey === modelData.key
                                            readonly property bool overdue: TasksService.isOverdue(modelData)

                                            width: ListView.view.width
                                            implicitHeight: tCol.implicitHeight + 16
                                            radius: Theme.radiusMedium
                                            color: sel
                                                ? Qt.alpha(Theme.accent, 0.18)
                                                : (overdue ? Qt.alpha(Theme.red, 0.12) : Theme.surfaceHoverIn(QsWindow.window))

                                            ColumnLayout {
                                                id: tCol
                                                anchors.fill: parent
                                                anchors.margins: 8
                                                spacing: 4

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 6

                                                    Text {
                                                        text: modelData.state === "done" ? "󰄲" : (modelData.state === "doing" ? "󰪡" : "󰄰")
                                                        font.family: Theme.fontMono
                                                        font.pixelSize: 15
                                                        color: modelData.state === "done" ? Theme.accent : Theme.textMuted

                                                        MouseArea {
                                                            anchors.fill: parent
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: TasksService.toggle(tCard.modelData.key)
                                                        }
                                                    }

                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: modelData.text
                                                        wrapMode: Text.WordWrap
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: Theme.fontSizeSmall
                                                        font.strikeout: modelData.state === "done"
                                                        color: modelData.state === "done" ? Theme.textMuted : Theme.text
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 6
                                                    visible: modelData.due !== "" || modelData.reminderEnabled || tCard.sel

                                                    Text {
                                                        visible: modelData.due !== ""
                                                        text: TasksService.dueLabel(modelData.due)
                                                        font.family: Theme.fontFamily
                                                        font.pixelSize: 11
                                                        color: tCard.overdue ? Theme.red : Theme.accent
                                                    }

                                                    // Toggleable Timed Reminder Pill with HH:MM editor
                                                    Rectangle {
                                                        Layout.preferredHeight: 20
                                                        implicitWidth: remTxt.implicitWidth + 10
                                                        radius: 10
                                                        color: modelData.reminderEnabled
                                                            ? Qt.alpha(Theme.accent, 0.22)
                                                            : Qt.alpha(Theme.text, 0.08)
                                                        Text {
                                                            id: remTxt
                                                            anchors.centerIn: parent
                                                            text: modelData.reminderEnabled
                                                                ? `󰂚 ${modelData.reminderTime || "09:00"}`
                                                                : "󰂜 Remind"
                                                            font.family: Theme.fontMono
                                                            font.pixelSize: 10
                                                            color: modelData.reminderEnabled ? Theme.accent : Theme.textMuted
                                                        }
                                                        MouseArea {
                                                            anchors.fill: parent
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: TasksService.setReminder(
                                                                tCard.modelData.key,
                                                                !tCard.modelData.reminderEnabled,
                                                                tCard.modelData.due || TasksService.todayKey,
                                                                tCard.modelData.reminderTime || "09:00"
                                                            )
                                                        }
                                                    }

                                                    Rectangle {
                                                        visible: !!modelData.reminderEnabled
                                                        Layout.preferredHeight: 20
                                                        Layout.preferredWidth: 46
                                                        radius: 6
                                                        color: Theme.cardIn(QsWindow.window)
                                                        border.width: 1
                                                        border.color: Qt.alpha(Theme.accent, 0.35)
                                                        TextInput {
                                                            anchors.fill: parent
                                                            horizontalAlignment: Text.AlignHCenter
                                                            verticalAlignment: TextInput.AlignVCenter
                                                            font.family: Theme.fontMono
                                                            font.pixelSize: 10
                                                            color: Theme.text
                                                            text: tCard.modelData.reminderTime || "09:00"
                                                            maximumLength: 5
                                                            onEditingFinished: {
                                                                const v = text.trim()
                                                                if (/^\d{2}:\d{2}$/.test(v))
                                                                    TasksService.setReminder(tCard.modelData.key, true, tCard.modelData.due || TasksService.todayKey, v)
                                                            }
                                                        }
                                                    }

                                                    Item { Layout.fillWidth: true }

                                                    IconButton {
                                                        visible: modelData.state !== "todo"
                                                        icon: "󰅁"
                                                        iconSize: 11
                                                        implicitWidth: 20
                                                        implicitHeight: 20
                                                        onClicked: TasksService.setState(modelData.key, modelData.state === "done" ? "doing" : "todo")
                                                    }

                                                    IconButton {
                                                        visible: modelData.state !== "done"
                                                        icon: "󰅂"
                                                        iconSize: 11
                                                        implicitWidth: 20
                                                        implicitHeight: 20
                                                        onClicked: TasksService.setState(modelData.key, modelData.state === "todo" ? "doing" : "done")
                                                    }

                                                    IconButton {
                                                        icon: "󰆴"
                                                        iconSize: 11
                                                        implicitWidth: 20
                                                        implicitHeight: 20
                                                        onClicked: {
                                                            if (root.selectedTaskKey === modelData.key)
                                                                root.selectedTaskKey = ""
                                                            TasksService.remove(modelData.key)
                                                        }
                                                    }
                                                }
                                            }

                                            MouseArea {
                                                anchors.fill: parent
                                                z: -1
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.selectedTaskKey = tCard.modelData.key
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Flat / Focused Task List View (used directly in "list" or automatically in split/board when tasksPane < 520px)
                    Rectangle {
                        visible: app.effectiveMode === "list" || tasksPane.width < 520
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: Theme.radiusLarge
                        color: Theme.cardIn(QsWindow.window)
                        border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        ListView {
                            anchors.fill: parent
                            anchors.margins: 12
                            clip: true
                            spacing: 6
                            model: {
                                const all = TasksService.inState("doing")
                                    .concat(TasksService.inState("todo"))
                                    .concat(TasksService.inState("done"))
                                if (app.term === "") return all
                                return all.filter(t => (t.text || "").toLowerCase().includes(app.term))
                            }

                            delegate: Rectangle {
                                required property var modelData
                                width: ListView.view.width
                                height: 42
                                radius: Theme.radiusMedium
                                color: root.selectedTaskKey === modelData.key ? Qt.alpha(Theme.accent, 0.18) : Theme.surfaceHoverIn(QsWindow.window)

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 10
                                    spacing: 10

                                    Text {
                                        text: modelData.state === "done" ? "󰄲" : (modelData.state === "doing" ? "󰪡" : "󰄰")
                                        font.family: Theme.fontMono
                                        font.pixelSize: 16
                                        color: modelData.state === "done" ? Theme.accent : Theme.textMuted
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: TasksService.toggle(modelData.key)
                                        }
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: modelData.text
                                        elide: Text.ElideRight
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontSizeSmall
                                        font.strikeout: modelData.state === "done"
                                        color: modelData.state === "done" ? Theme.textMuted : Theme.text
                                    }

                                    Text {
                                        visible: modelData.due !== ""
                                        text: TasksService.dueLabel(modelData.due)
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontSizeLabel
                                        color: TasksService.isOverdue(modelData) ? Theme.red : Theme.accent
                                    }

                                    PillButton {
                                        text: Tr.t(TasksService.stateEntry(modelData.state).label)
                                        implicitHeight: 24
                                        onClicked: TasksService.setState(modelData.key, modelData.state === "todo" ? "doing" : (modelData.state === "doing" ? "done" : "todo"))
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    z: -1
                                    onClicked: root.selectedTaskKey = modelData.key
                                }
                            }
                        }
                    }

                    // Selected Task Details Bar
                    Rectangle {
                        visible: app.currentTask !== null
                        Layout.fillWidth: true
                        implicitHeight: taskEditCol.implicitHeight + 20
                        radius: Theme.radiusLarge
                        color: Theme.cardIn(QsWindow.window)
                        border.width: Theme.styleIn(QsWindow.window) !== "classic" ? 1 : 0
                        border.color: Theme.cardBorderIn(QsWindow.window)

                        ColumnLayout {
                            id: taskEditCol
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 8

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                Text {
                                    text: Tr.t("SELECTED TASK")
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeLabel
                                    font.weight: Font.DemiBold
                                    color: Theme.accent
                                }

                                TextInput {
                                    Layout.fillWidth: true
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontSizeMedium
                                    font.weight: Font.DemiBold
                                    color: Theme.text
                                    text: app.currentTask ? app.currentTask.text : ""
                                    onTextEdited: if (app.currentTask) TasksService.update(app.currentTask.key, { text: text })
                                }

                                SegmentedControl {
                                    options: [
                                        { id: "none", label: Tr.t("Clear Date") },
                                        { id: TasksService.todayKey, label: Tr.t("Today") },
                                        { id: TasksService.shifted(1), label: Tr.t("Tomorrow") }
                                    ]
                                    current: app.currentTask ? (app.currentTask.due || "none") : "none"
                                    onSelected: id => { if (app.currentTask) TasksService.setDue(app.currentTask.key, id === "none" ? "" : id) }
                                }

                                IconButton {
                                    icon: "󰅖"
                                    iconSize: 13
                                    implicitWidth: 24
                                    implicitHeight: 24
                                    onClicked: root.selectedTaskKey = ""
                                }
                            }

                            TextInput {
                                Layout.fillWidth: true
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.textMuted
                                text: app.currentTask ? (app.currentTask.body || "") : ""
                                onTextEdited: if (app.currentTask) TasksService.update(app.currentTask.key, { body: text })

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: parent.text === ""
                                    text: Tr.t("Add notes or details for this task…")
                                    font: parent.font
                                    color: Theme.textMuted
                                    opacity: 0.65
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
