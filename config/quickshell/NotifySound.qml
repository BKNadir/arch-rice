pragma Singleton
import QtQuick
import Quickshell

// Sons de notification fournis avec simple-arch (originaux et libres) et son personnalisé.
// Settings.notifySoundFile contient l'identifiant d'un son inclus ou le chemin absolu d'un fichier.
Singleton {
    id: root

    readonly property string dir: Quickshell.shellPath("sounds")
    readonly property var builtins: [
        { id: "chime",   label: "SOUND_CHIME" },
        { id: "bell",    label: "SOUND_BELL" },
        { id: "pop",     label: "SOUND_POP" },
        { id: "marimba", label: "SOUND_MARIMBA" },
        { id: "soft",    label: "SOUND_SOFT" },
        { id: "bright",  label: "SOUND_BRIGHT" }
    ]

    function isCustom(v: string): bool { return (v ?? "").startsWith("/"); }
    function fileOf(v: string): string {
        if (isCustom(v)) return v;
        const b = builtins.find(x => x.id === v);
        return dir + "/" + (b ? b.id : "chime") + ".oga";
    }
    function labelOf(v: string): string {
        if (isCustom(v)) return v.split("/").pop();
        const b = builtins.find(x => x.id === v) ?? builtins[0];
        return I18n.t(b.label);
    }
    function play(): void {
        Quickshell.execDetached(["pw-play", fileOf(Settings.data.notifySoundFile)]);
    }
    function playFile(p: string): void {
        Quickshell.execDetached(["pw-play", p]);
    }
}
