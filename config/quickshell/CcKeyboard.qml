import QtQuick
import Quickshell.Io
import Quickshell

// Control center: keyboard layout, key repeat, num lock, console keymap.
Column {
    id: root
    // The keys that go to the next layout, as set in the shortcuts page: "" when there are none
    property string shortcut: ""
    FileView {
        path: Quickshell.env("HOME") + "/.config/hypr/qs-actions.tsv"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            const keys = text().split("\n").find(l => l.startsWith("ui.keyboard\t"))?.split("\t")[3] ?? "";
            root.shortcut = keys.split(/\s*\+\s*/).filter(k => k !== "").map(k => Layouts.printed(k)
                || (k.toUpperCase() === "SPACE" ? I18n.t("KEY_SPACE") : k[0].toUpperCase() + k.slice(1).toLowerCase())).join(" + ");
        }
    }
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)
    readonly property var s: Settings.data

    property string consoleMap: ""

    Cmd { id: vc; onDone: out => { const m = out.match(/VC Keymap:\s*(\S+)/); root.consoleMap = m ? m[1] : ""; } }
    Cmd { id: setConsole; onDone: vc.run(["localectl"]) }
    Component.onCompleted: vc.run(["localectl"])

    function variantsOf(layout: string): var {
        return [{ value: "", label: I18n.t("DEFAULT") }].concat(Layouts.variants.filter(v => v.layout === layout));
    }

    CcCard {
        width: root.w
        title: I18n.t("LAYOUT")
        Repeater {
            model: Layouts.list
            CcRow {
                id: kbd
                required property var modelData
                required property int index
                readonly property bool used: index === Layouts.index
                icon: "󰌌"
                label: Layouts.layouts.find(l => l.value === modelData.layout)?.label ?? modelData.layout
                hint: (modelData.variant === "" ? "" : Layouts.nameOf(modelData)) + (used && Layouts.several ? (modelData.variant === "" ? "" : " · ") + I18n.t("KBD_IN_USE") : "")
                clickable: true
                onClicked: ShellState.askPick(I18n.t("KBD_LAYOUT"), Layouts.layouts, modelData.layout, v => Layouts.change(index, v, ""))
                Row {
                    spacing: 8
                    CcButton {
                        visible: Layouts.several && !kbd.used
                        text: I18n.t("KBD_USE")
                        onClicked: Layouts.use(kbd.index)
                    }
                    CcButton {
                        visible: root.variantsOf(kbd.modelData.layout).length > 1
                        text: I18n.t("VARIANT")
                        onClicked: ShellState.askPick(I18n.t("VARIANT"), root.variantsOf(kbd.modelData.layout), kbd.modelData.variant,
                                                      v => Layouts.change(kbd.index, kbd.modelData.layout, v))
                    }
                    CcButton {
                        visible: Layouts.several && kbd.index > 0
                        icon: "󰁝"
                        onClicked: Layouts.first(kbd.index)
                    }
                    CcButton {
                        visible: Layouts.several
                        icon: "󰍴"
                        onClicked: Layouts.remove(kbd.index)
                    }
                }
            }
        }
        CcRow {
            visible: Layouts.list.length < Layouts.most
            icon: "󰐕"
            label: I18n.t("KBD_ADD")
            hint: Layouts.several && root.shortcut !== "" ? I18n.t("KBD_SWITCH_HINT", [root.shortcut]) : I18n.t("KBD_ADD_HINT")
            Row {
                spacing: 8
                CcButton {
                    text: I18n.t("KBD_FROM_LIST")
                    onClicked: ShellState.askPick(I18n.t("KBD_ADD"), Layouts.layouts.filter(l => !Layouts.has(l.value, "")), "", v => Layouts.add(v, ""))
                }
                CcButton {
                    text: I18n.t("KBD_RECOGNISE")
                    onClicked: guess.begin(false)
                }
            }
        }
        KeyboardGuess { id: guess }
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
