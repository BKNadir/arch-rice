pragma Singleton
import QtQuick
import Quickshell

// Which application shows up in which desktop: ~/.local/bin/qs-app-tags does the work.
// Without a tag an application is shown everywhere, otherwise only in the desktops it names.
Singleton {
    id: root

    property var hidden: []         // ids the launcher leaves out in this desktop
    property var desktops: []       // the desktops installed
    property var apps: []           // [{ id, name, icon }], for the settings page
    property var tags: ({})         // id -> [desktop]
    property bool failed: false     // the last change was refused
    property var queue: []

    readonly property string tool: Quickshell.env("HOME") + "/.local/bin/qs-app-tags"

    function refresh(): void { lister.run([tool, "list"]); }

    function toggle(app: string, desktop: string): void {
        const now = tags[app] ?? [];
        const next = now.includes(desktop) ? now.filter(d => d !== desktop) : now.concat([desktop]);
        tags = Object.assign({}, tags, { [app]: next });
        failed = false;
        queue = queue.filter(q => q[0] !== app).concat([[app].concat(next)]);
        step();
    }
    // One change at a time: starting a command again would cut the previous one short
    function step(): void {
        if (setter.running || queue.length === 0) return;
        const next = queue[0];
        queue = queue.slice(1);
        setter.run([tool, "set"].concat(next));
    }

    Cmd {
        id: setter
        onDone: (out, code) => {
            if (code !== 0) root.failed = true;
            if (root.queue.length > 0) Qt.callLater(root.step);
            else { settle.restart(); if (code !== 0) root.refresh(); }
        }
    }
    Cmd {
        id: lister
        onDone: (out, code) => {
            if (code !== 0) return;
            try {
                const d = JSON.parse(out), t = {};
                for (const a of d.apps) t[a.id] = a.tags;
                root.desktops = d.desktops;
                root.tags = t;
                root.apps = d.apps;
            } catch (e) {}
        }
    }
    Cmd {
        id: checker
        onDone: (out, code) => { if (code === 0) try { root.hidden = JSON.parse(out); } catch (e) {} }
    }
    // An application was installed, updated or removed: the tags are put back where needed
    Connections {
        target: DesktopEntries.applications
        function onValuesChanged() { settle.restart(); }
    }
    Timer { id: settle; interval: 400; onTriggered: if (!checker.running) checker.run([root.tool, "hidden"]); else restart() }
    Component.onCompleted: settle.restart()
}
