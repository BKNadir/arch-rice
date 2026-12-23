import QtQuick

// The recent calls and the contacts; a click opens the person's messages. A number can be typed and called.
Item {
    id: root
    signal write(string name, string number)
    readonly property bool searching: search.text.trim() !== ""
    readonly property var found: {
        const wanted = search.text.trim().toLowerCase();
        const digits = wanted.replace(/\D/g, "");
        const list = [];
        for (const c of Phone.topics.contacts ?? [])
            for (const number of c.numbers)
                if (c.name.toLowerCase().includes(wanted) || (digits !== "" && number.replace(/\D/g, "").includes(digits)))
                    list.push({ name: c.name, image: c.image, number: number });
        return list;
    }

    // What is typed, when it reads as a number to call.
    readonly property string number: /^\+?[\d\s().\/*#-]+$/.test(search.text.trim()) ? search.text.replace(/[^\d+*#]/g, "") : ""
    readonly property bool inCall: Phone.calls.some(call => call.state === "active")
    property bool keypad: false

    function dial(): void {
        if (number === "" || !Phone.canCall) return;
        Phone.run("call.dial", number, reason => { if (reason === "") search.text = ""; });
    }

    function describe(call: var): string {
        switch (call.kind) {
        case "missed": return I18n.t("CALL_MISSED");
        case "refused": return I18n.t("CALL_DECLINED");
        case "voicemail": return I18n.t("CALL_VOICEMAIL");
        case "outgoing": return I18n.t("CALL_OUTGOING") + " · " + Phone.lasting(call.seconds);
        default: return I18n.t("CALL_INCOMING") + " · " + Phone.lasting(call.seconds);
        }
    }

    CcField {
        id: search
        anchors { left: parent.left; right: pad.visible ? pad.left : parent.right; rightMargin: pad.visible ? 8 : 0 }
        placeholder: I18n.t("CONTACT_OR_NBR")
        onAccepted: root.dial()
    }
    BarItem {
        id: pad
        anchors { right: parent.right; verticalCenter: search.verticalCenter }
        visible: Phone.canCall
        icon: "󰘜"
        active: root.keypad
        onClicked: root.keypad = !root.keypad
    }
    PhoneKeypad {
        id: keys
        anchors { left: parent.left; right: parent.right; top: search.bottom; topMargin: 8 }
        visible: root.keypad && Phone.canCall
        ready: root.number !== ""
        onTyped: sign => {
            // During a call the keys answer its menus ("press 1").
            if (root.inCall) Phone.run("call.tones", sign);
            search.input.insert(search.input.cursorPosition, sign);
        }
        onErased: if (search.input.cursorPosition > 0) search.input.remove(search.input.cursorPosition - 1, search.input.cursorPosition)
        onCalled: root.dial()
    }
    // Without the keypad, a typed number is offered on top of the list.
    PhoneEntry {
        id: typed
        anchors { left: parent.left; right: parent.right; top: search.bottom; topMargin: 8 }
        visible: !keys.visible && Phone.canCall && root.number !== ""
        icon: "󰏲"
        title: I18n.t("CALL")
        subtitle: root.number
        onClicked: root.dial()
    }
    ListView {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; topMargin: 8
                  top: keys.visible ? keys.bottom : typed.visible ? typed.bottom : search.bottom }
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: root.searching ? root.found : (Phone.topics.calls ?? [])
        delegate: PhoneEntry {
            required property var modelData
            width: ListView.view.width
            source: modelData.image ?? ""
            title: modelData.name || modelData.number || I18n.t("CALL_HIDDEN_NBR")
            subtitle: root.searching ? modelData.number : root.describe(modelData)
            subtitleColor: modelData.kind === "missed" ? Theme.bad : Theme.fgDim
            trailing: root.searching ? "" : Phone.when(modelData.time)
            onClicked: if (modelData.number) root.write(modelData.name || modelData.number, modelData.number)

            BarItem {
                anchors { right: parent.right; rightMargin: root.searching ? 8 : 52; verticalCenter: parent.verticalCenter }
                visible: Phone.canCall && (parent.containsMouse || containsMouse) && !!parent.modelData.number
                icon: "󰏲"
                iconColor: Theme.accent
                active: true
                onClicked: ShellState.confirm = {
                    title: I18n.t("CALL_X_ASK", [parent.modelData.name || parent.modelData.number]),
                    text: parent.modelData.number,
                    button: I18n.t("CALL"),
                    action: () => Phone.run("call.dial", parent.modelData.number)
                }
            }
        }
    }
}
