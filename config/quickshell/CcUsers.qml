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
    readonly property string keyringBin: home + "/.local/bin/arch-rice-keyring"
    readonly property string renameBin: "/usr/local/bin/arch-rice-rename-user"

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
        if (t === "") { root.secMsg = I18n.t("Entre la clé du trousseau."); root.secBad = true; return; }
        krSave.run([root.keyringBin, "save"], t + "\n");
    }
    Cmd {
        id: krSave
        onDone: (out, code) => {
            if (code === 0) {
                keyField.text = "";
                root.secMsg = I18n.t("Clé enregistrée.");
                root.secBad = false;
            } else {
                root.secMsg = root.err.includes("invalid password") ? I18n.t("Clé incorrecte.") : I18n.t("Impossible d'accéder au trousseau.");
                root.secBad = true;
            }
            root.refreshSecurity();
        }
    }
    Cmd {
        id: krForget
        onDone: { root.secMsg = I18n.t("Clé supprimée."); root.secBad = false; root.refreshSecurity(); }
    }
    function forgetKey(): void { krForget.run([root.keyringBin, "forget"]) }

    function changeKey(): void {
        if (krChange.running) return;
        const old = oldKeyField.text, nw = newKeyField.text;
        if (nw === "") { root.pwMsg = I18n.t("Le nouveau mot de passe ne peut pas être vide."); root.pwBad = true; return; }
        krChange.run([root.keyringBin, "change"], old + "\n" + nw + "\n");
    }
    Cmd {
        id: krChange
        onDone: (out, code) => {
            if (code === 0) {
                oldKeyField.text = "";
                newKeyField.text = "";
                root.pwMsg = I18n.t("Mot de passe du trousseau changé.");
                root.pwBad = false;
                root.refreshSecurity();
            } else {
                root.pwMsg = root.err.includes("invalid password") ? I18n.t("Mot de passe actuel du trousseau incorrect.") : I18n.t("Impossible de changer le mot de passe du trousseau.");
                root.pwBad = true;
            }
        }
    }

    function askRename(t: string): void {
        const u = t.trim();
        if (!/^[a-z_][a-z0-9_-]{0,31}$/.test(u) || u === "root") {
            root.secMsg = I18n.t("Identifiant invalide (minuscules, chiffres, « _ » ou « - », 32 caractères max).");
            root.secBad = true;
            return;
        }
        if (u === root.me.user) {
            root.secMsg = I18n.t("C'est déjà ton identifiant.");
            root.secBad = true;
            return;
        }
        root.secMsg = "";
        ShellState.askConfirm(I18n.t("Renommer le compte ?"),
            I18n.t("L'identifiant passera de %1 à %2 au prochain démarrage ; le dossier personnel devient /home/%2.", [root.me.user, u]),
            I18n.t("Renommer"), () => root.term(I18n.t("Renommer"), "sudo arch-rice-rename-user schedule " + u));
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
                onAccepted: t => root.term(I18n.t("Nom complet"), "chfn -f \"" + t.replace(/"/g, "") + "\"")
            }
        }
        CcRow {
            icon: "󰌋"
            label: I18n.t("Mot de passe")
            clickable: true
            value: I18n.t("Changer…")
            onClicked: root.term(I18n.t("Mot de passe"), "passwd")
        }
        CcRow {
            icon: "󰆍"
            label: I18n.t("Shell")
            value: root.me.shell ?? ""
            clickable: true
            onClicked: ShellState.askPick(I18n.t("Shell"), root.shells.map(x => ({ value: x, label: x.split("/").pop(), hint: x })), root.me.shell,
                                          v => root.term(I18n.t("Shell"), "chsh -s " + v))
        }
        CcRow { icon: "󰋜"; label: I18n.t("Dossier personnel"); value: root.me.home ?? "" }
        CcRow { icon: "󰀎"; label: I18n.t("Groupes"); hint: (root.me.groups ?? []).join(", "); separator: false }
    }

    CcCard {
        width: root.w
        title: I18n.t("Sécurité")
        CcRow {
            icon: "󰀄"
            label: I18n.t("Identifiant de connexion")
            hint: root.pendingRename !== ""
                ? I18n.t("Renommage en attente : %1 → %2 (appliqué au prochain démarrage).", root.pendingRename.split(/\s+/))
                : I18n.t("Nom utilisé pour ouvrir la session. Le changement s'applique au prochain démarrage et déplace le dossier personnel.")
            Row {
                spacing: 8
                CcField {
                    id: loginField
                    width: 190
                    anchors.verticalCenter: parent.verticalCenter
                    placeholder: I18n.t("Nouvel identifiant")
                    onAccepted: t => root.askRename(t)
                }
                CcButton {
                    anchors.verticalCenter: parent.verticalCenter
                    text: I18n.t("Renommer")
                    onClicked: root.askRename(loginField.text)
                }
                CcButton {
                    visible: root.pendingRename !== ""
                    anchors.verticalCenter: parent.verticalCenter
                    text: I18n.t("Annuler")
                    onClicked: root.term(I18n.t("Renommer"), "sudo arch-rice-rename-user cancel")
                }
            }
        }
        CcRow {
            icon: root.keyringLocked === "0" ? "󰌾" : "󰌿"
            label: I18n.t("Trousseau de mots de passe")
            hint: root.keyringSaved
                ? I18n.t("Clé enregistrée : le trousseau est déverrouillé automatiquement à la connexion.")
                : I18n.t("Déverrouillé à la connexion si son mot de passe est identique à celui de la session.")
            value: root.keyringLocked === "0" ? I18n.t("Déverrouillé") : I18n.t("Verrouillé")
        }
        CcRow {
            icon: "󰌋"
            label: I18n.t("Clé du trousseau")
            hint: I18n.t("Pour un mot de passe de trousseau différent de celui de la session. Enregistrée dans ~/.config/arch-rice/keyring.key, lisible par ton compte uniquement.")
            Row {
                spacing: 8
                CcField {
                    id: keyField
                    width: 180
                    anchors.verticalCenter: parent.verticalCenter
                    password: true
                    revealable: true
                    placeholder: I18n.t("Clé du trousseau")
                    onAccepted: t => root.saveKey(t)
                }
                CcButton {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.keyringSaved ? I18n.t("Mettre à jour") : I18n.t("Enregistrer")
                    busy: krSave.running
                    onClicked: root.saveKey(keyField.text)
                }
                CcButton {
                    visible: root.keyringSaved
                    anchors.verticalCenter: parent.verticalCenter
                    text: I18n.t("Oublier")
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
        title: I18n.t("Mot de passe du trousseau")
        CcRow {
            icon: "󰌋"
            label: I18n.t("Mot de passe actuel")
            CcField {
                id: oldKeyField
                width: 220
                password: true
                revealable: true
            }
        }
        CcRow {
            icon: "󰌋"
            label: I18n.t("Nouveau mot de passe")
            hint: I18n.t("Si une clé est enregistrée, elle est mise à jour avec le nouveau mot de passe.")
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
            label: I18n.t("Changer le mot de passe du trousseau")
            separator: false
            CcButton {
                text: I18n.t("Changer")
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
            onClicked: root.term(I18n.t("Ajouter un utilisateur…"), "read -p 'Identifiant du nouvel utilisateur : ' u && sudo useradd -m -G users \"$u\" && sudo passwd \"$u\"")
        }
    }
}
