import QtQuick

// Control center: accessibility (text size, cursor size, motion, transparency, touch UI).
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)
    readonly property var s: Settings.data

    CcCard {
        width: root.w
        title: I18n.t("Vision")
        CcRow {
            icon: "󰛖"
            label: I18n.t("Taille du texte")
            value: Math.round(root.s.textScale * 100) + "%"
            Slider { width: 260; height: 28; value: (root.s.textScale - 0.85) / 0.6; onMoved: v => root.s.textScale = Math.round((0.85 + v * 0.6) * 20) / 20 }
        }
        CcRow {
            icon: "󰆿"
            label: I18n.t("Grand curseur")
            hint: I18n.t("Curseur de 48 pixels au lieu de 24.")
            Toggle { checked: root.s.cursorSize >= 48; onToggled: root.s.cursorSize = root.s.cursorSize >= 48 ? 24 : 48 }
        }
        CcRow {
            icon: "󰂵"
            label: I18n.t("Réduire la transparence")
            hint: I18n.t("Surfaces presque opaques : texte plus lisible.")
            Toggle { checked: root.s.transparency >= 0.9; onToggled: root.s.transparency = root.s.transparency >= 0.9 ? 0.58 : 0.92 }
        }
        CcRow {
            icon: "󰔎"
            label: I18n.t("Contraste élevé (noir pur)")
            hint: I18n.t("Utilise le mode OLED : fonds noirs, sans transparence.")
            separator: false
            Toggle { checked: root.s.oled; onToggled: root.s.oled = !root.s.oled }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("Mouvement")
        CcRow {
            icon: "󰖌"
            label: I18n.t("Réduire les animations")
            hint: I18n.t("Supprime les animations de l'interface et des fenêtres.")
            Toggle { checked: root.s.animations === "aucune"; onToggled: root.s.animations = root.s.animations === "aucune" ? "liquide" : "aucune" }
        }
        CcRow {
            icon: "󰁍"
            label: I18n.t("Fenêtres élastiques")
            separator: false
            Toggle { checked: root.s.wobble; onToggled: root.s.wobble = !root.s.wobble }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("Saisie")
        CcRow {
            icon: "󰑖"
            label: I18n.t("Délai avant répétition des touches")
            value: root.s.repeatDelay + " ms"
            clickable: true
            onClicked: ShellState.controlPage = "clavier"
        }
        CcRow {
            icon: "󰌌"
            label: I18n.t("Clavier tactile automatique")
            Toggle { checked: root.s.oskAuto; onToggled: root.s.oskAuto = !root.s.oskAuto }
        }
        CcRow {
            icon: "󰓶"
            label: I18n.t("Interface agrandie en mode tablette")
            separator: false
            Toggle { checked: root.s.tabletUi; onToggled: root.s.tabletUi = !root.s.tabletUi }
        }
    }
}
