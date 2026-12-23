import QtQuick
import Quickshell
import Quickshell.Bluetooth

// Centre de contrôle : Bluetooth (appareils, visibilité, adaptateur, agent d'appairage).
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)
    readonly property var adapter: Bluetooth.defaultAdapter
    property bool agentRunning: false

    Cmd { id: agent; onDone: (out, code) => root.agentRunning = code === 0 }
    Component.onCompleted: agent.run(["pgrep", "-f", "^python3 .*/bt-agent$"])

    CcCard {
        width: root.w
        visible: root.adapter === null
        CcRow { icon: "󰂲"; label: I18n.t("Aucun adaptateur Bluetooth détecté"); separator: false }
    }

    CcCard {
        width: root.w
        visible: root.adapter !== null
        CcRow {
            icon: "󰂯"
            label: I18n.t("Bluetooth")
            hint: root.adapter?.enabled ? I18n.t("Activé") : I18n.t("Désactivé")
            Toggle { checked: root.adapter?.enabled ?? false; onToggled: root.adapter.enabled = !root.adapter.enabled }
        }
        CcRow {
            icon: "󰈈"
            label: I18n.t("Visible par les autres appareils")
            hint: I18n.t("Pendant 3 minutes, pour appairer depuis un téléphone.")
            Toggle {
                checked: root.adapter?.discoverable ?? false
                onToggled: { root.adapter.pairable = true; root.adapter.discoverable = !root.adapter.discoverable; }
            }
        }
        CcRow { icon: "󰒍"; label: I18n.t("Nom de l'adaptateur"); value: root.adapter?.name ?? "" }
        CcRow {
            icon: root.agentRunning ? "󰄬" : "󰀦"
            label: I18n.t("Agent d'appairage")
            hint: root.agentRunning ? I18n.t("Actif : les confirmations d'appairage sont acceptées.")
                                    : I18n.t("Arrêté : les souris et claviers récents ne peuvent pas s'appairer.")
            separator: false
            CcButton {
                visible: !root.agentRunning
                text: I18n.t("Démarrer")
                onClicked: { Quickshell.execDetached(["sh", "-c", "setsid ~/.local/bin/bt-agent >/dev/null 2>&1 &"]); restart.start(); }
                Timer { id: restart; interval: 1500; onTriggered: agent.run(["pgrep", "-f", "^python3 .*/bt-agent$"]) }
            }
        }
    }

    CcCard {
        width: root.w
        visible: root.adapter?.enabled ?? false
        title: I18n.t("Appareils")
        hint: I18n.t("Pour appairer : mets l'appareil en mode appairage, lance la recherche puis touche son nom.")
        BluetoothPanel { width: parent.width; embedded: true }
    }
}
