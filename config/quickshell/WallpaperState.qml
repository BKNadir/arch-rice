pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Fond d'écran courant, mémorisé dans ~/.local/state/quickshell/.../wallpaper.txt
//   qs ipc call wallpaper random
//   qs ipc call wallpaper set /chemin/image.jpg
Singleton {
    id: root

    property string path: ""
    readonly property string dir: Quickshell.env("HOME") + "/wallpaper"

    function set(p: string): void {
        root.path = p;
        store.setText(p);
        GreeterSync.schedule();
    }

    function random(): void {
        finder.running = true;
    }

    FileView {
        id: store
        path: Quickshell.statePath("wallpaper.txt")
        printErrors: false
        onLoaded: { root.path = text().trim(); GreeterSync.schedule(); }
        onLoadFailed: root.random()
    }

    Process {
        id: finder
        command: ["find", root.dir, "-maxdepth", "2", "-type", "f",
                  "(", "-iname", "*.jpg", "-o", "-iname", "*.jpeg",
                  "-o", "-iname", "*.png", "-o", "-iname", "*.webp", ")"]
        stdout: StdioCollector {
            onStreamFinished: {
                const files = text.split("\n").filter(s => s.length > 0 && s !== root.path);
                if (files.length > 0)
                    root.set(files[Math.floor(Math.random() * files.length)]);
            }
        }
    }

    IpcHandler {
        target: "wallpaper"
        function random(): void { root.random(); }
        function set(path: string): void { root.set(path); }
    }
}
