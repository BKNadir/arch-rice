import QtQuick
import Quickshell.Io

// Lance une commande et rend sa sortie : cmd.run(["ls", "-l"]) → signal done(out, code).
// `text` garde la dernière sortie (pour des liaisons simples), `busy` pendant l'exécution.
Process {
    id: proc
    property string text: ""
    property string err: ""
    property bool busy: running
    signal done(string out, int code)

    function run(args: var): void {
        if (running) running = false;
        command = args;
        running = true;
    }
    stdout: StdioCollector { id: out }
    stderr: StdioCollector { id: errc }
    onExited: (code, status) => {
        proc.text = out.text;
        proc.err = errc.text;
        proc.done(out.text, code);
    }
}
