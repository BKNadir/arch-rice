pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Fond d'écran courant, mémorisé dans ~/.local/state/quickshell/.../wallpaper.txt
//   qs ipc call wallpaper toggle | open | close
//   qs ipc call wallpaper next | prev | random
//   qs ipc call wallpaper set /chemin/image.jpg
Singleton {
    id: root

    property string path: ""
    property var files: []
    property string pendingAction: ""
    property string dir: ""          // "wallpaper" in the pictures folder, given by the script
    property bool scanWanted: false
    readonly property string thumbDir: (Quickshell.env("XDG_CACHE_HOME") || (Quickshell.env("HOME") + "/.cache"))
        + "/simple-arch/wallpaper-thumbs"
    readonly property string thumbScript: Quickshell.env("HOME") + "/.local/bin/wallpaper-thumbs"

    function thumb(p: string): string {
        return root.thumbDir + "/" + p.split("/").pop() + ".jpg";
    }

    function set(p: string): void {
        if (p === "") return;
        root.path = p;
        store.setText(p);
        GreeterSync.schedule();
    }

    function scan(): void {
        if (root.dir === "") { root.scanWanted = true; return; }
        if (!finder.running) finder.running = true;
        if (!thumbs.running) thumbs.running = true;
    }

    function runAction(action: string): void {
        if (action === "random") pickRandom();
        // Never chosen yet: the one of the theme's own color
        else if (action === "first") {
            const own = root.files.find(f => f.endsWith("/simple-arch-blue.jpg"));
            if (own) root.set(own); else pickRandom();
        }
        else if (action === "next") step(1);
        else if (action === "prev") step(-1);
    }

    function request(action: string): void {
        if (root.files.length > 0) {
            root.runAction(action);
        } else {
            root.pendingAction = action;
            root.scan();
        }
    }

    function random(): void { request("random"); }
    function next(): void { request("next"); }
    function prev(): void { request("prev"); }

    function pickRandom(): void {
        const pool = root.files.filter(f => f !== root.path);
        if (pool.length > 0) {
            root.set(pool[Math.floor(Math.random() * pool.length)]);
        } else if (root.files.length > 0) {
            root.set(root.files[0]);
        }
    }

    function step(delta: int): void {
        const n = root.files.length;
        if (n === 0) return;
        const i = root.files.indexOf(root.path);
        const j = i < 0 ? (delta > 0 ? 0 : n - 1) : (i + delta + n) % n;
        root.set(root.files[j]);
    }

    FileView {
        id: store
        path: Quickshell.statePath("wallpaper.txt")
        printErrors: false
        onLoaded: {
            root.path = text().trim();
            GreeterSync.schedule();
            root.scan();
        }
        onLoadFailed: {
            root.pendingAction = "first";
            root.scan();
        }
    }

    Process {
        running: true
        command: [root.thumbScript, "--dir"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.dir = text.trim() || Quickshell.env("HOME") + "/Pictures/wallpaper";
                if (root.scanWanted) root.scan();
            }
        }
    }

    // Cache de vignettes JPEG pour un affichage instantané du sélecteur
    Process {
        id: thumbs
        command: [root.thumbScript, root.dir, root.thumbDir]
    }

    Process {
        id: finder
        command: ["find", root.dir, "-maxdepth", "2", "-type", "f",
                  "(", "-iname", "*.jpg", "-o", "-iname", "*.jpeg",
                  "-o", "-iname", "*.png", "-o", "-iname", "*.webp", ")"]
        stdout: StdioCollector {
            onStreamFinished: {
                const next = text.split("\n").filter(s => s.length > 0).sort();
                const same = next.length === root.files.length
                    && next.every((f, i) => f === root.files[i]);
                if (!same) root.files = next;
                const action = root.pendingAction;
                root.pendingAction = "";
                if (action !== "") root.runAction(action);
            }
        }
    }

    IpcHandler {
        target: "wallpaper"
        function toggle(): void { ShellState.toggleWallpaperPicker(); }
        function open(): void { ShellState.wallpaperPickerOpen = true; }
        function close(): void { ShellState.wallpaperPickerOpen = false; }
        function next(): void { root.next(); }
        function prev(): void { root.prev(); }
        function random(): void { root.random(); }
        function set(path: string): void { root.set(path); }
    }
}
