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
    readonly property var layoutVariants: [{ value: "", label: I18n.t("DEFAULT") }]
        .concat(allVariants.filter(v => v.layout === s.kbLayout))
    readonly property string layoutName: layouts.find(l => l.value === s.kbLayout)?.label ?? s.kbLayout
    readonly property string variantName: layoutVariants.find(v => v.value === s.kbVariant)?.label ?? s.kbVariant

    Cmd { id: vc; onDone: out => { const m = out.match(/VC Keymap:\s*(\S+)/); root.consoleMap = m ? m[1] : ""; } }
    Cmd { id: setConsole; onDone: vc.run(["localectl"]) }
    Component.onCompleted: vc.run(["localectl"])

    CcCard {
        width: root.w
        title: I18n.t("LAYOUT")
        CcRow {
            icon: "󰌌"
            label: I18n.t("KBD_LAYOUT")
            value: root.layoutName
            clickable: true
            onClicked: ShellState.askPick(I18n.t("KBD_LAYOUT"), root.layouts, root.s.kbLayout,
                                          v => { root.s.kbLayout = v; root.s.kbVariant = ""; })
        }
        CcRow {
            icon: "󰘳"
            label: I18n.t("VARIANT")
            value: root.variantName || I18n.t("DEFAULT")
            clickable: root.layoutVariants.length > 1
            onClicked: ShellState.askPick(I18n.t("VARIANT"), root.layoutVariants, root.s.kbVariant, v => root.s.kbVariant = v)
        }
        CcRow {
            icon: "󱊷"
            label: I18n.t("KBD_APPLY_CONSOLE_LOGIN")
            hint: I18n.t("CONSOLE_CURRENT_X", [root.consoleMap || "—"])
            separator: false
            CcButton {
                text: I18n.t("APPLY")
                onClicked: setConsole.run(["localectl", "set-x11-keymap", root.s.kbLayout, "", root.s.kbVariant])
            }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("TYPING")
        CcRow {
            icon: "󰑖"
            label: I18n.t("REPEAT_DELAY")
            value: root.s.repeatDelay + " ms"
            Slider {
                width: 260; height: 28
                value: (root.s.repeatDelay - 150) / 850
                onMoved: v => root.s.repeatDelay = Math.round((150 + v * 850) / 25) * 25
            }
        }
        CcRow {
            icon: "󰓅"
            label: I18n.t("REPEAT_SPEED")
            value: I18n.t("X_PER_SEC", [root.s.repeatRate])
            Slider {
                width: 260; height: 28
                value: (root.s.repeatRate - 5) / 55
                onMoved: v => root.s.repeatRate = Math.round(5 + v * 55)
            }
        }
        CcRow {
            icon: "󰎠"
            label: I18n.t("NUMLOCK_AT_STARTUP")
            Toggle { checked: root.s.numlock; onToggled: root.s.numlock = !root.s.numlock }
        }
        CcRow {
            icon: "󰏪"
            label: I18n.t("TRY")
            separator: false
            CcField { width: 300; placeholder: I18n.t("TYPE_HERE_TO_TEST") }
        }
    }

    CcCard {
        id: oskCard
        width: root.w
        title: I18n.t("KBD_ONSCREEN")
        readonly property var oskLayouts: [
            { value: "auto", label: I18n.t("AUTO_SYSTEM_LANG"), hint: I18n.t("UI_LANG") },
            { value: "be", label: "AZERTY", hint: "Belgique · België" },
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
            label: I18n.t("KBD_LAYOUT")
            value: oskCard.oskLayoutName
            clickable: true
            onClicked: ShellState.askPick(I18n.t("KBD_LAYOUT"), oskCard.oskLayouts, root.s.oskLayout,
                                          v => root.s.oskLayout = v)
        }
        CcRow {
            icon: "󰌌"
            label: I18n.t("KBD_AUTO_OPEN_TABLET")
            hint: I18n.t("NUMLOCK_HINT")
            separator: false
            Toggle { checked: root.s.oskAuto; onToggled: root.s.oskAuto = !root.s.oskAuto }
        }
    }
}
