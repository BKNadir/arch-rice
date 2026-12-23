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

    // Partage Wi-Fi instantané du téléphone via Phone Link (menu du tray)
    property var phoneHotspot: ({ available: false })
    property bool hotspotBusy: false
    function refreshPhoneHotspot(): void {
        if (!hotspotStatusCmd.running)
            hotspotStatusCmd.run([Quickshell.env("HOME") + "/.local/bin/qs-phonelink-hotspot", "status"]);
    }
    Cmd {
        id: hotspotStatusCmd
        onDone: (out, code) => {
            try {
                root.phoneHotspot = JSON.parse(out.trim());
            } catch (e) {
                root.phoneHotspot = { available: false };
            }
        }
    }
    function togglePhoneHotspot(): void {
        if (root.hotspotBusy || root.phoneHotspot.busy === true) return;
        root.hotspotBusy = true;
        hotspotToggleCmd.run([Quickshell.env("HOME") + "/.local/bin/qs-phonelink-hotspot", "toggle"]);
    }
    Cmd {
        id: hotspotToggleCmd
        onDone: (out, code) => {
            root.hotspotBusy = false;
            root.refreshPhoneHotspot();
        }
    }

    // Adresses IPv4 des interfaces connectées (Wi-Fi / Ethernet)
    property var ipv4: ({})
    function ipsFor(iface: string): string {
        const list = root.ipv4[iface] ?? [];
        return list.join(", ");
    }
    function refreshIps(): void {
        if (!ipCmd.running) ipCmd.run(["sh", "-c", "ip -4 -o addr show scope global"]);
    }
    Cmd {
        id: ipCmd
        onDone: (out, code) => {
            const map = {};
            if (code === 0) {
                for (const line of out.split("\n")) {
                    const m = line.match(/^\d+:\s+(\S+)\s+inet\s+([0-9.]+)/);
                    if (m) {
                        if (!map[m[1]]) map[m[1]] = [];
                        map[m[1]].push(m[2]);
                    }
                }
            }
            root.ipv4 = map;
        }
    }

    // Génération Wi-Fi (Wi-Fi 4/5/6/6E/7) et bandes disponibles par SSID
    property var wifiTypes: ({})
    property var wifiBands: ({})
    property var wifiProfiles: ({})
    property string bandBusy: ""

    function wifiRank(g: string): int {
        return ({ "Wi-Fi 4": 1, "Wi-Fi 5": 2, "Wi-Fi 6": 3, "Wi-Fi 6E": 4, "Wi-Fi 7": 5 })[g] ?? 0;
    }
    function wifiGeneration(freq: real, rate: real): string {
        if (!freq) return "";
        if (freq >= 5925) return rate >= 2800 ? "Wi-Fi 7" : "Wi-Fi 6E";
        if (freq >= 4900) {
            if (rate >= 2000) return "Wi-Fi 7";
            if (rate >= 1000) return "Wi-Fi 6";
            if (rate >= 700) return "Wi-Fi 5";
            return "Wi-Fi 4";
        }
        if (freq >= 2400) return rate >= 600 ? "Wi-Fi 6" : "Wi-Fi 4";
        return "";
    }
    function bandInfo(freq: real): var {
        if (freq >= 5925) return { key: "6", label: "6 GHz" };
        if (freq >= 4900) return { key: "5", label: "5 GHz" };
        return { key: "2.4", label: "2,4 GHz" };
    }
    function wifiTypeFor(ssid: string): string {
        return root.wifiTypes[ssid] ?? "";
    }
    function refreshWifiTypes(): void {
        if (!wifiListCmd.running)
            wifiListCmd.run(["nmcli", "-m", "multiline", "-f", "IN-USE,SSID,BSSID,FREQ,RATE,SIGNAL",
                             "device", "wifi", "list", "--rescan", "no"]);
    }
    Cmd {
        id: wifiListCmd
        onDone: (out, code) => {
            const types = {};
            const bands = {};
            if (code === 0) {
                const records = [];
                let cur = {};
                for (const line of out.split("\n")) {
                    const idx = line.indexOf(":");
                    if (idx < 0) continue;
                    const key = line.slice(0, idx).trim();
                    const val = line.slice(idx + 1).trim();
                    if (key === "IN-USE") {
                        if (cur.SSID !== undefined) records.push(cur);
                        cur = { inUse: val === "*" };
                    } else if (key === "SSID" || key === "BSSID" || key === "FREQ" || key === "RATE" || key === "SIGNAL") {
                        cur[key] = val;
                    }
                }
                if (cur.SSID !== undefined) records.push(cur);
                for (const r of records) {
                    const ssid = r.SSID ?? "";
                    if (ssid === "") continue;
                    const freq = parseFloat(r.FREQ) || 0;
                    const rate = parseFloat(r.RATE) || 0;
                    const sig = parseInt(r.SIGNAL) || 0;
                    const gen = root.wifiGeneration(freq, rate);
                    if (gen !== "" && root.wifiRank(gen) > root.wifiRank(types[ssid] ?? ""))
                        types[ssid] = gen;
                    const bi = root.bandInfo(freq);
                    if (!bands[ssid]) bands[ssid] = [];
                    let band = bands[ssid].find(b => b.key === bi.key);
                    if (!band) {
                        band = { key: bi.key, label: bi.label, bssid: r.BSSID ?? "", bssids: [],
                                 signal: sig, rate: rate, freq: freq, gen: gen };
                        bands[ssid].push(band);
                    }
                    if (r.BSSID) band.bssids.push(r.BSSID);
                    if (sig >= band.signal) {
                        band.signal = sig;
                        band.bssid = r.BSSID ?? band.bssid;
                        band.rate = rate;
                        band.freq = freq;
                        band.gen = gen;
                    }
                }
                for (const k in bands)
                    bands[k].sort((a, b) => parseFloat(a.key) - parseFloat(b.key));
            }
            root.wifiTypes = types;
            root.wifiBands = bands;
        }
    }
    function refreshProfiles(): void {
        if (profilesCmd.running) return;
        const script = `
            nmcli -t -f NAME,TYPE connection show 2>/dev/null | while IFS=: read -r name type; do
                [ "$type" = "802-11-wireless" ] || continue
                ssid=$(nmcli -g 802-11-wireless.ssid connection show id "$name" 2>/dev/null)
                bssid=$(nmcli -g 802-11-wireless.bssid connection show id "$name" 2>/dev/null)
                dev=$(nmcli -t -f NAME,DEVICE connection show --active 2>/dev/null | awk -F: -v n="$name" '$1==n{print $2}')
                printf '%s\t%s\t%s\t%s\n' "$name" "$ssid" "$bssid" "$dev"
            done`;
        profilesCmd.run(["sh", "-c", script]);
    }
    Cmd {
        id: profilesCmd
        onDone: (out, code) => {
            const map = {};
            if (code === 0) {
                for (const line of out.split("\n")) {
                    const f = line.split("\t");
                    if (f.length < 4) continue;
                    const ssid = f[1];
                    if (ssid === "") continue;
                    const prof = { name: f[0], bssid: f[2], active: f[3] !== "" };
                    if (!map[ssid] || prof.active || !map[ssid].active)
                        map[ssid] = prof;
                }
            }
            root.wifiProfiles = map;
        }
    }
    function bandsFor(ssid: string): var {
        return root.wifiBands[ssid] ?? [];
    }
    function profileFor(ssid: string): var {
        return root.wifiProfiles[ssid] ?? null;
    }
    function lockedBssid(ssid: string): string {
        const p = root.profileFor(ssid);
        return p ? (p.bssid ?? "") : "";
    }
    function bandSelected(ssid: string, band): bool {
        const locked = root.lockedBssid(ssid);
        return locked !== "" && band.bssids.includes(locked);
    }
    function selectBand(ssid: string, bandKey: string): void {
        const p = root.profileFor(ssid);
        if (!p || root.bandBusy !== "") return;
        let bssid = "";
        if (bandKey !== "") {
            const b = root.bandsFor(ssid).find(x => x.key === bandKey);
            if (!b) return;
            bssid = b.bssid;
        }
        root.bandBusy = ssid;
        root.error = "";
        bandCmd.run(["sh", "-c", 'nmcli connection modify id "$1" 802-11-wireless.bssid "$2" && nmcli connection up id "$1"',
                     "sh", p.name, bssid]);
    }
    Cmd {
        id: bandCmd
        onDone: (out, code) => {
            root.bandBusy = "";
            if (code !== 0)
                root.error = I18n.t("Échec du changement de bande");
            root.refreshProfiles();
            root.refreshWifiTypes();
            root.refreshIps();
        }
    }

    Timer {
        interval: 2000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: {
            root.refreshIps();
            root.refreshWifiTypes();
            root.refreshPhoneHotspot();
            if (!profilesCmd.running) root.refreshProfiles();
        }
    }
    Component.onCompleted: root.refreshProfiles()

    function networkSubtitle(n): string {
        let base = n.connected
            ? I18n.t("Connecté") + (root.ipsFor(root.wifiDev?.name ?? "") !== ""
                ? " · " + root.ipsFor(root.wifiDev?.name ?? "") : "")
            : n.known ? I18n.t("Enregistré")
            : root.enterprise(n) ? "802.1X"
            : root.secured(n) ? I18n.t("Sécurisé") : I18n.t("Ouvert");
        const t = root.wifiTypeFor(n.name);
        return base + (t !== "" ? " · " + t : "");
    }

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
        visible: root.phoneHotspot.available === true
        icon: "󰤨"
        title: I18n.t("Partage Wi-Fi du téléphone")
        subtitle: root.phoneHotspot.joined === true
            ? I18n.t("Connecté · cliquer pour déconnecter")
            : I18n.t("Cliquer pour activer le partage sur le téléphone")
        active: root.phoneHotspot.joined === true
        busy: root.hotspotBusy || root.phoneHotspot.busy === true
        onClicked: root.togglePhoneHotspot()
    }

    PanelRow {
        visible: root.wired !== null
        icon: "󰈀"
        title: I18n.t("Ethernet")
        subtitle: I18n.t("Connecté")
            + (root.ipsFor(root.wired?.name ?? "") !== "" ? " · " + root.ipsFor(root.wired?.name ?? "") : "")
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

    component BandChip: MouseArea {
        id: chip
        property string label: ""
        property bool selected: false
        width: lbl.implicitWidth + 20
        height: 24
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        enabled: root.bandBusy === ""
        opacity: root.bandBusy !== "" ? 0.5 : 1
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: chip.selected ? Theme.accentSoft : (chip.containsMouse ? Theme.surfaceHi : Theme.surface)
            border.width: 1
            border.color: chip.selected ? Theme.accentLine : Theme.border
            Behavior on color { ColorAnimation { duration: Theme.fast } }
        }
        Text {
            id: lbl
            anchors.centerIn: parent
            text: chip.label
            color: chip.selected ? Theme.accent : Theme.fg
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 3
        }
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
                subtitle: root.networkSubtitle(entry.modelData)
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

            // Sélecteur de bande (si le réseau est connu et diffusé sur plusieurs bandes)
            Flow {
                visible: root.bandsFor(entry.modelData.name).length > 1
                    && root.profileFor(entry.modelData.name) !== null
                width: root.width
                spacing: 6
                leftPadding: 4

                BandChip {
                    label: I18n.t("Auto")
                    selected: root.lockedBssid(entry.modelData.name) === ""
                    onClicked: root.selectBand(entry.modelData.name, "")
                }
                Repeater {
                    model: root.bandsFor(entry.modelData.name)
                    delegate: BandChip {
                        required property var modelData
                        label: modelData.label + " · " + modelData.signal + "%"
                        selected: root.bandSelected(entry.modelData.name, modelData)
                        onClicked: root.selectBand(entry.modelData.name, modelData.key)
                    }
                }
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
