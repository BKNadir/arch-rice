pragma Singleton
import QtQuick
import Quickshell

// État global partagé entre les composants (ouvert / fermé).
Singleton {
    property bool launcherOpen: false
    property string launcherMode: "apps"   // "apps" | "clip"
    property bool powerOpen: false
    property string panel: ""              // "" | "wifi" | "bluetooth" | "audio" | "system" | "settings"
    property bool locked: false
    property bool dnd: false               // ne pas déranger : masque les notifications non critiques

    function closeAll(): void {
        launcherOpen = false;
        powerOpen = false;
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
