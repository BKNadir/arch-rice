import QtQuick
import Quickshell

// Control center: keyboard shortcuts, read from Hyprland bind descriptions ("Category|Text[|Keys]").
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 900)

    property var categories: []
    readonly property var keyNames: ({
        "RETURN": "Entrée", "Return": "Entrée", "PRINT": "Impr", "Print": "Impr", "SPACE": "Espace", "space": "Espace",
        "Escape": "Échap", "left": "←", "right": "→", "up": "↑", "down": "↓",
        "mouse:272": "Clic gauche", "mouse:273": "Clic droit", "mouse_down": "Molette ↓", "mouse_up": "Molette ↑",
        "ampersand": "&", "eacute": "é", "quotedbl": "\"", "apostrophe": "'", "parenleft": "(", "section": "§",
        "egrave": "è", "exclam": "!", "ccedilla": "ç", "agrave": "à"
    })
    function caps(b: var): string {
        const out = [];
        if (b.modmask & 64) out.push("Super");
        if (b.modmask & 4) out.push("Ctrl");
        if (b.modmask & 8) out.push("Alt");
        if (b.modmask & 1) out.push("Shift");
        const k = b.key;
        out.push(I18n.t(keyNames[k] ?? (k.length === 1 ? k.toUpperCase() : k.replace(/^XF86/, ""))));
        return out.join(" + ");
    }
    Cmd {
        id: binds
        Component.onCompleted: run(["hyprctl", "binds", "-j"])
        onDone: out => {
            let list = [];
            try { list = JSON.parse(out); } catch (e) { return; }
            const order = [], by = {};
            for (const b of list) {
                if (!b.has_description || !b.description) continue;
                const p = b.description.split("|");
                const cat = p.length > 1 ? p[0] : "Divers";
                const text = p.length > 1 ? p[1] : p[0];
                const keys = p.length > 2 ? p[2] : root.caps(b);
                const hy = I18n.parts(b.description);
                if (!by[cat]) { by[cat] = { name: hy.cat, rows: [] }; order.push(by[cat]); }
                const row = by[cat].rows.find(r => r.text === hy.text);
                if (row) row.keys.push(keys); else by[cat].rows.push({ text: hy.text, keys: [keys] });
            }
            root.categories = order;
        }
    }

    Row {
        spacing: 8
        CcButton { icon: "󰌌"; text: I18n.t("Afficher la fenêtre d'aide (Super + H)"); onClicked: { ShellState.controlOpen = false; ShellState.toggleHelp(); } }
        CcButton { icon: "󰈮"; text: I18n.t("Modifier hyprland.lua"); onClicked: Quickshell.execDetached(["kitty", "-e", "nvim", Quickshell.env("HOME") + "/.config/hypr/hyprland.lua"]) }
    }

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
                    required property var modelData
                    required property int index
                    label: I18n.t(modelData.text)
                    separator: index < cat.modelData.rows.length - 1
                    Row {
                        spacing: 6
                        Repeater {
                            model: modelData.keys.slice(0, 2)
                            Rectangle {
                                required property string modelData
                                height: 26
                                width: kt.implicitWidth + 16
                                radius: 7
                                color: Theme.surfaceHi
                                border.width: 1
                                border.color: Theme.border
                                Text { id: kt; anchors.centerIn: parent; text: modelData; color: Theme.fg; font.family: Theme.font; font.pixelSize: Theme.fontSize - 2 }
                            }
                        }
                    }
                }
            }
        }
    }
}
