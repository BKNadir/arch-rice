import QtQuick

// The phone's calls under way: who it is, and the buttons to answer and hang up.
Column {
    id: root
    spacing: 6

    function name(call: var): string {
        const known = (Phone.topics.contacts ?? []).find(c => c.numbers.some(number => Phone.sameNumber(number, call.number)));
        return known?.name || call.name || call.number || I18n.t("CALL_HIDDEN_NBR");
    }
    function describe(state: string): string {
        return state === "incoming" ? I18n.t("CALL_INCOMING") : state === "outgoing" ? I18n.t("CALL_DIALING")
             : state === "held" ? I18n.t("CALL_ON_HOLD") : I18n.t("CALL_ACTIVE");
    }

    property double now: Date.now()
    Timer { interval: 1000; repeat: true; triggeredOnStart: true; running: root.visible; onTriggered: root.now = Date.now() }
    function clock(since: double): string {
        const s = Math.max(0, Math.floor((now - since) / 1000)), two = n => String(n).padStart(2, "0");
        return (s >= 3600 ? Math.floor(s / 3600) + ":" + two(Math.floor(s / 60) % 60) : Math.floor(s / 60)) + ":" + two(s % 60);
    }

    Repeater {
        model: Phone.calls
        delegate: Rectangle {
            id: card
            required property var modelData
            readonly property bool talking: modelData.state === "active"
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
                    width: parent.width
                    elide: Text.ElideRight
                    text: [root.describe(card.modelData.state), card.modelData.since ? root.clock(card.modelData.since) : "",
                           card.talking && Phone.callMuted ? I18n.t("CALL_MIC_OFF") : ""].filter(part => part !== "").join(" · ")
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
                    // Muted from the phone's own screen otherwise.
                    visible: card.talking && Phone.callHere
                    icon: Phone.callMuted ? "󰍭" : "󰍬"
                    active: Phone.callMuted
                    onClicked: Phone.callMuted = !Phone.callMuted
                }
                BarItem {
                    // Shows where the sound is; a click moves it.
                    visible: card.talking
                    enabled: !Phone.callMoving
                    opacity: enabled ? 1 : 0.5
                    icon: Phone.callHere ? "󰌢" : "󰄜"
                    onClicked: Phone.moveCall(!Phone.callHere)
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
