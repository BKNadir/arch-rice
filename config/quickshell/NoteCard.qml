import QtQuick
import Quickshell
import Quickshell.Widgets

// One notification: on the screen, or behind the bell.
MouseArea {
    id: root
    required property var note
    property bool flat: false          // in the menu, which is made of glass already
    property int count: 1              // how many this one stands for
    property bool whole: false         // the text entirely
    readonly property bool cut: body.truncated || whole && body.lineCount > 3
    readonly property bool answering: Notes.replying === note
    readonly property bool critical: note?.critical ?? false
    readonly property var n: note?.n ?? null
    signal closeAsked()
    signal unfold()

    implicitHeight: Math.max(picture.height, texts.implicitHeight) + 28
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: {
        if (count > 1) unfold();
        else if (!note?.main && cut && !whole) whole = true;
        else Notes.press(note);
    }

    Glass {
        visible: !root.flat
        anchors.fill: parent
        radius: Theme.radiusLg - 4
        strong: true
        border.color: root.critical ? Theme.bad : root.containsMouse ? Theme.borderHi : Theme.border
    }
    Rectangle {
        visible: root.flat
        anchors.fill: parent
        radius: Theme.radius
        color: root.containsMouse ? Theme.surfaceHi : Theme.surface
        border.width: root.critical ? 1 : 0
        border.color: Theme.bad
        Behavior on color { ColorAnimation { duration: Theme.fast } }
    }

    // The picture of who writes, with the icon of the application in its corner; otherwise the icon alone
    Item {
        id: picture
        x: 14; y: 14
        width: 48; height: 48
        readonly property string photo: root.note?.photo ?? ""
        readonly property var icons: root.note?.icons ?? []
        property int tried: 0
        onIconsChanged: tried = 0
        readonly property string icon: icons[tried] ?? ""
        function another(status: int): void { if (status === Image.Error && tried < icons.length) Qt.callLater(() => { tried++; }); }
        readonly property bool shown: photo !== "" && face.status !== Image.Error
        ClippingRectangle {
            anchors.fill: parent
            radius: 14
            color: Theme.surface
            Image {
                id: face
                anchors.fill: parent
                visible: picture.shown
                source: picture.photo
                sourceSize { width: 96; height: 96 }
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
            }
            IconImage {
                anchors.centerIn: parent
                visible: !picture.shown && picture.icon !== ""
                implicitSize: 34
                source: visible ? picture.icon : ""
                onStatusChanged: picture.another(status)
            }
            Text {
                anchors.centerIn: parent
                visible: !picture.shown && picture.icon === ""
                text: root.critical ? "󰀦" : "󰂚"
                color: root.critical ? Theme.bad : Theme.accent
                font.family: Theme.iconFont
                font.pixelSize: 24
            }
        }
        IconImage {
            visible: picture.shown && picture.icon !== ""
            anchors { right: parent.right; bottom: parent.bottom; margins: -5 }
            implicitSize: 20
            source: visible ? picture.icon : ""
            onStatusChanged: picture.another(status)
        }
    }

    Column {
        id: texts
        anchors { left: picture.right; right: parent.right; leftMargin: 14; rightMargin: 14 }
        y: 14
        spacing: 3

        Item {
            width: parent.width
            height: 18
            Text {
                id: appName
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, parent.width - time.width - 60)
                elide: Text.ElideRight
                text: root.note?.app ?? ""
                textFormat: Text.PlainText
                color: Theme.fgDim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 2
            }
            Rectangle {
                visible: root.count > 1
                anchors { left: appName.right; leftMargin: 7; verticalCenter: parent.verticalCenter }
                width: Math.max(18, number.implicitWidth + 10); height: 18; radius: 9
                color: Theme.accent
                Text {
                    id: number
                    anchors.centerIn: parent
                    text: root.count
                    color: Theme.accentInk
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize - 3
                    font.weight: Font.Bold
                }
            }
            Text {
                id: time
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                opacity: cross.visible ? 0 : 1
                text: root.note ? Notes.when(root.note.time) : ""
                color: Theme.fgDim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 2
            }
            MouseArea {
                id: cross
                anchors { right: parent.right; rightMargin: -5; verticalCenter: parent.verticalCenter }
                width: 26; height: 26
                visible: root.containsMouse || containsMouse || Theme.touch
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.closeAsked()
                Rectangle { anchors.fill: parent; radius: 13; color: cross.containsMouse ? Theme.bad : Theme.surfaceHi }
                Text {
                    anchors.centerIn: parent
                    text: "󰅖"
                    color: cross.containsMouse ? Theme.accentInk : Theme.fg
                    font.family: Theme.iconFont
                    font.pixelSize: 13
                }
            }
        }
        Text {
            width: parent.width
            visible: text !== ""
            elide: Text.ElideRight
            wrapMode: Text.Wrap
            maximumLineCount: root.whole ? 6 : 1
            text: root.n?.summary ?? ""
            textFormat: Text.PlainText
            color: Theme.fg
            font.family: Theme.font
            font.pixelSize: Theme.fontSize + 1
            font.weight: Font.DemiBold
        }
        Text {
            id: body
            width: parent.width
            visible: text !== ""
            text: root.n?.body ?? ""
            textFormat: Text.StyledText
            wrapMode: Text.Wrap
            maximumLineCount: root.whole ? 30 : 3
            elide: Text.ElideRight
            color: Theme.fg
            opacity: 0.85
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
        }

        Flow {
            width: parent.width
            topPadding: 6
            spacing: 6
            visible: root.count === 1 && (root.cut || (root.n?.hasInlineReply ?? false) || (root.note?.others.length ?? 0) > 0)
            CcButton {
                visible: root.n?.hasInlineReply ?? false
                height: 28
                text: I18n.t("REPLY")
                primary: root.answering
                onClicked: Notes.replying = root.answering ? null : root.note
            }
            Repeater {
                model: root.note?.others ?? []
                CcButton {
                    required property var modelData
                    height: 28
                    text: modelData.text
                    onClicked: modelData.invoke()
                }
            }
            // The rest of a long text, when a click on the card does something else
            CcButton {
                visible: root.cut
                height: 28
                icon: root.whole ? "󰅃" : "󰅀"
                onClicked: root.whole = !root.whole
            }
        }
        CcField {
            visible: root.answering
            width: parent.width
            placeholder: I18n.t("REPLY")
            onVisibleChanged: if (visible) input.forceActiveFocus()
            Keys.onEscapePressed: Notes.replying = null
            onAccepted: answer => {
                if (answer.trim() === "") return;
                const n = root.n;
                Notes.replying = null;
                n.sendInlineReply(answer);
            }
        }
    }
}
