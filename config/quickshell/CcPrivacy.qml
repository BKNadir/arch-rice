import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

// Control center: security and privacy (screen lock, firewall, clipboard history,
// recent files, microphone / camera use).
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)
    readonly property var s: Settings.data

    property string firewall: ""        // "ufw", "firewalld" or ""
    property bool firewallOn: false
    property int clipCount: 0
    property string cameraUsers: ""

    function refresh(): void {
        fw.run(["sh", "-c", "if command -v ufw >/dev/null; then echo ufw; systemctl is-active ufw; elif command -v firewall-cmd >/dev/null; then echo firewalld; systemctl is-active firewalld; fi"]);
        clip.run(["sh", "-c", "cliphist list 2>/dev/null | wc -l"]);
        cam.run(["sh", "-c", "for d in /dev/video*; do [ -e \"$d\" ] && fuser \"$d\" 2>/dev/null; done | xargs -r ps -o comm= -p 2>/dev/null | sort -u | tr '\\n' ' '"]);
    }
    Cmd { id: fw; onDone: out => { const l = out.trim().split("\n"); root.firewall = l[0] ?? ""; root.firewallOn = l[1] === "active"; } }
    Cmd { id: clip; onDone: out => root.clipCount = parseInt(out) || 0 }
    Cmd { id: cam; onDone: out => root.cameraUsers = out.trim() }
    Cmd { id: act; onDone: root.refresh() }
    Component.onCompleted: refresh()

    // Apps currently recording audio: capture streams (non-sink stream nodes)
    readonly property var recorders: Pipewire.nodes.values.filter(n => n.isStream && !n.isSink && n.audio)
    PwObjectTracker { objects: root.recorders }

    CcCard {
        width: root.w
        title: I18n.t("Verrouillage")
        CcRow {
            icon: "󰌾"
            label: I18n.t("Verrouiller l'écran après")
            value: root.s.idleLock === 0 ? I18n.t("Jamais") : I18n.t("%1 min", [root.s.idleLock])
            clickable: true
            onClicked: ShellState.controlPage = "energie"
        }
        CcRow {
            icon: "󰍁"
            label: I18n.t("Verrouiller avant la veille")
            separator: false
            Toggle { checked: root.s.lockOnSuspend; onToggled: root.s.lockOnSuspend = !root.s.lockOnSuspend }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("Pare-feu")
        CcRow {
            icon: root.firewallOn ? "󰒘" : "󰦞"
            label: root.firewall === "" ? I18n.t("Aucun pare-feu installé") : root.firewall
            hint: root.firewall === "" ? I18n.t("Installe ufw : bloque les connexions entrantes non sollicitées.")
                                       : (root.firewallOn ? I18n.t("Actif") : I18n.t("Inactif"))
            separator: false
            CcButton {
                visible: root.firewall === ""
                text: I18n.t("Installer")
                onClicked: Quickshell.execDetached(["kitty", "-e", "sh", "-c", "sudo pacman -S --needed ufw && sudo ufw default deny incoming && sudo ufw default allow outgoing && sudo ufw enable && sudo systemctl enable --now ufw; echo; read -p 'Entrée pour fermer' x"])
            }
            CcButton {
                visible: root.firewall === "ufw"
                text: root.firewallOn ? I18n.t("Désactiver") : I18n.t("Activer")
                onClicked: Quickshell.execDetached(["kitty", "-e", "sh", "-c", (root.firewallOn ? "sudo ufw disable" : "sudo ufw enable") + "; echo; read -p 'Entrée pour fermer' x"])
            }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("Confidentialité")
        CcRow {
            icon: "󰅌"
            label: I18n.t("Historique du presse-papiers")
            hint: I18n.t("%1 éléments enregistrés (Super + V).", [root.clipCount])
            CcButton {
                text: I18n.t("Effacer")
                onClicked: ShellState.askConfirm(I18n.t("Effacer l'historique du presse-papiers ?"), I18n.t("Tous les éléments copiés seront supprimés."),
                                                 I18n.t("Effacer"), () => act.run(["cliphist", "wipe"]))
            }
        }
        CcRow {
            icon: "󰋚"
            label: I18n.t("Fichiers récents")
            hint: I18n.t("Liste des documents ouverts récemment, gardée par les applications.")
            CcButton {
                text: I18n.t("Effacer")
                onClicked: act.run(["sh", "-c", "rm -f \"$HOME/.local/share/recently-used.xbel\""])
            }
        }
        CcRow {
            icon: "󰍬"
            label: I18n.t("Micro")
            hint: root.recorders.length > 0
                ? I18n.t("Utilisé par : %1", [root.recorders.map(n => n.properties["application.name"] ?? n.name).join(", ")])
                : I18n.t("Aucune application n'utilise le micro.")
        }
        CcRow {
            icon: "󰄀"
            label: I18n.t("Caméra")
            hint: root.cameraUsers !== "" ? I18n.t("Utilisée par : %1", [root.cameraUsers]) : I18n.t("Aucune application n'utilise la caméra.")
            separator: false
        }
    }
}
