import QtQuick
import Quickshell

// Network page: VPN profiles (every NetworkManager VPN type) and ZeroTier; Tailscale and NetBird have their own files.
// Profiles are created by bin/qs-vpn. Only what is installed is shown (install.sh --apps adds the rest).
Column {
    id: root
    spacing: 16
    visible: plugins.length > 0 || vpns.length > 0 || tailscale.shown || netbird.shown || zeroShown

    property var vpns: []           // [{ uuid, name, type, service, active }]
    property var plugins: []        // installed NetworkManager plugins ("openvpn", "l2tp"…)
    property var form: null         // entry of `types` being filled in
    property var values: ({})       // form contents
    property string msg: ""
    property string connecting: ""  // uuid being connected

    // ---- Form fields shared by several types
    readonly property var fServer: ({ key: "server", label: I18n.t("SERVER"), hint: "vpn.example.com" })
    readonly property var fUser: ({ key: "user", label: I18n.t("USERNAME") })
    readonly property var fPass: ({ key: "password", label: I18n.t("PWD"), secret: true, optional: true, hint: I18n.t("VPN_PWD_EMPTY_HINT") })

    // `plugin`: NetworkManager plugin needed, `set`: fixed values
    readonly property var types: [
        { id: "openvpn", label: "OpenVPN", hint: I18n.t("VPN_FILE_OVPN"), plugin: "openvpn",
          set: { type: "openvpn" }, fields: [
            { key: "file", label: I18n.t("FILE"), file: "ovpn" },
            { key: "user", label: I18n.t("USERNAME"), optional: true, hint: I18n.t("OPTIONAL") }, fPass] },
        { id: "wgfile", label: "WireGuard", hint: I18n.t("VPN_FILE_CONF"), plugin: "wireguard",
          set: { type: "wireguard" }, fields: [{ key: "file", label: I18n.t("FILE"), file: "conf" }] },
        { id: "wg", label: I18n.t("VPN_WG_MANUAL"), hint: I18n.t("VPN_WG_MANUAL_HINT"), plugin: "wireguard",
          set: { type: "wireguard" }, fields: [
            { key: "server", label: I18n.t("SERVER"), hint: "vpn.example.com:51820" },
            { key: "publicKey", label: I18n.t("VPN_SERVER_PUB_KEY") },
            { key: "privateKey", label: I18n.t("VPN_PRIVATE_KEY"), secret: true, optional: true, hint: I18n.t("VPN_PRIVATE_KEY_EMPTY_HINT") },
            { key: "psk", label: I18n.t("VPN_PSK"), secret: true, optional: true, hint: I18n.t("OPTIONAL") },
            { key: "address", label: I18n.t("VPN_PC_ADDR"), hint: "10.0.0.2/32" },
            { key: "dns", label: I18n.t("DNS_SERVERS"), optional: true, hint: I18n.t("OPTIONAL") },
            { key: "allowedIps", label: I18n.t("VPN_ALLOWED_NETS"), optional: true, hint: "0.0.0.0/0, ::/0" }] },
        { id: "ikev2", label: "IKEv2 / IPsec", hint: "strongSwan", plugin: "strongswan",
          set: { type: "ikev2" }, fields: [fServer, fUser, fPass,
            { key: "ca", label: I18n.t("VPN_SERVER_CERT"), optional: true, file: "cert", hint: I18n.t("OPTIONAL") }] },
        { id: "l2tp", label: "L2TP / IPsec", hint: "", plugin: "l2tp",
          set: { type: "l2tp" }, fields: [fServer, fUser, fPass,
            { key: "psk", label: I18n.t("VPN_PSK"), secret: true, optional: true, hint: I18n.t("VPN_L2TP_NO_IPSEC_HINT") }] },
        { id: "sstp", label: "SSTP", hint: "Microsoft", plugin: "sstp",
          set: { type: "sstp" }, fields: [fServer, fUser, fPass] },
        { id: "anyconnect", label: "Cisco AnyConnect", hint: "OpenConnect, ocserv", plugin: "openconnect",
          set: { type: "openconnect", protocol: "anyconnect" }, fields: [fServer] },
        { id: "gp", label: "Palo Alto GlobalProtect", hint: "OpenConnect", plugin: "openconnect",
          set: { type: "openconnect", protocol: "gp" }, fields: [fServer] },
        { id: "fortinet", label: "Fortinet SSL VPN", hint: "OpenConnect", plugin: "openconnect",
          set: { type: "openconnect", protocol: "fortinet" }, fields: [fServer] },
        { id: "pulse", label: "Ivanti / Pulse Connect Secure", hint: "OpenConnect", plugin: "openconnect",
          set: { type: "openconnect", protocol: "pulse" }, fields: [fServer] },
        { id: "nc", label: "Juniper Network Connect", hint: "OpenConnect", plugin: "openconnect",
          set: { type: "openconnect", protocol: "nc" }, fields: [fServer] },
        { id: "f5", label: "F5 BIG-IP", hint: "OpenConnect", plugin: "openconnect",
          set: { type: "openconnect", protocol: "f5" }, fields: [fServer] },
        { id: "array", label: "Array Networks", hint: "OpenConnect", plugin: "openconnect",
          set: { type: "openconnect", protocol: "array" }, fields: [fServer] },
        { id: "vpnc", label: "Cisco IPsec", hint: "vpnc", plugin: "vpnc",
          set: { type: "vpnc" }, fields: [fServer,
            { key: "group", label: I18n.t("GROUP") },
            { key: "psk", label: I18n.t("VPN_GROUP_SECRET"), secret: true }, fUser, fPass] },
        { id: "pptp", label: "PPTP", hint: I18n.t("VPN_PPTP_HINT"), plugin: "pptp",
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
        zt.run(["sh", "-c", "command -v zerotier-cli >/dev/null || { echo '{\"missing\":true}'; exit; }; "
            + "systemctl is-active -q zerotier-one || { echo '{\"stopped\":true}'; exit; }; "
            + "i=$(zerotier-cli -j info 2>/dev/null) && n=$(zerotier-cli -j listnetworks 2>/dev/null) || { echo '{\"denied\":true}'; exit; }; "
            + "printf '{\"info\":%s,\"networks\":%s}' \"$i\" \"$n\""]);
    }
    Component.onCompleted: refresh()
    Timer { interval: 4000; running: root.parent?.visible ?? false; repeat: true; onTriggered: if (!list.running && !zt.running) root.refresh() }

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

    // ---- Change a profile
    property var edited: null          // what qs-vpn show tells of it
    property var edits: ({})           // what was changed
    readonly property string helper: Quickshell.env("HOME") + "/.local/bin/qs-vpn"
    function change(key: string, value: var): void {
        const e = Object.assign({}, root.edits);
        e[key] = value;
        root.edits = e;
    }
    function closeEdit(): void { root.edited = null; root.edits = {}; root.msg = ""; }
    function saveEdit(): void {
        if (save.running) return;
        root.msg = "";
        save.run([root.helper, "edit"], JSON.stringify(Object.assign({ uuid: root.edited.uuid }, root.edits)) + "\n");
    }
    Cmd {
        id: showOne
        onDone: (out, code) => {
            if (code !== 0) { root.msg = err.trim(); return; }
            root.form = null;
            root.edits = {};
            root.edited = JSON.parse(out);
        }
    }
    Cmd { id: save; onDone: (out, code) => { if (code === 0) root.closeEdit(); else root.msg = err.trim(); root.refresh(); } }

    // ---- Add
    function choose(id: string): void {
        root.closeEdit();
        root.values = {};
        root.form = root.types.find(t => t.id === id);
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
            root.msg = key ? I18n.t("VPN_ADDED_PUB_KEY_X", [key]) : I18n.t("VPN_ADDED");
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
            ShellState.askPick(I18n.t("CHOOSE_FILE"),
                out.split("\n").filter(f => f).map(f => ({ value: f, label: f.split("/").pop(), hint: f })), "",
                f => { if (target) target.text = f; });
        }
    }

    CcCard {
        width: root.width
        visible: root.plugins.length > 0 || root.vpns.length > 0
        title: I18n.t("VPN")
        hint: root.msg
        Repeater {
            model: root.vpns
            CcRow {
                id: vpnRow
                required property var modelData
                icon: "󰖂"
                label: modelData.name
                hint: root.connecting === modelData.uuid ? I18n.t("CONNECTING") : (root.services[modelData.service] ?? modelData.service)
                Row {
                    spacing: 10
                    CcButton {
                        anchors.verticalCenter: parent.verticalCenter
                        icon: "󰏫"
                        onClicked: if (root.edited?.uuid === vpnRow.modelData.uuid) root.closeEdit();
                            else if (!showOne.running) showOne.run([root.helper, "show", vpnRow.modelData.uuid])
                    }
                    CcButton {
                        anchors.verticalCenter: parent.verticalCenter
                        icon: "󰩹"
                        onClicked: ShellState.askConfirm(I18n.t("VPN_DELETE_ASK"), vpnRow.modelData.name, I18n.t("DELETE"),
                            () => { root.closeEdit(); del.run(["nmcli", "connection", "delete", "uuid", vpnRow.modelData.uuid]); })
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
            visible: root.plugins.length > 0
            icon: "󰐕"
            label: I18n.t("VPN_ADD_BTN")
            clickable: true
            separator: false
            onClicked: ShellState.askPick(I18n.t("VPN_TYPE"),
                root.types.filter(t => root.plugins.includes(t.plugin)).map(t => ({ value: t.id, label: t.label, hint: t.hint })),
                "", id => root.choose(id))
        }
    }

    // ---- Profile being changed
    CcCard {
        width: root.width
        visible: root.edited !== null
        title: root.edited ? I18n.t("EDIT") + " · " + root.edited.name : ""
        Repeater {
            model: !root.edited ? [] : [
                { key: "name", label: I18n.t("NAME") },
                { key: "server", label: I18n.t("SERVER") },
                { key: "user", label: I18n.t("USERNAME") },
                { key: "allowedIps", label: I18n.t("VPN_ALLOWED_NETS") }].filter(f => root.edited[f.key] !== undefined)
                .concat(root.edited.password ? [{ key: "password", label: I18n.t("PWD"), secret: true, hint: I18n.t("VPN_PWD_KEEP_HINT") }] : [])
            CcRow {
                id: editRow
                required property var modelData
                label: modelData.label
                CcField {
                    width: 300
                    placeholder: editRow.modelData.hint ?? ""
                    password: editRow.modelData.secret ?? false
                    revealable: password
                    Component.onCompleted: text = root.edited[editRow.modelData.key] === true ? "" : root.edited[editRow.modelData.key]
                    input.onTextEdited: root.change(editRow.modelData.key, text)
                    onAccepted: root.saveEdit()
                }
            }
        }
        CcRow {
            visible: root.edited?.canAuto ?? false
            label: I18n.t("VPN_AUTO")
            Toggle { checked: root.edits.auto ?? root.edited?.auto ?? false; onToggled: root.change("auto", !checked) }
        }
        CcRow {
            visible: root.edited?.split !== undefined
            label: I18n.t("VPN_SPLIT")
            hint: I18n.t("VPN_SPLIT_HINT")
            Toggle { checked: root.edits.split ?? root.edited?.split ?? false; onToggled: root.change("split", !checked) }
        }
        CcRow {
            separator: false
            label: ""
            Row {
                spacing: 8
                CcButton { text: I18n.t("CANCEL"); onClicked: root.closeEdit() }
                CcButton { primary: true; busy: save.running; text: I18n.t("SAVE"); onClicked: root.saveEdit() }
            }
        }
    }

    // ---- New VPN form
    CcCard {
        width: root.width
        visible: root.form !== null
        title: root.form?.label ?? ""
        hint: root.form?.set.type === "openconnect" ? I18n.t("VPN_ASK_ON_CONNECT_HINT") : ""
        Repeater {
            model: root.form ? [{ key: "name", label: I18n.t("NAME"), optional: true, hint: I18n.t("OPTIONAL") }].concat(root.form.fields) : []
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
                        text: I18n.t("CHOOSE_BTN")
                        onClicked: root.pickFile(fieldRow.modelData.file, field)
                    }
                }
            }
        }
        CcRow {
            separator: false
            label: ""
            Row {
                spacing: 8
                CcButton { text: I18n.t("CANCEL"); onClicked: { root.form = null; root.values = {}; root.msg = ""; } }
                CcButton { primary: true; enabled: root.complete; busy: add.running; text: I18n.t("ADD"); onClicked: root.submit() }
            }
        }
    }

    CcTailscale { id: tailscale; width: root.width; live: root.parent?.visible ?? false }
    CcNetBird { id: netbird; width: root.width; live: root.parent?.visible ?? false }

    // ---- ZeroTier
    property var zero: ({})            // { missing } | { stopped } | { denied } | { info, networks }
    property var zeroNets: []
    property string zeroMsg: ""
    readonly property bool zeroShown: Object.keys(zero).length > 0 && !zero.missing
    readonly property bool zeroOn: zero.info !== undefined
    readonly property var zeroStates: ({ OK: I18n.t("CONNECTED"), REQUESTING_CONFIGURATION: I18n.t("CONNECTING"),
        ACCESS_DENIED: I18n.t("ZT_WAITING_APPROVAL"), NOT_FOUND: I18n.t("ZT_NET_NOT_FOUND") })

    Cmd {
        id: zt
        onDone: out => {
            try { root.zero = JSON.parse(out); } catch (e) { root.zero = { stopped: true }; }
            const nets = (root.zero.networks ?? []).map(n => ({ id: n.id, name: n.name, status: n.status,
                ips: n.assignedAddresses, dns: n.allowDNS, all: n.allowDefault, managed: n.allowManaged, global: n.allowGlobal }));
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
        if (!/^[0-9a-f]{16}$/.test(id)) { root.zeroMsg = I18n.t("ERR_ZT_ID_FORMAT"); return; }
        root.zerotier(["zerotier-cli", "join", id]);
        zeroId.text = "";
    }

    CcCard {
        width: root.width
        visible: root.zeroShown
        title: "ZeroTier"
        hint: root.zeroMsg

        CcRow {
            visible: !root.zeroOn
            icon: "󰖂"
            label: root.zero.denied ? I18n.t("ERR_ZT_NOT_ALLOWED") : I18n.t("ERR_ZT_SERVICE_STOPPED")
            separator: false
            CcButton {
                primary: true
                text: root.zero.denied ? I18n.t("ALLOW") : I18n.t("START")
                onClicked: Terminal.run("ZeroTier", "\"$HOME/.local/bin/qs-vpn\" zerotier-setup")
            }
        }
        CcRow {
            visible: root.zeroOn
            icon: "󰖂"
            label: I18n.t("ZT_SERVICE")
            hint: I18n.t("ZT_PC_ID_X", [root.zero.info?.address ?? ""])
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
                        onClicked: ShellState.askConfirm(I18n.t("ZT_LEAVE_ASK"), net.modelData.name || net.modelData.id,
                            I18n.t("LEAVE"), () => root.zerotier(["zerotier-cli", "leave", net.modelData.id]))
                    }
                }
                CcRow {
                    icon: "󰇖"
                    label: I18n.t("ZT_USE_DNS")
                    Toggle {
                        checked: net.modelData.dns
                        onToggled: root.zerotier(["zerotier-cli", "set", net.modelData.id, "allowDNS=" + (checked ? 0 : 1)])
                    }
                }
                CcRow {
                    icon: "󰑩"
                    label: I18n.t("ZT_MANAGED")
                    Toggle {
                        checked: net.modelData.managed
                        onToggled: root.zerotier(["zerotier-cli", "set", net.modelData.id, "allowManaged=" + (checked ? 0 : 1)])
                    }
                }
                CcRow {
                    visible: net.modelData.managed
                    icon: "󰖟"
                    label: I18n.t("ZT_GLOBAL")
                    Toggle {
                        checked: net.modelData.global
                        onToggled: root.zerotier(["zerotier-cli", "set", net.modelData.id, "allowGlobal=" + (checked ? 0 : 1)])
                    }
                }
                CcRow {
                    icon: "󰩠"
                    label: I18n.t("ZT_ROUTE_ALL")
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
            label: I18n.t("ZT_JOIN_NET")
            separator: false
            Row {
                spacing: 8
                CcField { id: zeroId; width: 220; placeholder: I18n.t("ZT_NET_ID"); onAccepted: root.joinZero() }
                CcButton { anchors.verticalCenter: parent.verticalCenter; primary: true; text: I18n.t("JOIN"); onClicked: root.joinZero() }
            }
        }
    }
}
