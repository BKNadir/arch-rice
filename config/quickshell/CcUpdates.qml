import QtQuick
import Quickshell

// Control center: updates (the desktop itself, official packages, AUR, Flatpak, firmware).
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)

    readonly property var repo: Updates.repo
    readonly property var aur: Updates.aur
    readonly property var flat: Updates.flat
    readonly property var snap: Updates.snap
    readonly property bool checking: Updates.checking
    property bool fwupd: false

    Cmd { id: firmware; onDone: (out, code) => root.fwupd = code === 0 }
    Component.onCompleted: { Updates.check(); firmware.run(["sh", "-c", "command -v fwupdmgr"]); }

    // Ouvre la commande dans le mini terminal intégré aux réglages
    function term(title: string, cmd: string): void {
        Terminal.run(title, cmd);
    }
    // Rafraîchit la liste dès qu'une mise à jour se termine
    Connections {
        target: Terminal
        function onFinishedChanged() { if (Terminal.finished) { Updates.check(); firmware.run(["sh", "-c", "command -v fwupdmgr"]); } }
    }
    readonly property int total: Updates.total

    CcCard {
        width: root.w
        CcRow {
            icon: root.checking || Updates.running ? "󰑓" : root.total > 0 ? "󰚰" : "󰄬"
            label: Updates.running ? I18n.t("UPD_RUNNING") + (Updates.last.total > 0 ? "  " + Math.min(Updates.last.done, Updates.last.total) + " / " + Updates.last.total : "")
                 : root.checking ? I18n.t("CHECKING_UPDATES")
                 : root.total > 0 ? I18n.t("X_UPDATES_AVAILABLE", [root.total]) : I18n.t("SYSTEM_UP_TO_DATE")
            hint: Updates.lastCheck ? I18n.t("LAST_CHECK_X", [Updates.lastCheck]) : ""
            separator: false
            Row {
                spacing: 8
                CcButton { visible: !Updates.running; text: I18n.t("CHECK"); busy: root.checking; onClicked: Updates.check() }
                CcButton {
                    visible: root.total > 0 || Updates.running
                    busy: Updates.running
                    primary: true
                    icon: "󰚰"
                    text: I18n.t("UPDATE_ALL")
                    onClicked: Updates.start()
                }
            }
        }
    }

    CcCard {
        width: root.w
        visible: Updates.restartText !== "" && !Updates.running
        CcRow {
            icon: "󰜉"
            label: Updates.restartText
            hint: Updates.restart.names.join(", ")
            separator: false
            CcButton { text: I18n.t(Updates.restart.what === "reboot" ? "RESTART" : "LOGOUT"); onClicked: Updates.askRestart() }
        }
    }

    // What the last run could not update
    CcCard {
        width: root.w
        visible: !Updates.running && Updates.failed.length > 0
        title: I18n.t("UPD_FAILED_X", [Updates.failed.length])
        Repeater {
            model: Updates.running ? [] : Updates.failed
            CcRow {
                required property var modelData
                required property int index
                icon: "󰀦"
                label: modelData.name
                hint: Updates.why(modelData)
                separator: index < Updates.failed.length - 1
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

    UpdList { title: "Simple-Arch"; items: Updates.desk }
    UpdList { title: I18n.t("PKGS_OFFICIAL_X", [root.repo.length]); items: root.repo }
    UpdList { title: I18n.t("AUR_X", [root.aur.length]); items: root.aur }
    UpdList { title: I18n.t("FLATPAK_X", [root.flat.length]); items: root.flat }
    UpdList { title: "Snap (" + root.snap.length + ")"; items: root.snap }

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
