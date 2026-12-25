import QtQuick
import Quickshell
import Quickshell.Io

// Réglages → Raccourcis : toutes les actions pratiques du DE, avec assignation de touche.
// Les actions sont exportées par hyprland.lua dans ~/.config/hypr/qs-actions.tsv
// (y compris celles des scripts custom via qs_bind) ; les choix sont écrits dans
// ~/.config/hypr/qs-keybinds.lua puis Hyprland est rechargé.
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 900)
    readonly property string actionsPath: Quickshell.env("HOME") + "/.config/hypr/qs-actions.tsv"
    readonly property string overridesPath: Quickshell.env("HOME") + "/.config/hypr/qs-keybinds.lua"
    focus: capturing !== null
    Keys.onPressed: event => root.onCaptureKey(event)

    property var actions: []       // [{ id, label, desc, key, default, category }]
    property var categories: []    // [{ name, rows: [...] }]
    property var overrides: ({})
    property var capturing: null   // action en cours de capture
    property string captureError: ""

    readonly property var keyNames: ({
        "RETURN": "KEY_ENTER", "Return": "KEY_ENTER", "PRINT": "KEY_PRINT", "Print": "KEY_PRINT", "SPACE": "KEY_SPACE", "space": "KEY_SPACE",
        "Escape": "KEY_ESC", "left": "←", "right": "→", "up": "↑", "down": "↓",
        "mouse:272": "KEY_CLICK_LEFT", "mouse:273": "KEY_CLICK_RIGHT", "mouse_down": "KEY_WHEEL_DOWN", "mouse_up": "KEY_WHEEL_UP",
        "ampersand": "&", "eacute": "é", "quotedbl": "\"", "apostrophe": "'", "parenleft": "(",
        "section": "§", "egrave": "è", "exclam": "!", "ccedilla": "ç", "agrave": "à"
    })

    readonly property var arrows: ({ left: "←", right: "→", up: "↑", down: "↓" })
    function labelOf(a): string {
        if (a.desc && a.desc !== "") {
            const p = I18n.parts(a.desc);
            if (a.id === "capture.area.print") return I18n.t("CAPTURE_AREA_PRINT");
            return p.text;
        }
        let m = /^ws\.focus\.(\d+)$/.exec(a.id);
        if (m) return I18n.t("WS_GO_TO_X", [m[1]]);
        m = /^ws\.move\.(\d+)$/.exec(a.id);
        if (m) return I18n.t("WS_SEND_WIN_TO_X", [m[1]]);
        m = /^win\.focus\.(left|right|up|down)$/.exec(a.id);
        if (m) return I18n.t("WIN_SWITCH") + " " + root.arrows[m[1]];
        m = /^win\.resize\.(left|right|up|down)$/.exec(a.id);
        if (m) return I18n.t("RESIZE") + " " + root.arrows[m[1]];
        return I18n.t(a.label);
    }

    function prettyKey(k: string): string {
        if (!k || k === "") return I18n.t("UNASSIGNED");
        const parts = k.split(/\s*\+\s*/);
        return parts.map(part => {
            const up = part.toUpperCase();
            if (up === "SUPER") return "Super";
            if (up === "CTRL" || up === "CONTROL") return "Ctrl";
            if (up === "ALT") return "Alt";
            if (up === "SHIFT") return "Shift";
            const printed = Layouts.printed(part);
            if (printed !== "") return printed;
            const n = root.keyNames[part] ?? root.keyNames[up] ?? root.keyNames[part.toLowerCase()];
            if (n) return I18n.t(n);
            if (part.length === 1) return part.toUpperCase();
            return part;
        }).join(" + ");
    }

    function parseActions(text: string): void {
        const rows = [];
        for (const line of text.split("\n")) {
            if (line.trim() === "") continue;
            const p = line.split("\t");
            if (p.length < 6) continue;
            rows.push({ id: p[0], label: p[1], desc: p[2], key: p[3], default: p[4], category: p[5] });
        }
        root.actions = rows;
        const order = [], by = {};
        for (const a of rows) {
            if (!by[a.category]) {
                by[a.category] = { name: I18n.t(a.category), id: a.category, rows: [] };
                order.push(by[a.category]);
            }
            by[a.category].rows.push(a);
        }
        root.categories = order;
    }

    function parseOverrides(text: string): void {
        const o = {};
        const re = /\["((?:\\.|[^"\\])*)"\]\s*=\s*"((?:\\.|[^"\\])*)"/g;
        let m;
        while ((m = re.exec(text)) !== null) {
            try { o[JSON.parse('"' + m[1] + '"')] = JSON.parse('"' + m[2] + '"'); } catch (e) {}
        }
        root.overrides = o;
    }
    function luaString(s: string): string {
        return '"' + s.replace(/\\/g, "\\\\").replace(/"/g, '\\"') + '"';
    }
    function reloadActions(): void {
        readActions.run(["sh", "-c", 'cat "$1" 2>/dev/null; echo; echo "---"; cat "$2" 2>/dev/null', "sh",
                         root.actionsPath, root.overridesPath]);
    }
    function applyReload(): void {
        // Laisse le FileView écrire qs-keybinds.lua avant de recharger Hyprland
        reloadCmd.run(["sh", "-c", "sleep 0.25; hyprctl reload >/dev/null"]);
    }
    function writeOverrides(): void {
        const lines = ["-- Généré par Quickshell (Réglages → Raccourcis). Ne pas modifier à la main.", "return {"];
        const ids = Object.keys(root.overrides).sort();
        for (const id of ids) {
            lines.push("    [" + root.luaString(id) + "] = " + root.luaString(root.overrides[id]) + ",");
        }
        lines.push("}");
        overridesFile.setText(lines.join("\n") + "\n");
    }

    // Permet au sous-map Hyprland d'annuler la capture avec Échap
    IpcHandler {
        target: "shortcuts"
        function cancel(): void { if (root.capturing) root.endCapture(); }
    }

    Component.onCompleted: reloadActions()
    Component.onDestruction: {
        if (root.capturing) submapCmd.run(["hyprctl", "dispatch", 'hl.dsp.submap("reset")']);
    }

    Cmd {
        id: readActions
        onDone: out => {
            const parts = out.split("\n---\n");
            root.parseActions(parts[0] ?? "");
            root.parseOverrides(parts[1] ?? "");
        }
    }
    Cmd {
        id: reloadCmd
        onDone: refreshTimer.restart()
    }
    Cmd {
        id: submapCmd
    }
    Timer {
        id: refreshTimer
        interval: 500
        onTriggered: root.reloadActions()
    }
    FileView {
        id: overridesFile
        path: root.overridesPath
        blockLoading: false
        printErrors: false
    }

    // ---- Capture d'une combinaison ----------------------------------------
    function startCapture(action): void {
        root.capturing = action;
        root.captureError = "";
        submapCmd.run(["hyprctl", "dispatch", 'hl.dsp.submap("qs-capture")']);
        Qt.callLater(() => root.forceActiveFocus());
    }
    function endCapture(): void {
        root.capturing = null;
        root.captureError = "";
        submapCmd.run(["hyprctl", "dispatch", 'hl.dsp.submap("reset")']);
    }
    function assign(combo: string): void {
        const a = root.capturing;
        if (!a) return;
        const o = {};
        for (const k in root.overrides) o[k] = root.overrides[k];
        if (combo === a.default) delete o[a.id];
        else o[a.id] = combo;
        root.overrides = o;
        root.endCapture();
        root.writeOverrides();
        root.applyReload();
    }
    function clearBinding(): void {
        const a = root.capturing;
        if (!a) return;
        const o = {};
        for (const k in root.overrides) o[k] = root.overrides[k];
        o[a.id] = "";
        root.overrides = o;
        root.endCapture();
        root.writeOverrides();
        root.applyReload();
    }
    function resetAll(): void {
        root.overrides = ({});
        root.writeOverrides();
        root.applyReload();
    }

    function symbolKey(text: string): string {
        if (!text || text.length === 0) return "";
        const map = {
            "&": "ampersand", "é": "eacute", "É": "Eacute", "\"": "quotedbl", "'": "apostrophe",
            "(": "parenleft", ")": "parenright", "§": "section", "è": "egrave", "È": "Egrave",
            "!": "exclam", "ç": "ccedilla", "Ç": "Ccedilla", "à": "agrave", "À": "Agrave",
            "-": "minus", "_": "underscore", "=": "equal", "+": "plus", "/": "slash",
            "\\": "backslash", ".": "period", ",": "comma", ";": "semicolon", ":": "colon",
            "?": "question", "*": "asterisk", "$": "dollar", "%": "percent", "^": "asciicircum",
            "£": "sterling", "µ": "mu", "²": "twosuperior", "~": "asciitilde", "<": "less",
            ">": "greater", "{": "braceleft", "}": "braceright", "[": "bracketleft",
            "]": "bracketright", "|": "bar", "@": "at", "#": "numbersign"
        };
        if (map[text]) return map[text];
        if (text.length === 1 && /[a-zA-Z0-9]/.test(text)) return text.toUpperCase();
        return "";
    }
    function comboOf(event): string {
        const k = event.key;
        // Touches modificatrices seules : on attend la touche principale
        if (k === Qt.Key_Shift || k === Qt.Key_Control || k === Qt.Key_Alt || k === Qt.Key_Meta
            || k === Qt.Key_AltGr)
            return "";
        const special = {};
        special[Qt.Key_Return] = "RETURN";
        special[Qt.Key_Enter] = "RETURN";
        special[Qt.Key_Tab] = "Tab";
        special[Qt.Key_Backspace] = "BackSpace";
        special[Qt.Key_Delete] = "Delete";
        special[Qt.Key_Space] = "space";
        special[Qt.Key_Print] = "PRINT";
        special[Qt.Key_Left] = "left";
        special[Qt.Key_Right] = "right";
        special[Qt.Key_Up] = "up";
        special[Qt.Key_Down] = "down";
        special[Qt.Key_Home] = "Home";
        special[Qt.Key_End] = "End";
        special[Qt.Key_PageUp] = "Prior";
        special[Qt.Key_PageDown] = "Next";
        special[Qt.Key_Insert] = "Insert";
        special[Qt.Key_Pause] = "Pause";
        special[Qt.Key_AudioPlay] = "XF86AudioPlay";
        special[Qt.Key_AudioPause] = "XF86AudioPause";
        special[Qt.Key_AudioNext] = "XF86AudioNext";
        special[Qt.Key_AudioPrevious] = "XF86AudioPrev";
        special[Qt.Key_VolumeUp] = "XF86AudioRaiseVolume";
        special[Qt.Key_VolumeDown] = "XF86AudioLowerVolume";
        special[Qt.Key_VolumeMute] = "XF86AudioMute";
        special[Qt.Key_BrightnessUp] = "XF86MonBrightnessUp";
        special[Qt.Key_BrightnessDown] = "XF86MonBrightnessDown";
        for (let i = 1; i <= 35; i++) {
            if (Qt["Key_F" + i] !== undefined) special[Qt["Key_F" + i]] = "F" + i;
        }

        let key = special[k] ?? Layouts.placeOf(event.nativeScanCode);
        if (!key && k >= Qt.Key_A && k <= Qt.Key_Z) key = String.fromCharCode(k).toUpperCase();
        if (!key && k >= Qt.Key_0 && k <= Qt.Key_9) key = root.symbolKey(event.text) || String.fromCharCode(k);
        if (!key) key = root.symbolKey(event.text || "");
        if (!key) return "";

        const mods = [];
        if (event.modifiers & Qt.MetaModifier) mods.push("SUPER");
        if (event.modifiers & Qt.ControlModifier) mods.push("CTRL");
        if (event.modifiers & Qt.AltModifier) mods.push("ALT");
        if (event.modifiers & Qt.ShiftModifier) mods.push("SHIFT");
        if (mods.length === 0) return key;
        return mods.join(" + ") + " + " + key;
    }
    function onCaptureKey(event): void {
        if (!root.capturing) return;
        event.accepted = true;
        if (event.key === Qt.Key_Escape) { root.endCapture(); return; }
        const combo = root.comboOf(event);
        if (combo === "") return;
        const conflict = root.actions.find(a => a.id !== root.capturing.id && a.key !== ""
            && a.key.toUpperCase() === combo.toUpperCase());
        if (conflict) {
            root.captureError = I18n.t("USED_ALREADY_BY_X", [root.labelOf(conflict)]);
            return;
        }
        root.assign(combo);
    }


    // ---- En-tête -----------------------------------------------------------
    Flow {
        width: root.w
        spacing: 8
        CcButton {
            icon: "󰌌"
            text: I18n.t("SHOW_HELP_WINDOW")
            onClicked: { ShellState.controlOpen = false; ShellState.toggleHelp(); }
        }
        CcButton {
            icon: "󰈮"
            text: I18n.t("EDIT_HYPRLAND_LUA")
            onClicked: Quickshell.execDetached(["kitty", "-e", Quickshell.env("HOME") + "/.local/bin/qs-edit", Quickshell.env("HOME") + "/.config/hypr/hyprland.lua"])
        }
        CcButton {
            icon: "󰑓"
            text: I18n.t("SHORTCUTS_RESET")
            onClicked: root.resetAll()
        }
    }

    // Bandeau de capture
    CcCard {
        width: root.w
        visible: root.capturing !== null
        CcRow {
            icon: root.captureError !== "" ? "󰅖" : "󰌌"
            label: root.capturing
                ? I18n.t("SHORTCUT_PRESS_FOR_X", [root.labelOf(root.capturing)])
                : ""
            hint: root.captureError !== "" ? root.captureError
                : I18n.t("SHORTCUT_CAPTURE_HINT")
            separator: false
            Row {
                spacing: 8
                CcButton {
                    text: I18n.t("DISABLE")
                    onClicked: root.clearBinding()
                }
                CcButton {
                    text: I18n.t("CANCEL")
                    onClicked: root.endCapture()
                }
            }
        }
    }

    // ---- Actions par catégorie --------------------------------------------
    Repeater {
        model: root.categories
        CcCard {
            id: cat
            required property var modelData
            width: root.w
            title: modelData.name
            Repeater {
                model: modelData.rows
                CcRow {
                    id: actRow
                    required property var modelData
                    required property int index
                    readonly property bool overridden: root.overrides[modelData.id] !== undefined
                    label: root.labelOf(modelData)
                    hint: overridden
                        ? I18n.t("DEFAULT_X", [root.prettyKey(modelData.default)])
                        : ""
                    separator: index < cat.modelData.rows.length - 1
                    MouseArea {
                        id: keyChip
                        width: chipText.implicitWidth + 24
                        height: 30
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.startCapture(actRow.modelData)
                        Rectangle {
                            anchors.fill: parent
                            radius: 8
                            color: root.capturing?.id === actRow.modelData.id ? Theme.accentSoft
                                 : keyChip.containsMouse ? Theme.surfaceHi : Theme.surface
                            border.width: 1
                            border.color: root.capturing?.id === actRow.modelData.id ? Theme.accentLine : Theme.border
                        }
                        Text {
                            id: chipText
                            anchors.centerIn: parent
                            text: root.prettyKey(actRow.modelData.key)
                            color: actRow.modelData.key === "" ? Theme.fgDim : Theme.fg
                            font.family: Theme.font
                            font.pixelSize: Theme.fontSize - 2
                        }
                    }
                }
            }
        }
    }

    CcCard {
        width: root.w
        visible: root.actions.length === 0
        CcRow {
            icon: "󰅖"
            label: I18n.t("NO_SHORTCUT_LOADED")
            hint: I18n.t("SHORTCUTS_RELOAD_HINT")
            separator: false
        }
    }
}
