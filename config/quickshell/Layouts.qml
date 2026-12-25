pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

// The layouts of the physical keyboard: "be,us" in the settings, four at most (XKB). Super + Ctrl + K goes to the next one.
// Tells what is printed on a key (bin/qs-keymap), for the names of the shortcuts.
Singleton {
    id: root

    readonly property int most: 4
    readonly property var list: {
        const variants = Settings.data.kbVariant.split(",");
        return (Settings.data.kbLayout || "us").split(",").map((l, i) => ({ layout: l, variant: variants[i] ?? "" }));
    }
    readonly property bool several: list.length > 1
    property int index: 0
    readonly property var current: list[Math.min(index, list.length - 1)]
    signal switched()

    // ---- Names, from the list of XKB
    property var layouts: []         // [{ value, label, hint }]
    property var variants: []        // [{ layout, value, label, hint }]
    function nameOf(l: var): string {
        const base = layouts.find(o => o.value === l.layout)?.label ?? l.layout;
        return l.variant === "" ? base : variants.find(v => v.layout === l.layout && v.value === l.variant)?.label ?? base + " · " + l.variant;
    }
    // Short, for the bar: BE, US… with a number when two share it
    function shortOf(i: int): string {
        const same = list.filter(l => l.layout === list[i]?.layout);
        const name = (list[i]?.layout ?? "").slice(0, 3).toUpperCase();
        return same.length > 1 ? name + (list.slice(0, i + 1).filter(l => l.layout === list[i].layout).length) : name;
    }
    Process {
        running: true
        command: ["cat", "/usr/share/X11/xkb/rules/base.lst"]
        stdout: StdioCollector {
            onStreamFinished: {
                let section = "";
                const lay = [], vars = [];
                for (const line of text.split("\n")) {
                    if (line.startsWith("! ")) { section = line.slice(2).trim(); continue; }
                    const m = line.match(/^\s+(\S+)\s+(.*)$/);
                    if (!m) continue;
                    if (section === "layout") lay.push({ value: m[1], label: m[2], hint: m[1] });
                    else if (section === "variant") {
                        const v = m[2].match(/^(\S+):\s*(.*)$/);
                        if (v) vars.push({ layout: v[1], value: m[1], label: v[2], hint: m[1] });
                    }
                }
                root.layouts = lay.sort((a, b) => a.label.localeCompare(b.label));
                root.variants = vars;
            }
        }
    }

    // ---- Changing them
    function keep(next: var, at: int): void {
        index = Math.max(0, Math.min(at, next.length - 1));
        Settings.data.kbVariant = next.every(l => l.variant === "") ? "" : next.map(l => l.variant).join(",");
        Settings.data.kbLayout = next.map(l => l.layout).join(",");
    }
    function has(layout: string, variant: string): bool { return list.some(l => l.layout === layout && l.variant === variant); }
    function add(layout: string, variant: string): void {
        if (list.length < most && !has(layout, variant)) keep(list.concat([{ layout: layout, variant: variant }]), index);
    }
    function remove(at: int): void { if (several) keep(list.filter((l, i) => i !== at), at < index ? index - 1 : index === at ? 0 : index); }
    function change(at: int, layout: string, variant: string): void {
        keep(list.map((l, i) => i === at ? { layout: layout, variant: variant } : l), index);
    }
    function first(at: int): void { keep([list[at]].concat(list.filter((l, i) => i !== at)), at === index ? 0 : at > index ? index + 1 : index); }

    // ---- The one in use. All keyboards follow: only one is typed on.
    function use(at: int): void {
        index = at;
        put.run(["hyprctl", "switchxkblayout", "all", String(at)]);
        switched();
    }
    function next(): void { use((index + 1) % list.length); }
    Cmd { id: put }
    // Kept until the end of the session, outside the interface: Hyprland may go back to the first one while the interface
    // starts again (an update), and nobody would know which one was in use.
    readonly property string session: Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") || "session"
    onIndexChanged: inUse.write()
    onSeveralChanged: if (several) again.restart()      // the settings may be read after this
    FileView {
        id: inUse
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/simple-arch-layout"
        blockLoading: true
        printErrors: false
        function read(): int {
            const [name, at] = text().trim().split(" ");
            return name === root.session ? Number(at) : -1;
        }
        function write(): void { if (read() !== root.index) setText(root.session + " " + root.index); }
    }
    // Hyprland goes back to the first one when it reads its configuration again
    Connections {
        target: Hyprland
        function onRawEvent(event: var): void {
            if (event.name === "configreloaded") again.restart();
            else if (event.name === "activelayout" && root.several) look.restart();
        }
    }
    Timer { id: again; interval: 250; onTriggered: if (root.several) put.run(["hyprctl", "switchxkblayout", "all", String(Math.min(root.index, root.list.length - 1))]) }
    // Changed by something else, or the interface was loaded again
    Timer { id: look; interval: 700; onTriggered: if (root.several && !again.running) devices.run(["hyprctl", "devices", "-j"]) }
    Cmd {
        id: devices
        onDone: out => {
            try {
                const main = JSON.parse(out).keyboards.find(k => k.main);
                if (main && main.active_layout_index < root.list.length) root.index = main.active_layout_index;
            } catch (e) {}
        }
    }

    // ---- What is printed on the keys: [{ "10": "&", … }], one per layout
    property var maps: []
    readonly property string wanted: Settings.data.kbLayout + "|" + Settings.data.kbVariant
    onWantedChanged: {
        reread.restart();
        // Before Hyprland reads the new list: when the one in use is no longer in it, it cuts off the interface, which stops
        put.run(["hyprctl", "switchxkblayout", "all", String(Math.min(index, list.length - 1))]);
    }
    Component.onCompleted: {
        reread.restart();
        const at = inUse.read();
        if (at < 0) { look.restart(); return; }
        index = at;
        again.restart();
    }
    Timer { id: reread; interval: 50; onTriggered: reader.run([Quickshell.env("HOME") + "/.local/bin/qs-keymap", "show", Settings.data.kbLayout || "us", Settings.data.kbVariant]) }
    Cmd { id: reader; onDone: out => { try { root.maps = JSON.parse(out); } catch (e) {} } }
    readonly property var keys: maps[Math.min(index, maps.length - 1)] ?? ({})
    function latin(map: var): bool { return Object.values(map ?? {}).includes("e"); }
    readonly property bool allLatin: maps.every(m => latin(m))

    // The name of the key of a shortcut, or "" when it is not one that types something
    function printed(key: string): string {
        const code = key.match(/^code:(\d+)$/i)?.[1];
        if (code) return (keys[code] ?? key).toUpperCase();
        if (!/^[a-z]$/i.test(key)) return "";
        // The letters follow the layout, unless one has none: they are then where the first layout has them
        if (allLatin || index === 0) return key.toUpperCase();
        const at = Object.keys(maps[0]).find(c => maps[0][c] === key.toLowerCase());
        return (keys[at] ?? key).toUpperCase();
    }
    // Keys that are kept by their place: all those that type something, but the latin letters
    function placeOf(code: int): string { return keys[code] && !/^[a-z]$/.test(keys[code]) ? "code:" + code : ""; }

    // qs ipc call keyboard next | use <number from 1> | add <layout> | remove <number> | status
    IpcHandler {
        target: "keyboard"
        function next(): void { root.next(); }
        function use(number: int): void { if (number >= 1 && number <= root.list.length) root.use(number - 1); }
        function add(layout: string): void { if (root.layouts.some(l => l.value === layout)) root.add(layout, ""); }
        function remove(number: int): void { if (number >= 1 && number <= root.list.length) root.remove(number - 1); }
        function status(): string { return (root.index + 1) + "/" + root.list.length + " " + root.nameOf(root.current); }
    }
}
