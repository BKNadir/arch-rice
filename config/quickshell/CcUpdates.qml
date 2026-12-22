import QtQuick
import Quickshell

// Control center: updates (official packages, AUR, Flatpak, firmware).
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)

    property var repo: []
    property var aur: []
    property var flat: []
    property bool checking: false
    property string lastCheck: ""
    property bool fwupd: false

    function check(): void {
        checking = true;
        upd.run(["sh", "-c", "checkupdates 2>/dev/null; echo ---; command -v yay >/dev/null && yay -Qua 2>/dev/null; echo ---; "
            + "command -v flatpak >/dev/null && flatpak remote-ls --updates --columns=application 2>/dev/null; echo ---; command -v fwupdmgr"]);
    }
    Cmd {
        id: upd
        onDone: out => {
            const [r, a, f, fw] = out.split("---\n");
            const lines = x => (x ?? "").split("\n").filter(l => l.trim());
            root.repo = lines(r);
            root.aur = lines(a);
            root.flat = lines(f);
            root.fwupd = (fw ?? "").trim() !== "";
            root.checking = false;
            root.lastCheck = new Date().toLocaleTimeString(Qt.locale(I18n.locale), Locale.ShortFormat);
        }
    }
    Component.onCompleted: check()

    // Ouvre la commande dans le mini terminal intégré aux réglages
    function term(title: string, cmd: string): void {
        Terminal.run(title, cmd);
    }
    // Rafraîchit la liste dès qu'une mise à jour se termine
    Connections {
        target: Terminal
        function onFinishedChanged() { if (Terminal.finished) root.check(); }
    }
    readonly property int total: repo.length + aur.length + flat.length

    CcCard {
        width: root.w
        CcRow {
            icon: root.checking ? "󰑓" : root.total > 0 ? "󰚰" : "󰄬"
            label: root.checking ? I18n.t("Recherche des mises à jour…")
                 : root.total > 0 ? I18n.t("%1 mises à jour disponibles", [root.total]) : I18n.t("Le système est à jour")
            hint: root.lastCheck ? I18n.t("Dernière vérification : %1", [root.lastCheck]) : ""
            separator: false
            Row {
                spacing: 8
                CcButton { text: I18n.t("Vérifier"); busy: root.checking; onClicked: root.check() }
                CcButton {
                    visible: root.total > 0
                    primary: true
                    icon: "󰚰"
                    text: I18n.t("Tout mettre à jour")
                    onClicked: root.term(I18n.t("Mises à jour"), "yay -Syu" + (root.flat.length > 0 ? " && flatpak update -y" : ""))
                }
            }
        }
    }

    component UpdList: CcCard {
        id: ul
        property var items: []
        property string kind: ""
        width: root.w
        visible: items.length > 0
        Repeater {
            model: ul.items.slice(0, 60)
            CcRow {
                required property string modelData
                required property int index
                readonly property var p: modelData.split(/\s+/)
                icon: "󰏗"
                label: p[0]
                value: p.length >= 4 ? p[1] + " → " + p[3] : (p[1] ?? "")
                separator: index < Math.min(ul.items.length, 60) - 1
            }
        }
    }

    UpdList { title: I18n.t("Paquets officiels (%1)", [root.repo.length]); items: root.repo }
    UpdList { title: I18n.t("AUR (%1)", [root.aur.length]); items: root.aur }
    UpdList { title: I18n.t("Flatpak (%1)", [root.flat.length]); items: root.flat }

    CcCard {
        width: root.w
        title: I18n.t("Micrologiciels")
        CcRow {
            icon: "󰍛"
            label: I18n.t("Mises à jour du BIOS et des périphériques")
            hint: root.fwupd ? I18n.t("Via fwupd (LVFS).") : I18n.t("Nécessite fwupd.")
            separator: false
            CcButton {
                text: root.fwupd ? I18n.t("Rechercher") : I18n.t("Installer")
                onClicked: root.term(I18n.t("Micrologiciels"), root.fwupd ? "fwupdmgr refresh; fwupdmgr get-updates && fwupdmgr update" : "sudo pacman -S --needed fwupd")
            }
        }
    }
}
