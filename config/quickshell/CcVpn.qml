import QtQuick
import Quickshell

// Network page: VPN profiles (every NetworkManager VPN type), Tailscale and ZeroTier.
// Profiles are created by bin/qs-vpn; missing clients are installed on demand.
Column {
    id: root
    spacing: 16

    property var vpns: []           // [{ uuid, name, type, service, active }]
    property var plugins: []        // installed NetworkManager plugins ("openvpn", "l2tp"…)
    property var form: null         // entry of `types` being filled in
    property var values: ({})       // form contents
    property string msg: ""
    property string connecting: ""  // uuid being connected

    // ---- Form fields shared by several types
    readonly property var fServer: ({ key: "server", label: I18n.t("Serveur"), hint: "vpn.example.com" })
    readonly property var fUser: ({ key: "user", label: I18n.t("Nom d'utilisateur") })
    readonly property var fPass: ({ key: "password", label: I18n.t("Mot de passe"), secret: true, optional: true, hint: I18n.t("Vide : demandé à chaque connexion") })

    // `plugin`: NetworkManager plugin needed, `pkgs`: packages that provide it, `set`: fixed values
    readonly property var types: [
        { id: "openvpn", label: "OpenVPN", hint: I18n.t("Fichier .ovpn"), plugin: "openvpn", pkgs: "networkmanager-openvpn",
          set: { type: "openvpn" }, fields: [
            { key: "file", label: I18n.t("Fichier"), file: "ovpn" },
            { key: "user", label: I18n.t("Nom d'utilisateur"), optional: true, hint: I18n.t("Facultatif") }, fPass] },
        { id: "wgfile", label: "WireGuard", hint: I18n.t("Fichier .conf"), plugin: "wireguard", pkgs: "wireguard-tools",
          set: { type: "wireguard" }, fields: [{ key: "file", label: I18n.t("Fichier"), file: "conf" }] },
        { id: "wg", label: I18n.t("WireGuard (saisie manuelle)"), hint: I18n.t("Clés, adresse et serveur"), plugin: "wireguard", pkgs: "wireguard-tools",
          set: { type: "wireguard" }, fields: [
            { key: "server", label: I18n.t("Serveur"), hint: "vpn.example.com:51820" },
            { key: "publicKey", label: I18n.t("Clé publique du serveur") },
            { key: "privateKey", label: I18n.t("Clé privée"), secret: true, optional: true, hint: I18n.t("Vide : en créer une") },
            { key: "psk", label: I18n.t("Clé partagée"), secret: true, optional: true, hint: I18n.t("Facultatif") },
            { key: "address", label: I18n.t("Adresse de ce PC"), hint: "10.0.0.2/32" },
            { key: "dns", label: I18n.t("Serveurs DNS"), optional: true, hint: I18n.t("Facultatif") },
            { key: "allowedIps", label: I18n.t("Réseaux accessibles"), optional: true, hint: "0.0.0.0/0, ::/0" }] },
        { id: "ikev2", label: "IKEv2 / IPsec", hint: "strongSwan", plugin: "strongswan", pkgs: "networkmanager-strongswan strongswan",
          set: { type: "ikev2" }, fields: [fServer, fUser, fPass,
            { key: "ca", label: I18n.t("Certificat du serveur"), optional: true, file: "cert", hint: I18n.t("Facultatif") }] },
        { id: "l2tp", label: "L2TP / IPsec", hint: "", plugin: "l2tp", pkgs: "networkmanager-l2tp strongswan xl2tpd",
          set: { type: "l2tp" }, fields: [fServer, fUser, fPass,
            { key: "psk", label: I18n.t("Clé partagée"), secret: true, optional: true, hint: I18n.t("Vide : L2TP sans IPsec, non chiffré") }] },
        { id: "sstp", label: "SSTP", hint: "Microsoft", plugin: "sstp", pkgs: "network-manager-sstp",
          set: { type: "sstp" }, fields: [fServer, fUser, fPass] },
        { id: "anyconnect", label: "Cisco AnyConnect", hint: "OpenConnect, ocserv", plugin: "openconnect", pkgs: "networkmanager-openconnect",
          set: { type: "openconnect", protocol: "anyconnect" }, fields: [fServer] },
        { id: "gp", label: "Palo Alto GlobalProtect", hint: "OpenConnect", plugin: "openconnect", pkgs: "networkmanager-openconnect",
          set: { type: "openconnect", protocol: "gp" }, fields: [fServer] },
        { id: "fortinet", label: "Fortinet SSL VPN", hint: "OpenConnect", plugin: "openconnect", pkgs: "networkmanager-openconnect",
          set: { type: "openconnect", protocol: "fortinet" }, fields: [fServer] },
        { id: "pulse", label: "Ivanti / Pulse Connect Secure", hint: "OpenConnect", plugin: "openconnect", pkgs: "networkmanager-openconnect",
          set: { type: "openconnect", protocol: "pulse" }, fields: [fServer] },
        { id: "nc", label: "Juniper Network Connect", hint: "OpenConnect", plugin: "openconnect", pkgs: "networkmanager-openconnect",
          set: { type: "openconnect", protocol: "nc" }, fields: [fServer] },
        { id: "f5", label: "F5 BIG-IP", hint: "OpenConnect", plugin: "openconnect", pkgs: "networkmanager-openconnect",
          set: { type: "openconnect", protocol: "f5" }, fields: [fServer] },
        { id: "array", label: "Array Networks", hint: "OpenConnect", plugin: "openconnect", pkgs: "networkmanager-openconnect",
          set: { type: "openconnect", protocol: "array" }, fields: [fServer] },
        { id: "vpnc", label: "Cisco IPsec", hint: "vpnc", plugin: "vpnc", pkgs: "networkmanager-vpnc",
          set: { type: "vpnc" }, fields: [fServer,
            { key: "group", label: I18n.t("Groupe") },
            { key: "psk", label: I18n.t("Secret du groupe"), secret: true }, fUser, fPass] },
        { id: "pptp", label: "PPTP", hint: I18n.t("Ancien et peu sûr : à éviter si possible"), plugin: "pptp", pkgs: "networkmanager-pptp",
          set: { type: "pptp" }, fields: [fServer, fUser, fPass] }
    ]
    readonly property var services: ({ openvpn: "OpenVPN", wireguard: "WireGuard", strongswan: "IKEv2 / IPsec", l2tp: "L2TP / IPsec",
        sstp: "SSTP", openconnect: "OpenConnect", vpnc: "Cisco IPsec", pptp: "PPTP" })
    readonly property bool ready: form !== null && plugins.includes(form.plugin)
    readonly property bool complete: form !== null && form.fields.every(f => f.optional || (values[f.key] ?? "").trim() !== "")

    function refresh(): void {
        list.run(["sh", "-c", "ls /usr/lib/NetworkManager/VPN 2>/dev/null | sed -n 's/^nm-\\(.*\\)-service\\.name$/\\1/p'; command -v wg >/dev/null && echo wireguard; echo ---; "
            + "nmcli -t -f UUID,TYPE,ACTIVE,NAME connection show | grep -E '^[^:]*:(vpn|wireguard):' | while IFS= read -r l; do "
            + "case $l in *:vpn:*) s=$(nmcli -g vpn.service-type connection show \"${l%%:*}\");; *) s=wireguard;; esac; printf '%s:%s\\n' \"${s##*.}\" \"$l\"; done"]);
        ts.run(["sh", "-c", "command -v tailscale >/dev/null || { echo '{\"missing\":true}'; exit; }; "
            + "s=$(tailscale status --json 2>/dev/null) && p=$(tailscale debug prefs 2>/dev/null) || { echo '{\"stopped\":true}'; exit; }; "
            + "printf '{\"status\":%s,\"prefs\":%s}' \"$s\" \"$p\""]);
        zt.run(["sh", "-c", "command -v zerotier-cli >/dev/null || { echo '{\"missing\":true}'; exit; }; "
            + "systemctl is-active -q zerotier-one || { echo '{\"stopped\":true}'; exit; }; "
            + "i=$(zerotier-cli -j info 2>/dev/null) && n=$(zerotier-cli -j listnetworks 2>/dev/null) || { echo '{\"denied\":true}'; exit; }; "
            + "printf '{\"info\":%s,\"networks\":%s}' \"$i\" \"$n\""]);
    }
    Component.onCompleted: refresh()
    Timer { interval: 4000; running: root.visible; repeat: true; onTriggered: if (!list.running && !ts.running && !zt.running) root.refresh() }

    Cmd {
        id: list
        onDone: out => {
            const [p, v] = out.split("---\n");
            root.plugins = p.split("\n").filter(l => l);
            const next = (v ?? "").split("\n").filter(l => l).map(l => {
                const q = l.split(":");
                return { service: q[0], uuid: q[1], type: q[2], active: q[3] === "yes",
                         name: q.slice(4).join(":").replace(/\\(.)/g, "$1") };
            });
            // Keep the same rows when nothing changed, so that a click is never lost
            if (JSON.stringify(next) !== JSON.stringify(root.vpns)) root.vpns = next;
        }
    }

    // ---- Connect, disconnect, delete
    function toggle(v: var): void {
        if (conn.running) return;
        root.msg = "";
        if (v.active) { conn.run(["nmcli", "connection", "down", "uuid", v.uuid]); return; }
        if (v.service === "openconnect") { root.ask(v.uuid, v.name); return; }
        root.connecting = v.uuid;
        conn.run(["env", "LC_ALL=C", "nmcli", "connection", "up", "uuid", v.uuid]);
    }
    // Asks for the missing passwords or codes in the built-in terminal
    function ask(uuid: string, name: string): void { Terminal.run(name, "nmcli --ask connection up uuid " + uuid); }
    Cmd {
        id: conn
        onDone: (out, code) => {
            const v = root.vpns.find(x => x.uuid === root.connecting);
            root.connecting = "";
            if (code !== 0) {
                if (v && /secret|password/i.test(err)) root.ask(v.uuid, v.name);
                else root.msg = err.trim();
            }
            root.refresh();
        }
    }
    Cmd { id: del; onDone: (out, code) => { root.msg = code === 0 ? "" : err.trim(); root.refresh(); } }

    // ---- Add
    function install(t: var): void {
        Terminal.run(t.label, "sudo pacman -S --needed " + t.pkgs);
    }
    function choose(id: string): void {
        root.msg = "";
        root.values = {};
        root.form = root.types.find(t => t.id === id);
        if (!root.ready) root.install(root.form);
    }
    function setValue(key: string, text: string): void {
        const v = Object.assign({}, root.values);
        v[key] = text;
        root.values = v;
    }
    function submit(): void {
        if (!root.ready || !root.complete || add.running) return;
        root.msg = "";
        add.run([Quickshell.env("HOME") + "/.local/bin/qs-vpn", "add"],
            JSON.stringify(Object.assign({}, root.values, root.form.set)) + "\n");
    }
    Cmd {
        id: add
        onDone: (out, code) => {
            if (code !== 0) { root.msg = err.trim(); return; }
            const key = JSON.parse(out).publicKey;
            root.msg = key ? I18n.t("VPN ajouté. Clé publique de ce PC, à donner au serveur : %1", [key]) : I18n.t("VPN ajouté.");
            root.form = null;
            root.values = {};
            root.refresh();
        }
    }
    property var fileTarget: null      // text field waiting for a file
    function pickFile(kind: string, field: var): void {
        root.fileTarget = field;
        const names = kind === "ovpn" ? "-name '*.ovpn'" : kind === "conf" ? "-name '*.conf'" : "\\( -name '*.pem' -o -name '*.crt' -o -name '*.cer' \\)";
        const filter = kind === "conf" ? " -exec grep -qi '^\\[Interface\\]' {} \\;" : "";
        files.run(["sh", "-c", "find \"$(xdg-user-dir DOWNLOAD)\" \"$HOME\" -maxdepth 2 -type f " + names + filter + " -print 2>/dev/null | sort -u | head -50"]);
    }
    Cmd {
        id: files
        onDone: out => {
            const target = root.fileTarget;
            ShellState.askPick(I18n.t("Choisir un fichier"),
                out.split("\n").filter(f => f).map(f => ({ value: f, label: f.split("/").pop(), hint: f })), "",
                f => { if (target) target.text = f; });
        }
    }

    CcCard {
        width: root.width
        title: I18n.t("VPN")
        hint: root.msg !== "" ? root.msg
            : root.vpns.length === 0 ? I18n.t("Aucun VPN. Ajoute-en un : OpenVPN, WireGuard, IKEv2, L2TP, SSTP, AnyConnect…") : ""
        Repeater {
            model: root.vpns
            CcRow {
                id: vpnRow
                required property var modelData
                icon: "󰖂"
                label: modelData.name
                hint: root.connecting === modelData.uuid ? I18n.t("Connexion…") : (root.services[modelData.service] ?? modelData.service)
                Row {
                    spacing: 10
                    CcButton {
                        anchors.verticalCenter: parent.verticalCenter
                        icon: "󰩹"
                        onClicked: ShellState.askConfirm(I18n.t("Supprimer ce VPN ?"), vpnRow.modelData.name, I18n.t("Supprimer"),
                            () => del.run(["nmcli", "connection", "delete", "uuid", vpnRow.modelData.uuid]))
                    }
                    Toggle {
                        anchors.verticalCenter: parent.verticalCenter
                        checked: vpnRow.modelData.active || root.connecting === vpnRow.modelData.uuid
                        onToggled: root.toggle(vpnRow.modelData)
                    }
                }
            }
        }
        CcRow {
            icon: "󰐕"
            label: I18n.t("Ajouter un VPN…")
            clickable: true
            separator: false
            onClicked: ShellState.askPick(I18n.t("Type de VPN"),
                root.types.map(t => ({ value: t.id, label: t.label, hint: root.plugins.includes(t.plugin) ? t.hint : I18n.t("Client à installer") })),
                "", id => root.choose(id))
        }
    }

    // ---- New VPN form
    CcCard {
        width: root.width
        visible: root.form !== null
        title: root.form?.label ?? ""
        hint: root.form?.set.type === "openconnect" ? I18n.t("L'identifiant et le mot de passe sont demandés à la connexion.") : ""
        Repeater {
            model: root.form ? [{ key: "name", label: I18n.t("Nom"), optional: true, hint: I18n.t("Facultatif") }].concat(root.form.fields) : []
            CcRow {
                id: fieldRow
                required property var modelData
                label: modelData.label
                Row {
                    spacing: 8
                    CcField {
                        id: field
                        width: 300
                        placeholder: fieldRow.modelData.hint ?? ""
                        password: fieldRow.modelData.secret ?? false
                        revealable: password
                        onTextChanged: root.setValue(fieldRow.modelData.key, text)
                        onAccepted: root.submit()
                    }
                    CcButton {
                        visible: fieldRow.modelData.file !== undefined
                        anchors.verticalCenter: parent.verticalCenter
                        text: I18n.t("Choisir…")
                        onClicked: root.pickFile(fieldRow.modelData.file, field)
                    }
                }
            }
        }
        CcRow {
            separator: false
            label: root.ready ? "" : I18n.t("Le client de ce VPN n'est pas installé")
            Row {
                spacing: 8
                CcButton { text: I18n.t("Annuler"); onClicked: { root.form = null; root.values = {}; root.msg = ""; } }
                CcButton { visible: !root.ready; primary: true; text: I18n.t("Installer"); onClicked: root.install(root.form) }
                CcButton { visible: root.ready; primary: true; enabled: root.complete; busy: add.running; text: I18n.t("Ajouter"); onClicked: root.submit() }
            }
        }
    }

    // ---- Tailscale
    property var tail: ({})            // { missing } | { stopped } | { status, prefs }
    property string tailMsg: ""
    readonly property string tailState: tail.status?.BackendState ?? ""
    readonly property bool tailSigned: tailState === "Running" || tailState === "Stopped" || tailState === "Starting"
    readonly property var exitNodes: Object.values(tail.status?.Peer ?? {}).filter(p => p.ExitNodeOption)
    readonly property var exitNode: exitNodes.find(p => p.ExitNode)
    readonly property string operatorCmd: "sudo tailscale set --operator=\"$(id -un)\""

    Cmd {
        id: ts
        onDone: out => { try { root.tail = JSON.parse(out); } catch (e) { root.tail = { stopped: true }; } }
    }
    function tailscale(args: var): void {
        if (tsAct.running) return;
        root.tailMsg = "";
        tsAct.run(["tailscale"].concat(args));
    }
    Cmd {
        id: tsAct
        onDone: (out, code) => {
            if (code !== 0) {
                // Changing settings without root needs this user to be the Tailscale operator
                if (/access denied|operator/i.test(err)) {
                    root.tailMsg = I18n.t("Autorise ce compte à gérer Tailscale, puis réessaie.");
                    Terminal.run("Tailscale", root.operatorCmd);
                } else root.tailMsg = err.trim();
            }
            root.refresh();
        }
    }
    function login(): void {
        if (tsLogin.running) return;
        const server = loginServer.text.trim();
        root.tailMsg = I18n.t("Termine la connexion dans le navigateur.");
        tsLogin.run([Quickshell.env("HOME") + "/.local/bin/qs-vpn", "tailscale-login"].concat(server ? [server] : []));
    }
    Cmd {
        id: tsLogin
        onDone: (out, code) => {
            root.tailMsg = code === 0 ? "" : err.trim();
            if (code !== 0 && /access denied|operator/i.test(err)) {
                root.tailMsg = I18n.t("Autorise ce compte à gérer Tailscale, puis réessaie.");
                Terminal.run("Tailscale", root.operatorCmd);
            }
            root.refresh();
        }
    }

    CcCard {
        width: root.width
        title: "Tailscale"
        hint: root.tailMsg

        CcRow {
            visible: root.tail.missing === true || root.tail.stopped === true
            icon: "󰖂"
            label: root.tail.missing ? I18n.t("Tailscale n'est pas installé") : I18n.t("Le service Tailscale est arrêté")
            separator: false
            CcButton {
                primary: true
                text: root.tail.missing ? I18n.t("Installer") : I18n.t("Démarrer")
                onClicked: Terminal.run("Tailscale", (root.tail.missing ? "sudo pacman -S --needed tailscale && " : "")
                    + "sudo systemctl enable --now tailscaled && " + root.operatorCmd)
            }
        }

        // Signed out
        CcRow {
            visible: root.tail.status !== undefined && !root.tailSigned
            icon: "󰒍"
            label: I18n.t("Serveur personnalisé")
            hint: I18n.t("Pour Headscale. Vide : serveur de Tailscale.")
            CcField { id: loginServer; width: 300; placeholder: "https://headscale.example.com" }
        }
        CcRow {
            visible: root.tail.status !== undefined && !root.tailSigned
            icon: "󰖂"
            label: I18n.t("Aucun compte connecté")
            separator: false
            CcButton { primary: true; busy: tsLogin.running; text: I18n.t("Se connecter"); onClicked: root.login() }
        }

        // Signed in
        CcRow {
            visible: root.tailSigned
            icon: "󰖂"
            label: root.tail.status?.CurrentTailnet?.Name ?? "Tailscale"
            hint: root.tailState === "Running" ? (root.tail.status?.Self?.TailscaleIPs ?? []).join(" · ") : I18n.t("Désactivé")
            Toggle {
                checked: root.tailState !== "Stopped"
                onToggled: root.tailscale([root.tailState === "Stopped" ? "up" : "down"])
            }
        }
        CcRow {
            visible: root.tailSigned
            icon: "󰩠"
            label: I18n.t("Nœud de sortie")
            hint: I18n.t("Fait passer tout le trafic Internet par un autre appareil.")
            value: root.exitNode?.HostName ?? I18n.t("Aucun")
            clickable: true
            onClicked: ShellState.askPick(I18n.t("Nœud de sortie"),
                [{ value: "", label: I18n.t("Aucun") }].concat(root.exitNodes.map(p => ({
                    value: p.TailscaleIPs[0], label: p.HostName, hint: p.Online ? p.TailscaleIPs[0] : I18n.t("Hors ligne") }))),
                root.exitNode?.TailscaleIPs[0] ?? "", ip => root.tailscale(["set", "--exit-node=" + ip]))
        }
        CcRow {
            visible: root.tailSigned && root.exitNode !== undefined
            icon: "󰈀"
            label: I18n.t("Garder l'accès au réseau local")
            Toggle {
                checked: root.tail.prefs?.ExitNodeAllowLANAccess ?? false
                onToggled: root.tailscale(["set", "--exit-node-allow-lan-access=" + !checked])
            }
        }
        CcRow {
            visible: root.tailSigned
            icon: "󰑩"
            label: I18n.t("Accepter les sous-réseaux partagés")
            Toggle {
                checked: root.tail.prefs?.RouteAll ?? false
                onToggled: root.tailscale(["set", "--accept-routes=" + !checked])
            }
        }
        CcRow {
            visible: root.tailSigned
            icon: "󰇖"
            label: I18n.t("Utiliser le DNS de Tailscale")
            Toggle {
                checked: root.tail.prefs?.CorpDNS ?? false
                onToggled: root.tailscale(["set", "--accept-dns=" + !checked])
            }
        }
        CcRow {
            visible: root.tailSigned
            icon: "󰒃"
            label: I18n.t("Bloquer les connexions entrantes")
            Toggle {
                checked: root.tail.prefs?.ShieldsUp ?? false
                onToggled: root.tailscale(["set", "--shields-up=" + !checked])
            }
        }
        CcRow {
            visible: root.tailSigned
            icon: "󰍃"
            label: I18n.t("Se déconnecter du compte")
            clickable: true
            separator: false
            onClicked: ShellState.askConfirm(I18n.t("Se déconnecter de Tailscale ?"),
                I18n.t("Ce PC quitte le réseau Tailscale ; il faudra se reconnecter dans le navigateur."),
                I18n.t("Se déconnecter"), () => root.tailscale(["logout"]))
        }
    }

    // ---- ZeroTier
    property var zero: ({})            // { missing } | { stopped } | { denied } | { info, networks }
    property var zeroNets: []
    property string zeroMsg: ""
    readonly property bool zeroOn: zero.info !== undefined
    readonly property var zeroStates: ({ OK: I18n.t("Connecté"), REQUESTING_CONFIGURATION: I18n.t("Connexion…"),
        ACCESS_DENIED: I18n.t("En attente : autorise ce PC dans l'administration du réseau"), NOT_FOUND: I18n.t("Réseau introuvable") })

    Cmd {
        id: zt
        onDone: out => {
            try { root.zero = JSON.parse(out); } catch (e) { root.zero = { stopped: true }; }
            const nets = (root.zero.networks ?? []).map(n => ({ id: n.id, name: n.name, status: n.status,
                ips: n.assignedAddresses, dns: n.allowDNS, all: n.allowDefault }));
            if (JSON.stringify(nets) !== JSON.stringify(root.zeroNets)) root.zeroNets = nets;
        }
    }
    function zerotier(args: var): void {
        if (ztAct.running) return;
        root.zeroMsg = "";
        ztAct.run(args);
    }
    Cmd { id: ztAct; onDone: (out, code) => { if (code !== 0) root.zeroMsg = (err.trim() || out.trim()); root.refresh(); } }
    function joinZero(): void {
        const id = zeroId.text.trim().toLowerCase();
        if (!/^[0-9a-f]{16}$/.test(id)) { root.zeroMsg = I18n.t("L'identifiant d'un réseau ZeroTier compte 16 caractères (0-9, a-f)."); return; }
        root.zerotier(["zerotier-cli", "join", id]);
        zeroId.text = "";
    }

    CcCard {
        width: root.width
        title: "ZeroTier"
        hint: root.zeroMsg

        CcRow {
            visible: !root.zeroOn && Object.keys(root.zero).length > 0
            icon: "󰖂"
            label: root.zero.missing ? I18n.t("ZeroTier n'est pas installé")
                : root.zero.denied ? I18n.t("Ce compte ne peut pas encore gérer ZeroTier") : I18n.t("Le service ZeroTier est arrêté")
            separator: false
            CcButton {
                primary: true
                text: root.zero.missing ? I18n.t("Installer") : root.zero.denied ? I18n.t("Autoriser") : I18n.t("Démarrer")
                onClicked: Terminal.run("ZeroTier", "\"$HOME/.local/bin/qs-vpn\" zerotier-setup")
            }
        }
        CcRow {
            visible: root.zeroOn
            icon: "󰖂"
            label: I18n.t("Service ZeroTier")
            hint: I18n.t("Identifiant de ce PC : %1", [root.zero.info?.address ?? ""])
            Row {
                spacing: 10
                CcButton {
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "󰆏"
                    onClicked: Quickshell.execDetached(["wl-copy", root.zero.info.address])
                }
                Toggle {
                    anchors.verticalCenter: parent.verticalCenter
                    checked: root.zeroOn
                    onToggled: root.zerotier(["systemctl", "disable", "--now", "zerotier-one"])
                }
            }
        }
        Repeater {
            model: root.zeroOn ? root.zeroNets : []
            Column {
                id: net
                required property var modelData
                width: parent.width
                CcRow {
                    icon: "󰛳"
                    label: net.modelData.name || net.modelData.id
                    hint: [root.zeroStates[net.modelData.status] ?? net.modelData.status].concat(net.modelData.ips).join(" · ")
                    CcButton {
                        icon: "󰩹"
                        onClicked: ShellState.askConfirm(I18n.t("Quitter ce réseau ?"), net.modelData.name || net.modelData.id,
                            I18n.t("Quitter"), () => root.zerotier(["zerotier-cli", "leave", net.modelData.id]))
                    }
                }
                CcRow {
                    icon: "󰇖"
                    label: I18n.t("Utiliser le DNS de ce réseau")
                    Toggle {
                        checked: net.modelData.dns
                        onToggled: root.zerotier(["zerotier-cli", "set", net.modelData.id, "allowDNS=" + (checked ? 0 : 1)])
                    }
                }
                CcRow {
                    icon: "󰩠"
                    label: I18n.t("Faire passer tout le trafic par ce réseau")
                    Toggle {
                        checked: net.modelData.all
                        onToggled: root.zerotier(["zerotier-cli", "set", net.modelData.id, "allowDefault=" + (checked ? 0 : 1)])
                    }
                }
            }
        }
        CcRow {
            visible: root.zeroOn
            icon: "󰐕"
            label: I18n.t("Rejoindre un réseau")
            separator: false
            Row {
                spacing: 8
                CcField { id: zeroId; width: 220; placeholder: I18n.t("Identifiant du réseau"); onAccepted: root.joinZero() }
                CcButton { anchors.verticalCenter: parent.verticalCenter; primary: true; text: I18n.t("Rejoindre"); onClicked: root.joinZero() }
            }
        }
    }
}
