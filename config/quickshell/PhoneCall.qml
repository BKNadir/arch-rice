import QtQuick

// The phone's calls under way: who it is, and the buttons to answer and hang up.
Column {
    id: root
    spacing: 6

    function name(call: var): string {
        const known = (Phone.topics.contacts ?? []).find(c => c.numbers.some(number => Phone.sameNumber(number, call.number)));
        return known?.name || call.name || call.number || I18n.t("Numéro masqué");
    }
    function describe(state: string): string {
        return state === "incoming" ? I18n.t("Appel entrant") : state === "outgoing" ? I18n.t("Appel en cours…")
             : state === "held" ? I18n.t("En attente") : I18n.t("En communication");
    }

    Repeater {
        model: Phone.calls
        delegate: Rectangle {
            id: card
            required property var modelData
            width: root.width
            height: 62
            radius: Theme.radius
            color: Theme.accentSoft
            border.width: 1
            border.color: Theme.accentLine

            Column {
                anchors { left: parent.left; right: buttons.left; leftMargin: 14; rightMargin: 8; verticalCenter: parent.verticalCenter }
                spacing: 2
                Text {
                    width: parent.width
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    text: root.name(card.modelData)
                    color: Theme.fg
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize + 1
                    font.weight: Font.DemiBold
                }
                Text {
                    text: root.describe(card.modelData.state)
                    color: Theme.fgDim
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize - 2
                }
            }
            Row {
                id: buttons
                anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                spacing: 6
                BarItem {
                    visible: card.modelData.state === "incoming"
                    icon: "󰏲"
                    iconColor: Theme.accent
                    onClicked: Phone.run("call.answer", card.modelData.id)
                }
                BarItem {
                    icon: "󰏵"
                    iconColor: Theme.bad
                    onClicked: Phone.run("call.hangup", card.modelData.id)
                }
            }
        }
    }
}
