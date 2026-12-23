import QtQuick
import Quickshell

// Control center: links this computer to the phone (Microsoft sign-in, then a code to scan), and unlinks it.
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)
    readonly property var setup: Phone.setup
    readonly property string state_: setup.state ?? ""
    readonly property bool busy: ["starting", "code", "scan", "pin", "again", "accept"].includes(state_)

    component Note: Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        color: Theme.fgDim
        font.family: Theme.font
        font.pixelSize: Theme.fontSize - 1
    }
    component Code: Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        color: Theme.fg
        font.family: Theme.font
        font.pixelSize: Theme.fontSize * 2.4
        font.weight: Font.DemiBold
        font.letterSpacing: 6
    }

    CcCard {
        width: root.w
        visible: !Phone.online
        CcRow { icon: "󰀦"; label: I18n.t("Le service My Phone ne répond pas"); separator: false }
    }

    // Not linked, or linked: what this computer is to the phone.
    CcCard {
        width: root.w
        visible: Phone.online && !root.busy
        hint: root.state_ === "linked" ? I18n.t("Délier retire seulement ce PC : vos autres ordinateurs restent liés au téléphone.")
                                       : I18n.t("Il faut l'application « Lien avec Windows » sur le téléphone, et le même compte Microsoft des deux côtés.")
        CcRow {
            visible: root.state_ === "linked"
            icon: "󰄜"
            label: root.setup.phone ?? Phone.phone?.name ?? I18n.t("Téléphone lié")
            hint: Phone.linked ? I18n.t("Lié · en ligne") : I18n.t("Lié · en attente du téléphone")
            CcButton {
                text: I18n.t("Délier")
                danger: true
                onClicked: ShellState.confirm = {
                    title: I18n.t("Délier le téléphone ?"),
                    text: I18n.t("Messages, photos, notifications et partage de connexion ne marcheront plus sur ce PC."),
                    button: I18n.t("Délier"),
                    action: () => Phone.run("setup.unlink")
                }
            }
        }
        CcRow {
            icon: "󰐲"
            label: root.state_ === "linked" ? I18n.t("Refaire la liaison") : I18n.t("Lier un téléphone")
            hint: I18n.t("Connexion au compte Microsoft, puis code QR à scanner.")
            separator: false
            CcButton {
                text: root.state_ === "linked" ? I18n.t("Recommencer") : I18n.t("Lier")
                primary: root.state_ !== "linked"
                onClicked: Phone.run("setup.start")
            }
        }
    }

    Text {
        readonly property string reason: root.setup.error ? Phone.explain(root.setup.error) : Phone.error
        visible: !root.busy && reason !== ""
        width: root.w
        leftPadding: 4
        wrapMode: Text.WordWrap
        text: reason
        color: Theme.bad
        font.family: Theme.font
        font.pixelSize: Theme.fontSize - 1
    }

    CcCard {
        width: root.w
        visible: Phone.online && root.busy
        title: root.state_ === "code" ? I18n.t("Étape 1 sur 3 : compte Microsoft")
             : root.state_ === "scan" ? I18n.t("Étape 2 sur 3 : code QR")
             : root.state_ === "starting" ? I18n.t("Préparation")
             : I18n.t("Étape 3 sur 3 : confirmation")

        Column {
            width: parent.width
            topPadding: 14
            bottomPadding: 14
            spacing: 14

            Note {
                visible: root.state_ === "starting"
                text: I18n.t("Un instant…")
            }

            Note {
                visible: root.state_ === "code"
                text: I18n.t("Ouvrez la page Microsoft, connectez-vous et tapez ce code :")
            }
            Code { visible: root.state_ === "code"; text: root.setup.code ?? "" }
            Row {
                visible: root.state_ === "code"
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 10
                CcButton {
                    icon: "󰏌"
                    text: I18n.t("Copier le code et ouvrir la page")
                    primary: true
                    onClicked: {
                        Quickshell.execDetached(["wl-copy", root.setup.code]);
                        Quickshell.execDetached(["xdg-open", root.setup.address]);
                    }
                }
            }

            Note {
                visible: root.state_ === "scan"
                text: I18n.t("Scannez ce code avec l'appareil photo du téléphone, puis suivez les étapes sur le téléphone.")
            }
            // Always dark on white, with its margin: a camera may not read the theme's colours.
            Rectangle {
                visible: root.state_ === "scan"
                anchors.horizontalCenter: parent.horizontalCenter
                readonly property int cell: Math.max(3, Math.floor(260 / Math.max(1, picture.rows.length)))
                width: (picture.rows.length + 8) * cell
                height: width
                radius: 12
                color: "white"
                Canvas {
                    id: picture
                    readonly property var rows: root.setup.rows ?? []
                    anchors.fill: parent
                    onRowsChanged: requestPaint()
                    onVisibleChanged: requestPaint()
                    onPaint: {
                        const c = getContext("2d"), cell = parent.cell;
                        c.clearRect(0, 0, width, height);
                        c.fillStyle = "black";
                        rows.forEach((row, y) => {
                            for (let x = 0; x < row.length; x++)
                                if (row[x] === "1") c.fillRect((x + 4) * cell, (y + 4) * cell, cell, cell);
                        });
                    }
                }
            }

            Note {
                visible: root.state_ === "pin"
                text: I18n.t("Tapez ce code sur le téléphone :")
            }
            Code { visible: root.state_ === "pin"; text: root.setup.pin ?? "" }

            Note {
                visible: root.state_ === "again"
                text: I18n.t("Le code était faux ou trop vieux.")
            }
            CcButton {
                visible: root.state_ === "again"
                anchors.horizontalCenter: parent.horizontalCenter
                text: I18n.t("Nouveau code")
                primary: true
                onClicked: Phone.run("setup.again")
            }

            Note {
                visible: root.state_ === "accept"
                text: I18n.t("Acceptez les autorisations demandées sur le téléphone.")
            }

            CcButton {
                anchors.horizontalCenter: parent.horizontalCenter
                text: I18n.t("Annuler")
                onClicked: Phone.run("setup.stop")
            }
        }
    }

    // The hotspot is turned on over Bluetooth, which has its own pairing.
    CcCard {
        width: root.w
        visible: Phone.online
        CcRow {
            icon: "󰂯"
            label: I18n.t("Bluetooth du téléphone")
            hint: Phone.phone === null ? I18n.t("À appairer aussi : c'est lui qui allume le partage de connexion.")
                                       : I18n.t("%1 est appairé.", [Phone.phone.name])
            clickable: true
            separator: false
            onClicked: ShellState.controlPage = "bluetooth"
        }
    }
}
