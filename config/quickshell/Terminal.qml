pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Mini terminal intégré à la fenêtre des réglages (centre de contrôle).
// Remplace les fenêtres kitty lancées en arrière-plan pour les mises à jour et installations :
//   Terminal.run("Mises à jour", "yay -Syu")   → affiche la sortie en direct dans le panneau
//   Terminal.send("y")                       → répond à une invite (yay, sudo, passwd…)
//   Terminal.stop()                          → envoie Ctrl+C
// La commande tourne dans un pseudo-terminal (script) pour que sudo, yay ou passwd
// puissent demander un mot de passe ou une confirmation.
Singleton {
    id: root

    property bool open: false
    property string title: ""
    property string command: ""
    property string raw: ""        // sortie accumulée (limitée)
    property string text: ""       // sortie nettoyée (sans codes ANSI, \r gérés)
    property bool running: false
    property bool finished: false
    property int exitCode: 0

    readonly property int maxRaw: 200000

    function run(title: string, cmd: string): void {
        if (proc.running) { root.open = true; return; }
        root.title = title;
        root.command = cmd;
        root.raw = "";
        root.text = "";
        root.exitCode = 0;
        root.finished = false;
        root.running = true;
        root.open = true;
        proc.command = ["env", "SHELL=/bin/sh", "TERM=xterm-256color",
                        "script", "-qfec", "stty rows 30 cols 100 2>/dev/null; " + cmd, "/dev/null"];
        proc.running = true;
    }
    function send(line: string): void {
        if (proc.running) proc.write(line + "\n");
    }
    function stop(): void {
        if (proc.running) proc.write("\u0003");
    }
    function clear(): void {
        if (proc.running) return;
        root.raw = "";
        root.text = "";
        root.exitCode = 0;
        root.finished = false;
    }
    function close(): void {
        if (!root.running) root.open = false;
    }

    function feed(stdout: string, stderr: string): void {
        const full = (stdout ?? "") + (stderr ?? "");
        const capped = full.length > root.maxRaw ? full.slice(-root.maxRaw) : full;
        if (capped === root.raw) return;
        root.raw = capped;
        root.text = root.clean(capped);
    }
    function clean(s: string): string {
        // OSC, séquences CSI (couleurs, curseur…), jeux de caractères et autres échappements
        s = s.replace(/\u001b\][^\u0007]*(?:\u0007|\u001b\\)/g, "");
        s = s.replace(/\u001b\[[0-9;?]*[ -\/]*[@-~]/g, "");
        s = s.replace(/\u001b[()][0-9A-Za-z]/g, "");
        s = s.replace(/\u001b[@-_]/g, "");
        s = s.replace(/\r\n/g, "\n");
        // Retour chariot seul (barres de progression) : on garde ce qui écrase la ligne
        return s.split("\n").map(l => l.includes("\r") ? l.slice(l.lastIndexOf("\r") + 1) : l).join("\n");
    }

    Process {
        id: proc
        stdinEnabled: true
        onExited: (code, status) => {
            root.running = false;
            root.finished = true;
            root.exitCode = code;
            root.feed(out.text, err.text);
        }
        stdout: StdioCollector {
            id: out
            waitForEnd: false
            onDataChanged: root.feed(out.text, err.text)
        }
        stderr: StdioCollector {
            id: err
            waitForEnd: false
            onDataChanged: root.feed(out.text, err.text)
        }
    }
}
