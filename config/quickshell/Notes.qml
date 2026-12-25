pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Notifications

// The notifications: shown on the screen for a while (Notifications.qml), then kept behind the bell of the bar
// (NotePanel.qml) until they are read, answered or closed there, or by their application. They stay alive meanwhile:
// their buttons and pictures still work. Nothing is written on the disk; the end of the session forgets them.
Singleton {
    id: root

    property var all: []                   // Note, the newest first
    readonly property int most: 100
    readonly property int missed: all.filter(x => !x.seen && !x.popup).length
    readonly property alias now: clock.date
    property var replying: null            // the note being answered

    // Where they come out: a corner, or the middle of a side
    readonly property var places: ["top-left", "left", "bottom-left", "top-right", "right", "bottom-right"]
    readonly property string place: places.includes(Settings.data.notifyPlace) ? Settings.data.notifyPlace : "right"
    readonly property int side: place.endsWith("left") ? -1 : 1

    SystemClock { id: clock; precision: SystemClock.Minutes }
    // The interface may reload in between: when each one came
    PersistentProperties {
        id: kept
        reloadableId: "notes"
        property string times: "{}"      // text: an object does not go from one engine to the next
        // Read back before the notifications come again, or after
        onReloaded: {
            const t = JSON.parse(times);
            for (const x of root.all) x.time = t[x.n?.id] ?? x.time;
            root.all = root.all.slice().sort((a, b) => b.time - a.time);
        }
    }

    NotificationServer {
        keepOnReload: true
        actionsSupported: true
        inlineReplySupported: true
        bodyMarkupSupported: true
        bodyHyperlinksSupported: false
        imageSupported: true
        persistenceSupported: true
        onNotification: n => {
            n.tracked = true;
            const old = n.lastGeneration;
            const note = maker.createObject(root, { n: n, time: old && JSON.parse(kept.times)[n.id] || Date.now(), seen: old });
            root.all = [note].concat(root.all).sort((a, b) => b.time - a.time);
            if (!old) note.show();
            else if (note.critical) note.popup = true;
            for (const x of root.all.slice(root.most)) x.n?.expire();
        }
    }
    Component { id: maker; Note {} }

    component Note: QtObject {
        id: note
        required property var n
        property double time: 0
        property bool popup: false         // on the screen now
        property bool seen: false
        property string screen: ""         // the one it came on: it does not follow the user to another
        readonly property bool critical: n?.urgency === NotificationUrgency.Critical
        readonly property string app: n?.appName || I18n.t("NOTIF")
        // Together: those of an application, the critical ones aside for they stay
        readonly property string key: (n?.desktopEntry || n?.appName || "") + (critical ? "!" : "")
        // A click does what the application gives as its "default" action, when it gives one
        readonly property var main: n?.actions.find(a => a.identifier === "default") ?? null
        readonly property var others: n?.actions.filter(a => a.identifier !== "default" && a.identifier !== "inline-reply") ?? []
        // Their picture: a name or a path comes as "image://icon/…", and a name is that of an icon
        readonly property string given: (n?.image ?? "").match(/^image:\/\/icon\/([^?]+)$/)?.[1] ?? ""
        readonly property string named: given.startsWith("/") ? "" : given
        readonly property string photo: named !== "" ? "" : root.sourceOf(given || (n?.image ?? ""))
        // Its icon, then others to try in turn: the first may be a file that is gone, or a name no theme has
        readonly property var icons: {
            const apps = DesktopEntries.applications.values;      // looked at again once they are known
            const id = n?.desktopEntry ?? "", name = n?.appName ?? "";
            const entry = apps.length === 0 ? null : (id && DesktopEntries.byId(id)) || (name && DesktopEntries.heuristicLookup(name)) || null;
            return [...new Set([n?.appIcon ?? "", named, entry?.icon ?? "", id, id.toLowerCase(), name.toLowerCase()].map(x => root.sourceOf(x)))].filter(x => x !== "");
        }

        function show(): void {
            time = Date.now();
            root.keep();
            if (ShellState.dnd && !critical) { seen = false; popup = false; return; }
            if (!popup) {
                const here = Hyprland.focusedMonitor?.name ?? Displays.mainScreen?.name ?? Quickshell.screens[0]?.name ?? "";
                // Beside the others of its application, when some are there already
                screen = root.all.find(x => x !== note && x.popup && x.key === key)?.screen ?? here;
                if (Settings.data.notifySound) NotifySound.play();
            }
            seen = false;
            popup = true;
            root.all = root.all.slice().sort((a, b) => b.time - a.time);
        }

        property Connections watch: Connections {
            target: note.n
            // The application changed it: shown again, once for the text and the title
            function onSummaryChanged() { Qt.callLater(note.show); }
            function onBodyChanged() { Qt.callLater(note.show); }
            function onClosed() { root.drop(note); }
        }
    }

    function keep(): void {
        const t = {};
        for (const x of all) if (x.n) t[x.n.id] = x.time;
        kept.times = JSON.stringify(t);
    }
    function drop(note: var): void {
        if (replying === note) replying = null;
        all = all.filter(x => x !== note);
        keep();
        note.destroy();
    }

    // ---- What is done with them, one or several
    // Their time on the screen is over: behind the bell, but those that ask not to be kept
    function rest(notes: var): void {
        for (const x of notes) { if (x?.n?.transient) x.n.expire(); else if (x) x.popup = false; }
    }
    function close(notes: var): void {
        for (const x of notes.slice()) if (x?.n) x.n.dismiss();
    }
    function press(note: var): void {
        const n = note?.n;
        if (!n) return;
        if (note.main) note.main.invoke();
        // Some ask to stay after their action: a click puts them away all the same
        if (n?.tracked) n.dismiss();
    }
    function readAll(): void { for (const x of all) x.seen = true; }

    // What can be shown for a path, an address or the name of an icon; "" when there is none
    function sourceOf(name: string): string {
        if (name === "" || /^(file|image|qrc|data):/.test(name)) return name;
        return name.startsWith("/") ? "file://" + name.split("/").map(encodeURIComponent).join("/") : Quickshell.iconPath(name, true);
    }

    function keysOf(notes: var): var { return [...new Set(notes.map(x => x.key))]; }

    function when(time: double): string {
        // The clock only says when to look again: it gives whole minutes
        const min = Math.floor((Math.max(now.getTime(), Date.now()) - time) / 60000), d = new Date(time);
        if (min < 1) return I18n.t("NOW");
        if (min < 60) return I18n.t("X_MIN", [min]);
        const hour = d.toLocaleString(Qt.locale(I18n.locale), Settings.data.clock24h ? "HH:mm" : "h:mm AP");
        return d.toDateString() === now.toDateString() ? hour : d.toLocaleString(Qt.locale(I18n.locale), "ddd ") + hour;
    }
}
