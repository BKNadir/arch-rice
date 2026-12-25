pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// État global partagé entre les composants (ouvert / fermé).
Singleton {
    property bool launcherOpen: false
    property string launcherMode: "apps"   // "apps" | "clip"
    property bool powerOpen: false
    property bool helpOpen: false          // fenêtre d'aide des raccourcis
    property bool wallpaperPickerOpen: false // sélecteur animé de fond d'écran
    // Shared by the file manager's windows
    property var fileClip: []
    property string fileClipMode: ""       // "" | "copy" | "cut"
    property int filesVersion: 0           // goes up when one of them changed files
    property bool oskOpen: false           // clavier tactile (mode tablette)
    // Coffee in the bar: no lock or suspend from inactivity, and the screen rests on its own (Idle.qml). Starts off with
    // every session, and lasts until its end: kept in a file, or a reload of the interface would silently turn it off.
    //   qs ipc call awake on | off | toggle | status
    property bool stayAwake: false
    onStayAwakeChanged: if ((awakeFile.text() === "1") !== stayAwake) awakeFile.setText(stayAwake ? "1" : "0")
    Component.onCompleted: stayAwake = awakeFile.text() === "1"
    FileView {
        id: awakeFile
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/simple-arch-awake"
        blockLoading: true
        printErrors: false
    }
    IpcHandler {
        target: "awake"
        function on(): void { stayAwake = true; }
        function off(): void { stayAwake = false; }
        function toggle(): void { stayAwake = !stayAwake; }
        function status(): string { return stayAwake ? "on" : "off"; }
    }
    property double wokeAt: 0              // when the screens were last lit again (Idle.qml, PluggedScreen.qml)
    property bool calibrationOpen: false   // assistant d'étalonnage de la rotation
    property var oskWindow: null           // fenêtre du clavier, pour les focus grabs des menus
    property real oskDrag: 0               // 0..1 : clavier tiré par la barre du bas (suit le doigt)
    property bool oskDragging: false
    property string settingsTab: "apparence"  // catégorie affichée dans les réglages
    property string panel: ""              // "" | "wifi" | "bluetooth" | "audio" | "system" | "settings" | "media"
    // Largeur actuelle des îlots de la barre : sert à faire grandir les menus depuis l'îlot cliqué.
    property real barLeftWidth: 0
    property real barCenterWidth: 0
    property real barRightWidth: 0
    // Îlot masqué pendant qu'il se déploie en menu/lanceur (la carte prend sa place).
    property bool leftIslandHidden: false
    property bool centerIslandHidden: false
    // Instantanés du contenu des îlots : l'ancien contenu glisse dans la carte pendant le dépliage.
    property var leftIslandShot: null
    property real leftIslandShotW: 0
    property real leftIslandShotH: 0
    property var centerIslandShot: null
    property real centerIslandShotW: 0
    property real centerIslandShotH: 0
    // Kept outside the interface: when it reloads (an update) or starts again (a crash), the screen stays locked.
    // Read before the first picture; the name of the session tells an old file from this one.
    property bool locked: kept.text().trim() === session
    readonly property string session: Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") || "session"
    onLockedChanged: kept.setText(locked ? session : "")
    FileView {
        id: kept
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/qs-locked"
        blockLoading: true
        blockWrites: true
        printErrors: false
    }
    // Centre de contrôle : ouvert, page affichée
    property bool controlOpen: false
    property string controlPage: "reseau"
    function openControl(page: string): void {
        if (page) controlPage = page === "oled" ? "ecran" : page;      // its options are with each screen
        panel = "";
        launcherOpen = false;
        controlOpen = true;
    }
    // Liste de choix avec recherche (centre de contrôle) : { title, items: [{ value, label, hint }], current, onPick }
    property var pick: null
    function askPick(title: string, items: var, current: var, onPick: var): void {
        pick = { title: title, items: items, current: current, onPick: onPick };
    }

    // Quick file picker: { title, button, onPick(paths) }
    property var filePick: null
    function askFiles(title: string, button: string, onPick: var): void {
        closeAll();
        filePick = { title: title, button: button, onPick: onPick };
    }

    // Petite fenêtre de confirmation dans les menus : { title, text, button, action }
    property var confirm: null
    function askConfirm(title: string, text: string, button: string, action: var, onCancel: var): void {
        confirm = { title: title, text: text, button: button, action: action, cancel: onCancel ?? null };
    }
    property bool dnd: false               // ne pas déranger : masque les notifications non critiques

    function closeAll(): void {
        launcherOpen = false;
        powerOpen = false;
        helpOpen = false;
        wallpaperPickerOpen = false;
        filePick = null;
        panel = "";
    }


    function toggleLauncher(mode: string): void {
        const reopen = !(launcherOpen && launcherMode === mode);
        closeAll();
        if (reopen) {
            launcherMode = mode;
            launcherOpen = true;
        }
    }

    function togglePower(): void {
        const reopen = !powerOpen;
        closeAll();
        powerOpen = reopen;
    }

    function toggleHelp(): void {
        const reopen = !helpOpen;
        closeAll();
        helpOpen = reopen;
    }

    function toggleWallpaperPicker(): void {
        const reopen = !wallpaperPickerOpen;
        closeAll();
        wallpaperPickerOpen = reopen;
    }

    function togglePanel(name: string): void {
        const reopen = panel !== name;
        closeAll();
        if (reopen) panel = name;
    }

    function lock(): void {
        closeAll();
        locked = true;
    }

    // État de verrouillage lisible par les scripts (qs ipc call lockstate status)
    IpcHandler {
        target: "lockstate"
        function status(): string { return locked ? "locked" : "unlocked"; }
    }
}
