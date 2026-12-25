import QtQuick

// Centre de contrôle : barre du haut.
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property var s: Settings.data

    SettingsPanel { width: Math.min(parent.width, 760); fixedTab: "barre" }

    CcBarIcons { width: Math.min(parent.width, 760) }

    CcCard {
        width: Math.min(parent.width, 760)
        title: I18n.t("CLOCK")
        CcRow {
            icon: "󰥔"
            label: I18n.t("FORMAT_24H")
            hint: I18n.t("FORMAT_12H_HINT")
            separator: false
            Toggle { checked: root.s.clock24h; onToggled: root.s.clock24h = !root.s.clock24h }
        }
    }
}
