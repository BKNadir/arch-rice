import QtQuick
import Quickshell

// Storage page: compressed memory used as swap (bin/qs-zram).
CcCard {
    id: root
    title: I18n.t("MEMORY")

    property var state: null           // see qs-zram status
    property int wanted: 0             // on the slider, applied by the button: the password is asked once
    property bool failed: false
    readonly property bool changed: state !== null && wanted !== state.chosen
    readonly property string tool: Quickshell.env("HOME") + "/.local/bin/qs-zram"

    function gb(n: int): string { return n + " " + I18n.t("UNIT_GB"); }
    function human(b: real): string { return b < 1073741824 ? Math.round(b / 1048576) + " " + I18n.t("UNIT_MB") : (b / 1073741824).toFixed(1) + " " + I18n.t("UNIT_GB"); }

    Cmd {
        id: look
        onDone: out => {
            try {
                const next = JSON.parse(out), untouched = root.state === null || !root.changed;
                root.state = next;
                if (untouched) root.wanted = next.chosen;
            } catch (e) {}
        }
    }
    Cmd {
        id: put
        onDone: (out, code) => {
            // 126 and 127: the password was not given
            root.failed = code !== 0 && code !== 126 && code !== 127;
            root.state = null;
            look.run([root.tool, "status"]);
        }
    }
    Timer { interval: 5000; repeat: true; triggeredOnStart: true; running: root.visible; onTriggered: if (!put.busy && !look.busy) look.run([root.tool, "status"]) }

    CcRow {
        icon: "󰘚"
        label: I18n.t("ZRAM")
        hint: I18n.t("ZRAM_HINT") + (root.state ? " " + I18n.t("ZRAM_ADVICE", [root.gb(root.state.advice)]) : "")
        value: root.wanted === 0 ? I18n.t("DISABLED") : root.gb(root.wanted)
        separator: note.visible || apply.visible
        Slider {
            width: 220; height: 28
            enabled: root.state !== null && !put.busy
            notches: root.state?.max ?? 0
            step: 1 / (root.state?.max ?? 16)
            value: root.wanted / (root.state?.max ?? 16)
            onMoved: v => { root.failed = false; root.wanted = Math.round(v * root.state.max); }
        }
    }
    CcRow {
        id: apply
        visible: root.changed || put.busy
        label: put.busy ? I18n.t("ZRAM_WAIT") : I18n.t("ZRAM_CHANGE", [root.state?.chosen ? root.gb(root.state.chosen) : I18n.t("DISABLED"), root.wanted ? root.gb(root.wanted) : I18n.t("DISABLED")])
        separator: false
        CcButton {
            visible: !put.busy
            text: I18n.t("APPLY")
            primary: true
            onClicked: { root.failed = false; put.run([root.tool, "set", String(root.wanted)]); }
        }
    }
    CcRow {
        id: note
        visible: !apply.visible && root.state !== null && (root.failed || root.state.active > 0 || root.state.active !== root.state.chosen)
        icon: root.failed ? "󰀦" : root.state?.active !== root.state?.chosen ? "󰜉" : "󰾆"
        label: root.failed ? I18n.t("ZRAM_FAILED") : root.state?.active !== root.state?.chosen ? I18n.t("ZRAM_LATER") : I18n.t("ZRAM_USED")
        value: !root.failed && root.state?.active === root.state?.chosen ? I18n.t("ZRAM_TAKES", [root.human(root.state?.used ?? 0), root.human(root.state?.takes ?? 0)]) : ""
        separator: false
    }
}
