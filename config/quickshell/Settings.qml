pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Réglages de l'interface, modifiables depuis le panneau « Réglages » (qs ipc call panel toggle settings).
// Enregistrés dans ~/.config/quickshell/settings.json ; la partie Hyprland est exportée dans
// ~/.config/hypr/qs-settings.lua, lu par hyprland.lua, puis Hyprland est rechargé.
Singleton {
    id: root

    // Palettes d'accent : [couleur principale, couleur secondaire du dégradé]
    readonly property var accents: ({
        "bleu":   ["#8ab4ff", "#c4a7ff"],
        "violet": ["#c4a7ff", "#f5a8e0"],
        "rose":   ["#ff9ec7", "#ffb38a"],
        "vert":   ["#8fe3b0", "#7fd6e8"],
        "orange": ["#ffb86b", "#ff8f8f"],
        "cyan":   ["#7fdcf0", "#8ab4ff"]
    })
    readonly property var accentNames: ["bleu", "violet", "rose", "vert", "orange", "cyan"]

    readonly property alias data: adapter

    FileView {
        id: file
        path: Quickshell.shellPath("settings.json")
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onAdapterUpdated: { writeAdapter(); hyprExport.restart(); }
        onLoadFailed: writeAdapter()

        JsonAdapter {
            id: adapter

            // Apparence
            property string accent: "bleu"
            property real transparency: 0.58     // opacité des surfaces en verre (0.3 – 0.95)
            property int radius: 22              // arrondis des cartes
            property real textScale: 1.0         // 0.85 – 1.25

            // Effets
            property string animations: "liquide"  // liquide | rapide | aucune
            property bool glassBlur: true          // flou « verre » (réfraction) de Hyprland
            property bool wobble: false            // fenêtres élastiques

            // Fenêtres
            property int gaps: 8

            // Barre
            property bool showMedia: true
            property bool clockSeconds: false
            property bool batteryPercent: true

            // Écran OLED
            property bool oled: false              // noir pur, sans transparence
            property bool pixelShift: true         // décale légèrement la barre (anti-marquage)
            property bool blackWallpaper: false    // fond d'écran noir
            property bool dimInactive: false       // assombrit les fenêtres inactives

            // Tablette (portable convertible)
            property string tabletMode: "auto"     // auto (écran replié) | tablette | pc
            property string autoRotate: "tablette" // tablette | toujours | jamais
            property bool tabletUi: true           // interface agrandie pour le tactile en mode tablette
            property bool tabletDisableInputs: true // clavier et pavé tactile coupés quand l'écran est replié
            property bool oskAuto: true            // clavier tactile automatique (lanceur, mots de passe)
            property string rotationCalib: ""      // positions étalonnées (JSON [{x, y, t}]), vide = défaut
            property bool calibrationAsked: false  // assistant déjà proposé automatiquement
        }
    }

    // ---- Export vers Hyprland (regroupé pour éviter un rechargement à chaque mouvement de curseur)
    Timer {
        id: hyprExport
        interval: 450
        onTriggered: {
            const a = root.accents[adapter.accent] ?? root.accents["bleu"];
            const lua = "-- Généré par Quickshell (panneau Réglages). Ne pas modifier à la main.\n"
                + "return {\n"
                + "    accent = \"" + a[0].slice(1) + "\",\n"
                + "    accent2 = \"" + a[1].slice(1) + "\",\n"
                + "    glass = " + (adapter.glassBlur && !adapter.oled) + ",\n"
                + "    wobble = " + adapter.wobble + ",\n"
                + "    gaps = " + adapter.gaps + ",\n"
                + "    rounding = " + Math.max(0, adapter.radius - 8) + ",\n"
                + "    animations = \"" + adapter.animations + "\",\n"
                + "    oled = " + adapter.oled + ",\n"
                + "    dim_inactive = " + adapter.dimInactive + ",\n"
                + "}\n";
            hyprFile.setText(lua);
            reloadHypr.running = true;
        }
    }

    FileView {
        id: hyprFile
        path: Quickshell.env("HOME") + "/.config/hypr/qs-settings.lua"
        printErrors: false
        blockLoading: false
    }

    Process {
        id: reloadHypr
        command: ["sh", "-c", "sleep 0.2; hyprctl reload >/dev/null"]
    }

    // qs ipc call settings set oled true   |   qs ipc call settings toggle oled
    IpcHandler {
        target: "settings"
        // Ouvre les réglages sur une catégorie : apparence | animations | fenetres | barre | oled
        function open(tab: string): void {
            if (tab !== "") ShellState.settingsTab = tab;
            if (ShellState.panel !== "settings") ShellState.togglePanel("settings");
        }
        function set(key: string, value: string): void {
            if (!(key in adapter)) return;
            let v = value;
            try { v = JSON.parse(value); } catch (e) {}
            adapter[key] = v;
        }
        function toggle(key: string): void {
            if (key in adapter && typeof adapter[key] === "boolean") adapter[key] = !adapter[key];
        }
        function get(key: string): string { return JSON.stringify(adapter[key]); }
    }

    function reset(): void {
        adapter.accent = "bleu";
        adapter.transparency = 0.58;
        adapter.radius = 22;
        adapter.textScale = 1.0;
        adapter.animations = "liquide";
        adapter.glassBlur = true;
        adapter.wobble = false;
        adapter.gaps = 8;
        adapter.showMedia = true;
        adapter.clockSeconds = false;
        adapter.batteryPercent = true;
        adapter.oled = false;
        adapter.pixelShift = true;
        adapter.blackWallpaper = false;
        adapter.dimInactive = false;
        adapter.tabletMode = "auto";
        adapter.autoRotate = "tablette";
        adapter.tabletUi = true;
        adapter.tabletDisableInputs = true;
        adapter.oskAuto = true;
        // rotationCalib est conservé : l'étalonnage dépend du matériel, pas des goûts
    }
}
