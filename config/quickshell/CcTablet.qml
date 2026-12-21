import QtQuick

// Centre de contrôle : mode tablette, rotation, clavier tactile.
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16

    SettingsPanel { width: Math.min(parent.width, 760); fixedTab: "tablette" }

    CcCard {
        width: Math.min(parent.width, 760)
        title: I18n.t("Matériel détecté")
        CcRow {
            icon: "󰓶"
            label: I18n.t("Écran repliable / clavier détachable")
            value: Tablet.hasSwitch ? (Tablet.folded ? I18n.t("Replié") : I18n.t("Déplié")) : I18n.t("Absent")
        }
        CcRow {
            icon: "󰑫"
            label: I18n.t("Accéléromètre")
            value: Tablet.hasAccel ? Tablet.accelName : I18n.t("Absent")
        }
        CcRow {
            icon: "󰑵"
            label: I18n.t("Rotation étalonnée")
            value: Tablet.calibrated ? I18n.t("Oui") : I18n.t("Non")
            separator: false
        }
    }
}
