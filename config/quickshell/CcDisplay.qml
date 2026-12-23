import QtQuick
import Quickshell

// Control center: screens (arrangement, resolution, scale, refresh rate, orientation), brightness and night light.
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)
    readonly property var s: Settings.data

    property real brightness: 1
    property bool sunsetInstalled: false

    Cmd { id: bright; onDone: out => { const p = out.split(","); if (p.length > 4) root.brightness = parseInt(p[3]) / 100; } }
    Cmd { id: sunset; onDone: (out, code) => root.sunsetInstalled = code === 0 }
    Cmd { id: setBright }
    Component.onCompleted: {
        Displays.refresh();
        bright.run(["brightnessctl", "-m"]);
        sunset.run(["sh", "-c", "command -v hyprsunset"]);
    }

    readonly property var layout: Displays.layout
    property string chosenId: ""
    readonly property var chosen: Displays.live.find(m => m.id === chosenId) ?? Displays.live.find(m => m.id === layout.main) ?? Displays.live[0] ?? null
    readonly property var chosenNow: chosen ? layout.screens[chosen.id] ?? null : null
    readonly property bool black: chosen !== null && Settings.oledOn(chosen.name)      // in OLED mode
    readonly property bool several: Displays.live.length > 1
    readonly property bool chosenOff: layout.use.startsWith("only ") && layout.use !== "only " + chosen?.id
    readonly property var turns: [I18n.t("NORMAL"), I18n.t("PORTRAIT"), I18n.t("FLIPPED"), I18n.t("PORTRAIT_FLIPPED")]
    function titleOf(m: var): string { return m.internal ? I18n.t("SCREEN_BUILT_IN") : m.label; }
    function percent(scale: real): string { return Math.round(scale * 100) + "%"; }
    function rate(hz: real): string { return (Math.abs(hz - Math.round(hz)) < 0.06 ? Math.round(hz) : hz.toFixed(2)) + " Hz"; }

    // To be confirmed within 15 s, else the screens go back to what they were: a wrong one may show nothing.
    property var before: null
    property string beforeKey: ""
    function change(next: var): void {
        if (before === null) before = { profile: Displays.profile };
        beforeKey = Displays.key;
        Displays.apply(next);
        revert.restart();
        ShellState.askConfirm(I18n.t("KEEP_DISPLAY_ASK"), I18n.t("DISPLAY_REVERT_HINT"),
            I18n.t("KEEP"), () => { revert.stop(); root.before = null; }, () => root.undo());
    }
    function set(values: var): void { change(Displays.changed(chosen.id, values)); }
    function undo(): void {
        revert.stop();
        if (before === null) return;
        const last = before.profile;
        before = null;
        ShellState.confirm = null;
        // Others were plugged in meanwhile: they have their own arrangement.
        if (beforeKey === Displays.key) Displays.apply(last);
    }
    Timer { id: revert; interval: 15000; onTriggered: root.undo() }
    Component.onDestruction: undo()

    CcCard {
        width: root.w
        visible: root.several
        title: I18n.t("SCREENS_ARRANGE")
        hint: root.layout.use === "extend" ? I18n.t("SCREENS_ARRANGE_HINT") : ""
        Item {
            width: parent.width
            height: map.height + 58
            ScreenMap {
                id: map
                y: 8
                width: parent.width
                chosen: root.chosen?.id ?? ""
                onChoose: id => root.chosenId = id
                onDrop: (id, x, y) => Displays.apply(Displays.moved(id, x, y))
            }
            Row {
                anchors { right: parent.right; bottom: parent.bottom; bottomMargin: 4 }
                spacing: 8
                CcButton { text: I18n.t("SCREENS_IDENTIFY"); onClicked: Displays.identify() }
                CcButton { text: I18n.t("SCREENS_DETECT"); onClicked: Displays.refresh() }
            }
        }
        CcRow {
            id: useRow
            readonly property var uses: ["extend", "mirror"].concat(Displays.live.map(m => "only " + m.id))
            icon: "󰍺"
            label: I18n.t("SCREENS_SEVERAL")
            separator: false
            Segmented {
                width: Math.min(useRow.width - 210, 130 * useRow.uses.length)
                height: 38
                options: [{ icon: "", label: I18n.t("SCREENS_EXTEND") }, { icon: "", label: I18n.t("SCREENS_DUPLICATE") }]
                    .concat(Displays.live.map(m => ({ icon: "", label: I18n.t("SCREENS_ONLY_X", [m.number]) })))
                currentIndex: Math.max(0, useRow.uses.indexOf(root.layout.use))
                onSelected: i => { if (useRow.uses[i] !== root.layout.use) root.change(Displays.withUse(useRow.uses[i])); }
            }
        }
    }

    CcCard {
        width: root.w
        visible: root.chosenNow !== null
        title: root.chosen ? (root.several ? root.chosen.number + " · " : "") + root.titleOf(root.chosen) : ""
        CcRow {
            visible: root.several && root.layout.use === "extend"
            icon: "󰓎"
            label: I18n.t("SCREEN_MAIN")
            hint: I18n.t("SCREEN_MAIN_HINT")
            Toggle {
                checked: root.layout.main === root.chosen?.id
                enabled: !checked
                onToggled: Displays.apply(Displays.withMain(root.chosen.id))
            }
        }
        CcRow {
            readonly property var sizes: {
                const all = [];
                for (const m of root.chosen?.modes ?? []) if (!all.some(o => o.w === m.w && o.h === m.h)) all.push(m);
                return all.sort((a, b) => b.w * b.h - a.w * a.h);
            }
            function name(w: int, h: int): string {
                const own = root.chosen.modes[0];
                return w + " × " + h + (own && own.w === w && own.h === h ? "  (" + I18n.t("RECOMMENDED_LOWER") + ")" : "");
            }
            icon: "󰍹"
            label: I18n.t("RESOLUTION")
            enabled: !root.chosenOff
            value: root.chosenNow ? name(root.chosenNow.w, root.chosenNow.h) : ""
            clickable: true
            onClicked: ShellState.askPick(I18n.t("RESOLUTION"), sizes.map(m => ({ value: m.w + "x" + m.h, label: name(m.w, m.h) })),
                root.chosenNow.w + "x" + root.chosenNow.h, picked => {
                    const [w, h] = picked.split("x").map(Number);
                    // The rate stays when this resolution has it, else the closest one.
                    const rates = root.chosen.modes.filter(m => m.w === w && m.h === h).map(m => m.hz);
                    const hz = rates.reduce((a, b) => Math.abs(b - root.chosenNow.hz) < Math.abs(a - root.chosenNow.hz) ? b : a);
                    root.set({ w: w, h: h, hz: hz, scale: Displays.fitting(root.chosen, w, h) });
                })
        }
        CcRow {
            readonly property var rates: (root.chosen?.modes ?? []).filter(m => m.w === root.chosenNow?.w && m.h === root.chosenNow?.h).map(m => m.hz).sort((a, b) => b - a)
            icon: "󰓅"
            label: I18n.t("REFRESH_RATE")
            enabled: !root.chosenOff
            value: root.chosenNow ? root.rate(root.chosenNow.hz) : ""
            clickable: rates.length > 1
            onClicked: ShellState.askPick(I18n.t("REFRESH_RATE"), rates.map(hz => ({ value: String(hz), label: root.rate(hz) })),
                String(rates.reduce((a, b) => Math.abs(b - root.chosenNow.hz) < Math.abs(a - root.chosenNow.hz) ? b : a)),
                hz => root.set({ hz: Number(hz) }))
        }
        CcRow {
            readonly property var scales: root.chosenNow ? Displays.scales(root.chosenNow.w, root.chosenNow.h) : []
            readonly property real own: root.chosenNow ? Displays.fitting(root.chosen, root.chosenNow.w, root.chosenNow.h) : 1
            function name(scale: real): string { return root.percent(scale) + (Math.abs(scale - own) < 0.01 ? "  (" + I18n.t("RECOMMENDED_LOWER") + ")" : ""); }
            icon: "󰁌"
            label: I18n.t("SCALING")
            hint: I18n.t("SCALE_HINT")
            enabled: !root.chosenOff
            value: root.chosenNow ? name(root.chosenNow.scale) : ""
            clickable: scales.length > 1
            onClicked: ShellState.askPick(I18n.t("SCALING"), scales.map(s => ({ value: String(s), label: name(s) })),
                String(root.chosenNow.scale), s => root.set({ scale: Number(s) }))
        }
        CcRow {
            // The tablet mode turns the built-in screen by itself.
            readonly property bool byTablet: (root.chosen?.internal ?? false) && Tablet.supported
            icon: "󰑵"
            label: I18n.t("ORIENTATION")
            value: root.turns[byTablet ? Tablet.transform : root.chosenNow?.transform ?? 0] ?? ""
            enabled: !root.chosenOff
            clickable: true
            onClicked: if (byTablet) ShellState.controlPage = "tablette";
                else ShellState.askPick(I18n.t("ORIENTATION"), root.turns.map((t, i) => ({ value: String(i), label: t })),
                    String(root.chosenNow.transform), t => root.set({ transform: Number(t) }))
        }
        CcRow {
            visible: root.chosen?.vrrCapable ?? false
            icon: "󰓅"
            label: I18n.t("SCREEN_VRR")
            Toggle { checked: root.chosenNow?.vrr ?? false; onToggled: root.set({ vrr: !checked }) }
        }
        CcRow {
            icon: "󰹑"
            label: I18n.t("OLED_MODE")
            hint: I18n.t(root.several ? "OLED_ON_SCREEN_HINT" : "OLED_MODE_HINT")
            separator: root.black
            Toggle { checked: root.black; onToggled: Settings.switchOled(root.chosen.name) }
        }
        CcRow {
            visible: root.black
            icon: "󰆾"
            label: I18n.t("ANTI_BURN_IN")
            hint: I18n.t("ANTI_BURN_IN_HINT")
            Toggle {
                checked: Settings.oledOption(root.chosen?.name ?? "", "pixelShift")
                onToggled: Settings.setOledOption(root.chosen.name, "pixelShift", !checked)
            }
        }
        CcRow {
            visible: root.black
            icon: "󰸉"
            label: I18n.t("WALLPAPER_BLACK")
            separator: false
            Toggle {
                checked: Settings.oledOption(root.chosen?.name ?? "", "blackWallpaper")
                onToggled: Settings.setOledOption(root.chosen.name, "blackWallpaper", !checked)
            }
        }
    }

    CcCard {
        width: root.w
        visible: Displays.profile !== null
        CcRow {
            icon: "󰦛"
            label: I18n.t("SCREENS_RESET")
            hint: I18n.t("SCREENS_RESET_HINT")
            separator: false
            CcButton { text: I18n.t("RESET"); onClicked: root.change(null) }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("BRIGHTNESS")
        CcRow {
            icon: "󰃠"
            label: I18n.t("SCREEN_BRIGHTNESS")
            hint: root.several ? I18n.t("SCREEN_BUILT_IN") : ""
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
}
