import QtQuick

// Centre de contrôle : barre du haut.
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property var s: Settings.data

    SettingsPanel { width: Math.min(parent.width, 760); fixedTab: "barre" }

    CcCard {
        width: Math.min(parent.width, 760)
        title: I18n.t("Horloge")
        CcRow {
            icon: "󰥔"
            label: I18n.t("Format 24 heures")
            hint: I18n.t("Sinon 12 heures avec AM / PM.")
            separator: false
            Toggle { checked: root.s.clock24h; onToggled: root.s.clock24h = !root.s.clock24h }
        }
    }
}
