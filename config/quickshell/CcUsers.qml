import QtQuick
import Quickshell

// Control center: user accounts (current user details, picture, password, shell, other users)
// and account security: login name rename, keyring auto-unlock and keyring password change.
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)
    readonly property string home: Quickshell.env("HOME")
    readonly property string keyringBin: home + "/.local/bin/simple-arch-keyring"
    readonly property string renameBin: "/usr/local/bin/simple-arch-rename-user"

    property var me: ({})
    property var users: []
    property var shells: []
    property int faceStamp: 0
    property bool hasFace: false
    // Security section state
    property string pendingRename: ""
    property string keyringLocked: ""   // "0" unlocked, "1" locked
    property bool keyringSaved: false
    property string secMsg: ""
    property bool secBad: false
    property string pwMsg: ""
    property bool pwBad: false

    Cmd { id: faceCheck; onDone: (out, code) => root.hasFace = code === 0 }
    onFaceStampChanged: faceCheck.run(["test", "-f", root.home + "/.face"])

    function refresh(): void {
        info.run(["sh", "-c", "getent passwd \"$USER\"; echo ---; id -Gn; echo ---; getent passwd | awk -F: '$3>=1000 && $3<60000 {print $1\":\"$5}'; echo ---; grep '^/' /etc/shells"]);
    }
    Cmd {
        id: info
        onDone: out => {
            const [pw, groups, others, sh] = out.split("---\n");
            const p = (pw ?? "").trim().split(":");
            root.me = { user: p[0], uid: p[2], name: (p[4] ?? "").split(",")[0], home: p[5], shell: p[6],
                        groups: (groups ?? "").trim().split(" ") };
            root.users = (others ?? "").trim().split("\n").filter(l => l).map(l => { const q = l.split(":"); return { user: q[0], name: q[1].split(",")[0] }; });
            root.shells = Array.from(new Set((sh ?? "").trim().split("\n").filter(l => l)));
        }
    }
    Cmd { id: act; onDone: { root.faceStamp++; root.refresh(); } }

    // Keyring status + saved key + pending rename
    function refreshSecurity(): void {
        krStatus.run([root.keyringBin, "status"]);
        renameState.run([root.renameBin, "pending"]);
    }
    Cmd {
        id: krStatus
        onDone: out => {
            for (const l of out.trim().split("\n")) {
                const [k, v] = l.split("=");
                if (k === "locked") root.keyringLocked = v;
                else if (k === "saved") root.keyringSaved = v === "1";
            }
        }
    }
    Cmd { id: renameState; onDone: out => root.pendingRename = out.trim() }
    Timer { interval: 3000; repeat: true; running: root.visible; onTriggered: root.refreshSecurity() }

    function saveKey(t: string): void {
        if (krSave.running) return;
        if (t === "") { root.secMsg = I18n.t("KEYRING_ENTER_KEY"); root.secBad = true; return; }
        krSave.run([root.keyringBin, "save"], t + "\n");
    }
    Cmd {
        id: krSave
        onDone: (out, code) => {
            if (code === 0) {
                keyField.text = "";
                root.secMsg = I18n.t("KEYRING_KEY_SAVED");
                root.secBad = false;
            } else {
                root.secMsg = root.err.includes("invalid password") ? I18n.t("ERR_KEYRING_KEY_WRONG") : I18n.t("ERR_KEYRING_ACCESS");
                root.secBad = true;
            }
            root.refreshSecurity();
        }
    }
    Cmd {
        id: krForget
        onDone: { root.secMsg = I18n.t("KEYRING_KEY_REMOVED"); root.secBad = false; root.refreshSecurity(); }
    }
    function forgetKey(): void { krForget.run([root.keyringBin, "forget"]) }

    function changeKey(): void {
        if (krChange.running) return;
        const old = oldKeyField.text, nw = newKeyField.text;
        if (nw === "") { root.pwMsg = I18n.t("ERR_NEW_PWD_EMPTY"); root.pwBad = true; return; }
        krChange.run([root.keyringBin, "change"], old + "\n" + nw + "\n");
    }
    Cmd {
        id: krChange
        onDone: (out, code) => {
            if (code === 0) {
                oldKeyField.text = "";
                newKeyField.text = "";
                root.pwMsg = I18n.t("KEYRING_PWD_CHANGED");
                root.pwBad = false;
                root.refreshSecurity();
            } else {
                root.pwMsg = root.err.includes("invalid password") ? I18n.t("ERR_KEYRING_PWD_WRONG") : I18n.t("ERR_KEYRING_PWD_CHANGE");
                root.pwBad = true;
            }
        }
    }

    function askRename(t: string): void {
        const u = t.trim();
        if (!/^[a-z_][a-z0-9_-]{0,31}$/.test(u) || u === "root") {
            root.secMsg = I18n.t("ERR_USERNAME_INVALID");
            root.secBad = true;
            return;
        }
        if (u === root.me.user) {
            root.secMsg = I18n.t("ERR_USERNAME_SAME");
            root.secBad = true;
            return;
        }
        root.secMsg = "";
        ShellState.askConfirm(I18n.t("RENAME_ACCOUNT_ASK"),
            I18n.t("RENAME_X_TO_Y_HINT", [root.me.user, u]),
            I18n.t("RENAME"), () => root.term(I18n.t("RENAME"), "sudo simple-arch-rename-user schedule " + u));
    }

    Component.onCompleted: { refresh(); faceCheck.run(["test", "-f", root.home + "/.face"]); refreshSecurity(); }

    // Ouvre la commande dans le mini terminal intégré aux réglages
    function term(title: string, cmd: string): void {
        Terminal.run(title, cmd);
    }

    // Profile header: picture (~/.face), name, login
    Row {
        spacing: 18
        MouseArea {
            id: face
            width: 84; height: 84
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: pics.run(["sh", "-c", "find \"$(xdg-user-dir PICTURES)\" \"$1\" -maxdepth 2 -type f \\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' \\) | sort -u | head -300", "sh", WallpaperState.dir])
            Rectangle {
                anchors.fill: parent
                radius: 42
                color: Theme.accentSoft
                border.width: 2
                border.color: face.containsMouse ? Theme.accent : Theme.accentLine
                clip: true
                Text {
                    anchors.centerIn: parent
                    visible: img.status !== Image.Ready
                    text: (root.me.name || root.me.user || "?").charAt(0).toUpperCase()
                    color: Theme.accent
                    font.family: Theme.font
                    font.pixelSize: 36
                    font.weight: Font.DemiBold
                }
                Image {
                    id: img
                    anchors.fill: parent
                    source: root.hasFace ? "file://" + root.home + "/.face?" + root.faceStamp : ""
                    sourceSize.width: 168
                    fillMode: Image.PreserveAspectCrop
                    cache: false
                }
            }
            Rectangle {
                anchors.right: parent.right; anchors.bottom: parent.bottom
                width: 28; height: 28; radius: 14
                color: Theme.accent
                Text { anchors.centerIn: parent; text: "󰏫"; color: Theme.accentInk; font.family: Theme.iconFont; font.pixelSize: 14 }
            }
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4
            Text { text: root.me.name || root.me.user || ""; color: Theme.fg; font.family: Theme.font; font.pixelSize: Theme.fontSize + 8; font.weight: Font.DemiBold }
            Text { text: root.me.user ? "@" + root.me.user + " · " + (root.me.groups.includes("wheel") ? I18n.t("ADMIN") : I18n.t("USER_STANDARD")) : ""; color: Theme.fgDim; font.family: Theme.font; font.pixelSize: Theme.fontSize }
        }
    }
    Cmd {
        id: pics
        onDone: out => ShellState.askPick(I18n.t("ACCOUNT_PICTURE"),
            out.split("\n").filter(f => f).map(f => ({ value: f, label: f.split("/").pop(), hint: f })), "",
            f => act.run(["magick", f, "-resize", "256x256^", "-gravity", "center", "-extent", "256x256", root.home + "/.face"]))
    }

    CcCard {
        width: root.w
        title: I18n.t("MY_ACCOUNT")
        CcRow {
            icon: "󰀄"
            label: I18n.t("FULL_NAME")
            hint: I18n.t("SHOWN_ON_LOGIN_SCREEN")
            CcField {
                width: 240
                text: root.me.name ?? ""
                onAccepted: t => root.term(I18n.t("FULL_NAME"), "chfn -f \"" + t.replace(/"/g, "") + "\"")
            }
        }
        CcRow {
            icon: "󰌋"
            label: I18n.t("PWD")
            clickable: true
            value: I18n.t("CHANGE_BTN")
            onClicked: root.term(I18n.t("PWD"), "passwd")
        }
        CcRow {
            icon: "󰆍"
            label: I18n.t("SHELL")
            value: root.me.shell ?? ""
            clickable: true
            onClicked: ShellState.askPick(I18n.t("SHELL"), root.shells.map(x => ({ value: x, label: x.split("/").pop(), hint: x })), root.me.shell,
                                          v => root.term(I18n.t("SHELL"), "chsh -s " + v))
        }
        CcRow { icon: "󰋜"; label: I18n.t("HOME_FOLDER"); value: root.me.home ?? "" }
        CcRow { icon: "󰀎"; label: I18n.t("GROUPS"); hint: (root.me.groups ?? []).join(", "); separator: false }
    }

    CcCard {
        width: root.w
        title: I18n.t("SECURITY")
        CcRow {
            icon: "󰀄"
            label: I18n.t("LOGIN_NAME")
            hint: root.pendingRename !== ""
                ? I18n.t("RENAME_X_TO_Y_PENDING", root.pendingRename.split(/\s+/))
                : I18n.t("LOGIN_NAME_HINT")
            Row {
                spacing: 8
                CcField {
                    id: loginField
                    width: 190
                    anchors.verticalCenter: parent.verticalCenter
                    placeholder: I18n.t("USERNAME_NEW")
                    onAccepted: t => root.askRename(t)
                }
                CcButton {
                    anchors.verticalCenter: parent.verticalCenter
                    text: I18n.t("RENAME")
                    onClicked: root.askRename(loginField.text)
                }
                CcButton {
                    visible: root.pendingRename !== ""
                    anchors.verticalCenter: parent.verticalCenter
                    text: I18n.t("CANCEL")
                    onClicked: root.term(I18n.t("RENAME"), "sudo simple-arch-rename-user cancel")
                }
            }
        }
        CcRow {
            icon: root.keyringLocked === "0" ? "󰌾" : "󰌿"
            label: I18n.t("KEYRING")
            hint: root.keyringSaved
                ? I18n.t("KEYRING_KEY_SAVED_AUTO")
                : I18n.t("KEYRING_UNLOCK_HINT")
            value: root.keyringLocked === "0" ? I18n.t("UNLOCKED") : I18n.t("LOCKED")
        }
        CcRow {
            icon: "󰌋"
            label: I18n.t("KEYRING_KEY")
            hint: I18n.t("KEYRING_KEY_HINT")
            Row {
                spacing: 8
                CcField {
                    id: keyField
                    width: 180
                    anchors.verticalCenter: parent.verticalCenter
                    password: true
                    revealable: true
                    placeholder: I18n.t("PWD")
                    onAccepted: t => root.saveKey(t)
                }
                CcButton {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.keyringSaved ? I18n.t("UPDATE") : I18n.t("SAVE")
                    busy: krSave.running
                    onClicked: root.saveKey(keyField.text)
                }
                CcButton {
                    visible: root.keyringSaved
                    anchors.verticalCenter: parent.verticalCenter
                    text: I18n.t("FORGET")
                    onClicked: root.forgetKey()
                }
            }
            separator: false
        }
    }
    Text {
        visible: root.secMsg !== ""
        width: root.w
        leftPadding: 4
        wrapMode: Text.WordWrap
        text: root.secMsg
        color: root.secBad ? Theme.bad : Theme.good
        font.family: Theme.font
        font.pixelSize: Theme.fontSize - 1
    }

    CcCard {
        width: root.w
        title: I18n.t("KEYRING_PWD")
        CcRow {
            icon: "󰌋"
            label: I18n.t("PWD_CURRENT")
            CcField {
                id: oldKeyField
                width: 220
                password: true
                revealable: true
            }
        }
        CcRow {
            icon: "󰌋"
            label: I18n.t("PWD_NEW")
            hint: I18n.t("KEYRING_KEY_UPDATE_HINT")
            CcField {
                id: newKeyField
                width: 220
                password: true
                revealable: true
                onAccepted: root.changeKey()
            }
        }
        CcRow {
            icon: "󰑓"
            label: I18n.t("KEYRING_CHANGE_PWD")
            separator: false
            CcButton {
                text: I18n.t("CHANGE")
                busy: krChange.running
                onClicked: root.changeKey()
            }
        }
    }
    Text {
        visible: root.pwMsg !== ""
        width: root.w
        leftPadding: 4
        wrapMode: Text.WordWrap
        text: root.pwMsg
        color: root.pwBad ? Theme.bad : Theme.good
        font.family: Theme.font
        font.pixelSize: Theme.fontSize - 1
    }

    CcCard {
        width: root.w
        title: I18n.t("OTHER_USERS")
        Repeater {
            model: root.users.filter(u => u.user !== root.me.user)
            CcRow { required property var modelData; icon: "󰀉"; label: modelData.name || modelData.user; value: modelData.user }
        }
        CcRow {
            icon: "󰐕"
            label: I18n.t("ADD_USER")
            hint: I18n.t("PWD_IN_TERMINAL_HINT")
            clickable: true
            separator: false
            onClicked: root.term(I18n.t("ADD_USER"), "read -p 'Identifiant du nouvel utilisateur : ' u && sudo useradd -m -G users \"$u\" && sudo passwd \"$u\"")
        }
    }
}
