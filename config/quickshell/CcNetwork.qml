import QtQuick
import Quickshell

// Centre de contrôle : réseau et Internet (Wi-Fi, détails, VPN, mode avion, Ethernet).
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)

    property var details: ({})      // propriétés de l'interface active (nmcli device show)
    property var ethernet: []       // [{ device, state, connection }]
    property bool airplane: false
    property string hostname: ""

    function refresh(): void {
        dev.run(["sh", "-c", "d=$(nmcli -t -f DEVICE,TYPE,STATE device | awk -F: '$3==\"connected\" && ($2==\"wifi\"||$2==\"ethernet\"){print $1; exit}'); [ -n \"$d\" ] && nmcli -t device show \"$d\""]);
        eth.run(["nmcli", "-t", "-f", "DEVICE,TYPE,STATE,CONNECTION", "device"]);
        radio.run(["nmcli", "-t", "radio", "all"]);
        host.run(["hostnamectl", "hostname"]);
    }
    Component.onCompleted: refresh()
    Timer { interval: 4000; running: true; repeat: true; onTriggered: root.refresh() }

    Cmd {
        id: dev
        onDone: out => {
            const d = {};
            for (const l of out.split("\n")) {
                const i = l.indexOf(":");
                if (i > 0) d[l.slice(0, i)] = l.slice(i + 1);
            }
            root.details = d;
        }
    }
    Cmd {
        id: eth
        onDone: out => root.ethernet = out.split("\n").filter(l => l.split(":")[1] === "ethernet").map(l => {
            const p = l.split(":"); return { device: p[0], state: p[2], connection: p[3] };
        })
    }
    Cmd { id: radio; onDone: out => root.airplane = !out.includes("enabled") }
    Cmd { id: host; onDone: out => root.hostname = out.trim() }
    Cmd { id: action; onDone: root.refresh() }

    // ---- Mode avion
    CcCard {
        width: root.w
        CcRow {
            icon: "󰀝"
            label: I18n.t("AIRPLANE_MODE")
            hint: I18n.t("AIRPLANE_MODE_HINT")
            separator: false
            Toggle {
                checked: root.airplane
                onToggled: {
                    root.airplane = !root.airplane;
                    action.run(["sh", "-c", root.airplane ? "nmcli radio all off; rfkill block all" : "rfkill unblock all; nmcli radio all on"]);
                }
            }
        }
    }

    // ---- Wi-Fi (le menu Wi-Fi complet)
    CcCard {
        width: root.w
        title: I18n.t("WIFI")
        WifiPanel { width: parent.width; embedded: true }
    }

    // ---- Connexion active
    CcCard {
        width: root.w
        visible: root.details["GENERAL.DEVICE"] !== undefined
        title: I18n.t("ACTIVE_CONNECTION")
        CcRow { icon: "󰛳"; label: I18n.t("NET"); value: root.details["GENERAL.CONNECTION"] ?? "" }
        CcRow { icon: "󰩟"; label: I18n.t("IPV4_ADDR"); value: (root.details["IP4.ADDRESS[1]"] ?? "—") }
        CcRow { icon: "󰩟"; label: I18n.t("IPV6_ADDR"); value: (root.details["IP6.ADDRESS[1]"] ?? "—") }
        CcRow { icon: "󰑩"; label: I18n.t("GATEWAY"); value: root.details["IP4.GATEWAY"] || "—" }
        CcRow {
            icon: "󰇖"
            label: I18n.t("DNS_SERVERS")
            value: [1, 2, 3].map(i => root.details["IP4.DNS[" + i + "]"]).filter(x => x).join(", ") || "—"
        }
        CcRow { icon: "󰒍"; label: I18n.t("MAC_ADDR"); value: root.details["GENERAL.HWADDR"] ?? "" }
        CcRow { icon: "󰾆"; label: I18n.t("UI"); value: (root.details["GENERAL.DEVICE"] ?? "") + " · " + (root.details["GENERAL.TYPE"] ?? "") }
        CcRow {
            icon: "󰆏"
            label: I18n.t("COPY_DETAILS")
            clickable: true
            separator: false
            onClicked: Quickshell.execDetached(["wl-copy", Object.keys(root.details).map(k => k + ": " + root.details[k]).join("\n")])
        }
    }

    // ---- Ethernet
    CcCard {
        width: root.w
        visible: root.ethernet.length > 0
        title: I18n.t("ETHERNET")
        Repeater {
            model: root.ethernet
            CcRow {
                required property var modelData
                icon: "󰈀"
                label: modelData.device
                value: modelData.state === "connected" ? modelData.connection : I18n.t("CABLE_UNPLUGGED")
                separator: false
            }
        }
    }

    // ---- VPN and Tailscale
    CcVpn { width: root.w }

    // ---- Avancé
    CcCard {
        width: root.w
        title: I18n.t("ADVANCED")
        CcRow {
            icon: "󰒍"
            label: I18n.t("DEVICE_NET_NAME")
            value: root.hostname
            clickable: true
            onClicked: ShellState.openControl("systeme")
        }
        CcRow {
            icon: "󰒓"
            label: I18n.t("NET_EDITOR_ADVANCED")
            hint: I18n.t("NET_ADVANCED_HINT")
            clickable: true
            separator: false
            onClicked: Quickshell.execDetached(["kitty", "--class", "nmtui", "-e", "nmtui"])
        }
    }
}
