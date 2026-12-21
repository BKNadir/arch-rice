import QtQuick
import Quickshell

// Control center: printers (CUPS). Offers to install CUPS when missing.
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)
    property bool cups: false
    property var printers: []     // [{ name, state }]
    property string defaultPrinter: ""

    function refresh(): void { check.run(["sh", "-c", "command -v lpstat && systemctl is-active cups"]); }
    Cmd {
        id: check
        onDone: (out, code) => {
            root.cups = out.includes("lpstat");
            if (root.cups) list.run(["sh", "-c", "lpstat -p 2>/dev/null; echo ---; lpstat -d 2>/dev/null"]);
        }
    }
    Cmd {
        id: list
        onDone: out => {
            const [p, d] = out.split("---");
            root.printers = (p ?? "").split("\n").filter(l => l.startsWith("printer ")).map(l => {
                const m = l.match(/^printer (\S+) (.*)$/); return { name: m[1], state: m[2] };
            });
            const dm = (d ?? "").match(/: (\S+)/);
            root.defaultPrinter = dm ? dm[1] : "";
        }
    }
    Cmd { id: act; onDone: root.refresh() }
    Component.onCompleted: refresh()

    CcCard {
        width: root.w
        visible: !root.cups
        hint: I18n.t("Installe CUPS (service d'impression) et l'outil de configuration des imprimantes.")
        CcRow {
            icon: "󰐪"
            label: I18n.t("Le service d'impression n'est pas installé")
            separator: false
            CcButton {
                text: I18n.t("Installer")
                primary: true
                onClicked: Quickshell.execDetached(["kitty", "-e", "sh", "-c",
                    "sudo pacman -S --needed cups cups-pdf system-config-printer && sudo systemctl enable --now cups.socket; echo; read -p 'Entrée pour fermer' x"])
            }
        }
    }

    CcCard {
        width: root.w
        visible: root.cups
        title: I18n.t("Imprimantes")
        hint: root.printers.length === 0 ? I18n.t("Aucune imprimante. Les imprimantes réseau récentes sont souvent détectées automatiquement.") : ""
        Repeater {
            model: root.printers
            CcRow {
                required property var modelData
                icon: "󰐪"
                label: modelData.name
                hint: modelData.state
                CcButton {
                    visible: modelData.name !== root.defaultPrinter
                    text: I18n.t("Par défaut")
                    onClicked: act.run(["lpoptions", "-d", modelData.name])
                }
                Text {
                    visible: modelData.name === root.defaultPrinter
                    text: I18n.t("Par défaut")
                    color: Theme.accent
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize - 1
                }
            }
        }
        CcRow {
            icon: "󰐕"
            label: I18n.t("Ajouter ou configurer une imprimante…")
            clickable: true
            separator: false
            onClicked: Quickshell.execDetached(["system-config-printer"])
        }
    }
}
