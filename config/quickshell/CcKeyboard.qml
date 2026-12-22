import QtQuick
import Quickshell

// Control center: keyboard layout, key repeat, num lock, console keymap.
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)
    readonly property var s: Settings.data

    property var layouts: []     // [{ value, label }]
    property var variants: []    // variants of the current layout
    property string consoleMap: ""

    // xkb rules list: "! layout" and "! variant" sections ("  name  description" / "  name  layout: description")
    Cmd {
        id: rules
        Component.onCompleted: run(["cat", "/usr/share/X11/xkb/rules/base.lst"])
        onDone: out => {
            let section = "";
            const lay = [], vars = [];
            for (const line of out.split("\n")) {
                if (line.startsWith("! ")) { section = line.slice(2).trim(); continue; }
                const m = line.match(/^\s+(\S+)\s+(.*)$/);
                if (!m) continue;
                if (section === "layout") lay.push({ value: m[1], label: m[2], hint: m[1] });
                else if (section === "variant") {
                    const v = m[2].match(/^(\S+):\s*(.*)$/);
                    if (v) vars.push({ layout: v[1], value: m[1], label: v[2], hint: m[1] });
                }
            }
            root.layouts = lay.sort((a, b) => a.label.localeCompare(b.label));
            root.allVariants = vars;
        }
    }
    property var allVariants: []
    readonly property var layoutVariants: [{ value: "", label: I18n.t("Par défaut") }]
        .concat(allVariants.filter(v => v.layout === s.kbLayout))
    readonly property string layoutName: layouts.find(l => l.value === s.kbLayout)?.label ?? s.kbLayout
    readonly property string variantName: layoutVariants.find(v => v.value === s.kbVariant)?.label ?? s.kbVariant

    Cmd { id: vc; onDone: out => { const m = out.match(/VC Keymap:\s*(\S+)/); root.consoleMap = m ? m[1] : ""; } }
    Cmd { id: setConsole; onDone: vc.run(["localectl"]) }
    Component.onCompleted: vc.run(["localectl"])

    CcCard {
        width: root.w
        title: I18n.t("Disposition")
        CcRow {
            icon: "󰌌"
            label: I18n.t("Disposition du clavier")
            value: root.layoutName
            clickable: true
            onClicked: ShellState.askPick(I18n.t("Disposition du clavier"), root.layouts, root.s.kbLayout,
                                          v => { root.s.kbLayout = v; root.s.kbVariant = ""; })
        }
        CcRow {
            icon: "󰘳"
            label: I18n.t("Variante")
            value: root.variantName || I18n.t("Par défaut")
            clickable: root.layoutVariants.length > 1
            onClicked: ShellState.askPick(I18n.t("Variante"), root.layoutVariants, root.s.kbVariant, v => root.s.kbVariant = v)
        }
        CcRow {
            icon: "󱊷"
            label: I18n.t("Appliquer aussi à la console et à l'écran de connexion")
            hint: I18n.t("Console actuelle : %1", [root.consoleMap || "—"])
            separator: false
            CcButton {
                text: I18n.t("Appliquer")
                onClicked: setConsole.run(["localectl", "set-x11-keymap", root.s.kbLayout, "", root.s.kbVariant])
            }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("Frappe")
        CcRow {
            icon: "󰑖"
            label: I18n.t("Délai avant répétition")
            value: root.s.repeatDelay + " ms"
            Slider {
                width: 260; height: 28
                value: (root.s.repeatDelay - 150) / 850
                onMoved: v => root.s.repeatDelay = Math.round((150 + v * 850) / 25) * 25
            }
        }
        CcRow {
            icon: "󰓅"
            label: I18n.t("Vitesse de répétition")
            value: I18n.t("%1 / s", [root.s.repeatRate])
            Slider {
                width: 260; height: 28
                value: (root.s.repeatRate - 5) / 55
                onMoved: v => root.s.repeatRate = Math.round(5 + v * 55)
            }
        }
        CcRow {
            icon: "󰎠"
            label: I18n.t("Verr. Num. activé au démarrage")
            Toggle { checked: root.s.numlock; onToggled: root.s.numlock = !root.s.numlock }
        }
        CcRow {
            icon: "󰏪"
            label: I18n.t("Essayer")
            separator: false
            CcField { width: 300; placeholder: I18n.t("Tape ici pour tester") }
        }
    }

    CcCard {
        id: oskCard
        width: root.w
        title: I18n.t("Clavier tactile")
        readonly property var oskLayouts: [
            { value: "auto", label: I18n.t("Automatique (langue du système)"), hint: I18n.t("Langue de l'interface") },
            { value: "be", label: "AZERTY", hint: "Belgique" },
            { value: "azerty", label: "AZERTY", hint: "France" },
            { value: "qwerty", label: "QWERTY", hint: "English" },
            { value: "qwertz", label: "QWERTZ", hint: "Deutsch" },
            { value: "ru", label: "Русский", hint: "ЙЦУКЕН" },
            { value: "uk", label: "Українська", hint: "ЙЦУКЕН" },
            { value: "el", label: "Ελληνικά", hint: "Ελληνικό" },
            { value: "he", label: "עברית", hint: "עברית" },
            { value: "ar", label: "العربية", hint: "العربية" }
        ]
        readonly property string oskLayoutName: oskLayouts.find(l => l.value === root.s.oskLayout)?.label ?? root.s.oskLayout
        CcRow {
            icon: "󰌌"
            label: I18n.t("Disposition du clavier")
            value: oskCard.oskLayoutName
            clickable: true
            onClicked: ShellState.askPick(I18n.t("Disposition du clavier"), oskCard.oskLayouts, root.s.oskLayout,
                                          v => root.s.oskLayout = v)
        }
        CcRow {
            icon: "󰌌"
            label: I18n.t("Ouvrir automatiquement en mode tablette")
            hint: I18n.t("Avec le lanceur et les champs de mot de passe.")
            separator: false
            Toggle { checked: root.s.oskAuto; onToggled: root.s.oskAuto = !root.s.oskAuto }
        }
    }
}
