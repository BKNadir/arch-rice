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
        title: I18n.t("Applications")
        hint: I18n.t("Appliqué aux applications GTK et Qt (Fichiers, Firefox, VLC…). Certaines applications doivent être relancées.")
        CcRow {
            icon: "󰔎"
            label: I18n.t("Style sombre")
            hint: I18n.t("Demande aux applications d'utiliser leur thème sombre.")
            Toggle { checked: root.s.appsDark; onToggled: root.s.appsDark = !root.s.appsDark }
        }
        CcRow {
            icon: "󰀻"
            label: I18n.t("Thème d'icônes")
            value: root.s.iconTheme
            clickable: true
            onClicked: ShellState.askPick(I18n.t("Thème d'icônes"),
                root.iconThemes.map(t => ({ value: t, label: t })), root.s.iconTheme, v => root.s.iconTheme = v)
        }
        CcRow {
            icon: "󰇀"
            label: I18n.t("Thème du curseur")
            value: root.s.cursorTheme
            clickable: true
            onClicked: ShellState.askPick(I18n.t("Thème du curseur"),
                root.cursorThemes.map(t => ({ value: t, label: t })), root.s.cursorTheme, v => root.s.cursorTheme = v)
        }
        CcRow {
            icon: "󰆿"
            label: I18n.t("Taille du curseur")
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
        title: I18n.t("Polices")
        CcRow { icon: "󰛖"; label: I18n.t("Interface"); value: Theme.font }
        CcRow { icon: "󰯂"; label: I18n.t("Icônes de l'interface"); value: Theme.iconFont }
        CcRow { icon: "󰆍"; label: I18n.t("Terminal"); value: "JetBrainsMono Nerd Font"; separator: false }
    }
}
