import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

// Fenêtre d'aide : tous les raccourcis clavier, regroupés par catégorie.
// Les raccourcis sont lus en direct depuis Hyprland (`hyprctl binds -j`) : seuls ceux qui ont une
// description « Catégorie|Texte[|Touches affichées] » dans hyprland.lua apparaissent.
PanelWindow {
    id: win

    readonly property bool open: ShellState.helpOpen

    visible: open || backdrop.opacity > 0.01
    screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "qs-help"

    // --- Données ------------------------------------------------------------
    property var categories: []      // [{ name, icon, rows: [{ text, keys: [[cap, cap…], …] }] }]
    property string query: ""

    readonly property var icons: ({
        "CAT_APPS": "󰀻", "CAT_UI": "󰕮", "CAT_CAPTURE": "󰹑", "CAT_WIN": "󰖯",
        "CAT_WS": "󰍺", "CAT_MEDIA": "󰝚", "CAT_SYSTEM": "󰒓"
    })

    readonly property var keyNames: ({
        "RETURN": "KEY_ENTER", "Return": "KEY_ENTER", "Tab": "KEY_TAB", "PRINT": "KEY_PRINT", "Print": "KEY_PRINT",
        "SPACE": "KEY_SPACE", "space": "KEY_SPACE", "Escape": "KEY_ESC",
        "left": "←", "right": "→", "up": "↑", "down": "↓",
        "mouse:272": "KEY_CLICK_LEFT", "mouse:273": "KEY_CLICK_RIGHT",
        "mouse_down": "KEY_WHEEL_DOWN", "mouse_up": "KEY_WHEEL_UP",
        "XF86AudioRaiseVolume": "KEY_VOL_UP", "XF86AudioLowerVolume": "KEY_VOL_DOWN", "XF86AudioMute": "KEY_MUTE",
        "XF86AudioMicMute": "KEY_MIC", "XF86MonBrightnessUp": "KEY_BRIGHT_UP", "XF86MonBrightnessDown": "KEY_BRIGHT_DOWN",
        "XF86AudioPlay": "PLAYBACK", "XF86AudioPause": "PAUSE",
        "XF86AudioNext": "NEXT", "XF86AudioPrev": "PREV"
    })

    function caps(b: var): var {
        const out = [];
        if (b.modmask & 64) out.push("Super");
        if (b.modmask & 4) out.push("Ctrl");
        if (b.modmask & 8) out.push("Alt");
        if (b.modmask & 1) out.push("Shift");
        const k = b.keycode > 0 ? "code:" + b.keycode : b.key;
        const printed = Layouts.printed(k);
        if (printed !== "") return out.concat([printed]);
        out.push(I18n.t(keyNames[k] ?? (k.length === 1 ? k.toUpperCase() : k)));
        return out;
    }

    function parse(json: string): void {
        let binds = [];
        try { binds = JSON.parse(json); } catch (e) { return; }
        const order = [], byName = {};
        for (const b of binds) {
            if (!b.has_description || !b.description) continue;
            const parts = b.description.split("|");
            const cat = parts.length > 1 ? parts[0] : "MISC";
            const rawText = parts.length > 1 ? parts[1] : parts[0];
            // "& … à": the ends of the number row, as they are on this keyboard
            const keys = parts.length > 2 ? I18n.t(parts[2]).split(" + ").map(k => /^& … /.test(k)
                ? Layouts.printed("code:10") + " … " + Layouts.printed("code:19") : k) : caps(b);
            const hy = I18n.parts(b.description);
            if (!byName[cat]) {
                byName[cat] = { name: hy.cat, icon: icons[cat] ?? "󰌌", rows: [] };
                order.push(byName[cat]);
            }
            // Même action sur plusieurs raccourcis : une seule ligne, plusieurs combinaisons
            const row = byName[cat].rows.find(r => r.text === hy.text);
            if (row) row.keys.push(keys);
            // The English words are found too, whatever the language is
            else byName[cat].rows.push({ text: hy.text, keys: [keys],
                words: I18n.plain(hy.text + " " + (I18n.fallback[rawText] ?? "")) });
        }
        categories = order;
    }

    readonly property var filtered: {
        const q = I18n.plain(query), words = q.split(" ");
        if (q === "") return categories;
        const res = [];
        for (const c of categories) {
            const catMatch = I18n.plain(c.name).includes(q);
            const rows = c.rows.filter(r => catMatch || words.every(w => r.words.includes(w))
                                        || r.keys.some(k => I18n.plain(k.join(" ")).includes(q)));
            if (rows.length > 0) res.push({ name: c.name, icon: c.icon, rows: rows });
        }
        return res;
    }

    // Répartition en colonnes équilibrées (chaque catégorie va dans la colonne la plus courte)
    readonly property int columnCount: Math.max(1, Math.min(3, Math.floor((card.width - 48) / 300)))
    readonly property var columns: {
        const cols = [], heights = [];
        for (let i = 0; i < columnCount; i++) { cols.push([]); heights.push(0); }
        for (const c of filtered) {
            let best = 0;
            for (let i = 1; i < columnCount; i++) if (heights[i] < heights[best]) best = i;
            cols[best].push(c);
            heights[best] += c.rows.length + 2;
        }
        return cols;
    }

    Process {
        id: binds
        command: ["hyprctl", "binds", "-j"]
        stdout: StdioCollector { onStreamFinished: win.parse(text) }
    }
    // Another layout while it is open
    Connections {
        target: Layouts
        function onKeysChanged(): void { if (win.open) binds.running = true; }
    }

    onOpenChanged: {
        if (open) {
            query = "";
            search.text = "";
            binds.running = true;
            search.forceActiveFocus();
        }
    }

    // --- Fond --------------------------------------------------------------
    Rectangle {
        id: backdrop
        anchors.fill: parent
        color: "#000000"
        opacity: win.open ? 0.5 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.slow; easing.type: Easing.OutCubic } }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: ShellState.helpOpen = false
    }

    // --- Carte -------------------------------------------------------------
    Popout {
        id: card
        open: win.open
        width: Math.min(1080, win.width - 120)
        // marges (48) + en-tête (40) + espacement (18) + contenu
        readonly property real contentH: win.filtered.length > 0 ? cols.implicitHeight : 40
        height: Math.min(win.height - 120, 48 + 40 + 18 + contentH)
        anchors.centerIn: parent
        originY: height / 2
        Behavior on height { SpringAnimation { spring: 4 * Theme.sk; damping: Math.min(1, 0.34 * Theme.dk); epsilon: 0.5 } }

        // Absorbe les clics pour ne pas fermer la fenêtre en cliquant dans la carte
        MouseArea { anchors.fill: parent }

        Column {
            id: body
            anchors.fill: parent
            anchors.margins: 24
            spacing: 18

            // En-tête : titre + recherche
            Item {
                width: parent.width
                height: 40

                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 12

                    Rectangle {
                        width: 40
                        height: 40
                        radius: 20
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Theme.accent }
                            GradientStop { position: 1; color: Theme.accent2 }
                        }
                        Text {
                            anchors.centerIn: parent
                            text: "󰌌"
                            color: Theme.accentInk
                            font.family: Theme.iconFont
                            font.pixelSize: 20
                        }
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        Text {
                            text: I18n.t("KBD_SHORTCUTS")
                            color: Theme.fg
                            font.family: Theme.font
                            font.pixelSize: Theme.fontSize + 5
                            font.weight: Font.DemiBold
                        }
                        Text {
                            text: I18n.t("HELP_FOOTER")
                            color: Theme.fgDim
                            font.family: Theme.font
                            font.pixelSize: Theme.fontSize - 2
                        }
                    }
                }

                // Champ de recherche
                Rectangle {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: 280
                    height: 38
                    radius: Theme.radius
                    color: Theme.surface
                    border.width: 1
                    border.color: search.activeFocus ? Theme.accentLine : Theme.border
                    Behavior on border.color { ColorAnimation { duration: Theme.med } }

                    Text {
                        id: searchIcon
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: "󰍉"
                        color: Theme.fgDim
                        font.family: Theme.iconFont
                        font.pixelSize: 15
                    }
                    TextInput {
                        id: search
                        anchors.left: searchIcon.right
                        anchors.leftMargin: 10
                        anchors.right: parent.right
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        color: Theme.fg
                        selectionColor: Theme.accentSoft
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize
                        clip: true
                        onTextChanged: win.query = text
                        Keys.onEscapePressed: {
                            if (text !== "") text = "";
                            else ShellState.helpOpen = false;
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: search.text === ""
                            text: I18n.t("SEARCH_SHORTCUT")
                            color: Theme.fgDim
                            font: search.font
                        }
                    }
                }
            }

            // Colonnes de catégories
            Flickable {
                width: parent.width
                height: Math.max(0, card.height - 48 - 40 - 18)
                contentHeight: cols.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Row {
                    id: cols
                    width: parent.width
                    spacing: 16

                    Repeater {
                        model: win.columns

                        delegate: Column {
                            id: col
                            required property var modelData
                            required property int index
                            width: (cols.width - cols.spacing * (win.columnCount - 1)) / win.columnCount
                            spacing: 16

                            Repeater {
                                model: col.modelData

                                delegate: Rectangle {
                                    id: group
                                    required property var modelData
                                    required property int index
                                    width: col.width
                                    implicitHeight: groupBody.implicitHeight + 28
                                    radius: Theme.radius
                                    color: Theme.surface
                                    border.width: 1
                                    border.color: Theme.border

                                    // Apparition en cascade, colonne par colonne
                                    property real appear: win.open ? 1 : 0
                                    Behavior on appear {
                                        SequentialAnimation {
                                            PauseAnimation { duration: win.open ? (col.index * 60 + group.index * 70) * Theme.tk : 0 }
                                            NumberAnimation { duration: 480 * Theme.tk; easing.type: Easing.OutBack; easing.overshoot: 1.6 }
                                        }
                                    }
                                    opacity: appear
                                    transform: Translate { y: (1 - group.appear) * 24 }

                                    Column {
                                        id: groupBody
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: 14
                                        spacing: 6

                                        Row {
                                            spacing: 8
                                            bottomPadding: 4
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: group.modelData.icon
                                                color: Theme.accent
                                                font.family: Theme.iconFont
                                                font.pixelSize: 16
                                            }
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: group.modelData.name
                                                color: Theme.fgDim
                                                font.family: Theme.font
                                                font.pixelSize: Theme.fontSize - 2
                                                font.weight: Font.Bold
                                                font.capitalization: Font.AllUppercase
                                                font.letterSpacing: 0.6
                                            }
                                        }

                                        Repeater {
                                            model: group.modelData.rows

                                            delegate: Item {
                                                id: line
                                                required property var modelData
                                                width: groupBody.width
                                                implicitHeight: Math.max(label.implicitHeight, combos.implicitHeight)

                                                Text {
                                                    id: label
                                                    anchors.left: parent.left
                                                    anchors.right: combos.left
                                                    anchors.rightMargin: 10
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: line.modelData.text
                                                    wrapMode: Text.WordWrap
                                                    color: Theme.fg
                                                    font.family: Theme.font
                                                    font.pixelSize: Theme.fontSize - 1
                                                }

                                                Column {
                                                    id: combos
                                                    anchors.right: parent.right
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    spacing: 4

                                                    Repeater {
                                                        model: line.modelData.keys
                                                        delegate: Row {
                                                            id: combo
                                                            required property var modelData
                                                            anchors.right: parent.right
                                                            spacing: 4

                                                            Repeater {
                                                                model: combo.modelData
                                                                delegate: Rectangle {
                                                                    id: cap
                                                                    required property string modelData
                                                                    readonly property bool isMod: ["Super", "Ctrl", "Alt", "Shift"].includes(modelData)
                                                                    width: Math.max(24, capText.implicitWidth + 14)
                                                                    height: 24
                                                                    radius: 7
                                                                    color: isMod ? Theme.accentSoft : Theme.surfaceHi
                                                                    border.width: 1
                                                                    border.color: isMod ? Theme.accentLine : Theme.borderHi
                                                                    // Ombre basse façon touche de clavier
                                                                    Rectangle {
                                                                        anchors.left: parent.left
                                                                        anchors.right: parent.right
                                                                        anchors.bottom: parent.bottom
                                                                        anchors.margins: 1
                                                                        height: 3
                                                                        radius: 2
                                                                        color: "#22000000"
                                                                    }
                                                                    Text {
                                                                        id: capText
                                                                        anchors.centerIn: parent
                                                                        anchors.verticalCenterOffset: -1
                                                                        text: cap.modelData
                                                                        color: cap.isMod ? Theme.accent : Theme.fg
                                                                        font.family: Theme.font
                                                                        font.pixelSize: Theme.fontSize - 2
                                                                        font.weight: Font.DemiBold
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

        }

        // Aucun résultat
        Text {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 24 + 40 + 18 + 10
                visible: win.filtered.length === 0 && win.categories.length > 0
                width: parent.width - 48
                horizontalAlignment: Text.AlignHCenter
                text: I18n.t("NO_SHORTCUT_MATCH") + win.query + " »"
                color: Theme.fgDim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize
        }
    }
}
