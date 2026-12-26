import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

// The file manager's windows: one per screen, opened on the one in use. They share the clipboard,
// and files can be dragged from one to the other.
//   Super + E   |   qs ipc call files toggle | open | openPath <path/uri> | openArchive <path/uri> | close | split
Scope {
    id: root

    // Windows already made: a closed one keeps its tabs for the next time.
    property var pool: [0]
    function here(): var {
        const name = Hyprland.focusedMonitor?.name ?? "";
        return windows.instances.find(w => w.open && w.screen?.name === name) ?? null;
    }
    function add(): var {
        ShellState.closeAll();
        if (!windows.instances.some(w => !w.open)) pool = pool.concat([pool.length]);
        const w = windows.instances.find(w => !w.open);
        w.open = true;
        return w;
    }

    Variants {
        id: windows
        model: root.pool
        FilesWindow { required property int modelData }
    }

    IpcHandler {
        target: "files"
        function toggle(): void {
            const w = root.here();
            if (w) w.close();
            else root.add();
        }
        function open(): void { if (!root.here()) root.add(); }
        function openPhone(): void {
            const w = root.here() ?? root.add();
            w.openPhone(w.activePane, "");
        }
        function openPath(path: string): void {
            const w = root.here() ?? root.add();
            if (path !== "") Qt.callLater(() => w.openPath(path));
        }
        // Default application of the archives
        function openArchive(path: string): void {
            const w = root.here() ?? root.add();
            if (path !== "") Qt.callLater(() => w.openArchive(path));
        }
        function close(): void { (root.here() ?? windows.instances.find(w => w.open))?.close(); }
        function split(): void { root.here()?.toggleSplit(); }
    }
}
