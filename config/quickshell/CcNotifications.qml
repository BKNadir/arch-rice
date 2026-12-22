import QtQuick
import Quickshell

// Control center: notifications (do not disturb, sound, test).
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)

    CcCard {
        width: root.w
        CcRow {
            icon: "󰂛"
            label: I18n.t("Ne pas déranger")
            hint: I18n.t("Masque les notifications, sauf les alertes critiques (batterie faible…).")
            Toggle { checked: ShellState.dnd; onToggled: ShellState.dnd = !ShellState.dnd }
        }
        CcRow {
            icon: "󰂞"
            label: I18n.t("Son des notifications")
            Toggle { checked: Settings.data.notifySound; onToggled: Settings.data.notifySound = !Settings.data.notifySound }
        }
        CcRow {
            icon: "󰓃"
            label: I18n.t("Son de notification")
            value: NotifySound.labelOf(Settings.data.notifySoundFile)
            clickable: true
            onClicked: ShellState.openControl("son")
        }
        CcRow {
            icon: "󰎟"
            label: I18n.t("Envoyer une notification de test")
            separator: false
            CcButton {
                text: I18n.t("Tester")
                onClicked: Quickshell.execDetached(["notify-send", "-a", I18n.t("Centre de contrôle"), I18n.t("Notification de test"), I18n.t("Les notifications fonctionnent.")])
            }
        }
    }
}
