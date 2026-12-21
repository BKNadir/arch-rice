import QtQuick
import Quickshell

// Control center: default applications and applications launched at startup.
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)
    readonly property string bin: Quickshell.env("HOME") + "/.local/bin/"

    property var defaults: ({})
    property var autostart: []     // [{ file, name, enabled }]

    readonly property var categories: [
        { id: "web", icon: "󰖟", label: "Navigateur web" },
        { id: "mail", icon: "󰇮", label: "Courriel" },
        { id: "files", icon: "󰉋", label: "Dossiers" },
        { id: "music", icon: "󰝚", label: "Musique" },
        { id: "video", icon: "󰕧", label: "Vidéos" },
        { id: "images", icon: "󰋩", label: "Images" },
        { id: "pdf", icon: "󰈦", label: "Documents PDF" },
        { id: "text", icon: "󰈙", label: "Fichiers texte" },
        { id: "archive", icon: "󰗄", label: "Archives" }
    ]

    function refresh(): void {
        defs.run([bin + "qs-defaults", "list"]);
        auto.run(["sh", "-c", "for f in \"$HOME\"/.config/autostart/*.desktop; do [ -f \"$f\" ] || continue; "
            + "n=$(sed -n 's/^Name=//p' \"$f\" | head -1); h=$(sed -n 's/^Hidden=//p' \"$f\" | head -1); echo \"$f|$n|$h\"; done"]);
    }
    Cmd { id: defs; onDone: out => { try { root.defaults = JSON.parse(out); } catch (e) {} } }
    Cmd {
        id: auto
        onDone: out => root.autostart = out.split("\n").filter(l => l).map(l => {
            const p = l.split("|"); return { file: p[0], name: p[1] || p[0].split("/").pop(), enabled: p[2] !== "true" };
        })
    }
    Cmd { id: act; onDone: root.refresh() }
    Component.onCompleted: refresh()

    function appName(cat: string, id: string): string {
        return (defaults[cat]?.apps ?? []).find(a => a.id === id)?.name ?? (id ? id.replace(/\.desktop$/, "") : I18n.t("Aucune"));
    }

    CcCard {
        width: root.w
        title: I18n.t("Applications par défaut")
        Repeater {
            model: root.categories
            CcRow {
                required property var modelData
                required property int index
                icon: modelData.icon
                label: I18n.t(modelData.label)
                value: root.appName(modelData.id, root.defaults[modelData.id]?.current ?? "")
                clickable: (root.defaults[modelData.id]?.apps.length ?? 0) > 0
                separator: index < root.categories.length - 1
                onClicked: ShellState.askPick(I18n.t(modelData.label),
                    root.defaults[modelData.id].apps.map(a => ({ value: a.id, label: a.name, hint: a.id })),
                    root.defaults[modelData.id].current,
                    id => act.run([root.bin + "qs-defaults", "set", modelData.id, id]))
            }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("Au démarrage")
        hint: I18n.t("Applications lancées automatiquement à l'ouverture de la session.")
        Repeater {
            model: root.autostart
            CcRow {
                required property var modelData
                icon: "󰐊"
                label: modelData.name
                hint: modelData.file.split("/").pop()
                Row {
                    spacing: 8
                    Toggle {
                        anchors.verticalCenter: parent.verticalCenter
                        checked: modelData.enabled
                        onToggled: act.run(["sh", "-c", modelData.enabled
                            ? "grep -q '^Hidden=' \"$1\" && sed -i 's/^Hidden=.*/Hidden=true/' \"$1\" || sed -i '/^\\[Desktop Entry\\]/a Hidden=true' \"$1\""
                            : "sed -i '/^Hidden=/d' \"$1\"", "sh", modelData.file])
                    }
                    CcButton {
                        icon: "󰩹"
                        text: ""
                        onClicked: ShellState.askConfirm(I18n.t("Retirer du démarrage ?"), modelData.name, I18n.t("Retirer"),
                                                         () => act.run(["rm", "-f", modelData.file]))
                    }
                }
            }
        }
        CcRow {
            icon: "󰐕"
            label: I18n.t("Ajouter une application…")
            clickable: true
            separator: false
            onClicked: apps.run([root.bin + "qs-defaults", "apps"])
        }
    }
    Cmd {
        id: apps
        onDone: out => {
            let list = [];
            try { list = JSON.parse(out); } catch (e) {}
            ShellState.askPick(I18n.t("Lancer au démarrage"), list.map(a => ({ value: a.id, label: a.name, hint: a.comment })), "",
                id => act.run(["sh", "-c", "mkdir -p \"$HOME/.config/autostart\"; for d in \"$HOME/.local/share/applications\" /usr/share/applications /var/lib/flatpak/exports/share/applications; do "
                    + "[ -f \"$d/$1\" ] && cp \"$d/$1\" \"$HOME/.config/autostart/$1\" && break; done", "sh", id]));
        }
    }
}
