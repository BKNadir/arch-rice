import QtQuick
import Quickshell

// Centre de contrôle : écran (luminosité, résolution, échelle, éclairage nocturne, écrans branchés).
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)
    readonly property var s: Settings.data

    property var monitors: []
    property real brightness: 1
    property bool sunsetInstalled: false

    Cmd { id: mons; onDone: out => { try { root.monitors = JSON.parse(out); } catch (e) {} } }
    Cmd { id: bright; onDone: out => { const p = out.split(","); if (p.length > 4) root.brightness = parseInt(p[3]) / 100; } }
    Cmd { id: sunset; onDone: (out, code) => root.sunsetInstalled = code === 0 }
    Cmd { id: setBright }
    Component.onCompleted: {
        mons.run(["hyprctl", "monitors", "-j"]);
        bright.run(["brightnessctl", "-m"]);
        sunset.run(["sh", "-c", "command -v hyprsunset"]);
    }

    readonly property var internal: monitors.find(m => m.name.startsWith("eDP")) ?? null
    readonly property var modes: {
        const set = new Set((internal?.availableModes ?? []).map(m => m.replace(/@.*/, "")));
        set.add(s.displayMode);
        ["1920x1080", "1600x900", "1280x720"].forEach(m => set.add(m));
        return Array.from(set).sort((a, b) => parseInt(b) - parseInt(a));
    }

    // Changement d'affichage : à confirmer sous 15 s, sinon retour aux anciens réglages
    property var previous: null
    function applyDisplay(mode: string, scale: real): void {
        previous = { mode: s.displayMode, scale: s.displayScale };
        s.displayMode = mode;
        s.displayScale = scale;
        revert.restart();
        ShellState.askConfirm(I18n.t("KEEP_DISPLAY_ASK"),
            I18n.t("DISPLAY_REVERT_HINT"),
            I18n.t("KEEP"), () => { revert.stop(); root.previous = null; }, () => root.undo());
    }
    function undo(): void {
        revert.stop();
        if (!previous) return;
        s.displayMode = previous.mode;
        s.displayScale = previous.scale;
        previous = null;
        ShellState.confirm = null;
    }
    Timer { id: revert; interval: 15000; onTriggered: root.undo() }

    CcCard {
        width: root.w
        title: I18n.t("BRIGHTNESS")
        CcRow {
            icon: "󰃠"
            label: I18n.t("SCREEN_BRIGHTNESS")
            separator: false
            Slider {
                width: 300
                height: 28
                value: root.brightness
                onMoved: v => {
                    root.brightness = Math.max(0.03, v);
                    setBright.run(["brightnessctl", "set", Math.round(root.brightness * 100) + "%"]);
                }
            }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("SCREEN_BUILT_IN")
        hint: root.internal ? I18n.t("X_MAX_RESOLUTION_Y", [root.internal.description || root.internal.name, (root.internal.availableModes ?? [""])[0].replace(/@.*/, "")]) : ""
        CcRow {
            icon: "󰍹"
            label: I18n.t("RESOLUTION")
            value: root.s.displayMode
            clickable: true
            onClicked: ShellState.askPick(I18n.t("RESOLUTION"), root.modes.map(m => ({ value: m, label: m.replace("x", " × ") })),
                                          root.s.displayMode, m => root.applyDisplay(m, root.s.displayScale))
        }
        CcRow {
            icon: "󰁌"
            label: I18n.t("SCALING")
            hint: I18n.t("SCALE_HINT")
            Segmented {
                width: 340
                options: [1, 1.25, 1.5, 1.75, 2].map(x => ({ icon: "", label: Math.round(x * 100) + "%" }))
                currentIndex: Math.max(0, [1, 1.25, 1.5, 1.75, 2].indexOf(root.s.displayScale))
                onSelected: i => root.applyDisplay(root.s.displayMode, [1, 1.25, 1.5, 1.75, 2][i])
            }
        }
        CcRow {
            icon: "󰑵"
            label: I18n.t("ORIENTATION")
            value: [I18n.t("NORMAL"), I18n.t("PORTRAIT"), I18n.t("FLIPPED"), I18n.t("PORTRAIT_FLIPPED")][Tablet.transform] ?? ""
            clickable: Tablet.supported
            separator: false
            onClicked: ShellState.controlPage = "tablette"
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("NIGHT_LIGHT")
        hint: root.sunsetInstalled ? I18n.t("NIGHT_LIGHT_HINT")
                                   : I18n.t("REQUIRES_HYPRSUNSET")
        CcRow {
            icon: "󰖔"
            label: I18n.t("WARM_FILTER")
            Toggle {
                visible: root.sunsetInstalled
                checked: root.s.nightLight
                onToggled: root.s.nightLight = !root.s.nightLight
            }
            CcButton {
                visible: !root.sunsetInstalled
                text: I18n.t("INSTALL")
                onClicked: Terminal.run(I18n.t("WARM_FILTER"), "sudo pacman -S --needed hyprsunset")
            }
        }
        CcRow {
            icon: "󰔏"
            label: I18n.t("INTENSITY")
            value: root.s.nightTemp + " K"
            separator: false
            Slider {
                width: 260
                height: 28
                value: (6500 - root.s.nightTemp) / 3500
                onMoved: v => root.s.nightTemp = Math.round((6500 - v * 3500) / 100) * 100
            }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("SCREENS_CONNECTED")
        Repeater {
            model: root.monitors
            CcRow {
                required property var modelData
                required property int index
                icon: modelData.name.startsWith("eDP") ? "󰌢" : "󰍹"
                label: (modelData.make + " " + modelData.model).trim() || modelData.name
                hint: modelData.name + " · " + modelData.width + " × " + modelData.height + " · "
                      + Math.round(modelData.refreshRate) + " Hz · " + I18n.t("SCALE_LOWER") + " " + modelData.scale
                separator: index < root.monitors.length - 1
            }
        }
    }
}
