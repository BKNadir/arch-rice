import QtQuick
import Quickshell

// Centre de contrôle : réseau et Internet (Wi-Fi, détails, VPN, mode avion, Ethernet).
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)

    property var details: ({})      // propriétés de l'interface active (nmcli device show)
    property var vpns: []           // [{ name, type, active }]
    property var ethernet: []       // [{ device, state, connection }]
    property bool airplane: false
    property string hostname: ""

    function refresh(): void {
        dev.run(["sh", "-c", "d=$(nmcli -t -f DEVICE,TYPE,STATE device | awk -F: '$3==\"connected\" && ($2==\"wifi\"||$2==\"ethernet\"){print $1; exit}'); [ -n \"$d\" ] && nmcli -t device show \"$d\""]);
        conns.run(["nmcli", "-t", "-f", "NAME,TYPE,ACTIVE", "connection", "show"]);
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
        id: conns
        onDone: out => root.vpns = out.split("\n").filter(l => /:(vpn|wireguard):/.test(l)).map(l => {
            const p = l.split(":"); return { name: p[0], type: p[1], active: p[2] === "yes" };
        })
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

    function nm(args: var): void { action.run(["nmcli"].concat(args)); }

    // ---- Mode avion
    CcCard {
        width: root.w
        CcRow {
            icon: "󰀝"
            label: I18n.t("Mode avion")
            hint: I18n.t("Coupe le Wi-Fi, le Bluetooth et toutes les radios.")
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
        title: I18n.t("Wi-Fi")
        WifiPanel { width: parent.width; embedded: true }
    }

    // ---- Connexion active
    CcCard {
        width: root.w
        visible: root.details["GENERAL.DEVICE"] !== undefined
        title: I18n.t("Connexion active")
        CcRow { icon: "󰛳"; label: I18n.t("Réseau"); value: root.details["GENERAL.CONNECTION"] ?? "" }
        CcRow { icon: "󰩟"; label: I18n.t("Adresse IPv4"); value: (root.details["IP4.ADDRESS[1]"] ?? "—") }
        CcRow { icon: "󰩟"; label: I18n.t("Adresse IPv6"); value: (root.details["IP6.ADDRESS[1]"] ?? "—") }
        CcRow { icon: "󰑩"; label: I18n.t("Passerelle"); value: root.details["IP4.GATEWAY"] || "—" }
        CcRow {
            icon: "󰇖"
            label: I18n.t("Serveurs DNS")
            value: [1, 2, 3].map(i => root.details["IP4.DNS[" + i + "]"]).filter(x => x).join(", ") || "—"
        }
        CcRow { icon: "󰒍"; label: I18n.t("Adresse matérielle (MAC)"); value: root.details["GENERAL.HWADDR"] ?? "" }
        CcRow { icon: "󰾆"; label: I18n.t("Interface"); value: (root.details["GENERAL.DEVICE"] ?? "") + " · " + (root.details["GENERAL.TYPE"] ?? "") }
        CcRow {
            icon: "󰆏"
            label: I18n.t("Copier les détails")
            clickable: true
            separator: false
            onClicked: Quickshell.execDetached(["wl-copy", Object.keys(root.details).map(k => k + ": " + root.details[k]).join("\n")])
        }
    }

    // ---- Ethernet
    CcCard {
        width: root.w
        visible: root.ethernet.length > 0
        title: I18n.t("Ethernet")
        Repeater {
            model: root.ethernet
            CcRow {
                required property var modelData
                icon: "󰈀"
                label: modelData.device
                value: modelData.state === "connected" ? modelData.connection : I18n.t("Câble débranché")
                separator: false
            }
        }
    }

    // ---- VPN
    CcCard {
        width: root.w
        title: I18n.t("VPN")
        hint: root.vpns.length === 0 ? I18n.t("Aucun VPN. Importer un fichier .ovpn ou WireGuard (.conf) l'ajoute ici.") : ""
        Repeater {
            model: root.vpns
            CcRow {
                required property var modelData
                icon: "󰖂"
                label: modelData.name
                hint: modelData.type === "wireguard" ? "WireGuard" : "OpenVPN"
                Toggle {
                    checked: modelData.active
                    onToggled: root.nm(["connection", modelData.active ? "down" : "up", "id", modelData.name])
                }
            }
        }
        CcRow {
            icon: "󰁅"
            label: I18n.t("Importer un VPN…")
            hint: I18n.t("Fichier OpenVPN (.ovpn) ou WireGuard (.conf) depuis ~/Téléchargements")
            clickable: true
            separator: false
            onClicked: {
                vpnFiles.run(["sh", "-c", "find \"$(xdg-user-dir DOWNLOAD)\" \"$HOME\" -maxdepth 2 -type f \\( -name '*.ovpn' -o -name '*.conf' \\) 2>/dev/null | head -50"]);
            }
        }
    }
    Cmd {
        id: vpnFiles
        onDone: out => {
            const files = out.split("\n").filter(f => f.length > 0);
            ShellState.askPick(I18n.t("Importer un VPN"),
                files.map(f => ({ value: f, label: f.split("/").pop(), hint: f })), "",
                f => root.nm(["connection", "import", "type", f.endsWith(".ovpn") ? "openvpn" : "wireguard", "file", f]));
        }
    }

    // ---- Avancé
    CcCard {
        width: root.w
        title: I18n.t("Avancé")
        CcRow {
            icon: "󰒍"
            label: I18n.t("Nom de l'appareil sur le réseau")
            value: root.hostname
            clickable: true
            onClicked: ShellState.openControl("systeme")
        }
        CcRow {
            icon: "󰒓"
            label: I18n.t("Éditeur de connexions avancé")
            hint: I18n.t("Proxy, IP fixe, DNS personnalisés… (nmtui dans le terminal)")
            clickable: true
            separator: false
            onClicked: Quickshell.execDetached(["kitty", "--class", "nmtui", "-e", "nmtui"])
        }
    }
}
