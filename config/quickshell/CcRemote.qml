import QtQuick
import Quickshell

// Control center: this PC from another one, in a terminal (SSH) or with its whole desktop (RDP). bin/qs-remote does the work.
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)
    readonly property string helper: Quickshell.env("HOME") + "/.local/bin/qs-remote"

    property var state: ({ user: "", addresses: [], ssh: { installed: false, on: false }, desktop: { installed: false, on: false, running: false, connected: false, password: "" } })
    readonly property var desk: state.desktop
    property bool shown: false          // the password
    property bool failed: false

    property var keys: ({ allowed: [], own: [], canCreate: false })
    property bool notKey: false         // what was pasted is not a public key

    function refresh(): void { if (!look.running) look.run([helper, "status"]); }
    function refreshKeys(): void { if (!listKeys.running) listKeys.run([helper, "keys"]); }
    function keyAct(args: var, data: string): void { failed = false; notKey = false; keyChange.run([helper].concat(args), data); }
    property string keysText: ""        // the rows are only made again when something changed
    Cmd { id: listKeys; onDone: out => { if (out === root.keysText) return; try { root.keys = JSON.parse(out); root.keysText = out; } catch (e) {} } }
    Cmd {
        id: keyChange
        onDone: (out, code) => {
            keyChange.input = "";       // it may be a passphrase
            root.notKey = code === 3;
            root.failed = code !== 0 && code !== 3;
            if (code === 0) { pasted.text = ""; passphrase.text = ""; }
            root.refreshKeys();
        }
    }
    function act(args: var): void { failed = false; change.run([helper].concat(args)); }
    Cmd { id: look; onDone: out => { try { root.state = JSON.parse(out); } catch (e) {} } }
    Cmd { id: change; onDone: (out, code) => { root.failed = code !== 0; root.refresh(); } }
    Component.onCompleted: { refresh(); refreshKeys(); }
    Timer { interval: 3000; repeat: true; running: true; onTriggered: { root.refresh(); root.refreshKeys(); } }
    Connections {
        target: Terminal
        function onFinishedChanged(): void { if (Terminal.finished) root.refresh(); }
    }

    // One line per way to this PC, with a button to copy it
    component Ways: Repeater {
        id: ways
        property string before: ""
        property bool last: true
        model: root.state.addresses
        delegate: CcRow {
            required property string modelData
            required property int index
            icon: index === 0 ? "󰩟" : " "
            label: index === 0 ? I18n.t("REMOTE_FROM_OTHER") : ""
            value: ways.before + modelData
            separator: !ways.last || index < ways.count - 1
            CcButton { icon: "󰆏"; onClicked: Quickshell.execDetached(["wl-copy", ways.before + modelData]) }
        }
    }

    Text {
        visible: root.failed
        width: root.w
        leftPadding: 4
        wrapMode: Text.WordWrap
        text: I18n.t("ERR_OPERATION")
        color: Theme.bad
        font.family: Theme.font
        font.pixelSize: Theme.fontSize
    }

    CcCard {
        width: root.w
        title: I18n.t("REMOTE_TERMINAL")
        CcRow {
            icon: "󰆍"
            label: "SSH"
            hint: I18n.t("REMOTE_SSH_HINT")
            separator: root.state.ssh.on
            Toggle {
                enabled: !change.busy
                opacity: enabled ? 1 : 0.4
                checked: root.state.ssh.on
                onToggled: root.act(["ssh", root.state.ssh.on ? "off" : "on"])
            }
        }
        Column {
            visible: root.state.ssh.on
            width: parent.width
            Ways { before: "ssh " + root.state.user + "@" }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("SSH_KEYS_ALLOWED")
        hint: I18n.t("SSH_KEYS_ALLOWED_HINT")
        Repeater {
            model: root.keys.allowed
            delegate: CcRow {
                required property var modelData
                icon: "󰌆"
                label: modelData.name || modelData.type
                hint: modelData.type + " · " + modelData.id
                CcButton {
                    text: I18n.t("REMOVE")
                    enabled: !keyChange.busy
                    onClicked: ShellState.askConfirm(I18n.t("SSH_KEY_REMOVE_ASK_X", [modelData.name || modelData.type]), I18n.t("SSH_KEY_REMOVE_HINT"), I18n.t("REMOVE"),
                        () => root.keyAct(["key-forbid", modelData.id], ""))
                }
            }
        }
        CcRow {
            icon: "󰐕"
            label: I18n.t("SSH_KEY_ADD")
            hint: root.notKey ? I18n.t("ERR_SSH_KEY") : ""
            separator: false
            Row {
                spacing: 8
                CcField {
                    id: pasted
                    width: 300
                    placeholder: "ssh-ed25519 AAAA…"
                    onTextChanged: root.notKey = false
                    onAccepted: if (text.trim() !== "") root.keyAct(["key-allow"], text.trim() + "\n")
                }
                CcButton {
                    anchors.verticalCenter: parent.verticalCenter
                    text: I18n.t("ADD")
                    enabled: pasted.text.trim() !== "" && !keyChange.busy
                    onClicked: root.keyAct(["key-allow"], pasted.text.trim() + "\n")
                }
            }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("SSH_KEYS_OWN")
        hint: I18n.t("SSH_KEYS_OWN_HINT")
        Repeater {
            model: root.keys.own
            delegate: CcRow {
                required property var modelData
                required property int index
                icon: modelData.locked ? "󰌾" : "󰌆"
                label: modelData.name || modelData.file
                hint: modelData.type + " · ~/.ssh/" + modelData.file + (modelData.locked ? " · " + I18n.t("SSH_KEY_LOCKED") : "") + "\n" + modelData.id
                separator: root.keys.canCreate || index < root.keys.own.length - 1
                Row {
                    spacing: 8
                    CcButton {
                        visible: modelData.public !== ""
                        icon: "󰆏"
                        text: I18n.t("SSH_KEY_PUBLIC")
                        onClicked: Quickshell.execDetached(["wl-copy", modelData.public])
                    }
                    CcButton {
                        icon: "󰩺"
                        enabled: !keyChange.busy
                        onClicked: ShellState.askConfirm(I18n.t("SSH_KEY_DELETE_ASK_X", [modelData.file]), I18n.t("SSH_KEY_DELETE_HINT"), I18n.t("DELETE"),
                            () => root.keyAct(["key-delete", modelData.file], ""))
                    }
                }
            }
        }
        CcRow {
            visible: root.keys.canCreate
            icon: "󰐕"
            label: I18n.t("SSH_KEY_NEW")
            hint: I18n.t("SSH_KEY_NEW_HINT")
            separator: false
            Row {
                spacing: 8
                CcField { id: passphrase; width: 220; password: true; revealable: true; placeholder: I18n.t("SSH_KEY_PASSPHRASE") }
                CcButton {
                    anchors.verticalCenter: parent.verticalCenter
                    text: I18n.t("CREATE")
                    busy: keyChange.busy
                    enabled: !keyChange.busy && (passphrase.text === "" || passphrase.text.length >= 5)      // the least ssh-keygen takes
                    onClicked: root.keyAct(["key-new"], passphrase.text + "\n")
                }
            }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("REMOTE_DESKTOP")
        hint: I18n.t("REMOTE_NOTE")
        CcRow {
            icon: "󰢹"
            label: "RDP"
            hint: I18n.t(root.desk.installed ? "REMOTE_DESKTOP_HINT" : "REMOTE_INSTALL_HINT")
            separator: root.desk.on && root.desk.installed
            Row {
                CcButton {
                    visible: !root.desk.installed
                    primary: true
                    text: I18n.t("INSTALL")
                    enabled: !Terminal.running
                    onClicked: Terminal.run(I18n.t("REMOTE_DESKTOP"), "\"$HOME/.local/bin/qs-remote\" install")
                }
                Toggle {
                    visible: root.desk.installed
                    enabled: !change.busy
                    opacity: enabled ? 1 : 0.4
                    checked: root.desk.on
                    onToggled: root.act(["desktop", root.desk.on ? "off" : "on"])
                }
            }
        }
        Column {
            visible: root.desk.on && root.desk.installed
            width: parent.width
            Ways { last: false }
            CcRow { icon: "󰀄"; label: I18n.t("USER_NAME"); value: root.state.user }
            CcRow {
                icon: "󰌾"
                label: I18n.t("PWD")
                hint: I18n.t("REMOTE_PWD_HINT")
                value: root.shown ? root.desk.password : "••••••••"
                separator: root.desk.connected
                Row {
                    spacing: 8
                    CcButton { icon: root.shown ? "󰈉" : "󰈈"; onClicked: root.shown = !root.shown }
                    CcButton { icon: "󰆏"; onClicked: Quickshell.execDetached(["wl-copy", "--sensitive", root.desk.password]) }
                    CcButton { icon: "󰑐"; text: I18n.t("PWD_NEW"); busy: change.busy; onClicked: root.act(["password"]) }
                }
            }
            CcRow {
                visible: root.desk.connected
                icon: "󰍹"
                label: I18n.t("REMOTE_CAME")
                separator: false
                CcButton { text: I18n.t("DISCONNECT"); onClicked: root.act(["kick"]) }
            }
        }
    }
}
