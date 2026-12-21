pragma Singleton
import QtQuick
import Quickshell

// État global partagé entre les composants (ouvert / fermé).
Singleton {
    property bool launcherOpen: false
    property string launcherMode: "apps"   // "apps" | "clip"
    property bool powerOpen: false
    property bool helpOpen: false          // fenêtre d'aide des raccourcis
    property bool oskOpen: false           // clavier tactile (mode tablette)
    property bool calibrationOpen: false   // assistant d'étalonnage de la rotation
    property var oskWindow: null           // fenêtre du clavier, pour les focus grabs des menus
    property real oskDrag: 0               // 0..1 : clavier tiré par la barre du bas (suit le doigt)
    property bool oskDragging: false
    property string settingsTab: "apparence"  // catégorie affichée dans les réglages
    property string panel: ""              // "" | "wifi" | "bluetooth" | "audio" | "system" | "settings" | "media"
    property bool locked: false
    // Petite fenêtre de confirmation dans les menus : { title, text, button, action }
    property var confirm: null
    function askConfirm(title: string, text: string, button: string, action: var): void {
        confirm = { title: title, text: text, button: button, action: action };
    }
    property bool dnd: false               // ne pas déranger : masque les notifications non critiques

    function closeAll(): void {
        launcherOpen = false;
        powerOpen = false;
        helpOpen = false;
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

    function togglePanel(name: string): void {
        const reopen = panel !== name;
        closeAll();
        if (reopen) panel = name;
    }

    function lock(): void {
        closeAll();
        locked = true;
    }
}
