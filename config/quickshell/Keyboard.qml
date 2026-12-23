import QtQuick

// Clavier tactile en verre. N'envoie rien lui-même : il émet `textKey` (caractère) ou
// `specialKey` (nom de touche XKB : BackSpace, Return, Left…), avec les modificateurs actifs.
//   - Osk.qml les envoie à l'application active avec wtype ;
//   - Lock.qml les écrit dans le champ du mot de passe.
// Disposition choisie dans les réglages (oskLayout) ou automatique d'après la disposition
// physique (kbLayout) : AZERTY belge/français, QWERTY, QWERTZ, cyrillique, grec, hébreu, arabe.
// Rangée de chiffres/symboles avec le second caractère (Maj) et le caractère AltGr en petit.
// Maj : un appui = une majuscule, deux appuis = verrouillage. Maintenir ⌫ ou une flèche répète.
Item {
    id: root

    signal textKey(string text, bool ctrl, bool alt, bool meta, bool altgr)
    signal specialKey(string keysym, bool ctrl, bool alt, bool meta, bool altgr)
    signal hideRequested()

    property bool showFunctionRow: true    // Échap, Tab, Ctrl, Alt, Super, AltGr, flèches
    property bool showHide: true

    property string keyLayer: "abc"           // abc | num | sym
    property int shift: 0                  // 0 : non, 1 : une fois, 2 : verrouillé
    property bool ctrl: false
    property bool alt: false
    property bool meta: false              // Super
    property bool altgr: false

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
        if (!layers || !layers.abc) return 12;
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

    // Disposition active : choix explicite dans les réglages, sinon disposition physique
    // (be → AZERTY belge, fr → AZERTY, de/ch/at → QWERTZ, us/gb → QWERTY…), sinon langue.
    function activeLayout(): string {
        const choice = Settings.data.oskLayout || "auto";
        if (choice !== "auto") return choice;
        const kb = (Settings.data.kbLayout || "").toLowerCase();
        const byKeymap = ({
            be: "be", fr: "azerty", de: "qwertz", ch: "qwertz", at: "qwertz",
            us: "qwerty", gb: "qwerty", ru: "ru", ua: "uk", gr: "el", il: "he", ara: "ar"
        })[kb];
        if (byKeymap) return byKeymap;
        const lang = I18n.lang;
        if (lang === "fr") return "azerty";
        if (lang === "de") return "qwertz";
        if (nativeLayouts[lang]) return lang;
        return "qwerty";
    }

    // Touche texte : { text, shift?, altgr? } ; les chaînes simples restent des lettres.
    function textKeyDef(text: string, shiftText: string, altgrText: string): var {
        const o = { text: text, w: 1 };
        if (shiftText) o.shift = shiftText;
        if (altgrText) o.altgr = altgrText;
        return o;
    }
    function letterDef(text: string, altgrText: string): var {
        const o = { text: text, w: 1 };
        if (altgrText) o.altgr = altgrText;
        return o;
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
        const K = textKeyDef;
        const L = letterDef;

        // Rangée des chiffres/symboles (caractère principal, Maj, AltGr)
        const numberRows = {
            be: [
                K("&", "1", "|"), K("é", "2", "@"), K("\"", "3", "#"), K("'", "4", "¼"),
                K("(", "5", "½"), K("§", "6", "^"), K("è", "7", "{"), K("!", "8", "["),
                K("ç", "9", "{"), K("à", "0", "}"), K(")", "°", "\\"), K("-", "_", "")
            ],
            azerty: [
                K("&", "1", "¹"), K("é", "2", "~"), K("\"", "3", "#"), K("'", "4", "{"),
                K("(", "5", "["), K("-", "6", "|"), K("è", "7", "`"), K("_", "8", "\\"),
                K("ç", "9", "^"), K("à", "0", "@"), K(")", "°", "]"), K("=", "+", "}")
            ],
            qwerty: [
                K("1", "!", ""), K("2", "@", ""), K("3", "#", ""), K("4", "$", ""),
                K("5", "%", ""), K("6", "^", ""), K("7", "&", ""), K("8", "*", ""),
                K("9", "(", ""), K("0", ")", ""), K("-", "_", ""), K("=", "+", "")
            ],
            qwertz: [
                K("^", "°", ""), K("1", "!", ""), K("2", "\"", "²"), K("3", "§", "³"),
                K("4", "$", ""), K("5", "%", ""), K("6", "&", ""), K("7", "/", "{"),
                K("8", "(", "["), K("9", ")", "]"), K("0", "=", "}"), K("ß", "?", "\\")
            ]
        };

        // Rangées de lettres
        const latin = {
            be: [
                [L("a", "@"), "z", L("e", "€"), "r", "t", "y", "u", "i", L("o", "œ"), "p"],
                [L("q", "æ"), "s", "d", "f", "g", "h", "j", "k", "l", "m", K("ù", "%", "")],
                [shift].concat([L("w", "«"), "x", "c", "v", "b", "n"], [back])
            ],
            azerty: [
                "a z e r t y u i o p".split(" "),
                "q s d f g h j k l m".split(" "),
                [shift].concat("w x c v b n".split(" "), ["'"], [back])
            ],
            qwerty: [
                "q w e r t y u i o p".split(" "),
                "a s d f g h j k l".split(" "),
                [shift].concat("z x c v b n m".split(" "), [back])
            ],
            qwertz: [
                "q w e r t z u i o p".split(" "),
                "a s d f g h j k l".split(" "),
                [shift].concat("y x c v b n m".split(" "), [back])
            ]
        };

        const syms = {
            be: "é è ê à ç ù â ô î ë".split(" "),
            azerty: "é è ê à ç ù â ô î ë".split(" "),
            qwerty: "á à é è í ì ó ò ú ù".split(" "),
            qwertz: "ä ö ü ß á à é è ú ù".split(" ")
        };
        const name = activeLayout();
        const abc = latin[name] ?? nativeLayouts[name] ?? latin.qwerty;
        const numRow = numberRows[name] ?? numberRows.qwerty;
        return {
            abc: [numRow].concat(abc),
            sym: (syms[name] ?? syms.qwerty).concat([sym]),
            num: num
        };
    }
    readonly property var layers: buildLayers()

    readonly property var functionRow: [
        { k: "Escape", label: I18n.t("KEY_ESC"), w: 1.2 },
        { k: "Tab", label: I18n.t("KEY_TAB_ARROW"), w: 1.2 },
        { act: "ctrl", label: I18n.t("KEY_CTRL"), w: 1.1 },
        { act: "alt", label: I18n.t("KEY_ALT"), w: 1.1 },
        { act: "meta", label: "Super", w: 1.2 },
        { act: "altgr", label: "AltGr", w: 1.2 },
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

    function isTextKey(key: var): bool {
        return typeof key === "string" || (key !== null && typeof key === "object" && key.text !== undefined);
    }
    // Caractère produit selon Maj/AltGr actifs
    function resolvedText(key: var): string {
        const primary = typeof key === "string" ? key : key.text;
        if (root.altgr && typeof key === "object" && key.altgr) return key.altgr;
        if (root.shift > 0) {
            if (typeof key === "object" && key.shift) return key.shift;
            return primary.toUpperCase();
        }
        return primary;
    }

    function press(key: var): void {
        if (root.isTextKey(key)) {
            root.textKey(root.resolvedText(key), root.ctrl, root.alt, root.meta, root.altgr);
            releaseOneShot();
            return;
        }
        switch (key.act) {
        case "shift": root.shift = root.shift === 0 ? 1 : root.shift === 1 ? 2 : 0; return;
        case "layer": root.keyLayer = key.to; root.shift = 0; return;
        case "ctrl": root.ctrl = !root.ctrl; return;
        case "alt": root.alt = !root.alt; return;
        case "meta": root.meta = !root.meta; return;
        case "altgr": root.altgr = !root.altgr; return;
        case "hide": root.hideRequested(); return;
        }
        if (key.k === "space") root.textKey(" ", root.ctrl, root.alt, root.meta, root.altgr);
        else root.specialKey(key.k, root.ctrl, root.alt, root.meta, root.altgr);
        releaseOneShot();
    }

    function releaseOneShot(): void {
        if (root.shift === 1) root.shift = 0;
        root.ctrl = false;
        root.alt = false;
        root.meta = false;
        root.altgr = false;
    }

    // --- Touche -----------------------------------------------------------
    component Key: MouseArea {
        id: key
        required property var modelData
        readonly property bool isText: root.isTextKey(modelData)
        readonly property real w: isText ? 1 : (modelData.w ?? 1)
        readonly property bool toggled: !isText && ((modelData.act === "shift" && root.shift > 0)
                                                    || (modelData.act === "ctrl" && root.ctrl)
                                                    || (modelData.act === "alt" && root.alt)
                                                    || (modelData.act === "meta" && root.meta)
                                                    || (modelData.act === "altgr" && root.altgr))
        readonly property bool accent: !isText && (modelData.accent ?? false)
        readonly property string shiftLegend: isText && typeof modelData === "object" && modelData.shift
            ? String(modelData.shift) : ""
        readonly property string altgrLegend: isText && typeof modelData === "object" && modelData.altgr
            ? String(modelData.altgr) : ""
        readonly property string label: isText ? root.resolvedText(modelData)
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
        // Second caractère (Maj), en petit dans le coin haut-gauche
        Text {
            visible: key.shiftLegend !== ""
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.leftMargin: 5
            anchors.topMargin: 2
            text: key.shiftLegend
            color: root.shift > 0 ? Theme.accent : Theme.fgDim
            font.family: Theme.font
            font.pixelSize: Math.max(8, Math.round(root.keyH * 0.2))
            font.weight: Font.DemiBold
        }
        // Caractère AltGr, en petit dans le coin bas-droit
        Text {
            visible: key.altgrLegend !== ""
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.rightMargin: 5
            anchors.bottomMargin: 2
            text: key.altgrLegend
            color: root.altgr ? Theme.accent : Theme.fgDim
            font.family: Theme.font
            font.pixelSize: Math.max(8, Math.round(root.keyH * 0.2))
            font.weight: Font.DemiBold
            opacity: root.altgr ? 1 : 0.8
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
