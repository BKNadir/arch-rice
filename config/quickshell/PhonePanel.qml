import QtQuick

// "My Phone" panel: the phone's state, its hotspot and its media player.
Column {
    id: root
    spacing: 8

    readonly property var media: Phone.media

    PanelHeader { icon: "󰏲"; title: "My Phone" }

    Text {
        visible: Phone.phone === null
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
        visible: Phone.phone !== null
        icon: "󰄜"
        title: Phone.phone?.name ?? ""
        subtitle: Phone.connected ? I18n.t("Connecté") + (Phone.battery !== null ? " · " + Phone.battery + "%" : "")
                                  : I18n.t("Hors ligne · cliquer pour connecter")
        trailing: Phone.connected ? "󰄬" : ""
        active: Phone.connected
        onClicked: if (!Phone.connected) Phone.run("phone.connect")
    }

    PanelRow {
        visible: Phone.phone !== null
        icon: "󰀃"
        title: I18n.t("Partage de connexion")
        subtitle: Phone.hotspot === "on" ? I18n.t("Connecté · cliquer pour déconnecter")
                                         : I18n.t("Cliquer pour activer le partage sur le téléphone")
        active: Phone.hotspot === "on"
        busy: Phone.hotspotBusy
        onClicked: Phone.toggleHotspot()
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
        visible: Phone.connected && (root.media?.title ?? "") !== ""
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
