pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// How often each application is started from the launcher. A start counts half as much after two weeks,
// so that the ones used lately come first. Stays on this PC.
Singleton {
    id: root
    property var seen: ({})        // id -> { n, t }: weight at the time t

    function weight(id: string): real {
        const e = seen[id];
        return e ? e.n * Math.pow(0.5, (Date.now() - e.t) / (14 * 86400000)) : 0;
    }
    function count(id: string): void {
        const next = Object.assign({}, seen);
        next[id] = { n: weight(id) + 1, t: Date.now() };
        seen = next;
        file.setText(JSON.stringify(next));
    }

    FileView {
        id: file
        path: Quickshell.statePath("launches.json")
        printErrors: false
        blockLoading: true
    }
    // At once: this is first asked for while the launcher opens
    Component.onCompleted: { try { seen = JSON.parse(file.text()); } catch (e) {} }
}
