import QtQuick

// The phone's notifications, with their buttons and answer fields.
Item {
    id: root
    readonly property var items: Phone.topics.notifications ?? []

    ListView {
        anchors { left: parent.left; right: parent.right; top: parent.top; bottom: clear.top; bottomMargin: 6 }
        clip: true
        spacing: 8
        boundsBehavior: Flickable.StopAtBounds
        model: root.items
        delegate: Rectangle {
            id: card
            required property var modelData
            property var replying: null     // the action being answered
            width: ListView.view.width
            height: column.height + 20
            radius: Theme.radius
            color: Theme.surface

            Column {
                id: column
                x: 12
                y: 10
                width: parent.width - 24
                spacing: 6

                Row {
                    width: parent.width
                    spacing: 10
                    PhonePicture { id: icon; source: card.modelData.image ?? ""; icon: "󰂚"; corner: 9 }
                    Column {
                        width: parent.width - icon.width - close.width - 20
                        Text {
                            width: parent.width
                            elide: Text.ElideRight
                            text: card.modelData.app + " · " + Phone.when(card.modelData.time)
                            color: Theme.fgDim
                            font.family: Theme.font
                            font.pixelSize: Theme.fontSize - 3
                        }
                        Text {
                            width: parent.width
                            visible: text !== ""
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                            text: card.modelData.title ?? ""
                            color: Theme.fg
                            font.family: Theme.font
                            font.pixelSize: Theme.fontSize
                            font.weight: Font.DemiBold
                        }
                    }
                    BarItem {
                        id: close
                        icon: "󰅖"
                        onClicked: Phone.run("notifications.dismiss", card.modelData.key)
                    }
                }
                Text {
                    width: parent.width
                    visible: text !== ""
                    wrapMode: Text.Wrap
                    maximumLineCount: 5
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    text: card.modelData.text ?? ""
                    color: Theme.fg
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize - 1
                }
                Flow {
                    width: parent.width
                    visible: card.modelData.actions.length > 0
                    spacing: 4
                    Repeater {
                        model: card.modelData.actions
                        CcButton {
                            id: button
                            required property var modelData
                            text: modelData.name
                            primary: card.replying?.index === modelData.index
                            onClicked: {
                                if (modelData.reply) { card.replying = primary ? null : modelData; return; }
                                if (busy) return;
                                busy = true;
                                Phone.run("notifications.act", { key: card.modelData.key, index: modelData.index },
                                          () => { if (button) button.busy = false; });
                            }
                        }
                    }
                }
                CcField {
                    visible: card.replying !== null
                    width: parent.width
                    placeholder: I18n.t("Répondre")
                    onVisibleChanged: if (visible) input.forceActiveFocus()
                    onAccepted: answer => {
                        if (answer.trim() === "") return;
                        Phone.run("notifications.act", { key: card.modelData.key, index: card.replying.index, text: answer },
                                  reason => { if (reason === "" && card) card.replying = null; });
                    }
                }
            }
        }
    }
    Text {
        anchors.centerIn: parent
        visible: root.items.length === 0
        text: I18n.t("Aucune notification")
        color: Theme.fgDim
        font.family: Theme.font
        font.pixelSize: Theme.fontSize
    }
    BarItem {
        id: clear
        anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter }
        visible: root.items.length > 0
        icon: "󰎟"
        label: I18n.t("Tout effacer")
        onClicked: Phone.run("notifications.clear")
    }
}
