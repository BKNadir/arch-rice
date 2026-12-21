pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Desktop sessions found on the system (Wayland + X11 .desktop entries).
// QS_GREETER_SESSION selects the default session by its desktop id (e.g. "plasma").
Singleton {
    id: root

    property var list: []
    property int index: 0
    property bool loading: true
    readonly property var current: (index >= 0 && index < list.length) ? list[index] : null

    function select(i: int): void {
        if (i >= 0 && i < list.length) root.index = i;
    }

    function reload(): void {
        proc.running = false;
        proc.running = true;
    }

    Process {
        id: proc
        command: ["python3", Quickshell.shellPath("sessions.py")]
        stdout: StdioCollector { id: out }
        stderr: StdioCollector { id: err }
        onExited: (code, status) => {
            root.loading = false;
            if (code !== 0) {
                console.warn("sessions.py failed: " + err.text.trim());
                return;
            }
            try {
                const parsed = JSON.parse(out.text);
                if (!Array.isArray(parsed)) throw new Error("not a list");
                root.list = parsed;
                const wanted = (Quickshell.env("QS_GREETER_SESSION") || "").toLowerCase();
                let idx = wanted !== "" ? root.list.findIndex(s => s.id.toLowerCase() === wanted) : -1;
                if (idx < 0) {
                    // Preview: preselect the session (desktop) we are currently running in.
                    const current = (Quickshell.env("XDG_CURRENT_DESKTOP") || "").split(":")[0].toLowerCase();
                    if (current !== "") {
                        idx = root.list.findIndex(s => s.id.toLowerCase() === current
                            || (s.desktop_names || "").toLowerCase().split(";").includes(current));
                    }
                }
                root.index = idx >= 0 ? idx : 0;
            } catch (e) {
                console.warn("sessions.py: unreadable output (" + e + ")");
                root.list = [];
                root.index = 0;
            }
        }
    }

    Component.onCompleted: proc.running = true
}
