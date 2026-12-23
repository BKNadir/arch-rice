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
        onAdapterUpdated: {
            writeAdapter();
            hyprExport.restart();
            GreeterSync.schedule();
            if (lastAppThemeMode === "") lastAppThemeMode = adapter.appThemeMode;
            else if (lastAppThemeMode !== adapter.appThemeMode) {
                lastAppThemeMode = adapter.appThemeMode;
                refreshPhonelink.running = true;
            }
        }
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
            property bool tabletKeepLayout: true   // rotation : côte à côte → l'un au-dessus de l'autre
            property bool oskAuto: true            // clavier tactile automatique (lanceur, mots de passe)
            property string oskLayout: "auto"      // clavier tactile : auto | be | azerty | qwerty | qwertz | ru | uk | el | he | ar
            property string rotationCalib: ""      // positions étalonnées (JSON [{x, y, t}]), vide = défaut
            property bool calibrationAsked: false  // assistant déjà proposé automatiquement

            // Langue et horloge
            property string language: "auto"      // auto (langue du système) | fr | en | …
            property bool clock24h: true

            // Batterie : limite de charge (60 à 100 %, par pas de 10)
            property int batteryChargeLimit: 100

            // Inactivité (minutes, 0 = jamais)
            property int idleLock: 10
            property int idleScreenOff: 11
            property int idleSuspend: 30
            property bool lockOnSuspend: true

            // Clavier
            property string kbLayout: "be"
            property string kbVariant: ""
            property int repeatRate: 25            // répétitions par seconde
            property int repeatDelay: 600          // ms avant répétition
            property bool numlock: true

            // Pavé tactile et souris
            property bool touchpadTap: true
            property bool naturalScroll: false
            property bool touchpadDwt: true        // désactivé pendant la frappe
            property real touchpadSpeed: 0         // -1 … 1
            property real mouseSpeed: 0            // -1 … 1
            property string mouseAccel: "adaptive" // adaptive | flat
            property bool mouseNatural: false

            // Écran interne
            property string displayMode: "1920x1080"
            property real displayScale: 1
            property bool nightLight: false
            property int nightTemp: 4000           // kelvins

            // Notifications
            property bool notifySound: false
            property string notifySoundFile: "chime"   // id d'un son inclus ou chemin absolu personnalisé

            // Zone de notification : ordre et icônes cachées (listes JSON d'identifiants)
            property string trayOrder: "[]"
            property string trayHidden: "[]"
            property bool trayDrag: true           // glisser-déposer des icônes dans la barre

            // Accessibilité et thèmes des applications
            property int cursorSize: 24
            property string iconTheme: "Papirus"
            property string cursorTheme: "Bibata-Modern-Ice"
            property bool appsDark: true           // applications GTK / Qt en sombre (compatibilité)
            property string appThemeMode: "auto"   // auto | light | dark | oled (applications / Phone Link)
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
                + "    kb_layout = " + JSON.stringify(adapter.kbLayout) + ",\n"
                + "    kb_variant = " + JSON.stringify(adapter.kbVariant) + ",\n"
                + "    repeat_rate = " + adapter.repeatRate + ",\n"
                + "    repeat_delay = " + adapter.repeatDelay + ",\n"
                + "    numlock = " + adapter.numlock + ",\n"
                + "    tap = " + adapter.touchpadTap + ",\n"
                + "    natural_scroll = " + adapter.naturalScroll + ",\n"
                + "    dwt = " + adapter.touchpadDwt + ",\n"
                + "    touchpad_speed = " + adapter.touchpadSpeed.toFixed(2) + ",\n"
                + "    mouse_speed = " + adapter.mouseSpeed.toFixed(2) + ",\n"
                + "    mouse_accel = " + JSON.stringify(adapter.mouseAccel) + ",\n"
                + "    mouse_natural = " + adapter.mouseNatural + ",\n"
                + "    display_mode = " + JSON.stringify(adapter.displayMode) + ",\n"
                + "    display_scale = " + adapter.displayScale + ",\n"
                + "    cursor_size = " + adapter.cursorSize + ",\n"
                + "    cursor_theme = " + JSON.stringify(adapter.cursorTheme) + ",\n"
                + "}\n";
            hyprFile.setText(lua);
            reloadHypr.running = true;
            applyTheme.running = false;
            const appMode = adapter.appThemeMode;
            const appDark = appMode === "light" ? false
                : (appMode === "dark" || appMode === "oled") ? true
                : (adapter.oled || adapter.appsDark);
            applyTheme.command = [Quickshell.env("HOME") + "/.local/bin/qs-apply-theme", adapter.iconTheme,
                                  adapter.cursorTheme, String(adapter.cursorSize), appDark ? "dark" : "light",
                                  a[0], a[1], String(adapter.transparency),
                                  (adapter.oled || appMode === "oled") ? "1" : "0"];
            applyTheme.running = true;
        }
    }

    FileView {
        id: hyprFile
        path: Quickshell.env("HOME") + "/.config/hypr/qs-settings.lua"
        printErrors: false
        blockLoading: false
    }

    property string lastAppThemeMode: ""
    Process { id: applyTheme }
    Process {
        id: refreshPhonelink
        command: [Quickshell.env("HOME") + "/.local/bin/qs-phonelink", "--refresh-theme"]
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

    Component.onCompleted: GreeterSync.schedule()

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
        adapter.appThemeMode = "auto";
        adapter.pixelShift = true;
        adapter.blackWallpaper = false;
        adapter.dimInactive = false;
        adapter.tabletMode = "auto";
        adapter.autoRotate = "tablette";
        adapter.tabletUi = true;
        adapter.tabletDisableInputs = true;
        adapter.tabletKeepLayout = true;
        adapter.oskAuto = true;
        adapter.clock24h = true;
        adapter.batteryChargeLimit = 100;
        adapter.cursorSize = 24;
        // rotationCalib est conservé : l'étalonnage dépend du matériel, pas des goûts
    }
}
