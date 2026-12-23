import QtQuick

// "My Phone" panel: one tab for the phone's state, hotspot and media player, then one for each kind of content.
Column {
    id: root
    spacing: 8

    readonly property var media: Phone.media
    readonly property string tab: Phone.tab
    readonly property bool home: tab === "home"
    readonly property var status: Phone.topics.status ?? null
    readonly property int unread: (Phone.topics.conversations ?? []).reduce((sum, c) => sum + c.unread, 0)

    PanelHeader { icon: "󰏲"; title: "My Phone" }

    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 6
        Repeater {
            model: [
                { tab: "home", icon: "󰋜" }, { tab: "messages", icon: "󰍡" }, { tab: "notifications", icon: "󰂚" },
                { tab: "people", icon: "󰏲" }, { tab: "photos", icon: "󰋩" }, { tab: "apps", icon: "󰀻" }
            ]
            delegate: BarItem {
                required property var modelData
                icon: modelData.icon
                label: modelData.tab === "messages" && root.unread > 0 ? root.unread
                     : modelData.tab === "notifications" && (Phone.topics.notifications ?? []).length > 0 ? Phone.topics.notifications.length : ""
                active: root.tab === modelData.tab
                onClicked: Phone.tab = modelData.tab
            }
        }
    }

    PhoneCall { width: parent.width; visible: Phone.calls.length > 0 }

    // The other tabs. A kept height: the card must not jump with every message.
    Loader {
        id: page
        width: parent.width
        height: 500
        active: !root.home
        visible: active
        sourceComponent: ({ messages: messages, notifications: notifications, people: people, photos: photos, apps: apps })[root.tab] ?? null
    }
    Component { id: messages; PhoneMessages {} }
    Component { id: notifications; PhoneNotifications {} }
    Component { id: photos; PhonePhotos {} }
    Component { id: apps; PhoneApps {} }
    Component {
        id: people
        PhonePeople {
            onWrite: (name, number) => {
                Phone.tab = "messages";
                page.item.write(name, number);
            }
        }
    }

    Text {
        visible: root.home && Phone.phone === null
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        topPadding: 10
        bottomPadding: 10
        text: Phone.online ? I18n.t("Aucun téléphone appairé") : I18n.t("Le service My Phone ne répond pas")
        color: Theme.fgDim
        font.family: Theme.font
        font.pixelSize: Theme.fontSize
    }

    PanelRow {
        visible: root.home && Phone.unlinked
        icon: "󰐲"
        title: I18n.t("Lier un téléphone")
        subtitle: I18n.t("Dans les réglages : compte Microsoft et code QR")
        onClicked: ShellState.openControl("telephone")
    }

    PanelRow {
        visible: root.home && Phone.phone !== null
        icon: "󰄜"
        title: Phone.phone?.name ?? ""
        subtitle: Phone.connected ? I18n.t("Connecté") + (Phone.battery !== null ? " · " + Phone.battery + "%" : "")
                                  : I18n.t("Hors ligne · cliquer pour connecter")
        trailing: Phone.connected ? "󰄬" : ""
        active: Phone.connected
        onClicked: if (!Phone.connected) Phone.run("phone.connect")
    }

    PanelRow {
        visible: root.home && Phone.phone !== null
        icon: "󰀃"
        title: I18n.t("Partage de connexion")
        subtitle: Phone.hotspot === "on" ? I18n.t("Connecté · cliquer pour déconnecter")
                                         : I18n.t("Cliquer pour activer le partage sur le téléphone")
        active: Phone.hotspot === "on"
        busy: Phone.hotspotBusy
        onClicked: Phone.toggleHotspot()
    }

    PanelRow {
        visible: root.home && Phone.linked
        icon: "󰄶"
        title: I18n.t("Écran du téléphone")
        subtitle: Phone.screen.state === "accept" ? I18n.t("Déverrouillez le téléphone et acceptez le partage")
                : Phone.screen.state === "open" ? I18n.t("Ouvert · cliquer pour fermer")
                : Phone.screen.state === "failed" ? Phone.explain(Phone.screen.error ?? "")
                : I18n.t("L'afficher et le contrôler ici")
        active: Phone.screen.state === "open" || Phone.screen.state === "accept"
        busy: Phone.screen.state === "connecting"
        onClicked: Phone.screen.state === "open" || Phone.screenBusy ? Phone.run("screen.close") : Phone.openScreen("")
    }

    PanelRow {
        visible: root.home && Phone.linked
        icon: "󰈔"
        title: Phone.sending ? (Phone.transfer.sending ? I18n.t("Envoi vers le téléphone") : I18n.t("Réception du téléphone"))
                             : I18n.t("Envoyer des fichiers")
        subtitle: {
            const t = Phone.transfer;
            if (t?.state === "running") return Math.round(100 * (t.done ?? 0) / Math.max(1, t.total ?? 1)) + "% · " + I18n.t("cliquer pour annuler");
            if (t?.state === "failed") return Phone.explain(t.error ?? "");
            if (t?.state === "done") return t.sending ? I18n.t("Envoyé") : I18n.t("Reçu dans Téléchargements");
            return I18n.t("Choisir des fichiers sur ce PC");
        }
        active: Phone.sending
        onClicked: Phone.sending ? Phone.run("files.cancel") : Phone.pickFiles()
    }

    PanelRow {
        visible: root.home && Phone.linked
        icon: "󰂞"
        title: I18n.t("Faire sonner le téléphone")
        subtitle: Phone.ringing ? I18n.t("Il sonne · cliquer pour arrêter") : I18n.t("Pour le retrouver")
        active: Phone.ringing
        onClicked: Phone.toggleRinging()
    }

    PanelRow {
        // 1 is off, 2 and more are on (all, alarms only, priority only); below is unknown.
        visible: root.home && Phone.linked && (root.status?.doNotDisturb ?? 0) >= 1
        icon: "󰍶"
        title: I18n.t("Ne pas déranger (téléphone)")
        subtitle: active ? I18n.t("Activé") : I18n.t("Désactivé")
        active: (root.status?.doNotDisturb ?? 0) > 1
        onClicked: Phone.run("status.doNotDisturb", active ? 1 : 2)
    }

    PanelRow {
        // 0 silent, 1 vibrates, 2 rings; some phones offer none of it.
        readonly property int mode: root.status?.ringer ?? -1
        visible: root.home && Phone.linked && mode >= 0
        icon: ["󰖁", "󰕃", "󰕾"][mode] ?? ""
        title: I18n.t("Sonnerie du téléphone")
        subtitle: [I18n.t("Silencieux"), I18n.t("Vibreur"), I18n.t("Sonnerie")][mode] ?? ""
        active: mode === 2
        onClicked: Phone.run("status.ringer", mode === 2 ? 1 : mode === 1 ? 0 : 2)
    }

    PanelRow {
        visible: root.home && Phone.online
        icon: "󰅍"
        title: I18n.t("Presse-papiers partagé")
        subtitle: Phone.settings.clipboard ? I18n.t("Activé") : I18n.t("Désactivé")
        active: Phone.settings.clipboard ?? false
        onClicked: Phone.run("settings.set", { name: "clipboard", on: !Phone.settings.clipboard })
    }

    PanelRow {
        visible: root.home && Phone.online
        icon: "󰍡"
        title: I18n.t("Notifications du téléphone sur ce PC")
        subtitle: Phone.settings.banners ? I18n.t("Activé") : I18n.t("Désactivé")
        active: Phone.settings.banners ?? false
        onClicked: Phone.run("settings.set", { name: "banners", on: !Phone.settings.banners })
    }

    Text {
        visible: root.home && Phone.online && !Phone.linked && !Phone.unlinked
        width: parent.width
        leftPadding: 12
        rightPadding: 12
        wrapMode: Text.Wrap
        text: I18n.t("Messages, photos et notifications : en attente du téléphone…")
        color: Theme.fgDim
        font.family: Theme.font
        font.pixelSize: Theme.fontSize - 2
    }

    // What the phone says of itself.
    Text {
        visible: root.home && Phone.linked && root.status !== null
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        text: [
            root.status?.batteryPercent !== undefined ? (root.status.charging ? "󰂄 " : "󰁹 ") + root.status.batteryPercent + "%" : "",
            root.status?.operator ? "󰢾 " + root.status.operator + " " + root.status.signal + "/" + root.status.signalMax : "",
            root.status?.wifi ? "󰖩 " + I18n.t("Wi-Fi") : "",
            root.status?.airplane ? "󰀝 " + I18n.t("Mode avion") : ""
        ].filter(part => part !== "").join("   ")
        color: Theme.fgDim
        font.family: Theme.iconFont
        font.pixelSize: Theme.fontSize - 2
    }

    Text {
        visible: Phone.error !== ""
        width: parent.width
        leftPadding: 12
        rightPadding: 12
        wrapMode: Text.Wrap
        text: Phone.error
        color: Theme.bad
        font.family: Theme.font
        font.pixelSize: Theme.fontSize - 1
    }

    // ---- Media player of the phone ----
    Rectangle {
        visible: root.home && Phone.connected && (root.media?.title ?? "") !== ""
        width: parent.width
        height: player.implicitHeight + 24
        radius: Theme.radius
        color: Theme.surface

        Column {
            id: player
            x: 14
            y: 12
            width: parent.width - 28
            spacing: 4

            Text {
                width: parent.width
                elide: Text.ElideRight
                text: root.media?.title ?? ""
                color: Theme.fg
                font.family: Theme.font
                font.pixelSize: Theme.fontSize + 1
                font.weight: Font.DemiBold
            }
            Text {
                width: parent.width
                visible: text !== ""
                elide: Text.ElideRight
                text: root.media?.artist ?? ""
                color: Theme.fgDim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 1
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 8

                Repeater {
                    model: [
                        { icon: "󰒮", command: "media.previous" },
                        { icon: root.media?.playing ? "󰏤" : "󰐊", command: root.media?.playing ? "media.pause" : "media.play" },
                        { icon: "󰒭", command: "media.next" }
                    ]
                    delegate: BarItem {
                        required property var modelData
                        icon: modelData.icon
                        onClicked: Phone.run(modelData.command)
                    }
                }
            }
        }
    }
}
