pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

// The screens plugged in and how they are arranged. An arrangement is kept for each set of screens, as the same
// laptop is used at home, at work and alone; ~/.config/hypr/screens.lua puts it in place from qs-screens.tsv.
// Nothing is kept until something is changed: the screens then follow the defaults of screens.lua.
Singleton {
    id: root

    property var live: []               // as Hyprland tells them, those turned off included
    property var profiles: ({})         // set of screens → { use, main, screens: { id: … } }
    property bool loaded: false
    property bool identifying: false

    readonly property string key: live.map(m => m.id).sort().join(" + ")
    readonly property var profile: profiles[key] ?? null
    // What is in place, whether it was chosen or not.
    readonly property var layout: {
        const screens = {};
        for (const m of live) {
            const kept = profile?.screens[m.id];
            const on = !m.disabled && !m.mirrored;
            const best = m.modes[0];
            const mode = on || !kept ? (m.w > 0 ? { w: m.w, h: m.h, hz: m.hz } : best) : kept;
            screens[m.id] = {
                w: mode.w, h: mode.h, hz: mode.hz,
                scale: (on ? m.scale : kept?.scale) || fitting(m, mode.w, mode.h),
                transform: on ? (m.internal && Tablet.supported ? kept?.transform ?? 0 : m.transform) : kept?.transform ?? 0,
                x: kept?.x ?? m.x, y: kept?.y ?? m.y, vrr: kept?.vrr ?? false
            };
        }
        return { use: profile?.use ?? "extend", main: profile?.main ?? (live.find(m => m.internal) ?? live[0])?.id ?? "", screens: screens };
    }
    // The main screen, once one was chosen: notifications stay on it.
    readonly property var mainScreen: {
        const name = profile ? live.find(m => m.id === profile.main)?.name : "";
        return Quickshell.screens.find(s => s.name === name) ?? null;
    }

    function parse(text: string): void {
        let all;
        try { all = JSON.parse(text); } catch (e) { return; }
        const seen = {};
        all.filter(m => !/^(HEADLESS|FALLBACK)/.test(m.name)).forEach(m => seen[m.description] = (seen[m.description] ?? 0) + 1);
        const list = all.filter(m => !/^(HEADLESS|FALLBACK)/.test(m.name)).map(m => {
            const modes = [];
            for (const text of m.availableModes ?? []) {
                const [, w, h, hz] = text.match(/^(\d+)x(\d+)@([\d.]+)/) ?? [];
                if (w && !modes.some(o => o.w === +w && o.h === +h && o.hz === +hz)) modes.push({ w: +w, h: +h, hz: +hz });
            }
            const internal = /^(eDP|DSI|LVDS)/.test(m.name);
            return {
                // Two screens of the same make without a serial number are told apart by their socket.
                id: m.description && seen[m.description] === 1 ? m.description : (m.description + " " + m.name).trim(),
                name: m.name, internal: internal, modes: modes, mm: m.physicalWidth ?? 0,
                label: internal ? "" : m.model && !/^0x/.test(m.model) ? m.model : m.make || m.name, make: m.make ?? "",
                w: m.width, h: m.height, hz: m.refreshRate, scale: m.scale, transform: m.transform, x: m.x, y: m.y,
                disabled: m.disabled, mirrored: (m.mirrorOf ?? "none") !== "none", vrrCapable: m.hardwareDetails?.vrrCapable ?? false
            };
        });
        list.sort((a, b) => (b.internal - a.internal) || a.name.localeCompare(b.name));
        list.forEach((m, i) => m.number = i + 1);
        if (JSON.stringify(list) !== JSON.stringify(live)) live = list;
        known = true;
    }
    property bool known: false

    // ---- Sizes. The same rule as fitting() in screens.lua.
    function whole(w: int, h: int, scale: real): real {
        const near = Math.round(scale * 120);
        for (let off = 0; off <= 6; off++)
            for (const k of [near - off, near + off])
                if (w * 120 % k === 0 && h * 120 % k === 0) return k / 120;
        return 0;
    }
    readonly property var choices: [1, 1.25, 1.5, 1.75, 2, 2.5, 3]
    function scales(w: int, h: int): var {
        return choices.map(c => c === 1 ? 1 : whole(w, h, c)).filter((s, i, all) => s > 0 && all.indexOf(s) === i && (s === 1 || h / s >= 600));
    }
    function fitting(m: var, w: int, h: int): real {
        const want = m.mm < 100 ? (m.internal ? h / 1080 : h / 1440) : m.mm > 1000 ? w / 1920 : w / (m.mm / 25.4) / (m.internal ? 150 : 108);
        return scales(w, h).reduce((best, s) => Math.abs(want - s) < Math.abs(want - best) ? s : best, 1);
    }
    // What a screen takes on the desktop.
    function sizeOf(s: var): var {
        const w = Math.round(s.w / s.scale), h = Math.round(s.h / s.scale);
        return s.transform % 2 === 1 ? { w: h, h: w } : { w: w, h: h };
    }

    // ---- Places
    function rects(screens: var): var {
        return Object.keys(screens).map(id => Object.assign({ id: id, x: screens[id].x, y: screens[id].y }, sizeOf(screens[id])));
    }
    function overlap(a: var, b: var): bool {
        return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h;
    }
    // The nearest place for a screen that touches another without covering any.
    function place(r: var, others: var): var {
        if (others.length === 0) return { x: 0, y: 0 };
        const near = Math.max(40, Math.min(r.w, r.h) * 0.12);
        // Lines up with the other's start, middle or end when it is close to it.
        const line = (at, size, from, length) => {
            const spots = [from, from + (length - size) / 2, from + length - size];
            const best = spots.reduce((a, b) => Math.abs(b - at) < Math.abs(a - at) ? b : a);
            if (Math.abs(best - at) < near) return best;
            return Math.min(Math.max(at, from - size + near), from + length - near);
        };
        let best = null;
        for (const o of others) {
            const y = line(r.y, r.h, o.y, o.h), x = line(r.x, r.w, o.x, o.w);
            for (const c of [{ x: o.x + o.w, y: y }, { x: o.x - r.w, y: y }, { x: x, y: o.y + o.h }, { x: x, y: o.y - r.h }]) {
                const spot = { x: Math.round(c.x), y: Math.round(c.y), w: r.w, h: r.h };
                if (others.some(other => overlap(spot, other))) continue;
                const far = Math.hypot(spot.x - r.x, spot.y - r.y);
                if (!best || far < best.far) best = { x: spot.x, y: spot.y, far: far };
            }
        }
        return best ?? { x: Math.max(...others.map(o => o.x + o.w)), y: 0 };
    }
    // Starts at 0, 0: some older applications are lost on the left of it.
    function settled(screens: var): var {
        const all = rects(screens), left = Math.min(...all.map(r => r.x)), top = Math.min(...all.map(r => r.y));
        const out = {};
        for (const id in screens) out[id] = Object.assign({}, screens[id], { x: screens[id].x - left, y: screens[id].y - top });
        return out;
    }

    // Every screen touches another: one left alone, or covered, comes to the nearest place. `first` stays.
    function joined(screens: var, first: string): void {
        const rest = rects(screens), done = rest.splice(rest.findIndex(r => r.id === first), 1);
        const touch = (r, o) => r.x <= o.x + o.w && o.x <= r.x + r.w && r.y <= o.y + o.h && o.y <= r.y + r.h;
        while (rest.length > 0) {
            let i = rest.findIndex(r => done.some(o => touch(r, o)) && !done.some(o => overlap(r, o)));
            if (i < 0) { i = 0; Object.assign(rest[0], place(rest[0], done)); }
            const r = rest.splice(i, 1)[0];
            done.push(r);
            screens[r.id].x = r.x;
            screens[r.id].y = r.y;
        }
    }

    // ---- Changes: each gives a new arrangement for apply().
    function moved(id: string, x: real, y: real): var {
        const l = JSON.parse(JSON.stringify(layout));
        const spot = place(Object.assign({ x: x, y: y }, sizeOf(l.screens[id])), rects(l.screens).filter(r => r.id !== id));
        l.screens[id].x = spot.x;
        l.screens[id].y = spot.y;
        joined(l.screens, id);
        l.screens = settled(l.screens);
        return l;
    }
    function changed(id: string, values: var): var {
        const l = JSON.parse(JSON.stringify(layout)), old = sizeOf(l.screens[id]);
        Object.assign(l.screens[id], values);
        const now = sizeOf(l.screens[id]), at = l.screens[id];
        // What was on its right or below follows its edge.
        for (const other in l.screens) {
            const s = l.screens[other];
            if (other === id) continue;
            if (s.x >= at.x + old.w) s.x += now.w - old.w;
            else if (s.y >= at.y + old.h) s.y += now.h - old.h;
        }
        joined(l.screens, id);
        l.screens = settled(l.screens);
        return l;
    }
    function withUse(use: string): var { return Object.assign({}, layout, { use: use }); }
    function withMain(id: string): var { return Object.assign({}, layout, { main: id }); }

    function apply(l: var): void {
        const all = Object.assign({}, profiles);
        if (l) {
            // Side by side whatever it comes from: copies stand on each other.
            l = JSON.parse(JSON.stringify(l));
            joined(l.screens, l.screens[l.main] ? l.main : Object.keys(l.screens)[0]);
            l.screens = settled(l.screens);
            all[key] = l;
        } else delete all[key];
        profiles = all;
        kept.setText(JSON.stringify(all, null, 2) + "\n");
        send();
    }

    // ---- To Hyprland
    function lines(): string {
        const l = profile;
        if (!l) return "";
        const only = l.use.startsWith("only ") ? l.use.slice(5) : "";
        const main = live.find(m => m.id === l.main) ?? live[0];
        return live.map(m => {
            const s = l.screens[m.id], size = sizeOf(s), alone = only === m.id;
            const use = only !== "" ? (alone ? "on" : "off") : l.use === "mirror" && m !== main ? main.name : "on";
            const at = only !== "" || l.use === "mirror" ? { x: 0, y: 0 } : s;
            const isMain = only !== "" ? alone : m === main;
            return [m.name, use, s.w + "x" + s.h + "@" + Number(s.hz).toFixed(2), s.scale.toFixed(6), s.transform, at.x, at.y,
                    size.w, size.h, s.vrr ? 1 : 0, isMain ? 1 : 0].join("\t") + "\n";
        }).join("");
    }
    function send(): void {
        const text = lines();
        put.command = ["sh", "-c", 'f="$HOME/.config/hypr/qs-screens.tsv"; [ -e "$f" ] && [ "$(cat "$f")" = "$(printf %s "$1")" ] && exit 0; '
            + 'printf %s "$1" > "$f.new" && mv -f "$f.new" "$f" && hyprctl eval "qs_screens()" >/dev/null', "sh", text];
        put.running = false;
        put.running = true;
        GreeterSync.schedule();
        look.restart();
    }
    Process { id: put }

    // Other screens than before: their own arrangement, or the defaults.
    readonly property string plugged: loaded && known ? key : ""
    onPluggedChanged: if (plugged !== "") send()

    function refresh(): void { list.run(["hyprctl", "monitors", "all", "-j"]); }
    // The sockets themselves, for a screen that did not say it was plugged in.
    function detect(): void { if (!sockets.running) sockets.run([Quickshell.env("HOME") + "/.local/bin/qs-screens-detect"]); }
    Cmd { id: sockets; onDone: look.restart() }
    Cmd { id: list; onDone: out => { root.parse(out); root.rescue(); root.copyAgain(); } }
    // A screen cannot be copied while it is still coming back on: asked once more.
    property int copies: 0
    function copyAgain(): void {
        if (profile?.use !== "mirror" || live.length < 2 || live.some(m => m.mirrored)) { copies = 0; return; }
        if (++copies > 3) return;
        Quickshell.execDetached(["hyprctl", "eval", "qs_screens()"]);
        look.restart();
    }
    // Never left in the dark: with every screen off, back to the defaults.
    property int darkness: 0
    function rescue(): void {
        if (live.length === 0 || live.some(m => !m.disabled)) { darkness = 0; return; }
        if (++darkness < 2) { look.restart(); return; }
        darkness = 0;
        const all = Object.assign({}, profiles);
        delete all[key];
        profiles = all;
        kept.setText(JSON.stringify(all, null, 2) + "\n");
        Quickshell.execDetached(["sh", "-c", ': > "$HOME/.config/hypr/qs-screens.tsv"; hyprctl reload']);
    }
    Timer { id: look; interval: 700; onTriggered: root.refresh() }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (["monitoraddedv2", "monitorremovedv2", "configreloaded"].includes(event.name)) look.restart();
        }
    }
    FileView {
        id: kept
        path: Quickshell.env("HOME") + "/.config/simple-arch/screens.json"
        printErrors: false
        onLoaded: { try { root.profiles = JSON.parse(text()); } catch (e) {} root.loaded = true; }
        onLoadFailed: root.loaded = true
    }
    Component.onCompleted: refresh()

    Timer { id: hide; interval: 3000; onTriggered: root.identifying = false }
    function identify(): void { identifying = true; hide.restart(); }

    // qs ipc call screens use extend | mirror | internal | external | auto,  identify,  detect,  status
    IpcHandler {
        target: "screens"
        function use(mode: string): void {
            if (mode === "auto") { root.apply(null); return; }
            const one = root.live.find(m => m.internal === (mode === "internal"));
            root.apply(root.withUse(["internal", "external"].includes(mode) && one ? "only " + one.id : mode === "mirror" ? "mirror" : "extend"));
        }
        function identify(): void { root.identify(); }
        function detect(): void { root.detect(); }
        function status(): string { return JSON.stringify({ key: root.key, layout: root.layout, kept: root.profile !== null }); }
    }
}
