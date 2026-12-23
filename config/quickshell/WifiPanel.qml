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
        entCert.text = "";
        entKey.text = "";
        root.method = root.methods[0] ?? "";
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
    // What the network asks for, in the words of bin/qs-wifi.
    function kindOf(n): string {
        switch (n?.security) {
        case WifiSecurityType.Open:
        case WifiSecurityType.Unknown:
        case undefined: return "open";
        case WifiSecurityType.Owe: return "owe";
        case WifiSecurityType.StaticWep: return "wep";
        case WifiSecurityType.Leap: return "leap";
        case WifiSecurityType.DynamicWep: return "dynwep";
        case WifiSecurityType.WpaEap:
        case WifiSecurityType.Wpa2Eap: return "eap";
        case WifiSecurityType.Wpa3SuiteB192: return "eap192";
        default: return "psk";
        }
    }
    // It wants a user name too, not only a password.
    function enterprise(n): bool {
        return ["leap", "dynwep", "eap", "eap192"].includes(root.kindOf(n));
    }
    // Ways of signing in to an 802.1X network; the strictest one only takes certificates.
    readonly property var methods: ({
        eap: ["peap", "ttls", "ttls-pap", "pwd", "tls"], dynwep: ["peap", "ttls", "ttls-pap", "tls"], eap192: ["tls"]
    })[root.kindOf(root.pending)] ?? []
    property string method: ""

    // Every way of joining goes through bin/qs-wifi: it makes the NetworkManager profile that fits.
    function join(n, kind: string, more: var): void {
        if (root.entBusy || n === null) return;
        root.error = "";
        root.entBusy = true;
        joinCmd.run([Quickshell.env("HOME") + "/.local/bin/qs-wifi", "connect"],
            JSON.stringify(Object.assign({ ssid: n.name, iface: root.wifiDev?.name ?? "", kind: kind }, more)) + "\n");
    }
    function joinWithAccount(): void {
        const tls = root.method === "tls";
        if (entId.text.trim() === "" || (tls ? entCert.text === "" : entPass.text === "")) return;
        root.join(root.pending, root.kindOf(root.pending), {
            user: entId.text.trim(), password: entPass.text, method: root.method,
            cert: entCert.text.trim(), key: entKey.text.trim()
        });
    }

    Cmd {
        id: joinCmd
        onDone: (out, code) => {
            root.entBusy = false;
            if (code === 0) {
                root.pending = null;
                root.error = "";
            } else {
                root.error = joinCmd.err.includes("AUTH_FAIL") ? I18n.t("ERR_PWD_WRONG") : I18n.t("ERR_CONNECTION");
            }
        }
    }

    readonly property var networks: wifiDev
        ? wifiDev.networks.values
            .filter(n => n.name && n.name.length > 0)
            .slice()
            .sort((a, b) => (b.connected - a.connected) || (b.known - a.known) || (strength(b) - strength(a)))
        : []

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
                root.error = I18n.t("ERR_WIFI_BAND");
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
            if (!profilesCmd.running) root.refreshProfiles();
        }
    }
    Component.onCompleted: root.refreshProfiles()

    function networkSubtitle(n): string {
        let base = n.connected
            ? I18n.t("CONNECTED") + (root.ipsFor(root.wifiDev?.name ?? "") !== ""
                ? " · " + root.ipsFor(root.wifiDev?.name ?? "") : "")
            : n.known ? I18n.t("SAVED")
            : root.kindOf(n) === "leap" ? "LEAP" : root.enterprise(n) ? "802.1X"
            : root.secured(n) ? I18n.t("SECURED") : I18n.t("OPEN");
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
            root.error = reason === ConnectionFailReason.NoSecrets ? I18n.t("ERR_PWD_WRONG") : I18n.t("ERR_CONNECTION");
        }
        function onConnectedChanged() {
            if (root.pending?.connected) { root.pending = null; root.error = ""; }
        }
    }

    function activate(n): void {
        error = "";
        if (n.connected) {
            n.disconnect();
        } else if (n.known && kindOf(n) === "psk") {
            pending = n;
            join(n, "known");       // its protection may have changed since it was saved
        } else if (n.known || kindOf(n) === "open") {
            pending = n;
            n.connect();
        } else if (kindOf(n) === "owe") {
            pending = n;
            join(n, "owe");
        } else {
            pending = (pending === n) ? null : n;
        }
    }

    PanelHeader {
        icon: "󰤨"
        title: I18n.t("WIFI")
        controlPage: "reseau"
        embedded: root.embedded
        hasToggle: true
        checked: Networking.wifiEnabled
        onToggled: Networking.wifiEnabled = !Networking.wifiEnabled
    }

    PanelRow {
        visible: Phone.linked || Phone.connected || Phone.hotspot !== "off"
        icon: Phone.hotspot === "on" ? "󰀃" : "󰏲"     // same icon as in the bar
        title: I18n.t("HOTSPOT_WIFI_PHONE")
        subtitle: Phone.hotspot === "on"
            ? I18n.t("CONNECTED_CLICK_TO_DISCONNECT")
            : I18n.t("HOTSPOT_CLICK_TO_ENABLE")
        active: Phone.hotspot === "on"
        busy: Phone.hotspotBusy
        onClicked: Phone.toggleHotspot()
    }

    PanelRow {
        visible: root.wired !== null
        icon: "󰈀"
        title: I18n.t("ETHERNET")
        subtitle: I18n.t("CONNECTED")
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
            onAccepted: if (text !== "") root.join(root.pending, root.kindOf(root.pending), { password: text })
            Keys.onEscapePressed: root.pending = null

            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: psk.text === ""
                text: I18n.t("PWD_THEN_ENTER")
                color: Theme.fgDim
                font: psk.font
            }
        }
    }

    // 802.1X and LEAP: a user name with a password or a certificate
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
                    text: (root.pending?.name ?? "") + (root.methods.length > 0 ? " · 802.1X" : " · LEAP")
                    color: Theme.fg
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize
                    font.weight: Font.DemiBold
                }
                Text {
                    id: cancel
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: I18n.t("CANCEL")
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

            Flow {
                visible: root.methods.length > 1
                width: parent.width
                spacing: 6
                Repeater {
                    model: root.methods
                    delegate: BandChip {
                        required property string modelData
                        label: modelData.toUpperCase().replace("-", " · ")
                        selected: root.method === modelData
                        onClicked: root.method = modelData
                    }
                }
            }

            CcField {
                id: entId
                width: parent.width
                placeholder: I18n.t("USERNAME")
                onAccepted: (root.method === "tls" ? entCert : entPass).input.forceActiveFocus()
            }
            CcField {
                id: entCert
                visible: root.method === "tls"
                width: parent.width
                placeholder: I18n.t("WIFI_CLIENT_CERT")
                onAccepted: entKey.input.forceActiveFocus()
            }
            CcField {
                id: entKey
                visible: root.method === "tls"
                width: parent.width
                placeholder: I18n.t("WIFI_CLIENT_KEY")
                onAccepted: entPass.input.forceActiveFocus()
            }
            CcField {
                id: entPass
                width: parent.width
                password: true
                revealable: true
                placeholder: I18n.t("PWD")
                onAccepted: root.joinWithAccount()
            }
            Rectangle {
                width: parent.width
                height: 32
                radius: height / 2
                color: Theme.accent
                opacity: root.entBusy ? 0.6 : 1

                Text {
                    anchors.centerIn: parent
                    text: root.entBusy ? I18n.t("CONNECTING") : I18n.t("SIGN_IN")
                    color: Theme.accentInk
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize
                    font.weight: Font.DemiBold
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: !root.entBusy
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.joinWithAccount()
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
        text: root.wifiDev === null ? I18n.t("ERR_NO_WIFI_CARD") : I18n.t("WIFI_DISABLED")
        color: Theme.fgDim
        font.family: Theme.font
        font.pixelSize: Theme.fontSize
    }

    Text {
        visible: Networking.wifiEnabled && root.wifiDev !== null && root.networks.length === 0
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        topPadding: 10
        text: I18n.t("SCANNING_NETS")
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
                busy: entry.modelData.stateChanging || (root.entBusy && root.pending === entry.modelData)
                removable: entry.modelData.known
                onRemoveRequested: {
                    const net = entry.modelData;
                    ShellState.askConfirm(I18n.t("WIFI_FORGET_ASK"),
                        I18n.t("WIFI_FORGET_X_HINT", [net.name]),
                        I18n.t("FORGET"), () => {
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
                    label: I18n.t("AUTO")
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
        text: I18n.t("CLICK_CONNECT_DISCONNECT")
        color: Theme.fgDim
        font.family: Theme.font
        font.pixelSize: Theme.fontSize - 3
    }
}
