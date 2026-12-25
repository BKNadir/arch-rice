pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

// Sound channels: which exist and which app goes where. bin/qs-channels makes them.
Singleton {
    id: root

    readonly property string helper: Quickshell.env("HOME") + "/.local/bin/qs-channels"
    property var conf: ({})             // { channels: [{ id, name, icon, kind, auto, outputs, inputs }], apps: { id: { name, match, channels } }, mixName, off, micFilter }
    // "System" comes first, and always stays: it takes what has no other place
    readonly property var list: (conf.channels ?? []).slice().sort((a, b) => (autoOf(b) === "system") - (autoOf(a) === "system"))
    function isSystem(ch: var): bool { return ch.id === autoChannels.system; }
    readonly property var apps: conf.apps ?? {}
    readonly property bool on: list.length > 0 && !conf.off
    function turn(on: bool): void { save({ off: !on }); }
    // Noise reduction of the microphone: apart from the channels, it works without them
    readonly property bool micFilter: conf.micFilter ?? false
    function filterMic(on: bool): void { save({ micFilter: on, micFilterName: I18n.t("MIC_NOISE") }); }

    // The nodes the channels are made of: never shown among the outputs, microphones and apps
    function own(n: var): bool { return (n?.name ?? "").startsWith("simple-arch."); }
    readonly property var nodes: Pipewire.nodes.values.filter(n => own(n) && n.audio !== null)
    function node(name: string): var { return nodes.find(n => n.name === "simple-arch." + name) ?? null; }
    PwObjectTracker { objects: root.on ? root.nodes.concat(root.streams) : [] }

    // ---- Apps: those installed, and those that play without being in the menu
    readonly property var streams: Pipewire.nodes.values.filter(n => n.isStream && n.isSink && n.audio !== null && !own(n))
    property var playing: []            // [{ key, names }], from the helper
    readonly property var soundKinds: ["AudioVideo", "Audio", "Video", "Player", "Music", "Game", "WebBrowser", "InstantMessaging", "Chat", "VideoConference", "Telephony"]

    // The names under which an app may play: its command, its identifier, its window
    function names(e: var): var {
        const cmd = (e.command ?? []).filter(a => !/^[A-Z_]+=/.test(a));
        const program = (cmd[0] ?? "").split("/").pop();
        const steam = /steam:\/\/rungameid\/(\d+)/.exec(e.execString ?? cmd.join(" "));
        if (steam) return ["steam:" + steam[1], e.name];
        const all = [e.id, e.id.split(".").pop(), e.name, e.startupClass ?? ""];
        if (!/^(env|sh|bash|flatpak|electron\d*|python[\d.]*|java|wine.*)$/.test(program)) all.push(program);
        return all.map(n => n.toLowerCase()).filter((n, i, l) => n !== "" && l.indexOf(n) === i);
    }
    // ---- By kind: a channel in auto mode takes the apps of its kind that were not placed by hand,
    // and "system" takes all those left
    readonly property var kinds: ({
        system: { name: "SYSTEM", icon: "󰒓" }, media: { name: "MEDIA", icon: "󰝚" }, browser: { name: "BIND_BROWSER", icon: "󰖟" }, messaging: { name: "MESSAGING", icon: "󰍡" },
        games: { name: "GAMES", icon: "󰊴" }
    })
    function kindOf(categories: var): string {
        const has = (...l) => l.some(c => categories.includes(c));
        return has("Game") ? "games"
            : has("WebBrowser") ? "browser"
            : has("InstantMessaging", "Chat", "IRCClient", "VideoConference", "Telephony") ? "messaging"
            : has("AudioVideo", "Audio", "Video", "Music", "Player", "TV") ? "media" : "";
    }
    function addKinds(names: var): void { add(names.map(k => ({ name: I18n.t(kinds[k].name), icon: kinds[k].icon, kind: k, auto: k }))); }
    function autoOf(ch: var): string { return ch.kind === "system" ? "system" : kinds[ch.auto] ? ch.auto : ""; }
    readonly property var autoChannels: {
        const by = {};
        for (const ch of list) {
            const k = autoOf(ch);
            if (k !== "" && !by[k]) by[k] = ch.id;
        }
        return by;
    }
    // No input chosen anywhere: the usual microphone goes in the mix, once, through this channel
    readonly property string micChannel: autoChannels.system ?? list[0]?.id ?? ""
    readonly property string usualMic: {
        const mic = Pipewire.defaultAudioSource;
        return mic && !own(mic) ? mic.name : "";
    }
    readonly property bool mixRecorded: Pipewire.linkGroups.values.some(l => l.source?.name === "simple-arch.mix.source")
    onUsualMicChanged: if (on) route.restart()
    readonly property string unplugged: Outputs.unavailable.join()
    onUnpluggedChanged: if (on) route.restart()
    onMixRecordedChanged: if (on) route.restart()
    readonly property string auto: JSON.stringify({ mic: micChannel, speakers: Outputs.speakers, auto: autoChannels, apps: installed.map(a => ({ match: a.match, kind: a.kind })) })
    // Where an app goes: by hand first, or by its kind
    function placeOf(app: string, kind: string): var { return apps[app]?.channels ?? [autoChannels[kind || "system"]].filter(c => c); }

    readonly property var installed: DesktopEntries.applications.values.filter(e => !e.noDisplay && !e.runInTerminal)
        .map(e => ({ id: e.id, name: e.name, match: names(e), kind: kindOf(e.categories ?? []), sound: (e.categories ?? []).some(c => soundKinds.includes(c)) }))
    function plays(match: var): bool { return playing.some(p => match.some(m => p.names.includes(m.toLowerCase()))); }

    // An app that plays without being in the menu
    function unlisted(p: var): var {
        const [program, name] = p.key.split("|");
        return { id: "=" + p.key, name: name || program, match: ["=" + p.key.toLowerCase()], kind: Object.keys(autoChannels).find(k => autoChannels[k] === p.auto) ?? "", sound: true };
    }
    function appOf(p: var): var { return installed.find(a => a.match.some(m => p.names.includes(m.toLowerCase()))) ?? unlisted(p); }

    // To add to a channel: what plays now, then what usually has sound, then the rest
    function choices(id: string): var {
        const all = installed.slice();
        for (const p of playing) {
            if (!all.some(a => a.match.some(m => p.names.includes(m.toLowerCase()))) && !/pw-play|qs-notify/.test(p.key))
                all.push(unlisted(p));
        }
        const rank = a => plays(a.match) ? 0 : a.sound ? 1 : 2;
        return all.filter(a => !placeOf(a.id, a.kind).includes(id))
            .map(a => Object.assign({ rank: rank(a) }, a)).sort((a, b) => a.rank - b.rank || a.name.localeCompare(b.name));
    }
    function appsOf(id: string): var {
        const here = Object.keys(apps).filter(k => (apps[k].channels ?? []).includes(id)).map(k => ({ key: k, name: apps[k].name }));
        // Those that come by themselves: the installed ones of its kind, playing or not, and what else plays there now.
        // What lands in "system" for want of a kind is not listed.
        const byKind = installed.filter(a => a.kind !== "" && autoChannels[a.kind] === id && !apps[a.id]);
        for (const a of byKind.concat(id === autoChannels.system ? [] : playing.filter(p => p.auto === id).map(appOf))) {
            if (!here.some(h => h.key === a.id)) here.push({ key: a.id, name: a.name, auto: a });
        }
        return here.sort((a, b) => a.name.localeCompare(b.name));
    }

    function save(change: var): void {
        root.conf = Object.assign({}, root.conf, change);
        file.setText(JSON.stringify(root.conf, null, 2) + "\n");
        apply.restart();
    }
    function newId(): string { return "c" + Date.now().toString(36) + Math.floor(Math.random() * 1296).toString(36); }
    function add(entries: var): void {
        save({ mixName: root.conf.mixName ?? I18n.t("MIX_NAME"), channels: list.concat(entries.map(e => Object.assign({ id: newId() }, e))) });
    }
    function edit(id: string, change: var): void {
        save({ channels: list.map(c => c.id === id ? Object.assign({}, c, change) : c) });
    }
    function put(app: var, id: string): void {
        const a = Object.assign({}, apps);
        // It stays in its other channels, but leaves "system" if it was there only for want of a kind
        const before = apps[app.id] || app.kind !== "" ? placeOf(app.id, app.kind) : [];
        a[app.id] = { name: app.name, match: app.match, channels: before.filter(c => c !== id).concat([id]) };
        save({ apps: a });
    }
    function without(id: string, only: string): var {      // the apps out of a channel: one, or all of them
        const a = {};
        for (const k in apps) {
            const left = only !== "" && k !== only ? apps[k].channels : apps[k].channels.filter(c => c !== id);
            if (left.length > 0 || apps[k].channels.length === 0) a[k] = Object.assign({}, apps[k], { channels: left });
        }
        return a;
    }
    // Taken out by hand, an app does not come back by its kind: it keeps an empty place
    function take(app: string, id: string): void {
        const a = Object.assign({}, apps), from = a[app] ?? appsOf(id).find(x => x.key === app)?.auto;
        if (!from) return;
        a[app] = { name: from.name, match: from.match, channels: (from.channels ?? []).filter(c => c !== id) };
        save({ apps: a });
    }
    function remove(id: string): void { if (id !== autoChannels.system) save({ channels: list.filter(c => c.id !== id), apps: without(id, "") }); }

    FileView {
        id: file
        path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/simple-arch/channels.json"
        printErrors: false
        onLoaded: {
            try { root.conf = JSON.parse(text()); } catch (e) { return; }
            if (root.list.length > 0 || root.micFilter) apply.restart();
        }
    }
    // Apps leave a channel before it stops
    Timer { id: apply; interval: 150; onTriggered: work.run(["sh", "-c", '"$1" route "$2" >/dev/null; "$1" apply', "sh", root.helper, root.auto]) }
    Cmd { id: work; onDone: (out, code) => { if (code !== 0) console.warn("channels:", err); route.restart(); } }

    // An app starts to play, a channel is ready, a device is plugged
    readonly property string present: !on ? "" : Pipewire.nodes.values.filter(n => n.audio !== null).map(n => n.id).join()
    onAutoChanged: if (on) route.restart()
    onPresentChanged: if (present !== "") route.restart()
    Timer {
        id: route
        interval: 250
        onTriggered: if (work.running || links.running) restart(); else links.run([root.helper, "route", root.auto])
    }
    Cmd { id: links; onDone: out => { try { root.playing = JSON.parse(out); } catch (e) {} } }
}
