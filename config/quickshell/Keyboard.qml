import QtQuick

// Clavier tactile AZERTY en verre. N'envoie rien lui-même : il émet `textKey` (caractère) ou
// `specialKey` (nom de touche XKB : BackSpace, Return, Left…), avec les modificateurs actifs.
//   - Osk.qml les envoie à l'application active avec wtype ;
//   - Lock.qml les écrit dans le champ du mot de passe.
// Maj : un appui = une majuscule, deux appuis = verrouillage. Maintenir ⌫ ou une flèche répète.
Item {
    id: root

    signal textKey(string text, bool ctrl, bool alt)
    signal specialKey(string keysym, bool ctrl, bool alt)
    signal hideRequested()

    property bool showFunctionRow: true    // Échap, Tab, Ctrl, Alt, flèches
    property bool showHide: true

    property string keyLayer: "abc"           // abc | num | sym
    property int shift: 0                  // 0 : non, 1 : une fois, 2 : verrouillé
    property bool ctrl: false
    property bool alt: false

    // Width of the widest row, in key units: every key scales from it (native layouts have wider rows).
    readonly property real cols: {
        let m = 1;
        function widthOf(row) {
            let wsum = 0;
            for (let i = 0; i < row.length; i++) {
                const k = row[i];
                wsum += (typeof k === "string" ? 1 : (k.w !== undefined ? k.w : 1));
            }
            return wsum;
        }
        if (!layers || !layers.abc) return 10;
        const rows2 = layers.abc.concat(layers.sym);
        rows2.push(bottomRow, functionRow);
        for (let i = 0; i < rows2.length; i++) m = Math.max(m, widthOf(rows2[i]));
        return m;
    }
    readonly property real unit: Math.min(64 * Theme.ts, (width - (cols - 1) * gapX) / cols)
    readonly property real keyH: Math.round(Math.max(44, Math.min(58 * Theme.ts, unit * 0.92)))
    readonly property real gapX: 6
    readonly property real gapY: 7

    implicitHeight: rows.implicitHeight

    // Layout chosen in Settings (oskLayout), or automatic from the interface language:
    // AZERTY for French, QWERTZ for German, native rows for Cyrillic/Greek/Hebrew/Arabic,
    // QWERTY otherwise. "sym" adapts to the layout.
    function activeLayout(): string {
        const choice = Settings.data.oskLayout || "auto";
        if (choice !== "auto") return choice;
        const lang = I18n.lang;
        if (lang === "fr") return "azerty";
        if (lang === "de") return "qwertz";
        if (nativeLayouts[lang]) return lang;
        return "qwerty";
    }
    function buildLayers(): var {
        const back = { k: "BackSpace", label: "󰭜", w: 1.5, rep: true };
        const shift = { act: "shift", w: 1.5 };
        const num = [
            "1 2 3 4 5 6 7 8 9 0".split(" "),
            ["@", "#", "€", "&", "-", "_", "(", ")", "\"", "/"],
            [{ act: "layer", to: "sym", label: "=\\<", w: 1.5 }, "!", "?", ":", ";", "%", "+", "*", back]
        ];
        const sym = [
            ["[", "]", "{", "}", "<", ">", "|", "\\", "~", "^"],
            [{ act: "layer", to: "num", label: "123", w: 1.5 }, "$", "£", "=", "`", "°", "§", "µ", back]
        ];
        const latin = {
            azerty: ["a z e r t y u i o p".split(" "), "q s d f g h j k l m".split(" "),
                     [shift].concat("w x c v b n".split(" "), ["'"], [back])],
            qwerty: ["q w e r t y u i o p".split(" "), "a s d f g h j k l".split(" "),
                     [shift].concat("z x c v b n m".split(" "), [back])],
            qwertz: ["q w e r t z u i o p".split(" "), "a s d f g h j k l".split(" "),
                     [shift].concat("y x c v b n m".split(" "), [back])]
        };
        const syms = {
            azerty: "é è ê à ç ù â ô î ë".split(" "),
            qwerty: "á à é è í ì ó ò ú ù".split(" "),
            qwertz: "ä ö ü ß á à é è ú ù".split(" ")
        };
        const name = activeLayout();
        return {
            abc: nativeLayouts[name] ?? latin[name] ?? latin.qwerty,
            sym: (syms[name] ?? syms.qwerty).concat([sym]),
            num: num
        };
    }
    readonly property var nativeLayouts: ({
        ru: ["й ц у к е н г ш щ з х".split(" "), "ф ы в а п р о л д ж э".split(" "),
             [{ act: "shift", w: 1.5 }].concat("я ч с м и т ь б ю".split(" "), [{ k: "BackSpace", label: "󰭜", w: 1.5, rep: true }])],
        uk: ["й ц у к е н г ш щ з х".split(" "), "ф і в а п р о л д ж".split(" "),
             [{ act: "shift", w: 1.5 }].concat("я ч с м и т ь б ю".split(" "), [{ k: "BackSpace", label: "󰭜", w: 1.5, rep: true }])],
        el: ["ς ε ρ τ υ θ ι ο π".split(" "), "α σ δ φ γ η ξ κ λ".split(" "),
             [{ act: "shift", w: 1.5 }].concat("ζ χ ψ ω β ν μ".split(" "), [{ k: "BackSpace", label: "󰭜", w: 1.5, rep: true }])],
        he: [["/", "'", "ק", "ר", "א", "ט", "ו", "ן", "ם", "פ"],
             ["ש", "ד", "ג", "כ", "ע", "י", "ח", "ל", "ך", "ף"],
             [{ act: "shift", w: 1.5 }].concat(["ז", "ס", "ב", "ה", "נ", "מ", "צ", "ת", "ץ"], [{ k: "BackSpace", label: "󰭜", w: 1.5, rep: true }])],
        ar: ["ض ص ث ق ف غ ع ه خ ح".split(" "), "ش س ي ب ل ا ت ن م ك".split(" "),
             [{ act: "shift", w: 1.5 }].concat("ظ ط ذ ر و ز د ج".split(" "), [{ k: "BackSpace", label: "󰭜", w: 1.5, rep: true }])]
    })
    readonly property var layers: buildLayers()

    readonly property var functionRow: [
        { k: "Escape", label: I18n.t("Échap"), w: 1.3 },
        { k: "Tab", label: I18n.t("Tab ⇥"), w: 1.3 },
        { act: "ctrl", label: I18n.t("Ctrl"), w: 1.2 },
        { act: "alt", label: I18n.t("Alt"), w: 1.2 },
        { k: "Left", label: "←", rep: true },
        { k: "Down", label: "↓", rep: true },
        { k: "Up", label: "↑", rep: true },
        { k: "Right", label: "→", rep: true },
        { act: "hide", label: "󰌐", w: 1 }
    ]

    readonly property var bottomRow: [
        { act: "layer", to: keyLayer === "abc" ? "num" : "abc", label: keyLayer === "abc" ? "?123" : "abc", w: 1.5 },
        ",",
        { k: "space", label: "", w: 4.5 },
        ".",
        { k: "Return", label: "⏎", w: 2, accent: true }
    ]

    function press(key: var): void {
        if (typeof key === "string") {
            const upper = root.keyLayer === "abc" && root.shift > 0;
            root.textKey(upper ? key.toUpperCase() : key, root.ctrl, root.alt);
            releaseOneShot();
            return;
        }
        switch (key.act) {
        case "shift": root.shift = root.shift === 0 ? 1 : root.shift === 1 ? 2 : 0; return;
        case "layer": root.keyLayer = key.to; root.shift = 0; return;
        case "ctrl": root.ctrl = !root.ctrl; return;
        case "alt": root.alt = !root.alt; return;
        case "hide": root.hideRequested(); return;
        }
        if (key.k === "space") root.textKey(" ", root.ctrl, root.alt);
        else root.specialKey(key.k, root.ctrl, root.alt);
        releaseOneShot();
    }

    function releaseOneShot(): void {
        if (root.shift === 1) root.shift = 0;
        root.ctrl = false;
        root.alt = false;
    }

    // --- Touche -----------------------------------------------------------
    component Key: MouseArea {
        id: key
        required property var modelData
        readonly property bool isText: typeof modelData === "string"
        readonly property real w: isText ? 1 : (modelData.w ?? 1)
        readonly property bool toggled: !isText && ((modelData.act === "shift" && root.shift > 0)
                                                    || (modelData.act === "ctrl" && root.ctrl)
                                                    || (modelData.act === "alt" && root.alt))
        readonly property bool accent: !isText && (modelData.accent ?? false)
        readonly property string label: isText
            ? (root.keyLayer === "abc" && root.shift > 0 ? modelData.toUpperCase() : modelData)
            : modelData.act === "shift" ? (root.shift === 2 ? "󰘲" : "󰘶")
            : (modelData.label ?? "")

        width: root.unit * w + root.gapX * (w - 1)
        height: root.keyH

        onPressed: {
            root.press(modelData);
            if (!isText && modelData.rep) repeatDelay.start();
        }
        onReleased: { repeatDelay.stop(); repeatTimer.stop(); }
        onCanceled: { repeatDelay.stop(); repeatTimer.stop(); }

        Timer { id: repeatDelay; interval: 420; onTriggered: repeatTimer.start() }
        Timer { id: repeatTimer; interval: 55; repeat: true; onTriggered: root.press(key.modelData) }

        Rectangle {
            anchors.fill: parent
            radius: Math.min(12, height / 4)
            color: key.pressed ? Theme.accentSoft
                 : key.toggled ? Theme.accentLine
                 : key.isText ? Theme.surfaceHi : Theme.surface
            border.width: 1
            border.color: key.pressed || key.toggled ? Theme.accentLine : Theme.border
            scale: key.pressed ? 0.9 : 1
            Behavior on scale { SpringAnimation { spring: 6 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }
            Behavior on color { ColorAnimation { duration: Theme.fast } }

            gradient: key.accent ? accentGradient : null
            Gradient {
                id: accentGradient
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Theme.accent }
                GradientStop { position: 1; color: Theme.accent2 }
            }
        }

        Text {
            anchors.centerIn: parent
            text: key.label
            color: key.accent ? Theme.accentInk : key.toggled ? Theme.accent : Theme.fg
            font.family: key.label.length === 1 && key.label.charCodeAt(0) > 0xE000 ? Theme.iconFont : Theme.font
            font.pixelSize: key.isText ? Math.round(root.keyH * 0.4) : Math.round(root.keyH * 0.3)
            font.weight: key.isText ? Font.Normal : Font.DemiBold
            scale: key.pressed ? 1.25 : 1
            Behavior on scale { SpringAnimation { spring: 6 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }
        }
    }

    Column {
        id: rows
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: root.gapY

        Row {
            visible: root.showFunctionRow
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: root.gapX
            Repeater {
                model: root.showHide ? root.functionRow : root.functionRow.filter(k => k.act !== "hide")
                delegate: Key {}
            }
        }

        Repeater {
            model: root.layers[root.keyLayer]
            delegate: Row {
                id: row
                required property var modelData
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: root.gapX
                Repeater {
                    model: row.modelData
                    delegate: Key {}
                }
            }
        }

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: root.gapX
            Repeater {
                model: root.bottomRow
                delegate: Key {}
            }
        }
    }
}
