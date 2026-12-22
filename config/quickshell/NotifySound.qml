pragma Singleton
import QtQuick
import Quickshell

// Sons de notification fournis avec arch-rice (originaux et libres) et son personnalisé.
// Settings.notifySoundFile contient l'identifiant d'un son inclus ou le chemin absolu d'un fichier.
Singleton {
    id: root

    readonly property string dir: Quickshell.shellPath("sounds")
    readonly property var builtins: [
        { id: "chime",   label: "Carillon" },
        { id: "bell",    label: "Cloche" },
        { id: "pop",     label: "Pop" },
        { id: "marimba", label: "Marimba" },
        { id: "soft",    label: "Doux" },
        { id: "bright",  label: "Éclat" }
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
