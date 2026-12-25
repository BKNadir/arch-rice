import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

// What the launcher finds: applications, open windows, settings and power actions, files when they are asked for.
// Rows: { key, head, best, icon (picture) or glyph, title, sub, entry (applications), twice (asks again), run }
Scope {
    id: root
    property bool active: false
    property string query: ""
    readonly property string q: I18n.plain(query)

    readonly property var apps: DesktopEntries.applications.values
        .filter(e => !e.noDisplay && !AppTags.hidden.includes(e.id))
        .sort((a, b) => a.name.localeCompare(b.name))
    // The most used ones, for the home, once there are a few
    function top(count: int): var {
        const used = apps.map(e => ({ e: e, w: Launches.weight(e.id) })).filter(x => x.w > 0.05)
            .sort((a, b) => b.w - a.w).slice(0, count).map(x => x.e);
        return used.length < 3 ? [] : used;
    }
    // Those with a window open
    readonly property var running: {
        const ids = {};
        if (active) for (const t of Hyprland.toplevels.values) {
            const e = DesktopEntries.heuristicLookup(MinimizedState.classOf(t));
            if (e) ids[e.id] = true;
        }
        return ids;
    }

    // 100: starts with it … 0: nothing to do with it
    function match(text: string): int {
        const t = I18n.plain(text ?? "");
        if (t === "") return 0;
        if (t.startsWith(q)) return 100;
        const words = t.split(/[\s\-_.:/()]+/);
        if (words.some(w => w.startsWith(q))) return 80;
        if (t.includes(q)) return q.length > 1 ? 60 : 0;
        if (q.length > 1 && words.map(w => w[0] ?? "").join("").startsWith(q)) return 55;
        const asked = q.split(" ");
        if (asked.length > 1 && asked.every(a => words.some(w => w.startsWith(a)))) return 50;
        return 0;
    }
    // In the words that describe something: only at the start of one of them
    function among(text: string): int {
        return q.length > 1 && I18n.plain(text ?? "").split(/[\s,;]+/).some(w => w.startsWith(q)) ? 35 : 0;
    }

    function start(entry: var): void {
        Launches.count(entry.id);
        if (!restoreBackground(entry)) entry.execute();
    }
    // Lecteur rangé en arrière-plan (Super + Q pendant une lecture) : on le ramène au lieu de
    // relancer l'application (une web-app Firefox refuserait de rouvrir le même profil)
    function restoreBackground(entry: var): bool {
        const cls = entry.startupClass ?? "";
        if (cls === "") return false;
        const t = Hyprland.toplevels.values.find(w => MinimizedState.classOf(w) === cls
                                                    && (w.workspace?.name ?? "").startsWith("special:musique"));
        if (!t) return false;
        goTo(t);
        return true;
    }
    function goTo(t: var): void {
        const window = "address:" + (String(t.address).startsWith("0x") ? t.address : "0x" + t.address);
        // Put aside, or a player in the background: it comes here
        if ((t.workspace?.name ?? "").startsWith("special:"))
            Hyprland.dispatch(`hl.dsp.window.move({ workspace = "${Hyprland.focusedWorkspace?.id ?? 1}", window = "${window}" })`);
        Hyprland.dispatch(`hl.dsp.focus({ window = "${window}" })`);
    }

    readonly property var rows: {
        if (!active || q === "") return [];
        const found = [];
        const add = (group, score, row) => { if (score > 0) found.push(Object.assign(row, { group: group, score: score })); };

        for (const e of apps) {
            const words = (e.genericName ?? "") + " " + (e.keywords ?? []).join(" ") + " " + (e.comment ?? "");
            const s = Math.max(match(e.name), among(words));
            add(0, s && s + Math.min(18, Launches.weight(e.id) * 4), {
                key: "app:" + e.id, icon: Quickshell.iconPath(e.icon, "application-x-executable"), title: e.name,
                sub: e.comment || e.genericName || "", entry: e, run: () => root.start(e)
            });
        }
        for (const t of Hyprland.toplevels.values) {
            const cls = MinimizedState.classOf(t);
            if (cls === "" && !t.title) continue;
            const name = DesktopEntries.heuristicLookup(cls)?.name ?? cls;
            const place = t.workspace?.name ?? "";
            add(1, Math.max(match(name), match(t.title)) * 0.9, {
                key: "win:" + t.address, icon: MinimizedState.iconFor(t), title: t.title || name,
                sub: name + (place !== "" && !place.startsWith("special:") ? " · " + place : ""), run: () => root.goTo(t)
            });
        }
        for (const p of SettingsPages.pages)
            add(2, Math.max(match(I18n.t(p.label)) * 0.88, among(I18n.t(p.kw) + " " + p.label.replace(/_/g, " ") + " " + (p.more ? I18n.t(p.more) : ""))), {
                key: "set:" + p.id, glyph: p.icon, title: I18n.t(p.label), sub: I18n.t("SETTINGS"), run: () => ShellState.openControl(p.id)
            });
        if (q.length > 1) for (const a of PowerActions.all)
            add(2, Math.max(match(a.label), match(a.id)) >= 80 ? 78 : 0, {
                key: "power:" + a.id, glyph: a.icon, title: a.label, sub: "", twice: !["lock", "suspend"].includes(a.id), run: a.run
            });
        if (looked.query === query) for (const [i, f] of looked.files.entries()) {
            const cut = f.path.lastIndexOf("/");
            add(3, 30 - i, {
                key: "file:" + f.path, glyph: f.folder ? "󰉋" : "󰈔", title: f.path.slice(cut + 1),
                sub: f.path.slice(0, cut).replace(Quickshell.env("HOME"), "~"),
                run: () => Quickshell.execDetached(f.folder ? ["qs", "ipc", "call", "files", "openPath", f.path] : ["xdg-open", f.path])
            });
        }
        if (found.length === 0) return [];

        found.sort((a, b) => b.score - a.score || a.group - b.group || a.title.localeCompare(b.title));
        const best = found.shift();
        best.best = true;
        best.head = "";
        const out = [best], heads = [I18n.t("APPS"), I18n.t("WIN"), I18n.t("SETTINGS"), I18n.t("FILES")], most = [6, 5, 4, 8];
        for (let g = 0; g < 4; g++)
            found.filter(r => r.group === g).slice(0, most[g]).forEach((r, i) => { r.head = i === 0 ? heads[g] : ""; r.best = false; out.push(r); });
        return out;
    }

    // ---- Files: read when the launcher opens, forgotten when it closes
    property var looked: ({ query: "", files: [] })
    onQueryChanged: if (files.running) asking.restart()
    Timer { id: asking; interval: 90; onTriggered: if (files.running && root.query.trim().length > 1) files.write(root.query + "\n") }
    Process {
        id: files
        running: root.active && Settings.data.launcherFiles
        command: [Quickshell.env("HOME") + "/.local/bin/qs-launcher", "files"]
        stdinEnabled: true
        stdout: SplitParser { onRead: line => { try { root.looked = JSON.parse(line); } catch (e) {} } }
    }
}
