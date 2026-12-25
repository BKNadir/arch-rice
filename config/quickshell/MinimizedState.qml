pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

// Windows minimized to the hidden "special:minimized" workspace (Super + X).
// Shown in the left bar island; clicking one restores it to the current workspace.
Singleton {
    id: root

    readonly property string workspaceName: "special:minimized"
    readonly property var windows: Hyprland.toplevels.values
        .filter(t => t.workspace?.name === root.workspaceName)

    function restore(t): void {
        if (!t) return;
        const ws = Hyprland.focusedWorkspace;
        const target = (ws && ws.id > 0) ? String(ws.id) : "1";
        const addr = String(t.address).startsWith("0x") ? String(t.address) : "0x" + t.address;
        Hyprland.dispatch(`hl.dsp.window.move({ workspace = "${target}", window = "address:${addr}", follow = true })`);
    }

    function minimizeActive(): void {
        const t = Hyprland.activeToplevel;
        if (!t) return;
        const ws = t.workspace;
        if (ws && ws.name === root.workspaceName) return;
        const addr = String(t.address).startsWith("0x") ? String(t.address) : "0x" + t.address;
        Hyprland.dispatch(`hl.dsp.window.move({ workspace = "${root.workspaceName}", window = "address:${addr}", follow = false })`);
    }

    IpcHandler {
        target: "window"
        function minimize(): void { root.minimizeActive(); }
        function restore(): void { if (root.windows.length > 0) root.restore(root.windows[0]); }
    }

    // lastIpcObject stays empty for the windows opened after the interface; the window itself always tells its application.
    function classOf(t): string {
        return String(t?.wayland?.appId || t?.lastIpcObject?.class || "");
    }

    function iconFor(t): string {
        const cls = classOf(t);
        if (cls === "") return "";
        const entry = DesktopEntries.heuristicLookup(cls);
        const icon = entry?.icon || cls;
        return Quickshell.iconPath(icon, "application-x-executable");
    }
}
