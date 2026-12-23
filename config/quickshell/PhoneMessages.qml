import QtQuick

// The phone's messages: the conversations, then the opened one with its answer field.
Item {
    id: root
    property var conversation: null     // { id, name, numbers }
    readonly property var thread: Phone.topics.thread?.id === conversation?.id ? Phone.topics.thread : null

    function open(target: var): void {
        root.conversation = target;
        Phone.run("messages.open", target.id ?? null);
        if ((target.unread ?? 0) > 0) Phone.run("messages.read", target.id);
        field.input.forceActiveFocus();
    }
    // Writes to a number, in its conversation when there is one.
    function write(name: string, number: string): void {
        const known = (Phone.topics.conversations ?? []).find(c => c.numbers.length === 1 && Phone.sameNumber(c.numbers[0], number));
        root.open(known ?? { name: name, numbers: [number] });
    }

    Component.onDestruction: Phone.run("messages.open", null)

    ListView {
        anchors.fill: parent
        visible: root.conversation === null
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: Phone.topics.conversations ?? []
        delegate: PhoneEntry {
            required property var modelData
            width: ListView.view.width
            source: modelData.image ?? ""
            title: modelData.name
            subtitle: (modelData.mine ? I18n.t("MSG_YOU_X", [modelData.text]) : modelData.text) || I18n.t("MSG_IMAGE")
            trailing: Phone.when(modelData.time)
            badge: modelData.unread
            strong: modelData.unread > 0
            onClicked: root.open(modelData)
        }
    }

    Item {
        anchors.fill: parent
        visible: root.conversation !== null

        BarItem {
            id: back
            icon: "󰁍"
            onClicked: { root.conversation = null; Phone.run("messages.open", null); }
        }
        Text {
            anchors { left: back.right; right: parent.right; leftMargin: 8; verticalCenter: back.verticalCenter }
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: root.conversation?.name ?? ""
            color: Theme.fg
            font.family: Theme.font
            font.pixelSize: Theme.fontSize + 1
            font.weight: Font.DemiBold
        }

        // Newest at the bottom, so the view starts there.
        ListView {
            anchors { left: parent.left; right: parent.right; top: back.bottom; bottom: field.top; topMargin: 6; bottomMargin: 8 }
            clip: true
            spacing: 6
            verticalLayoutDirection: ListView.BottomToTop
            boundsBehavior: Flickable.StopAtBounds
            model: (root.thread?.messages ?? []).slice().reverse()
            delegate: Item {
                id: message
                required property var modelData
                width: ListView.view.width
                height: bubble.height + (time.visible ? time.height + 2 : 0)

                Rectangle {
                    id: bubble
                    anchors.right: message.modelData.mine ? parent.right : undefined
                    width: Math.min(message.width * 0.8, Math.max(body.implicitWidth, pictures.visible ? 200 : 0) + 24)
                    height: content.height + 16
                    radius: Theme.radius
                    color: message.modelData.mine ? Theme.accentSoft : Theme.surface

                    Column {
                        id: content
                        x: 12
                        y: 8
                        width: parent.width - 24
                        spacing: 6
                        Column {
                            id: pictures
                            visible: message.modelData.images.length > 0
                            width: parent.width
                            Repeater {
                                model: message.modelData.images.filter(i => i)
                                Image {
                                    required property string modelData
                                    width: parent.width
                                    source: "file://" + modelData
                                    sourceSize.width: 500
                                    fillMode: Image.PreserveAspectFit
                                    asynchronous: true
                                }
                            }
                        }
                        TextEdit {
                            id: body
                            visible: text !== ""
                            width: message.width * 0.8 - 24
                            readOnly: true
                            selectByMouse: true
                            textFormat: TextEdit.PlainText
                            wrapMode: TextEdit.Wrap
                            text: message.modelData.text
                            color: Theme.fg
                            selectionColor: Theme.accent
                            font.family: Theme.font
                            font.pixelSize: Theme.fontSize
                        }
                    }
                }
                Text {
                    id: time
                    anchors.top: bubble.bottom
                    anchors.topMargin: 2
                    anchors.right: message.modelData.mine ? parent.right : undefined
                    leftPadding: 8
                    rightPadding: 8
                    text: message.modelData.failed ? I18n.t("MSG_NOT_SENT") : Phone.when(message.modelData.time)
                    color: message.modelData.failed ? Theme.bad : Theme.fgDim
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize - 4
                }
            }
        }

        CcField {
            id: field
            property bool sending: false
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            enabled: !sending
            opacity: sending ? 0.5 : 1
            placeholder: sending ? I18n.t("MSG_SENDING") : I18n.t("MSG_WRITE")
            onAccepted: message => {
                if (message.trim() === "") return;
                sending = true;
                Phone.run("messages.send", { thread: root.conversation.id ?? null, to: root.conversation.numbers, text: message }, reason => {
                    field.sending = false;
                    if (reason === "") field.text = "";     // kept when it failed
                });
            }
            Connections {
                target: Phone
                function onOnlineChanged() { field.sending = false; }
            }
        }
    }
}
