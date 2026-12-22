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
    property bool entBusy: false
    property string error: ""
    readonly property bool pskOpen: root.pending !== null && !root.enterprise(root.pending)
        && !root.pending.known && !root.pending.connected
    readonly property bool entOpen: root.pending !== null && root.enterprise(root.pending)
        && !root.pending.connected && (root.entBusy || !root.pending.known)

    spacing: 8

    onPendingChanged: {
        root.error = "";
        psk.text = "";
        entId.text = "";
        entPass.text = "";
        entPass.pinnedReveal = false;
    }
    onPskOpenChanged: { if (root.pskOpen) psk.forceActiveFocus(); }
    onEntOpenChanged: { if (root.entOpen) entId.input.forceActiveFocus(); }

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
    function enterprise(n): bool {
        return n !== null && n !== undefined
            && (n.security === WifiSecurityType.Wpa2Eap || n.security === WifiSecurityType.WpaEap);
    }

    // WPA2/WPA 802.1X (govroam, eduroam…): create the NetworkManager profile
    // (PEAP + MSCHAPv2, system CA certificates) and activate it.
    function connectEnterprise(n): void {
        if (root.entBusy || n === null) return;
        const user = entId.text.trim();
        const pass = entPass.text;
        if (user === "" || pass === "") return;
        root.error = "";
        root.entBusy = true;
        const iface = root.wifiDev ? root.wifiDev.name : "";
        const script =
            'add() {\n' +
            '  nmcli connection add type wifi con-name "$1" ifname "$2" ssid "$1" ' +
            'wifi-sec.key-mgmt wpa-eap 802-1x.eap peap 802-1x.phase2-auth mschapv2 ' +
            '802-1x.identity "$3" 802-1x.password "$4" 802-1x.system-ca-certs "$5" ' +
            'connection.autoconnect yes >/dev/null 2>&1\n' +
            '}\n' +
            'cert_error() {\n' +
            '  journalctl -b -u wpa_supplicant --since "$SINCE" --no-pager 2>/dev/null ' +
            '| grep -qiE "certificate verification failed|unable to get local issuer certificate|EAP-TLS-CERT-ERROR|unknown CA|certificate verify failed"\n' +
            '}\n' +
            'SINCE=$(date "+%Y-%m-%d %H:%M:%S")\n' +
            'nmcli connection delete id "$1" >/dev/null 2>&1 || true\n' +
            'add "$1" "$2" "$3" "$4" yes || exit 1\n' +
            'nmcli -w 40 connection up id "$1" >/dev/null 2>&1 &\n' +
            'UPID=$!\n' +
            'CERT=0\n' +
            'I=0\n' +
            'while kill -0 "$UPID" 2>/dev/null && [ "$I" -lt 120 ]; do\n' +
            '  sleep 0.25; I=$((I + 1))\n' +
            '  if cert_error; then CERT=1; kill "$UPID" 2>/dev/null; wait "$UPID" 2>/dev/null; break; fi\n' +
            'done\n' +
            'if [ "$CERT" = 0 ]; then\n' +
            '  wait "$UPID"; CODE=$?\n' +
            '  if [ "$CODE" = 0 ]; then exit 0; fi\n' +
            '  cert_error && CERT=1\n' +
            'fi\n' +
            'if [ "$CERT" = 0 ]; then\n' +
            '  nmcli connection delete id "$1" >/dev/null 2>&1\n' +
            '  echo AUTH_FAIL; exit 1\n' +
            'fi\n' +
            // Certificate signed by a private authority (e.g. govroam/fedris):
            // retry once without CA validation (PEAP tunnel still encrypts the password).
            'nmcli connection delete id "$1" >/dev/null 2>&1\n' +
            'add "$1" "$2" "$3" "$4" no || exit 1\n' +
            'if nmcli -w 40 connection up id "$1" >/dev/null 2>&1; then echo CERT_FALLBACK; exit 0; fi\n' +
            'nmcli connection delete id "$1" >/dev/null 2>&1\n' +
            'echo AUTH_FAIL; exit 1';
        entConn.run(["sh", "-c", script, "sh", n.name, iface, user, pass]);
    }

    Cmd {
        id: entConn
        onDone: (out, code) => {
            root.entBusy = false;
            if (code === 0) {
                root.error = "";
                entPass.text = "";
                entPass.pinnedReveal = false;
                root.pending = null;
            } else {
                const msg = out + "\n" + entConn.err;
                if (msg.includes("AUTH_FAIL") || msg.toLowerCase().includes("secrets")
                    || msg.toLowerCase().includes("password") || msg.toLowerCase().includes("authentication")
                    || msg.toLowerCase().includes("802-1x") || msg.toLowerCase().includes("supplicant"))
                    root.error = I18n.t("Mot de passe incorrect");
                else
                    root.error = I18n.t("Échec de la connexion");
            }
        }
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

    // Saisie du mot de passe (réseau WPA/WPA2 classique)
    Rectangle {
        visible: root.pskOpen
        width: parent.width
        height: 40
        radius: Theme.radius
        color: Theme.surface
        border.width: 1
        border.color: root.error !== "" ? Theme.bad : (psk.activeFocus ? Theme.accent : Theme.border)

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
            onAccepted: if (text !== "" && root.pending) { root.error = ""; root.pending.connectWithPsk(text); }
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

    // WPA2-Enterprise (802.1X) : identifiant + mot de passe
    Rectangle {
        visible: root.entOpen
        width: parent.width
        height: entBox.height + 20
        radius: Theme.radius
        color: Theme.surface
        border.width: 1
        border.color: root.error !== "" ? Theme.bad
            : (entId.input.activeFocus || entPass.input.activeFocus ? Theme.accent : Theme.border)

        Column {
            id: entBox
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
            spacing: 6

            Item {
                width: parent.width
                height: 20
                Text {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - cancel.width - 8
                    elide: Text.ElideRight
                    text: (root.pending ? root.pending.name : "") + " · 802.1X"
                    color: Theme.fg
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize
                    font.weight: Font.DemiBold
                }
                Text {
                    id: cancel
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: I18n.t("Annuler")
                    color: cancelArea.containsMouse ? Theme.fg : Theme.fgDim
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize - 2
                    MouseArea {
                        id: cancelArea
                        anchors.fill: parent
                        anchors.margins: -6
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.pending = null
                    }
                }
            }

            CcField {
                id: entId
                width: parent.width
                placeholder: I18n.t("Nom d'utilisateur")
                onAccepted: entPass.input.forceActiveFocus()
            }
            CcField {
                id: entPass
                width: parent.width
                password: true
                revealable: true
                placeholder: I18n.t("Mot de passe")
                onAccepted: root.connectEnterprise(root.pending)
            }
            Rectangle {
                width: parent.width
                height: 32
                radius: height / 2
                color: Theme.accent
                opacity: root.entBusy ? 0.6 : 1

                Text {
                    anchors.centerIn: parent
                    text: root.entBusy ? I18n.t("Connexion…") : I18n.t("Se connecter")
                    color: Theme.accentInk
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize
                    font.weight: Font.DemiBold
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: !root.entBusy
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.connectEnterprise(root.pending)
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
        }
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
                        : root.enterprise(entry.modelData) ? "802.1X"
                        : root.secured(entry.modelData) ? I18n.t("Sécurisé") : I18n.t("Ouvert")
                trailing: entry.modelData.connected ? "󰄬" : root.secured(entry.modelData) ? "󰌾" : ""
                active: entry.modelData.connected
                busy: entry.modelData.stateChanging
                removable: entry.modelData.known
                onRemoveRequested: {
                    const net = entry.modelData;
                    ShellState.askConfirm(I18n.t("Oublier ce réseau ?"),
                        I18n.t("« %1 » et son mot de passe seront supprimés de ce PC.", [net.name]),
                        I18n.t("Oublier"), () => {
                            if (root.pending === net) root.pending = null;
                            net.forget();
                        });
                }
                onClicked: root.activate(entry.modelData)
            }
        }
    }

    Text {
        visible: root.error !== "" && !root.entOpen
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
