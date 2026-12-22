import QtQuick
import Quickshell

// Control center: storage (disks, partitions usage, caches, trash, orphan packages).
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)

    property var mounts: []       // [{ source, target, fstype, size, used, avail }]
    property var disks: []        // [{ name, model, size }]
    property var sizes: ({})      // cache sizes in bytes
    property int orphans: 0

    function human(b: real): string {
        const u = ["o", "Ko", "Mo", "Go", "To"];
        let i = 0;
        while (b >= 1024 && i < u.length - 1) { b /= 1024; i++; }
        return (i > 1 ? b.toFixed(1) : Math.round(b)) + " " + I18n.t(u[i]);
    }
    function refresh(): void {
        df.run(["df", "-B1", "--output=source,target,fstype,size,used,avail", "-x", "tmpfs", "-x", "devtmpfs", "-x", "efivarfs", "-x", "overlay"]);
        lsblk.run(["lsblk", "-J", "-b", "-d", "-o", "NAME,MODEL,SIZE,TYPE,ROTA"]);
        du.run(["sh", "-c", "for p in /var/cache/pacman/pkg \"$HOME/.cache/yay\" \"$HOME/.cache\" \"$HOME/.local/share/Trash\" \"$HOME/.cache/thumbnails\"; do "
            + "printf '%s\\t%s\\n' \"$p\" \"$(du -sb \"$p\" 2>/dev/null | cut -f1)\"; done"]);
        orph.run(["sh", "-c", "pacman -Qdtq 2>/dev/null | wc -l"]);
    }
    Cmd {
        id: df
        onDone: out => root.mounts = out.split("\n").slice(1).filter(l => l.trim()).map(l => {
            const p = l.trim().split(/\s+/);
            return { source: p[0], target: p[1], fstype: p[2], size: +p[3], used: +p[4], avail: +p[5] };
        }).filter(m => m.size > 0 && !m.target.startsWith("/run") && !m.target.startsWith("/sys"))
    }
    Cmd { id: lsblk; onDone: out => { try { root.disks = JSON.parse(out).blockdevices.filter(d => d.type === "disk"); } catch (e) {} } }
    Cmd {
        id: du
        onDone: out => {
            const s = {};
            for (const l of out.split("\n")) { const [p, n] = l.split("\t"); if (p) s[p.replace(Quickshell.env("HOME"), "~")] = +n || 0; }
            root.sizes = s;
        }
    }
    Cmd { id: orph; onDone: out => root.orphans = parseInt(out) || 0 }
    Cmd { id: act; onDone: root.refresh() }
    Component.onCompleted: refresh()

    // Ouvre la commande dans le mini terminal intégré aux réglages
    function term(title: string, cmd: string): void {
        Terminal.run(title, cmd);
    }

    CcCard {
        width: root.w
        title: I18n.t("Disques")
        Repeater {
            model: root.disks
            CcRow {
                required property var modelData
                icon: modelData.rota ? "󰋊" : "󰨣"
                label: (modelData.model || modelData.name).trim()
                hint: "/dev/" + modelData.name + " · " + (modelData.rota ? I18n.t("Disque dur") : I18n.t("SSD"))
                value: root.human(modelData.size)
            }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("Espace utilisé")
        Repeater {
            model: root.mounts
            Item {
                required property var modelData
                width: parent.width
                height: 62
                Text {
                    y: 10
                    text: modelData.target + "  ·  " + modelData.fstype
                    color: Theme.fg
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize
                }
                Text {
                    y: 10
                    anchors.right: parent.right
                    text: I18n.t("%1 libres sur %2", [root.human(modelData.avail), root.human(modelData.size)])
                    color: Theme.fgDim
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize - 1
                }
                Rectangle {
                    y: 38
                    width: parent.width
                    height: 10
                    radius: 5
                    color: Theme.surfaceHi
                    Rectangle {
                        readonly property real f: modelData.used / modelData.size
                        width: parent.width * f
                        height: parent.height
                        radius: 5
                        color: f > 0.9 ? Theme.bad : f > 0.75 ? Theme.warn : Theme.accent
                    }
                }
            }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("Nettoyage")
        CcRow {
            icon: "󰏗"
            label: I18n.t("Cache des paquets (pacman)")
            hint: I18n.t("Garde la dernière version de chaque paquet installé.")
            value: root.human(root.sizes["/var/cache/pacman/pkg"] ?? 0)
            CcButton { text: I18n.t("Nettoyer"); onClicked: root.term(I18n.t("Cache des paquets (pacman)"), "sudo paccache -rk1 && sudo paccache -ruk0") }
        }
        CcRow {
            icon: "󰣇"
            label: I18n.t("Cache AUR (yay)")
            value: root.human(root.sizes["~/.cache/yay"] ?? 0)
            CcButton { text: I18n.t("Vider"); onClicked: act.run(["sh", "-c", "rm -rf \"$HOME/.cache/yay\"/*"]) }
        }
        CcRow {
            icon: "󰋩"
            label: I18n.t("Miniatures")
            value: root.human(root.sizes["~/.cache/thumbnails"] ?? 0)
            CcButton { text: I18n.t("Vider"); onClicked: act.run(["sh", "-c", "rm -rf \"$HOME/.cache/thumbnails\"/*"]) }
        }
        CcRow {
            icon: "󰩹"
            label: I18n.t("Corbeille")
            value: root.human(root.sizes["~/.local/share/Trash"] ?? 0)
            CcButton {
                text: I18n.t("Vider")
                onClicked: ShellState.askConfirm(I18n.t("Vider la corbeille ?"), I18n.t("Les fichiers seront supprimés définitivement."), I18n.t("Vider"),
                                                 () => act.run(["gio", "trash", "--empty"]))
            }
        }
        CcRow {
            icon: "󰆧"
            label: I18n.t("Paquets orphelins")
            hint: I18n.t("Dépendances qui ne servent plus à aucun paquet.")
            value: String(root.orphans)
            separator: false
            CcButton { visible: root.orphans > 0; text: I18n.t("Supprimer"); onClicked: root.term(I18n.t("Paquets orphelins"), "sudo pacman -Rns $(pacman -Qdtq)") }
        }
    }
}
