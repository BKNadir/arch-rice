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

    readonly property real unit: Math.min(64 * Theme.ts, (width - 9 * gapX) / 10)
    readonly property real keyH: Math.round(Math.max(44, Math.min(58 * Theme.ts, unit * 0.92)))
    readonly property real gapX: 6
    readonly property real gapY: 7

    implicitHeight: rows.implicitHeight

    readonly property var layers: ({
        "abc": [
            "a z e r t y u i o p".split(" "),
            "q s d f g h j k l m".split(" "),
            [{ act: "shift", w: 1.5 }, "w", "x", "c", "v", "b", "n", "'", { k: "BackSpace", label: "󰭜", w: 1.5, rep: true }]
        ],
        "num": [
            "1 2 3 4 5 6 7 8 9 0".split(" "),
            ["@", "#", "€", "&", "-", "_", "(", ")", "\"", "/"],
            [{ act: "layer", to: "sym", label: "=\\<", w: 1.5 }, "!", "?", ":", ";", "%", "+", "*", { k: "BackSpace", label: "󰭜", w: 1.5, rep: true }]
        ],
        "sym": [
            "é è ê à ç ù â ô î ë".split(" "),
            ["[", "]", "{", "}", "<", ">", "|", "\\", "~", "^"],
            [{ act: "layer", to: "num", label: "123", w: 1.5 }, "$", "£", "=", "`", "°", "§", "µ", { k: "BackSpace", label: "󰭜", w: 1.5, rep: true }]
        ]
    })

    readonly property var functionRow: [
        { k: "Escape", label: "Échap", w: 1.3 },
        { k: "Tab", label: "Tab ⇥", w: 1.3 },
        { act: "ctrl", label: "Ctrl", w: 1.2 },
        { act: "alt", label: "Alt", w: 1.2 },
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
