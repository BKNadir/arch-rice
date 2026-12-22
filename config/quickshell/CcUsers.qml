import QtQuick
import Quickshell

// Control center: user accounts (current user details, picture, password, shell, other users).
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)
    readonly property string home: Quickshell.env("HOME")

    property var me: ({})
    property var users: []
    property var shells: []
    property int faceStamp: 0
    property bool hasFace: false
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
    Component.onCompleted: { refresh(); faceCheck.run(["test", "-f", root.home + "/.face"]); }

    function term(cmd: string): void {
        Quickshell.execDetached(["kitty", "-e", "sh", "-c", cmd + "; echo; read -p 'Entrée pour fermer' x"]);
    }

    // Profile header: picture (~/.face), name, login
    Row {
        spacing: 18
        MouseArea {
            id: face
            width: 84; height: 84
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: pics.run(["sh", "-c", "find \"$(xdg-user-dir PICTURES)\" \"$HOME/Pictures/wallpaper\" -maxdepth 2 -type f \\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' \\) | head -300"])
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
            Text { text: root.me.user ? "@" + root.me.user + " · " + (root.me.groups.includes("wheel") ? I18n.t("Administrateur") : I18n.t("Utilisateur standard")) : ""; color: Theme.fgDim; font.family: Theme.font; font.pixelSize: Theme.fontSize }
        }
    }
    Cmd {
        id: pics
        onDone: out => ShellState.askPick(I18n.t("Photo du compte"),
            out.split("\n").filter(f => f).map(f => ({ value: f, label: f.split("/").pop(), hint: f })), "",
            f => act.run(["magick", f, "-resize", "256x256^", "-gravity", "center", "-extent", "256x256", root.home + "/.face"]))
    }

    CcCard {
        width: root.w
        title: I18n.t("Mon compte")
        CcRow {
            icon: "󰀄"
            label: I18n.t("Nom complet")
            hint: I18n.t("Affiché sur l'écran de connexion.")
            CcField {
                width: 240
                text: root.me.name ?? ""
                onAccepted: t => root.term("chfn -f \"" + t.replace(/"/g, "") + "\"")
            }
        }
        CcRow {
            icon: "󰌋"
            label: I18n.t("Mot de passe")
            clickable: true
            value: I18n.t("Changer…")
            onClicked: root.term("passwd")
        }
        CcRow {
            icon: "󰆍"
            label: I18n.t("Shell")
            value: root.me.shell ?? ""
            clickable: true
            onClicked: ShellState.askPick(I18n.t("Shell"), root.shells.map(x => ({ value: x, label: x.split("/").pop(), hint: x })), root.me.shell,
                                          v => root.term("chsh -s " + v))
        }
        CcRow { icon: "󰋜"; label: I18n.t("Dossier personnel"); value: root.me.home ?? "" }
        CcRow { icon: "󰀎"; label: I18n.t("Groupes"); hint: (root.me.groups ?? []).join(", "); separator: false }
    }

    CcCard {
        width: root.w
        title: I18n.t("Autres utilisateurs")
        Repeater {
            model: root.users.filter(u => u.user !== root.me.user)
            CcRow { required property var modelData; icon: "󰀉"; label: modelData.name || modelData.user; value: modelData.user }
        }
        CcRow {
            icon: "󰐕"
            label: I18n.t("Ajouter un utilisateur…")
            hint: I18n.t("Dans le terminal, avec ton mot de passe administrateur.")
            clickable: true
            separator: false
            onClicked: root.term("read -p 'Identifiant du nouvel utilisateur : ' u && sudo useradd -m -G users \"$u\" && sudo passwd \"$u\"")
        }
    }
}
