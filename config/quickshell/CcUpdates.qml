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
            label: root.checking ? I18n.t("CHECKING_UPDATES")
                 : root.total > 0 ? I18n.t("X_UPDATES_AVAILABLE", [root.total]) : I18n.t("SYSTEM_UP_TO_DATE")
            hint: root.lastCheck ? I18n.t("LAST_CHECK_X", [root.lastCheck]) : ""
            separator: false
            Row {
                spacing: 8
                CcButton { text: I18n.t("CHECK"); busy: root.checking; onClicked: root.check() }
                CcButton {
                    visible: root.total > 0
                    primary: true
                    icon: "󰚰"
                    text: I18n.t("UPDATE_ALL")
                    onClicked: root.term(I18n.t("UPDATES"), "if command -v yay >/dev/null; then yay -Syu; else sudo pacman -Syu; fi" + (root.flat.length > 0 ? " && flatpak update -y" : ""))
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

    UpdList { title: I18n.t("PKGS_OFFICIAL_X", [root.repo.length]); items: root.repo }
    UpdList { title: I18n.t("AUR_X", [root.aur.length]); items: root.aur }
    UpdList { title: I18n.t("FLATPAK_X", [root.flat.length]); items: root.flat }

    CcCard {
        width: root.w
        title: I18n.t("FIRMWARE")
        CcRow {
            icon: "󰍛"
            label: I18n.t("FIRMWARE_HINT")
            hint: root.fwupd ? I18n.t("VIA_FWUPD") : I18n.t("REQUIRES_FWUPD")
            separator: false
            CcButton {
                text: root.fwupd ? I18n.t("SEARCH") : I18n.t("INSTALL")
                onClicked: root.term(I18n.t("FIRMWARE"), root.fwupd ? "fwupdmgr refresh; fwupdmgr get-updates && fwupdmgr update" : "sudo pacman -S --needed fwupd")
            }
        }
    }
}
