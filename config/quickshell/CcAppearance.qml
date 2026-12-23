import QtQuick

// Centre de contrôle : apparence du DE et des applications.
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property var s: Settings.data
    readonly property real w: Math.min(width, 760)

    property var iconThemes: []
    property var cursorThemes: []

    // Thèmes installés : un dossier avec « cursors » = curseur, avec « Directories= » = icônes
    Cmd {
        id: scan
        Component.onCompleted: run(["sh", "-c",
            "for d in /usr/share/icons/* \"$HOME\"/.local/share/icons/* \"$HOME\"/.icons/*; do [ -d \"$d\" ] || continue; n=${d##*/};"
            + " [ -d \"$d/cursors\" ] && echo \"c $n\"; grep -q '^Directories=' \"$d/index.theme\" 2>/dev/null && [ \"$n\" != default ] && [ \"$n\" != hicolor ] && [ \"$n\" != locolor ] && echo \"i $n\"; done | sort -u"])
        onDone: out => {
            const lines = out.split("\n").filter(l => l.length > 2);
            root.iconThemes = lines.filter(l => l[0] === "i").map(l => l.slice(2));
            root.cursorThemes = lines.filter(l => l[0] === "c").map(l => l.slice(2));
        }
    }

    SettingsPanel { width: root.w; fixedTab: "apparence" }

    CcCard {
        width: root.w
        title: I18n.t("APPS")
        hint: I18n.t("THEME_GTK_QT_HINT")
        CcRow {
            icon: "󰀻"
            label: I18n.t("ICON_THEME")
            value: root.s.iconTheme
            clickable: true
            onClicked: ShellState.askPick(I18n.t("ICON_THEME"),
                root.iconThemes.map(t => ({ value: t, label: t })), root.s.iconTheme, v => root.s.iconTheme = v)
        }
        CcRow {
            icon: "󰇀"
            label: I18n.t("CURSOR_THEME")
            value: root.s.cursorTheme
            clickable: true
            onClicked: ShellState.askPick(I18n.t("CURSOR_THEME"),
                root.cursorThemes.map(t => ({ value: t, label: t })), root.s.cursorTheme, v => root.s.cursorTheme = v)
        }
        CcRow {
            icon: "󰆿"
            label: I18n.t("CURSOR_SIZE")
            separator: false
            Segmented {
                width: 260
                options: [{ icon: "", label: "24" }, { icon: "", label: "32" }, { icon: "", label: "48" }, { icon: "", label: "64" }]
                currentIndex: Math.max(0, [24, 32, 48, 64].indexOf(root.s.cursorSize))
                onSelected: i => root.s.cursorSize = [24, 32, 48, 64][i]
            }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("FONTS")
        CcRow { icon: "󰛖"; label: I18n.t("UI"); value: Theme.font }
        CcRow { icon: "󰯂"; label: I18n.t("UI_ICONS"); value: Theme.iconFont }
        CcRow { icon: "󰆍"; label: I18n.t("TERMINAL"); value: "JetBrainsMono Nerd Font"; separator: false }
    }
}
