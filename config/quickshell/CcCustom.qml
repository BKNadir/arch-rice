import QtQuick
import Quickshell

// Control center : scripts Lua custom propres à ce PC.
// Un fichier ~/.config/hypr/custom/<nom>.lua = une feature, chargée par hyprland.lua.
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 900)
    readonly property string dir: Quickshell.env("HOME") + "/.config/hypr/custom"
    property var scripts: []     // [{ file, path, enabled, name, description }]
    property bool loaded: false

    function refresh(): void {
        list.run(["sh", "-c",
            'dir="$1"; [ -d "$dir" ] || exit 0; ' +
            'for f in "$dir"/*.lua "$dir"/*.lua.disabled; do ' +
            '  [ -f "$f" ] || continue; ' +
            '  b=${f##*/}; case "$b" in *.disabled) en=0; b=${b%.disabled};; *) en=1;; esac; ' +
            '  name=$(sed -n "s/^-- [Nn]ame:[[:space:]]*//p" "$f" | head -1); ' +
            '  desc=$(sed -n "s/^-- [Dd]escription:[[:space:]]*//p" "$f" | head -1); ' +
            '  printf "%s\\t%s\\t%s\\t%s\\t%s\\n" "$b" "$en" "$name" "$desc" "$f"; ' +
            'done | sort',
            "sh", dir]);
    }

    Component.onCompleted: refresh()

    Cmd {
        id: list
        onDone: out => {
            const rows = [];
            for (const line of out.split("\n")) {
                if (line.trim() === "") continue;
                const p = line.split("\t");
                if (p.length < 5) continue;
                rows.push({
                    file: p[0],
                    enabled: p[1] === "1",
                    name: p[2] || p[0],
                    description: p[3] || "",
                    path: p[4]
                });
            }
            root.scripts = rows;
            root.loaded = true;
        }
    }

    Cmd { id: act; onDone: root.refresh() }

    Timer {
        id: refreshLater
        interval: 600
        onTriggered: root.refresh()
    }

    function applyChange(): void {
        act.run(["hyprctl", "reload"]);
        refreshLater.restart();
    }
    function toggle(script): void {
        const from = script.path;
        const to = script.enabled ? from + ".disabled" : from.replace(/\.disabled$/, "");
        Quickshell.execDetached(["sh", "-c", 'mv -- "$1" "$2" && hyprctl reload', "sh", from, to]);
        refreshLater.restart();
    }
    function edit(script): void {
        Quickshell.execDetached(["kitty", "-e", "nvim", script.path]);
    }
    function create(): void {
        let name = newName.text.trim().toLowerCase();
        if (name === "") return;
        if (!name.endsWith(".lua")) name += ".lua";
        if (!/^[a-z0-9_-]+\.lua$/.test(name)) return;
        newName.text = "";
        Quickshell.execDetached(["sh", "-c",
            'mkdir -p "$1"; f="$2/$3"; ' +
            '[ -e "$f" ] || printf -- "-- name: %s\\n-- description: %s\\n\\n" "$4" "$5" > "$f"; ' +
            'kitty -e nvim "$f" >/dev/null 2>&1 &',
            "sh", root.dir, root.dir, name, name.replace(/\.lua$/, ""), ""]);
        refreshLater.restart();
    }

    CcCard {
        width: root.w
        title: I18n.t("Scripts custom (Lua)")
        hint: I18n.t("Un fichier = une feature, dans %1. Activer ou désactiver un script recharge Hyprland. Les actions déclarées avec qs_bind apparaissent aussi dans Raccourcis.", [root.dir])

        CcRow {
            icon: "󰉋"
            label: I18n.t("Dossier des scripts custom")
            hint: root.dir
            separator: true
            Row {
                spacing: 8
                CcButton {
                    icon: "󰉏"
                    text: I18n.t("Ouvrir")
                    onClicked: Quickshell.execDetached(["xdg-open", root.dir])
                }
                CcButton {
                    icon: "󰑓"
                    text: I18n.t("Recharger Hyprland")
                    onClicked: root.applyChange()
                }
            }
        }

        CcRow {
            icon: "󰐕"
            label: I18n.t("Nouveau script Lua")
            hint: I18n.t("Crée un fichier vide dans le dossier custom et l'ouvre dans l'éditeur")
            separator: root.scripts.length > 0
            Row {
                spacing: 8
                CcField {
                    id: newName
                    width: 230
                    placeholder: "ma-feature.lua"
                    onAccepted: root.create()
                }
                CcButton {
                    text: I18n.t("Créer")
                    enabled: newName.text.trim() !== ""
                    onClicked: root.create()
                }
            }
        }

        Repeater {
            model: root.scripts
            CcRow {
                id: row
                required property var modelData
                required property int index
                icon: "󰆍"
                label: I18n.t(row.modelData.name)
                hint: (row.modelData.description !== "" ? I18n.t(row.modelData.description) + " · " : "") + row.modelData.file
                value: row.modelData.enabled ? I18n.t("Actif") : I18n.t("Désactivé")
                separator: index < root.scripts.length - 1
                Row {
                    spacing: 8
                    CcButton {
                        icon: "󰏫"
                        text: I18n.t("Modifier")
                        onClicked: root.edit(row.modelData)
                    }
                    Toggle {
                        anchors.verticalCenter: parent.verticalCenter
                        checked: row.modelData.enabled
                        onToggled: root.toggle(row.modelData)
                    }
                }
            }
        }

        CcRow {
            visible: root.loaded && root.scripts.length === 0
            icon: "󰅖"
            label: I18n.t("Aucun script custom")
            hint: I18n.t("Crée un fichier ci-dessus ou dépose un .lua dans le dossier custom.")
            separator: false
        }
    }
}
