import QtQuick

// The recent calls and the contacts; a click opens the person's messages.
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

    function describe(call: var): string {
        switch (call.kind) {
        case "missed": return I18n.t("Appel manqué");
        case "refused": return I18n.t("Appel refusé");
        case "voicemail": return I18n.t("Messagerie vocale");
        case "outgoing": return I18n.t("Appel sortant") + " · " + Phone.lasting(call.seconds);
        default: return I18n.t("Appel entrant") + " · " + Phone.lasting(call.seconds);
        }
    }

    CcField {
        id: search
        width: parent.width
        placeholder: I18n.t("Chercher un contact")
    }
    ListView {
        anchors { left: parent.left; right: parent.right; top: search.bottom; bottom: parent.bottom; topMargin: 8 }
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: root.searching ? root.found : (Phone.topics.calls ?? [])
        delegate: PhoneEntry {
            required property var modelData
            width: ListView.view.width
            source: modelData.image ?? ""
            title: modelData.name || modelData.number || I18n.t("Numéro masqué")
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
                    title: I18n.t("Appeler %1 ?", [parent.modelData.name || parent.modelData.number]),
                    text: parent.modelData.number,
                    button: I18n.t("Appeler"),
                    action: () => Phone.run("call.dial", parent.modelData.number)
                }
            }
        }
    }
}
