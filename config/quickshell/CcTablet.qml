import QtQuick

// Centre de contrôle : mode tablette, rotation, clavier tactile.
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16

    SettingsPanel { width: Math.min(parent.width, 760); fixedTab: "tablette" }

    CcCard {
        width: Math.min(parent.width, 760)
        title: I18n.t("HARDWARE_DETECTED")
        CcRow {
            icon: "󰓶"
            label: I18n.t("FOLDABLE_OR_DETACHABLE")
            value: Tablet.hasSwitch ? (Tablet.folded ? I18n.t("FOLDED") : I18n.t("UNFOLDED")) : I18n.t("AWAY")
        }
        CcRow {
            icon: "󰑫"
            label: I18n.t("ACCELEROMETER")
            value: Tablet.hasAccel ? Tablet.accelName : I18n.t("AWAY")
        }
        CcRow {
            icon: "󰑵"
            label: I18n.t("ROTATION_CALIBRATED")
            value: Tablet.calibrated ? I18n.t("YES") : I18n.t("NO")
            separator: false
        }
    }
}
