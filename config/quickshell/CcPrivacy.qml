import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

// Control center: security and privacy (screen lock, firewall, clipboard history,
// recent files, microphone / camera use).
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)
    readonly property var s: Settings.data

    property string firewall: ""        // "ufw", "firewalld" or ""
    property bool firewallOn: false
    property int clipCount: 0
    property string cameraUsers: ""

    function refresh(): void {
        fw.run(["sh", "-c", "if command -v ufw >/dev/null; then echo ufw; systemctl is-active ufw; elif command -v firewall-cmd >/dev/null; then echo firewalld; systemctl is-active firewalld; fi"]);
        clip.run(["sh", "-c", "cliphist list 2>/dev/null | wc -l"]);
        cam.run(["sh", "-c", "for d in /dev/video*; do [ -e \"$d\" ] && fuser \"$d\" 2>/dev/null; done | xargs -r ps -o comm= -p 2>/dev/null | sort -u | tr '\\n' ' '"]);
    }
    Cmd { id: fw; onDone: out => { const l = out.trim().split("\n"); root.firewall = l[0] ?? ""; root.firewallOn = l[1] === "active"; } }
    Cmd { id: clip; onDone: out => root.clipCount = parseInt(out) || 0 }
    Cmd { id: cam; onDone: out => root.cameraUsers = out.trim() }
    Cmd { id: act; onDone: root.refresh() }
    Component.onCompleted: refresh()

    // Apps currently recording audio: capture streams (non-sink stream nodes)
    readonly property var recorders: Pipewire.nodes.values.filter(n => n.isStream && !n.isSink && n.audio && !Channels.own(n))
    PwObjectTracker { objects: root.recorders }

    CcCard {
        width: root.w
        title: I18n.t("LOCKING")
        CcRow {
            icon: "󰌾"
            label: I18n.t("LOCK_SCREEN_AFTER")
            value: root.s.idleLock === 0 ? I18n.t("NEVER") : I18n.t("X_MIN", [root.s.idleLock])
            clickable: true
            onClicked: ShellState.controlPage = "energie"
        }
        CcRow {
            icon: "󰍁"
            label: I18n.t("LOCK_BEFORE_SUSPEND")
            separator: false
            Toggle { checked: root.s.lockOnSuspend; onToggled: root.s.lockOnSuspend = !root.s.lockOnSuspend }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("FIREWALL")
        CcRow {
            icon: root.firewallOn ? "󰒘" : "󰦞"
            label: root.firewall === "" ? I18n.t("ERR_NO_FIREWALL") : root.firewall
            hint: root.firewall === "" ? I18n.t("INSTALL_UFW_HINT")
                                       : (root.firewallOn ? I18n.t("ACTIVE") : I18n.t("INACTIVE"))
            separator: false
            CcButton {
                visible: root.firewall === ""
                text: I18n.t("INSTALL")
                onClicked: Terminal.run(I18n.t("FIREWALL"),
                    "sudo pacman -S --needed ufw && sudo ufw default deny incoming && sudo ufw default allow outgoing && sudo ufw enable && sudo systemctl enable --now ufw")
            }
            CcButton {
                visible: root.firewall === "ufw"
                text: root.firewallOn ? I18n.t("DISABLE") : I18n.t("ENABLE")
                onClicked: Terminal.run(I18n.t("FIREWALL"), root.firewallOn ? "sudo ufw disable" : "sudo ufw enable")
            }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("PRIVACY")
        CcRow {
            icon: "󰅌"
            label: I18n.t("CLIPBOARD_HISTORY")
            hint: I18n.t("CLIPBOARD_X_SAVED", [root.clipCount])
            CcButton {
                text: I18n.t("CLEAR")
                onClicked: ShellState.askConfirm(I18n.t("CLIPBOARD_CLEAR_ASK"), I18n.t("CLIPBOARD_CLEAR_HINT"),
                                                 I18n.t("CLEAR"), () => act.run(["cliphist", "wipe"]))
            }
        }
        CcRow {
            icon: "󰋚"
            label: I18n.t("RECENT_FILES")
            hint: I18n.t("RECENT_FILES_HINT")
            CcButton {
                text: I18n.t("CLEAR")
                onClicked: act.run(["sh", "-c", "rm -f \"$HOME/.local/share/recently-used.xbel\""])
            }
        }
        CcRow {
            icon: "󰍬"
            label: I18n.t("KEY_MIC")
            hint: root.recorders.length > 0
                ? I18n.t("USED_BY_X", [root.recorders.map(n => n.properties["application.name"] ?? n.name).join(", ")])
                : I18n.t("NO_APP_USES_MIC")
        }
        CcRow {
            icon: "󰄀"
            label: I18n.t("CAMERA")
            hint: root.cameraUsers !== "" ? I18n.t("USED_BY_X_FEM", [root.cameraUsers]) : I18n.t("NO_APP_USES_CAMERA")
            separator: false
        }
    }
}
