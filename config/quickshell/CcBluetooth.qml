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
        CcRow { icon: "󰂲"; label: I18n.t("ERR_NO_BT_ADAPTER_DETECTED"); separator: false }
    }

    CcCard {
        width: root.w
        visible: root.adapter !== null
        CcRow {
            icon: "󰂯"
            label: I18n.t("BLUETOOTH")
            hint: root.adapter?.enabled ? I18n.t("ENABLED") : I18n.t("DISABLED")
            Toggle { checked: root.adapter?.enabled ?? false; onToggled: root.adapter.enabled = !root.adapter.enabled }
        }
        CcRow {
            icon: "󰈈"
            label: I18n.t("BT_VISIBLE")
            hint: I18n.t("BT_VISIBLE_HINT")
            Toggle {
                checked: root.adapter?.discoverable ?? false
                onToggled: { root.adapter.pairable = true; root.adapter.discoverable = !root.adapter.discoverable; }
            }
        }
        CcRow { icon: "󰒍"; label: I18n.t("BT_ADAPTER_NAME"); value: root.adapter?.name ?? "" }
        CcRow {
            icon: root.agentRunning ? "󰄬" : "󰀦"
            label: I18n.t("BT_PAIRING_AGENT")
            hint: root.agentRunning ? I18n.t("BT_AGENT_ON_HINT")
                                    : I18n.t("BT_AGENT_OFF_HINT")
            separator: false
            CcButton {
                visible: !root.agentRunning
                text: I18n.t("START")
                onClicked: { Quickshell.execDetached(["sh", "-c", "setsid ~/.local/bin/bt-agent >/dev/null 2>&1 &"]); restart.start(); }
                Timer { id: restart; interval: 1500; onTriggered: agent.run(["pgrep", "-f", "^python3 .*/bt-agent$"]) }
            }
        }
    }

    CcCard {
        width: root.w
        visible: root.adapter?.enabled ?? false
        title: I18n.t("DEVICES")
        hint: I18n.t("BT_PAIR_HINT")
        BluetoothPanel { width: parent.width; embedded: true }
    }
}
