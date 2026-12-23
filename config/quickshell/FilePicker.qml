import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

// Quick file picker, opened by ShellState.askFiles(title, button, onPick).
// It starts on the newest files, the usual folders are one click away, and typing filters.
// Click selects, double click takes the file at once, Enter confirms, Escape cancels.
PanelWindow {
    id: win

    readonly property bool open: ShellState.filePick !== null
    readonly property string helper: Quickshell.env("HOME") + "/.local/bin/qs-files"
    // Kept while the window fades out
    property string title: ""
    property string button: ""

    property var places: []
    property string uri: ""            // shown folder; "" = newest files
    property string parentUri: ""
    property var entries: []
    property var known: ({})           // every entry seen, by uri
    // Kept from one folder to the next
    readonly property var selected: list.selected.map(uri => known[uri]).filter(e => e)
    property string problem: ""
    readonly property real selectedSize: selected.reduce((sum, e) => sum + e.size, 0)
    readonly property var shown: {
        const q = filter.text.trim().toLowerCase();
        return q === "" ? entries : entries.filter(e => e.displayName.toLowerCase().includes(q));
    }
    onShownChanged: list.cursor = shown.length > 0 ? 0 : -1

    visible: open || backdrop.opacity > 0.01
    screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "qs-file-picker"

    onOpenChanged: {
        if (!open) return;
        title = ShellState.filePick.title;
        button = ShellState.filePick.button;
        known = {};
        list.selected = [];
        placesCmd.run([helper, "places"]);
        go("");
        focusTimer.restart();
    }
    Timer { id: focusTimer; interval: 60; onTriggered: filter.input.forceActiveFocus() }

    function go(target: string): void {
        uri = target;
        filter.text = "";
        entries = [];
        problem = "";
        parentUri = "";
        listCmd.run(target === "" ? [helper, "recent"] : [helper, "list", target]);
    }
    function finish(files: var): void {
        const pick = ShellState.filePick;
        if (!pick || files.length === 0) return;
        ShellState.filePick = null;
        pick.onPick(files.map(e => decodeURIComponent(e.uri.slice("file://".length))));
    }
    function cancel(): void { ShellState.filePick = null; }

    Cmd {
        id: placesCmd
        onDone: out => {
            try {
                const found = JSON.parse(out);
                // Only real folders of this computer: the receiver of the files needs a path
                win.places = [...found.places.filter(p => p.id !== "trash" && p.id !== "root"),
                              ...found.mounts.map(m => ({ id: "mount", label: m.label, uri: m.uri }))]
                             .filter(p => p.uri.startsWith("file://"));
            } catch (e) { win.places = []; }
        }
    }
    Cmd {
        id: listCmd
        onDone: out => {
            let found;
            try { found = JSON.parse(out); } catch (e) { return; }   // stopped by a newer request
            if (!found.ok) { win.problem = I18n.t(found.error ?? "ERR_FOLDER_OPEN"); return; }
            win.parentUri = found.parent ?? "";
            const seen = Object.assign({}, win.known);
            for (const e of found.entries) seen[e.uri] = e;
            win.known = seen;
            win.entries = found.entries;
        }
    }

    Rectangle {
        id: backdrop
        anchors.fill: parent
        color: "#000000"
        opacity: win.open ? 0.45 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.med } }
        MouseArea { anchors.fill: parent; enabled: win.open; onClicked: win.cancel() }
    }

    Glass {
        id: card
        strong: true
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 720)
        height: Math.min(parent.height - 80, 620)
        opacity: win.open ? 1 : 0
        scale: win.open ? 1 : 0.96
        Behavior on opacity { NumberAnimation { duration: Theme.med; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: Theme.med; easing.type: Easing.OutCubic } }
        LayoutMirroring.enabled: I18n.rtl
        LayoutMirroring.childrenInherit: true

        MouseArea { anchors.fill: parent }   // a click in the card must not close it

        Keys.onPressed: event => {
            event.accepted = true;
            const e = win.shown[list.cursor];
            if (event.key === Qt.Key_Escape) win.cancel();
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                if (e?.isDir) win.go(e.uri);
                else if (win.selected.length > 0) win.finish(win.selected);
                else if (e) win.finish([e]);
            } else event.accepted = list.key(event.key, event.modifiers);
        }

        Text {
            id: heading
            anchors.left: parent.left
            anchors.right: filter.left
            anchors.leftMargin: 22
            anchors.rightMargin: 12
            anchors.verticalCenter: filter.verticalCenter
            horizontalAlignment: Text.AlignLeft
            elide: Text.ElideRight
            text: win.title
            color: Theme.fg
            font.family: Theme.font
            font.pixelSize: Theme.fontSize + 4
            font.weight: Font.DemiBold
        }
        CcField {
            id: filter
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 16
            width: 240
            placeholder: I18n.t("FILTER_PLACEHOLDER")
        }

        // Shortcuts: newest files, then the usual folders
        Flow {
            id: chips
            anchors.top: filter.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: 12
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            spacing: 6
            Repeater {
                model: [{ id: "recent", label: "RECENT_FILES", uri: "" }, ...win.places]
                delegate: MouseArea {
                    id: chip
                    required property var modelData
                    readonly property bool current: win.uri === modelData.uri
                    width: chipText.implicitWidth + 24
                    height: Theme.touch ? 38 : 30
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: win.go(modelData.uri)
                    Rectangle {
                        anchors.fill: parent
                        radius: height / 2
                        color: chip.current ? Theme.accentSoft : chip.containsMouse ? Theme.surfaceHi : Theme.surface
                        border.width: 1
                        border.color: chip.current ? Theme.accentLine : Theme.border
                        Behavior on color { ColorAnimation { duration: Theme.fast } }
                    }
                    Text {
                        id: chipText
                        anchors.centerIn: parent
                        text: I18n.t(chip.modelData.label)
                        color: chip.current ? Theme.accent : Theme.fg
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize - 2
                    }
                }
            }
        }

        // Where we are, inside a folder; a click goes up
        MouseArea {
            id: up
            visible: win.uri !== "" && win.parentUri !== ""
            anchors.top: chips.bottom
            anchors.topMargin: visible ? 8 : 0
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            height: visible ? 30 : 0
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: win.go(win.parentUri)
            Text {
                anchors.fill: parent
                anchors.leftMargin: 8
                verticalAlignment: Text.AlignVCenter
                horizontalAlignment: Text.AlignLeft
                elide: Text.ElideMiddle
                text: "󰁞  " + (win.uri.startsWith("file://") ? decodeURIComponent(win.uri.slice(7)) : win.uri)
                color: up.containsMouse ? Theme.accent : Theme.fgDim
                font.family: Theme.iconFont
                font.pixelSize: Theme.fontSize - 2
            }
        }

        SelectableList {
            id: list
            anchors.top: up.bottom
            anchors.bottom: footer.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: 8
            anchors.bottomMargin: 8
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            items: win.shown
            toggles: true
            selectable: e => !e.isDir
            rowHeight: Theme.touch ? 54 : 46
            touch: Theme.touch
            selectedColor: Theme.accentSoft
            hoverColor: Theme.surfaceHi
            lineColor: Theme.accentLine
            onTouched: filter.input.forceActiveFocus()
            onOpened: e => e.isDir ? win.go(e.uri) : win.finish([...win.selected.filter(s => s.uri !== e.uri), e])
            row: Item {
                Item {
                    id: look
                    anchors.left: parent.left
                    anchors.leftMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    width: 36
                    height: 36
                    Text {
                        anchors.centerIn: parent
                        visible: thumb.status !== Image.Ready
                        text: FileInfo.iconFor(modelData)
                        color: FileInfo.colorFor(modelData)
                        font.family: Theme.iconFont
                        font.pixelSize: 20
                    }
                    Image {
                        id: thumb
                        anchors.fill: parent
                        asynchronous: true
                        fillMode: Image.PreserveAspectCrop
                        sourceSize.width: 72
                        source: modelData.mime.startsWith("image/") && modelData.size < 40e6 ? modelData.uri : ""
                    }
                }
                Column {
                    anchors.left: look.right
                    anchors.right: mark.left
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignLeft
                        elide: Text.ElideMiddle
                        text: modelData.displayName
                        color: Theme.fg
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize - 1
                    }
                    Text {
                        visible: !modelData.isDir
                        width: parent.width
                        horizontalAlignment: Text.AlignLeft
                        elide: Text.ElideRight
                        text: FileInfo.humanSize(modelData.size) + "  ·  " + FileInfo.formatDate(modelData.mtime)
                        color: Theme.fgDim
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize - 3
                    }
                }
                Text {
                    id: mark
                    anchors.right: parent.right
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    width: 20
                    text: modelData.isDir ? (I18n.rtl ? "󰅁" : "󰅂") : chosen ? "󰗠" : ""
                    color: chosen ? Theme.accent : Theme.fgDim
                    font.family: Theme.iconFont
                    font.pixelSize: 18
                }
            }
        }
        Text {
            anchors.centerIn: list
            width: list.width - 40
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            visible: win.problem !== "" || (!listCmd.busy && win.entries.length === 0)
            text: win.problem !== "" ? win.problem : I18n.t("FOLDER_EMPTY")
            color: win.problem !== "" ? Theme.bad : Theme.fgDim
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
        }

        Item {
            id: footer
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 16
            height: actions.height
            Text {
                anchors.left: parent.left
                anchors.right: actions.left
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignLeft
                elide: Text.ElideRight
                text: win.selected.length === 0 ? I18n.t("NO_FILE_SELECTED")
                    : win.selected.length + " " + I18n.t("SELECTED_LOWER") + "  ·  " + FileInfo.humanSize(win.selectedSize)
                color: Theme.fgDim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 1
            }
            Row {
                id: actions
                anchors.right: parent.right
                spacing: 8
                CcButton { text: I18n.t("CANCEL"); onClicked: win.cancel() }
                CcButton {
                    primary: true
                    enabled: win.selected.length > 0
                    text: win.button
                    onClicked: win.finish(win.selected)
                }
            }
        }
    }
}
