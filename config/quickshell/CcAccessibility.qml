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
        title: I18n.t("VISION")
        CcRow {
            icon: "󰛖"
            label: I18n.t("TEXT_SIZE")
            value: Math.round(root.s.textScale * 100) + "%"
            Slider { width: 260; height: 28; value: (root.s.textScale - 0.85) / 0.6; onMoved: v => root.s.textScale = Math.round((0.85 + v * 0.6) * 20) / 20 }
        }
        CcRow {
            icon: "󰆿"
            label: I18n.t("BIG_CURSOR")
            hint: I18n.t("BIG_CURSOR_HINT")
            Toggle { checked: root.s.cursorSize >= 48; onToggled: root.s.cursorSize = root.s.cursorSize >= 48 ? 24 : 48 }
        }
        CcRow {
            icon: "󰂵"
            label: I18n.t("REDUCE_TRANSPARENCY")
            hint: I18n.t("REDUCE_TRANSPARENCY_HINT")
            Toggle { checked: root.s.transparency >= 0.9; onToggled: root.s.transparency = root.s.transparency >= 0.9 ? 0.58 : 0.92 }
        }
        CcRow {
            icon: "󰔎"
            label: I18n.t("HIGH_CONTRAST")
            hint: I18n.t("HIGH_CONTRAST_HINT")
            separator: false
            Toggle { checked: root.s.oled; onToggled: root.s.oled = !root.s.oled }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("MOTION")
        CcRow {
            icon: "󰖌"
            label: I18n.t("REDUCE_ANIMATIONS")
            hint: I18n.t("REDUCE_ANIMATIONS_HINT")
            Toggle { checked: root.s.animations === "aucune"; onToggled: root.s.animations = root.s.animations === "aucune" ? "liquide" : "aucune" }
        }
        CcRow {
            icon: "󰁍"
            label: I18n.t("ELASTIC_WIN")
            separator: false
            Toggle { checked: root.s.wobble; onToggled: root.s.wobble = !root.s.wobble }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("INPUT")
        CcRow {
            icon: "󰑖"
            label: I18n.t("REPEAT_DELAY_KEY")
            value: root.s.repeatDelay + " ms"
            clickable: true
            onClicked: ShellState.controlPage = "clavier"
        }
        CcRow {
            icon: "󰌌"
            label: I18n.t("KBD_ONSCREEN_AUTO")
            Toggle { checked: root.s.oskAuto; onToggled: root.s.oskAuto = !root.s.oskAuto }
        }
        CcRow {
            icon: "󰓶"
            label: I18n.t("UI_BIGGER_TABLET")
            separator: false
            Toggle { checked: root.s.tabletUi; onToggled: root.s.tabletUi = !root.s.tabletUi }
        }
    }
}
