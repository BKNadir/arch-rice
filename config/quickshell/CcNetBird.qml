import QtQuick
import Quickshell

// Network page: NetBird, when it is installed.
CcCard {
    id: root
    property bool live: false          // the page is on screen
    property var bird: ({})            // { missing } | { stopped } | what `qs-vpn netbird-state` tells
    property string msg: ""
    readonly property string state: bird.state ?? ""
    readonly property bool shown: state !== "" || bird.stopped === true
    readonly property bool signedIn: state === "Connected" || state === "Connecting" || state === "Idle"
    readonly property bool connected: state === "Connected"
    readonly property var options: bird.options ?? ({})
    readonly property var networks: bird.networks ?? []
    readonly property var exitNodes: networks.filter(n => n.exit)
    readonly property var accounts: bird.accounts ?? []
    readonly property string helper: Quickshell.env("HOME") + "/.local/bin/qs-vpn"
    readonly property string setup: "\"" + helper + "\" netbird-setup"

    visible: shown
    title: "NetBird"
    hint: msg

    function refresh(): void {
        read.run(["sh", "-c", "command -v netbird >/dev/null || { echo '{\"missing\":true}'; exit; }; "
            + "systemctl is-active -q netbird@main netbird && \"$1\" netbird-state || echo '{\"stopped\":true}'", "sh", root.helper]);
    }
    Component.onCompleted: refresh()
    Timer { interval: 4000; running: root.live; repeat: true; onTriggered: if (!read.running) root.refresh() }
    Cmd {
        id: read
        onDone: out => {
            let next;
            try { next = JSON.parse(out); } catch (e) { next = { stopped: true }; }
            if (JSON.stringify(next) !== JSON.stringify(root.bird)) root.bird = next;
        }
    }

    function run(args: var): void {
        if (act.running) return;
        root.msg = "";
        act.run(args);
    }
    function up(options: var): void {
        if (act.running) return;
        root.run([root.helper, "netbird-up"].concat(options));
        if (!root.signedIn) root.msg = I18n.t("TS_FINISH_IN_BROWSER");
    }
    Cmd {
        id: act
        onDone: (out, code) => {
            const said = err.trim() || out.trim();
            root.msg = code === 0 ? "" : said.split("\n")[0];
            // Only the owner of the profile controls it
            if (code !== 0 && /owner|another user/i.test(said)) {
                root.msg = I18n.t("ERR_VPN_NOT_ALLOWED_X", ["NetBird"]);
                Terminal.run("NetBird", root.setup);
            }
            root.refresh();
        }
    }
    // Another account: added, chosen, then signed in
    function addAccount(): void {
        root.run(["sh", "-c", "netbird profile add \"$1\" && netbird profile select \"$1\"", "sh", I18n.t("VPN_ACCOUNT") + " " + (root.accounts.length + 1)]);
    }

    CcRow {
        visible: root.bird.stopped === true
        icon: "󰖂"
        label: I18n.t("ERR_VPN_SERVICE_STOPPED_X", ["NetBird"])
        separator: false
        CcButton { primary: true; text: I18n.t("START"); onClicked: Terminal.run("NetBird", root.setup) }
    }

    CcRow {
        visible: root.signedIn
        icon: "󰖂"
        label: root.bird.name || "NetBird"
        hint: root.connected ? root.bird.ip : I18n.t(root.state === "Connecting" ? "CONNECTING" : "DISABLED")
        Toggle { checked: root.state !== "Idle"; onToggled: if (checked) root.run(["netbird", "down"]); else root.up([]) }
    }
    CcRow {
        visible: root.accounts.length > 0
        icon: "󰀄"
        label: I18n.t("VPN_ACCOUNT")
        value: root.accounts.find(a => a.on)?.name ?? ""
        clickable: true
        onClicked: ShellState.askPick(I18n.t("VPN_ACCOUNT"),
            root.accounts.map(a => ({ value: a.id, label: a.name, hint: "" })).concat([{ value: "+", label: I18n.t("VPN_ACCOUNT_ADD"), hint: "" }]),
            root.accounts.find(a => a.on)?.id ?? "",
            id => { if (id === "+") root.addAccount(); else root.run(["netbird", "profile", "select", id]); })
    }

    // Signed out
    CcRow {
        visible: root.state !== "" && !root.signedIn
        icon: "󰒍"
        label: I18n.t("TS_CUSTOM_SERVER")
        hint: I18n.t("OPTIONAL")
        CcField { id: server; width: 300; placeholder: "https://netbird.example.com" }
    }
    CcRow {
        visible: root.state !== "" && !root.signedIn
        icon: "󰖂"
        label: I18n.t("TS_NO_ACCOUNT")
        separator: false
        CcButton {
            primary: true
            busy: act.running
            text: I18n.t("SIGN_IN")
            onClicked: { const url = server.text.trim(); root.up(url ? ["--management-url=" + url] : []); }
        }
    }

    // Signed in
    CcVpnDevices { width: parent.width; visible: root.connected && devices.length > 0; devices: root.bird.peers ?? [] }
    CcRow {
        visible: root.exitNodes.length > 0
        icon: "󰩠"
        label: I18n.t("TS_EXIT_NODE")
        hint: I18n.t("TS_EXIT_NODE_HINT")
        value: root.exitNodes.find(n => n.on)?.id ?? I18n.t("NONE_MASC")
        clickable: true
        onClicked: ShellState.askPick(I18n.t("TS_EXIT_NODE"),
            [{ value: "", label: I18n.t("NONE_MASC") }].concat(root.exitNodes.map(n => ({ value: n.id, label: n.id }))),
            root.exitNodes.find(n => n.on)?.id ?? "", id => root.run([root.helper, "netbird-exit"].concat(id ? [id] : [])))
    }
    Repeater {
        model: root.networks.filter(n => !n.exit)
        CcRow {
            id: net
            required property var modelData
            icon: "󰛳"
            label: modelData.id
            hint: modelData.range
            Toggle {
                checked: net.modelData.on
                onToggled: root.run(["netbird", "networks"].concat(checked ? ["deselect"] : ["select", "-a"]).concat([net.modelData.id]))
            }
        }
    }
    CcRow {
        visible: root.connected && root.options.disableClientRoutes !== undefined
        icon: "󰑩"
        label: I18n.t("TS_ACCEPT_ROUTES")
        Toggle { checked: !root.options.disableClientRoutes; onToggled: root.up(["--disable-client-routes=" + checked]) }
    }
    CcRow {
        visible: root.connected && root.options.disableDns !== undefined
        icon: "󰇖"
        label: I18n.t("VPN_USE_DNS_X", ["NetBird"])
        Toggle { checked: !root.options.disableDns; onToggled: root.up(["--disable-dns=" + checked]) }
    }
    CcRow {
        visible: root.connected && root.options.blockInbound !== undefined
        icon: "󰒃"
        label: I18n.t("TS_BLOCK_INCOMING")
        Toggle { checked: root.options.blockInbound ?? false; onToggled: root.up(["--block-inbound=" + !checked]) }
    }
    CcRow {
        visible: root.signedIn
        icon: "󰍃"
        label: I18n.t("SIGN_OUT")
        clickable: true
        separator: false
        onClicked: ShellState.askConfirm(I18n.t("VPN_SIGN_OUT_ASK_X", ["NetBird"]), I18n.t("VPN_SIGN_OUT_HINT_X", ["NetBird"]),
            I18n.t("SIGN_OUT_CONFIRM"), () => root.run(["netbird", "logout"]))
    }
}
