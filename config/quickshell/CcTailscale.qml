import QtQuick
import Quickshell

// Network page: Tailscale (or a Headscale server), when it is installed.
CcCard {
    id: root
    property bool live: false          // the page is on screen
    property var tail: ({})            // { missing } | { stopped } | { status, prefs, accounts, lans, forwarding }
    property string msg: ""
    readonly property bool shown: tail.status !== undefined || tail.stopped === true
    readonly property var status: tail.status ?? ({})
    readonly property var prefs: tail.prefs ?? ({})
    readonly property string state: status.BackendState ?? ""
    readonly property bool signedIn: state === "Running" || state === "Stopped" || state === "Starting"
    readonly property bool running: state === "Running"
    readonly property var peers: Object.values(status.Peer ?? {})
    readonly property var exitNodes: peers.filter(p => p.ExitNodeOption)
    readonly property var exitNode: exitNodes.find(p => p.ExitNode)
    readonly property var devices: peers.map(p => ({ name: nameOf(p), ip: p.TailscaleIPs?.[0] ?? "",
        on: running && p.Online, files: running && p.TaildropTarget === 1 })).sort((a, b) => b.on - a.on || a.name.localeCompare(b.name))
    readonly property var allRoutes: ["0.0.0.0/0", "::/0"]
    readonly property var routes: (prefs.AdvertiseRoutes ?? []).filter(r => !allRoutes.includes(r))
    readonly property bool beExit: (prefs.AdvertiseRoutes ?? []).includes("0.0.0.0/0")
    readonly property string helper: Quickshell.env("HOME") + "/.local/bin/qs-vpn"
    readonly property string operatorCmd: "sudo tailscale set --operator=\"$(id -un)\""

    visible: shown
    title: "Tailscale"
    hint: msg

    // Phones are often all called "localhost": the name on the network tells them apart
    function nameOf(p: var): string { return (p.DNSName ?? "").split(".")[0] || p.HostName; }

    function refresh(): void {
        read.run(["sh", "-c", "command -v tailscale >/dev/null || { echo '{\"missing\":true}'; exit; }; "
            + "s=$(tailscale status --json 2>/dev/null) && p=$(tailscale debug prefs 2>/dev/null) || { echo '{\"stopped\":true}'; exit; }; "
            + "a=$(tailscale switch --list --json 2>/dev/null) || a='[]'; "
            // The networks this PC is plugged in, not those of virtual machines and other VPNs
            + "l=$(ip -j -4 route show scope link 2>/dev/null); "
            + "h=$(cd /sys/class/net && for i in *; do [ -e $i/device ] && printf '\"%s\",' $i; done); "
            + "printf '{\"status\":%s,\"prefs\":%s,\"accounts\":%s,\"links\":%s,\"cards\":[%s\"\"],\"forwarding\":%s}' "
            + "\"$s\" \"$p\" \"${a:-[]}\" \"${l:-[]}\" \"$h\" \"$(cat /proc/sys/net/ipv4/ip_forward)\""]);
    }
    Component.onCompleted: refresh()
    Timer { interval: 4000; running: root.live; repeat: true; onTriggered: if (!read.running) root.refresh() }
    Cmd {
        id: read
        onDone: out => {
            let next;
            try { next = JSON.parse(out); } catch (e) { next = { stopped: true }; }
            // The same rows when nothing changed, so that a click is never lost
            if (JSON.stringify(next) !== JSON.stringify(root.tail)) root.tail = next;
        }
    }

    function run(args: var): void {
        if (act.running) return;
        root.msg = "";
        act.run(["tailscale"].concat(args));
    }
    function failed(said: string): void {
        // Changing settings without root needs this user to be the Tailscale operator
        if (/access denied|operator/i.test(said)) {
            root.msg = I18n.t("ERR_VPN_NOT_ALLOWED_X", ["Tailscale"]);
            Terminal.run("Tailscale", root.operatorCmd);
        } else root.msg = said;
    }
    Cmd { id: act; onDone: (out, code) => { if (code !== 0) root.failed(err.trim()); root.refresh(); } }

    function login(server: string): void {
        if (signIn.running) return;
        root.msg = I18n.t("TS_FINISH_IN_BROWSER");
        signIn.run([root.helper, "tailscale-login"].concat(server ? [server] : []));
    }
    Cmd { id: signIn; onDone: (out, code) => { root.msg = ""; if (code !== 0) root.failed(err.trim()); root.refresh(); } }

    // Sharing: the PC has to pass on traffic, which takes root the first time
    function share(option: string, on: bool): void {
        if (on && root.tail.forwarding !== 1) Terminal.run("Tailscale", "\"" + root.helper + "\" forwarding && tailscale set '" + option + "'");
        else root.run(["set", option]);
    }

    function send(device: var): void {
        ShellState.askFiles(I18n.t("FILES_SEND"), I18n.t("FILES_SEND"), paths => {
            if (files.running) return;
            root.msg = I18n.t("MSG_SENDING");
            files.run(["tailscale", "file", "cp", "--update-interval=0"].concat(paths).concat([device.ip + ":"]));
        });
    }
    Cmd { id: files; onDone: (out, code) => { root.msg = I18n.t("FILES_SENT"); if (code !== 0) root.failed(err.trim()); } }
    Cmd { id: inbox; onDone: (out, code) => { const said = (err.trim() || out.trim()).split("\n").pop(); if (code === 0) root.msg = said; else root.failed(said); } }

    CcRow {
        visible: root.tail.stopped === true
        icon: "󰖂"
        label: I18n.t("ERR_VPN_SERVICE_STOPPED_X", ["Tailscale"])
        separator: false
        CcButton {
            primary: true
            text: I18n.t("START")
            onClicked: Terminal.run("Tailscale", "sudo systemctl enable --now tailscaled && " + root.operatorCmd)
        }
    }

    // Signed out
    CcRow {
        visible: root.tail.status !== undefined && !root.signedIn
        icon: "󰒍"
        label: I18n.t("TS_CUSTOM_SERVER")
        hint: I18n.t("TS_CUSTOM_SERVER_HINT")
        CcField { id: server; width: 300; placeholder: "https://headscale.example.com" }
    }
    CcRow {
        visible: root.tail.status !== undefined && !root.signedIn
        icon: "󰖂"
        label: I18n.t("TS_NO_ACCOUNT")
        separator: false
        CcButton { primary: true; busy: signIn.running; text: I18n.t("SIGN_IN"); onClicked: root.login(server.text.trim()) }
    }

    // Signed in
    CcRow {
        visible: root.signedIn
        icon: "󰖂"
        label: root.status.CurrentTailnet?.Name ?? "Tailscale"
        hint: root.running ? (root.status.Self?.TailscaleIPs ?? []).join(" · ") : I18n.t("DISABLED")
        Toggle { checked: root.state !== "Stopped"; onToggled: root.run([root.state === "Stopped" ? "up" : "down"]) }
    }
    CcRow {
        visible: root.signedIn
        icon: "󰀄"
        label: I18n.t("VPN_ACCOUNT")
        value: (root.tail.accounts ?? []).find(a => a.selected)?.account ?? ""
        clickable: true
        onClicked: ShellState.askPick(I18n.t("VPN_ACCOUNT"),
            (root.tail.accounts ?? []).map(a => ({ value: a.id, label: a.nickname || a.account, hint: a.tailnet }))
                .concat([{ value: "+", label: I18n.t("VPN_ACCOUNT_ADD"), hint: "" }]),
            (root.tail.accounts ?? []).find(a => a.selected)?.id ?? "",
            id => { if (id === "+") root.login(""); else root.run(["switch", id]); })
    }
    CcVpnDevices {
        width: parent.width
        visible: root.signedIn && devices.length > 0
        devices: root.devices
        onSend: device => root.send(device)
    }
    CcRow {
        visible: root.running
        icon: "󰇚"
        label: I18n.t("TS_GET_FILES")
        hint: I18n.t("TS_GET_FILES_HINT")
        clickable: true
        onClicked: if (!inbox.running) inbox.run(["sh", "-c", "tailscale file get --verbose --conflict=rename \"$(xdg-user-dir DOWNLOAD)\""])
    }
    CcRow {
        visible: root.signedIn
        icon: "󰩠"
        label: I18n.t("TS_EXIT_NODE")
        hint: I18n.t("TS_EXIT_NODE_HINT")
        value: root.exitNode ? root.nameOf(root.exitNode) : I18n.t("NONE_MASC")
        clickable: true
        onClicked: ShellState.askPick(I18n.t("TS_EXIT_NODE"),
            [{ value: "", label: I18n.t("NONE_MASC") }].concat(root.exitNodes.map(p => ({
                value: p.TailscaleIPs[0], label: root.nameOf(p), hint: p.Online ? p.TailscaleIPs[0] : I18n.t("OFFLINE") }))),
            root.exitNode?.TailscaleIPs[0] ?? "", ip => root.run(["set", "--exit-node=" + ip]))
    }
    CcRow {
        visible: root.signedIn && root.exitNode !== undefined
        icon: "󰈀"
        label: I18n.t("TS_KEEP_LAN_ACCESS")
        Toggle { checked: root.prefs.ExitNodeAllowLANAccess ?? false; onToggled: root.run(["set", "--exit-node-allow-lan-access=" + !checked]) }
    }
    CcRow {
        visible: root.signedIn
        icon: "󰛳"
        label: I18n.t("TS_BE_EXIT_NODE")
        hint: I18n.t("TS_APPROVE_HINT")
        Toggle { checked: root.beExit; onToggled: root.share("--advertise-exit-node=" + !checked, !checked) }
    }
    CcRow {
        visible: root.signedIn
        icon: "󰒗"
        label: I18n.t("VPN_SHARE_LAN")
        hint: I18n.t("TS_APPROVE_HINT")
        value: root.routes.join(", ") || I18n.t("NONE_MASC")
        clickable: true
        onClicked: {
            const lans = (root.tail.links ?? []).filter(l => root.tail.cards.includes(l.dev) && l.dst.includes("/")).map(l => l.dst);
            const all = [...new Set(lans.concat(root.routes))];
            ShellState.askPick(I18n.t("VPN_SHARE_LAN"), [{ value: "", label: I18n.t("NONE_MASC") }].concat(all.map(r => ({ value: r, label: r }))),
                root.routes[0] ?? "", r => root.share("--advertise-routes=" + r, r !== ""));
        }
    }
    CcRow {
        visible: root.signedIn
        icon: "󰑩"
        label: I18n.t("TS_ACCEPT_ROUTES")
        Toggle { checked: root.prefs.RouteAll ?? false; onToggled: root.run(["set", "--accept-routes=" + !checked]) }
    }
    CcRow {
        visible: root.signedIn
        icon: "󰇖"
        label: I18n.t("VPN_USE_DNS_X", ["Tailscale"])
        Toggle { checked: root.prefs.CorpDNS ?? false; onToggled: root.run(["set", "--accept-dns=" + !checked]) }
    }
    CcRow {
        visible: root.signedIn
        icon: "󰒃"
        label: I18n.t("TS_BLOCK_INCOMING")
        Toggle { checked: root.prefs.ShieldsUp ?? false; onToggled: root.run(["set", "--shields-up=" + !checked]) }
    }
    CcRow {
        visible: root.signedIn
        icon: "󰆍"
        label: "SSH"
        hint: I18n.t("TS_SSH_HINT")
        Toggle { checked: root.prefs.RunSSH ?? false; onToggled: root.run(["set", "--ssh=" + !checked]) }
    }
    CcRow {
        visible: root.signedIn
        icon: "󰌢"
        label: I18n.t("DEVICE_NET_NAME")
        Row {
            spacing: 8
            CcField {
                id: pcName
                width: 220
                placeholder: root.prefs.Hostname || (root.status.Self?.HostName ?? "")
                onAccepted: if (text.trim() !== "") { root.run(["set", "--hostname=" + text.trim()]); text = ""; }
            }
            CcButton { anchors.verticalCenter: parent.verticalCenter; enabled: pcName.text.trim() !== ""; text: I18n.t("SAVE"); onClicked: pcName.accepted(pcName.text) }
        }
    }
    CcRow {
        visible: root.signedIn
        icon: "󰍃"
        label: I18n.t("SIGN_OUT")
        clickable: true
        separator: false
        onClicked: ShellState.askConfirm(I18n.t("VPN_SIGN_OUT_ASK_X", ["Tailscale"]), I18n.t("VPN_SIGN_OUT_HINT_X", ["Tailscale"]),
            I18n.t("SIGN_OUT_CONFIRM"), () => root.run(["logout"]))
    }
}
