pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland

// Lock, log out, suspend, restart, power off: for the power menu and the launcher.
Singleton {
    readonly property var all: [
        { id: "lock", key: Qt.Key_V, icon: "󰌾", label: I18n.t("LOCK"), run: () => ShellState.lock() },
        { id: "logout", key: Qt.Key_D, icon: "󰍃", label: I18n.t("LOGOUT"), run: () => Hyprland.dispatch("hl.dsp.exit()") },
        { id: "suspend", key: Qt.Key_S, icon: "󰒲", label: I18n.t("SUSPEND"), run: () => { ShellState.lock(); Quickshell.execDetached(["sh", "-c", "sleep 1; systemctl suspend"]); } },
        { id: "restart", key: Qt.Key_R, icon: "󰜉", label: I18n.t("RESTART"), run: () => Quickshell.execDetached(["systemctl", "reboot"]) },
        { id: "off", key: Qt.Key_E, icon: "󰐥", label: I18n.t("POWER_OFF"), run: () => Quickshell.execDetached(["systemctl", "poweroff"]) }
    ]
}
