import QtQuick
import Quickshell
import Quickshell.Networking

// Menu Wi-Fi : activer/désactiver, liste des réseaux, connexion avec mot de passe.
Column {
    id: root
    property bool embedded: false   // affiché dans le centre de contrôle

    readonly property var devices: Networking.devices.values
    readonly property var wifiDev: devices.find(d => d.type === DeviceType.Wifi) ?? null
    readonly property var wired: devices.find(d => d.type === DeviceType.Wired && d.connected) ?? null
    property var pending: null      // réseau qui attend un mot de passe
    property string error: ""

    spacing: 8

    function strength(n): real {
        return n.signalStrength > 1 ? n.signalStrength / 100 : n.signalStrength;
    }
    function signalIcon(n): string {
        const s = strength(n);
        return s > 0.75 ? "󰤨" : s > 0.5 ? "󰤥" : s > 0.25 ? "󰤢" : "󰤟";
    }
    function secured(n): bool {
        return n.security !== WifiSecurityType.Open && n.security !== WifiSecurityType.Unknown;
    }

    readonly property var networks: wifiDev
        ? wifiDev.networks.values
            .filter(n => n.name && n.name.length > 0)
            .slice()
            .sort((a, b) => (b.connected - a.connected) || (b.known - a.known) || (strength(b) - strength(a)))
        : []

    // Scanner tant que le menu est ouvert
    Binding {
        target: root.wifiDev
        property: "scannerEnabled"
        value: true
        when: root.wifiDev !== null && Networking.wifiEnabled
    }

    Connections {
        target: root.pending
        ignoreUnknownSignals: true
        function onConnectionFailed(reason) {
            root.error = reason === ConnectionFailReason.NoSecrets ? I18n.t("Mot de passe incorrect") : I18n.t("Échec de la connexion");
        }
        function onConnectedChanged() {
            if (root.pending?.connected) { root.pending = null; root.error = ""; }
        }
    }

    function activate(n): void {
        error = "";
        if (n.connected) {
            n.disconnect();
        } else if (n.known || !secured(n)) {
            pending = n;
            n.connect();
        } else {
            pending = (pending === n) ? null : n;
        }
    }

    PanelHeader {
        icon: "󰤨"
        title: I18n.t("Wi-Fi")
        controlPage: "reseau"
        embedded: root.embedded
        hasToggle: true
        checked: Networking.wifiEnabled
        onToggled: Networking.wifiEnabled = !Networking.wifiEnabled
    }

    PanelRow {
        visible: root.wired !== null
        icon: "󰈀"
        title: I18n.t("Ethernet")
        subtitle: I18n.t("Connecté")
        active: true
        cursorShape: Qt.ArrowCursor
    }

    Text {
        visible: !Networking.wifiEnabled || root.wifiDev === null
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        topPadding: 10
        bottomPadding: 10
        text: root.wifiDev === null ? I18n.t("Aucune carte Wi-Fi") : I18n.t("Wi-Fi désactivé")
        color: Theme.fgDim
        font.family: Theme.font
        font.pixelSize: Theme.fontSize
    }

    Text {
        visible: Networking.wifiEnabled && root.wifiDev !== null && root.networks.length === 0
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        topPadding: 10
        text: I18n.t("Recherche des réseaux…")
        color: Theme.fgDim
        font.family: Theme.font
        font.pixelSize: Theme.fontSize
    }

    Repeater {
        model: Networking.wifiEnabled ? root.networks : []

        delegate: Column {
            id: entry
            required property var modelData
            width: root.width
            spacing: 4

            PanelRow {
                icon: root.signalIcon(entry.modelData)
                title: entry.modelData.name
                subtitle: entry.modelData.connected ? I18n.t("Connecté")
                        : entry.modelData.known ? I18n.t("Enregistré")
                        : root.secured(entry.modelData) ? I18n.t("Sécurisé") : I18n.t("Ouvert")
                trailing: entry.modelData.connected ? "󰄬" : root.secured(entry.modelData) ? "󰌾" : ""
                active: entry.modelData.connected
                busy: entry.modelData.stateChanging
                removable: entry.modelData.known
                onRemoveRequested: {
                    const net = entry.modelData;
                    ShellState.askConfirm(I18n.t("Oublier ce réseau ?"),
                        I18n.t("« %1 » et son mot de passe seront supprimés de ce PC.", [net.name]),
                        I18n.t("Oublier"), () => net.forget());
                }
                onClicked: root.activate(entry.modelData)
            }

            // Saisie du mot de passe
            Rectangle {
                visible: root.pending === entry.modelData && !entry.modelData.known && !entry.modelData.connected
                width: parent.width
                height: 40
                radius: Theme.radius
                color: Theme.surface
                border.width: 1
                border.color: root.error !== "" ? Theme.bad : (psk.activeFocus ? Theme.accent : Theme.border)

                onVisibleChanged: if (visible) { psk.text = ""; psk.forceActiveFocus(); }

                TextInput {
                    id: psk
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    verticalAlignment: TextInput.AlignVCenter
                    echoMode: TextInput.Password
                    color: Theme.fg
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize
                    onAccepted: if (text !== "") { root.error = ""; entry.modelData.connectWithPsk(text); }
                    Keys.onEscapePressed: root.pending = null

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: psk.text === ""
                        text: I18n.t("Mot de passe puis Entrée")
                        color: Theme.fgDim
                        font: psk.font
                    }
                }
            }
        }
    }

    Text {
        visible: root.error !== ""
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        text: root.error
        color: Theme.bad
        font.family: Theme.font
        font.pixelSize: Theme.fontSize - 1
    }

    Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        topPadding: 4
        text: I18n.t("Clic : connecter / déconnecter")
        color: Theme.fgDim
        font.family: Theme.font
        font.pixelSize: Theme.fontSize - 3
    }
}
