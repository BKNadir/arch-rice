import QtQuick
import QtQuick.Controls.Basic
import Quickshell
import Quickshell.Io

// Preview beside the files: what the selected one holds, without opening it. bin/qs-peek reads it.
Rectangle {
    id: root

    property var entry: null            // from qs-files; null when not exactly one file is selected
    property bool on: true
    signal openAsked(var entry)
    signal extractAsked(var entry)
    signal closeAsked()

    readonly property string uri: entry ? entry.target || entry.uri : ""      // in the trash, the real place
    property int page: 1
    property var res: null
    readonly property string kind: res?.kind ?? "none"
    readonly property string picture: kind === "image" && res?.image ? "file://" + res.image.split("/").map(encodeURIComponent).join("/") : ""

    radius: Theme.radius
    color: Theme.surface
    border.width: 1
    border.color: Theme.border
    clip: true

    // A file that changed is read again
    readonly property string key: on && entry ? uri + "|" + entry.mtime + "|" + entry.size : ""
    onKeyChanged: {
        player.running = false;
        res = null;
        page = 1;
        wait.restart();
    }
    function look(): void { if (key !== "") reader.run([Quickshell.env("HOME") + "/.local/bin/qs-peek", uri, String(page)]); }
    function turn(by: int): void { page = Math.max(1, Math.min(res?.pages ?? 1, page + by)); look(); }
    Timer { id: wait; interval: 120; onTriggered: root.look() }      // the arrows may be held
    Cmd {
        id: reader
        onDone: out => {
            let r = null;
            try { r = JSON.parse(out); } catch (e) { return; }
            if (r.uri === root.uri && r.asked === root.page) root.res = r;
        }
    }
    Process {
        id: player
        command: ["ffplay", "-nodisp", "-autoexit", "-loglevel", "quiet", "-protocol_whitelist", "file", "file:" + decodeURIComponent(root.uri.replace(/^file:\/\//, ""))]
    }

    component Dim: Text {
        color: Theme.fgDim
        font.family: Theme.font
        font.pixelSize: Theme.fontSize - 2
        wrapMode: Text.Wrap
    }

    Text {
        id: title
        x: 12
        height: 38
        verticalAlignment: Text.AlignVCenter
        text: I18n.t("PREVIEW")
        color: Theme.fgDim
        font.family: Theme.font
        font.pixelSize: Theme.fontSize - 1
        font.weight: Font.DemiBold
    }
    MouseArea {
        id: closer
        anchors.right: parent.right
        anchors.rightMargin: 6
        anchors.verticalCenter: title.verticalCenter
        width: 28; height: 28
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.closeAsked()
        Rectangle { anchors.fill: parent; radius: 14; color: closer.containsMouse ? Theme.surfaceHi : "transparent" }
        Text { anchors.centerIn: parent; text: "󰅖"; color: Theme.fgDim; font.family: Theme.iconFont; font.pixelSize: 13 }
    }

    Dim {
        anchors.centerIn: parent
        width: parent.width - 40
        horizontalAlignment: Text.AlignHCenter
        visible: !root.entry
        text: I18n.t("PREVIEW_HINT")
    }

    // ---- What it holds
    Item {
        id: box
        anchors.top: title.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: about.top
        anchors.margins: 10
        anchors.topMargin: 0
        visible: root.entry !== null

        Column {
            anchors.centerIn: parent
            width: parent.width - 20
            spacing: 10
            visible: root.kind === "none"
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: FileInfo.iconFor(root.entry)
                color: FileInfo.colorFor(root.entry)
                font.family: Theme.iconFont
                font.pixelSize: 72
            }
            Dim {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: root.reading ? I18n.t("LOADING")
                    : !root.res ? ""
                    : root.res.items !== undefined ? root.res.items + " " + I18n.t(root.res.items === 1 ? "ITEM_LOWER" : "ITEMS_LOWER")
                    : root.res?.locked ? I18n.t("ARCHIVE_LOCKED")
                    : root.res.play || (root.entry?.size ?? 0) === 0 ? "" : I18n.t("NO_PREVIEW")
            }
        }

        Image {
            id: still
            anchors.fill: parent
            anchors.bottomMargin: pager.visible ? pager.height + 6 : 0
            visible: root.picture !== "" && !root.res?.animated
            source: visible ? root.picture : ""
            sourceSize.width: Math.round(width * Screen.devicePixelRatio)
            asynchronous: true
            autoTransform: true
            cache: false
            fillMode: implicitWidth <= width && implicitHeight <= height ? Image.Pad : Image.PreserveAspectFit
        }
        AnimatedImage {
            anchors.fill: parent
            visible: root.picture !== "" && root.res?.animated === true
            source: visible ? root.picture : ""
            playing: visible && root.on
            cache: false
            fillMode: implicitWidth <= width && implicitHeight <= height ? Image.Pad : Image.PreserveAspectFit
        }
        Row {
            id: pager
            anchors.bottom: parent.bottom
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 10
            visible: root.kind === "image" && (root.res?.pages ?? 1) > 1
            CcButton { icon: "󰅁"; enabled: root.page > 1; onClicked: root.turn(-1) }
            Text { anchors.verticalCenter: parent.verticalCenter; text: root.page + " / " + (root.res?.pages ?? 1); color: Theme.fg; font.family: Theme.font; font.pixelSize: Theme.fontSize - 1 }
            CcButton { icon: "󰅂"; enabled: root.page < (root.res?.pages ?? 1); onClicked: root.turn(1) }
        }

        Rectangle {
            anchors.fill: parent
            visible: root.kind === "text" || root.kind === "list"
            radius: 8
            color: Qt.rgba(0, 0, 0, 0.18)
            Flickable {
                anchors.fill: parent
                anchors.margins: 8
                visible: root.kind === "text"
                clip: true
                contentHeight: words.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {}
                Text {
                    id: words
                    width: parent.width
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    text: root.kind === "text" ? (root.res?.text ?? "") + (root.res?.more ? "\n…" : "") : ""
                    color: Theme.fg
                    font.family: root.res?.mono ? Theme.iconFont : Theme.font
                    font.pixelSize: Theme.fontSize - (root.res?.mono ? 3 : 2)
                }
            }
            ListView {
                anchors.fill: parent
                anchors.margins: 6
                visible: root.kind === "list"
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {}
                model: root.kind === "list" ? root.res?.entries ?? [] : []
                delegate: Item {
                    id: line
                    required property var modelData
                    readonly property var file: ({ name: modelData.name, isDir: modelData.dir, mime: "" })
                    width: ListView.view.width
                    height: 24
                    Text { id: mark; width: 22; anchors.verticalCenter: parent.verticalCenter; text: FileInfo.iconFor(line.file); color: FileInfo.colorFor(line.file); font.family: Theme.iconFont; font.pixelSize: 13 }
                    Text {
                        anchors.left: mark.right
                        anchors.right: weight.left
                        anchors.rightMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: line.modelData.name
                        elide: Text.ElideMiddle
                        color: Theme.fg
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize - 2
                    }
                    Text { id: weight; anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; text: line.modelData.dir ? "" : FileInfo.humanSize(line.modelData.size); color: Theme.fgDim; font.family: Theme.font; font.pixelSize: Theme.fontSize - 3 }
                }
            }
        }
    }
    readonly property bool reading: slow.late && !res
    Timer { id: slow; property bool late: false; interval: 400; running: root.key !== "" && !root.res; onRunningChanged: late = false; onTriggered: late = true }

    // ---- What it is
    Column {
        id: about
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 12
        spacing: 6
        visible: root.entry !== null
        Text {
            width: parent.width
            textFormat: Text.PlainText
            text: root.entry?.displayName || root.entry?.name || ""
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            color: Theme.fg
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
            font.weight: Font.DemiBold
        }
        Dim {
            width: parent.width
            visible: text !== ""
            textFormat: Text.PlainText
            maximumLineCount: 4
            elide: Text.ElideRight
            text: (root.res?.facts ?? []).concat(root.kind === "list" ? [root.res?.count + (root.res?.more && root.res?.count > 500 ? "+ " : " ") + I18n.t(root.res?.count === 1 ? "ITEM_LOWER" : "ITEMS_LOWER")] : [],
                                                 root.kind === "list" && root.res?.locked ? [I18n.t("ARCHIVE_LOCKED")] : []).join(" · ")
        }
        Dim {
            width: parent.width
            text: (root.entry?.isDir ? "" : FileInfo.humanSize(root.entry?.size ?? 0) + " · ") + FileInfo.formatDate(root.entry?.mtime ?? 0)
        }
        Flow {
            width: parent.width
            topPadding: 4
            spacing: 6
            CcButton { icon: "󰏌"; text: I18n.t("OPEN_BTN"); visible: !FileInfo.isArchive(root.entry); onClicked: root.openAsked(root.entry) }
            CcButton { icon: "󰛫"; text: I18n.t("EXTRACT_HERE"); primary: true; visible: root.res?.archive === true && FileInfo.isArchive(root.entry); onClicked: root.extractAsked(root.entry) }
            CcButton { icon: player.running ? "󰓛" : "󰐊"; text: I18n.t(player.running ? "STOP" : "LISTEN"); visible: root.res?.play === true && root.uri.startsWith("file://"); onClicked: player.running = !player.running }
        }
    }
}
