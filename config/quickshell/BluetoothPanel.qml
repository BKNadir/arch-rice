import QtQuick
import Quickshell
import Quickshell.Bluetooth

// Menu Bluetooth : activer/désactiver, recherche, appairage, connexion.
Column {
    id: root
    property bool embedded: false   // affiché dans le centre de contrôle

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool enabled: adapter?.enabled ?? false

    spacing: 8

    function label(d): string { return d.name || d.deviceName || d.address; }

    function deviceIcon(d): string {
        const i = d.icon ?? "";
        if (i.includes("headset") || i.includes("headphone")) return "󰋋";
        if (i.includes("audio")) return "󰓃";
        if (i.includes("mouse")) return "󰍽";
        if (i.includes("keyboard")) return "󰌌";
        if (i.includes("phone")) return "󰏲";
        if (i.includes("gaming") || i.includes("joystick")) return "󰊴";
        if (i.includes("computer")) return "󰟀";
        return "󰂯";
    }

    readonly property var devices: adapter
        ? adapter.devices.values
            .filter(d => d.paired || d.connected || (d.name && d.name.length > 0 && d.name !== d.address.replace(/:/g, "-")))
            .slice()
            .sort((a, b) => (b.connected - a.connected) || (b.paired - a.paired) || label(a).localeCompare(label(b)))
        : []

    // Arrête la recherche à la fermeture du menu
    Component.onDestruction: if (adapter?.discovering) adapter.discovering = false

    function activate(d): void {
        if (d.connected) {
            d.disconnect();
        } else if (d.paired) {
            d.connect();
        } else {
            // Appairage : adaptateur appairable, appareil de confiance (reconnexion automatique),
            // puis connexion dès que l'appairage réussit. Les confirmations sont gérées par bt-agent.
            if (root.adapter) root.adapter.pairable = true;
            d.trusted = true;
            root.pairing = d;
            d.pair();
        }
    }

    property var pairing: null
    Connections {
        target: root.pairing
        function onPairedChanged() {
            const d = root.pairing;
            if (d && d.paired) {
                root.pairing = null;
                d.trusted = true;
                if (!d.connected) d.connect();
            }
        }
    }

    PanelHeader {
        icon: "󰂯"
        title: I18n.t("Bluetooth")
        controlPage: "bluetooth"
        embedded: root.embedded
        hasToggle: root.adapter !== null
        checked: root.enabled
        onToggled: root.adapter.enabled = !root.adapter.enabled
    }

    Text {
        visible: !root.enabled
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        topPadding: 10
        bottomPadding: 10
        text: root.adapter === null ? I18n.t("Aucun adaptateur Bluetooth") : I18n.t("Bluetooth désactivé")
        color: Theme.fgDim
        font.family: Theme.font
        font.pixelSize: Theme.fontSize
    }

    Repeater {
        model: root.enabled ? root.devices : []

        delegate: PanelRow {
            required property var modelData
            icon: root.deviceIcon(modelData)
            title: root.label(modelData)
            subtitle: modelData.pairing ? I18n.t("Appairage…")
                    : modelData.connected ? I18n.t("Connecté") + (modelData.batteryAvailable ? " · " + Math.round((modelData.battery > 1 ? modelData.battery : modelData.battery * 100)) + "%" : "")
                    : modelData.paired ? I18n.t("Appairé") : "Disponible"
            trailing: modelData.connected ? "󰄬" : ""
            active: modelData.connected
            busy: modelData.state === BluetoothDeviceState.Connecting || modelData.state === BluetoothDeviceState.Disconnecting
            removable: modelData.paired
            onRemoveRequested: {
                const dev = modelData;
                ShellState.askConfirm(I18n.t("Supprimer l'appareil ?"),
                    I18n.t("« %1 » sera oublié. Il faudra l'appairer de nouveau pour le reconnecter.", [root.label(dev)]),
                    I18n.t("Supprimer"), () => dev.forget());
            }
            onClicked: root.activate(modelData)
        }
    }

    // Bouton de recherche
    MouseArea {
        id: scan
        visible: root.enabled
        width: parent.width
        height: 38
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: { root.adapter.pairable = true; root.adapter.discovering = !root.adapter.discovering; }

        Rectangle {
            anchors.fill: parent
            radius: Theme.radius
            color: scan.containsMouse ? Theme.surfaceHi : Theme.surface
        }
        Text {
            anchors.centerIn: parent
            text: "󰑐  " + I18n.t(root.adapter?.discovering ? "Recherche en cours… (cliquer pour arrêter)" : "Rechercher des appareils")
            color: root.adapter?.discovering ? Theme.accent : Theme.fg
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
        }
    }

    Text {
        visible: root.enabled
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        text: I18n.t("Clic : connecter / appairer")
        color: Theme.fgDim
        font.family: Theme.font
        font.pixelSize: Theme.fontSize - 3
    }
}
