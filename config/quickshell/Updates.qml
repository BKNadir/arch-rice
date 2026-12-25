pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

// Updates of the desktop itself (bin/simple-arch) and of the packages (pacman, AUR, Flatpak, Snap): how many there are, and the run that installs them.
// bin/qs-updates does the work on its own: it goes on if the interface restarts.
Singleton {
    id: root

    property var desk: []               // the desktop itself: "simple-arch old -> new"
    property var repo: []               // "name old -> new"
    property var aur: []
    property var flat: []               // names
    property var snap: []               // names
    readonly property int total: desk.length + repo.length + aur.length + flat.length + snap.length
    readonly property bool checking: look.running
    property string lastCheck: ""

    property var last: ({})             // what the run tells: { state, done, total, updated, failed, restart, told }
    readonly property bool running: last.state === "running"
    readonly property var failed: last.failed ?? []
    readonly property string helper: Quickshell.env("HOME") + "/.local/bin/qs-updates"

    function check(): void { if (!look.running && !root.running) look.run([root.helper, "check"]); }
    Cmd {
        id: look
        onDone: (out, code) => {
            let l;
            try { l = JSON.parse(out); } catch (e) { return; }
            // Told once, also when the update was made in a terminal
            const news = (l.restart?.what ?? "") !== "" && l.restart.what !== root.restart.what;
            root.know(l);
            if (news) root.askRestart();
            if (l.offline) { retry.restart(); return; }
            root.lastCheck = new Date().toLocaleTimeString(Qt.locale(I18n.locale), Locale.ShortFormat);
        }
    }
    // What waits for a restart: { what: "reboot" | "session" | "", names }
    property var restart: ({ what: "", names: [] })
    readonly property string restartText: restart.what === "reboot" ? I18n.t("UPD_RESTART_HINT") : restart.what === "session" ? I18n.t("UPD_SESSION_HINT") : ""
    function askRestart(): void {
        if (restartAsk.running || restart.what === "") return;
        restartAsk.run(["notify-send", "-e", "-a", I18n.t("UPDATES"), "-i", "system-reboot", "-t", "15000",
            "-A", "now=" + I18n.t(restart.what === "reboot" ? "RESTART" : "LOGOUT"), "-A", "later=" + I18n.t("LATER"), restartText, restart.names.join(", ")]);
    }
    Cmd {
        id: restartAsk
        onDone: out => {
            if (out.trim() !== "now") return;
            if (root.restart.what === "reboot") Quickshell.execDetached(["systemctl", "reboot"]);
            else Hyprland.dispatch("hl.dsp.exit()");
        }
    }
    function know(l: var): void {
        root.restart = l.restart ?? root.restart;
        root.desk = l.desk ?? [];
        root.repo = l.repo;
        root.aur = l.aur;
        root.flat = l.flat;
        root.snap = l.snap ?? [];
    }
    // What the last look found, shown at once when the interface starts
    FileView {
        path: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/qs-updates.json"
        printErrors: false
        // Not the restart: it may have been done since
        onLoaded: { try { root.know(Object.assign(JSON.parse(text()), { restart: null })); } catch (e) {} }
    }
    Cmd {
        id: restartLook
        onDone: out => { try { root.restart = JSON.parse(out); } catch (e) {} }
    }
    Component.onCompleted: restartLook.run([root.helper, "restart"])
    Timer { id: retry; interval: 300000; onTriggered: root.check() }
    // At the start (once the network is there), then every two hours
    Timer { interval: 15000; running: true; onTriggered: root.check() }
    Timer { interval: 7200000; running: true; repeat: true; onTriggered: root.check() }
    // Something was installed from elsewhere
    FileView { path: "/var/log/pacman.log"; preload: false; watchChanges: true; printErrors: false; onFileChanged: soon.restart() }
    Timer { id: soon; interval: 8000; onTriggered: root.check() }

    // Click on the icon: a notification asks first
    function ask(): void {
        if (root.running || root.total === 0) { ShellState.openControl("majs"); return; }
        if (question.running) return;
        const lines = root.desk.concat(root.repo, root.aur);
        const names = lines.map(l => l.split(" ")[0]).concat(root.flat, root.snap);
        question.run(["notify-send", "-e", "-a", I18n.t("UPDATES"), "-i", "system-software-update", "-t", "15000", "-A", "now=" + I18n.t("UPDATE"), "-A", "later=" + I18n.t("LATER"),
            root.total === 1 ? names[0] : I18n.t("X_UPDATES_AVAILABLE", [root.total]),
            root.total === 1 ? (lines[0] ?? "").split(" ").slice(1).join(" ").replace("->", "→")
                : names.slice(0, 8).join(", ") + (names.length > 8 ? "…" : "")]);
    }
    Cmd { id: question; onDone: out => { if (out.trim() === "now") root.start(); } }

    function start(): void {
        if (root.running) return;
        root.last = { state: "running", done: 0, total: root.total };
        Quickshell.execDetached(["setsid", "-f", root.helper, "run"]);
    }

    function why(f: var): string {
        switch (f.why) {
            case "NEEDED": return I18n.t("ERR_UPD_NEEDED_BY_X", [f.detail]);
            case "WAITS": return I18n.t("ERR_UPD_WAITS_X", [f.detail]);
            case "CONFLICT": return I18n.t("ERR_UPD_CONFLICT_X", [f.detail]);
            case "FILES": return I18n.t("ERR_UPD_FILE_X", [f.detail]);
            case "SIGNATURE": return I18n.t("ERR_UPD_SIGNATURE");
            case "DOWNLOAD": return I18n.t("ERR_UPD_DOWNLOAD");
            case "BUILD": return I18n.t("ERR_UPD_BUILD") + (f.detail ? " (" + f.detail + ")" : "");
            case "LOCKED": return I18n.t("ERR_UPD_LOCKED");
            case "SPACE": return I18n.t("ERR_UPD_SPACE");
            case "REFUSED": return I18n.t("ERR_UPD_REFUSED");
            case "LOCAL": return I18n.t("ERR_UPD_LOCAL_X", [f.detail]);
            case "BRANCH": return I18n.t("ERR_UPD_BRANCH");
            case "RUNNING": return I18n.t("ERR_UPD_RUNNING");
            case "STEP": return I18n.t("ERR_UPD_STEP");
        }
        return f.detail || I18n.t("ERR_OPERATION");
    }

    FileView {
        id: file
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/qs-updates.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try { root.last = JSON.parse(text()); } catch (e) { return; }
            if (root.last.state === "done" && !root.last.told) root.tell();
        }
    }
    // The file does not exist before the first run, and cannot be watched then
    Timer { interval: 1500; repeat: true; running: root.running; onTriggered: file.reload() }

    // The end: what was updated, and what was not with the reason. A click opens the page with all of it.
    function tell(): void {
        const plain = t => t.replace(/&/g, "&amp;").replace(/</g, "&lt;");
        const n = (root.last.updated ?? []).length;
        const lines = root.failed.slice(0, 4).map(f => "<b>" + plain(f.name) + "</b> — " + plain(root.why(f).slice(0, 90)));
        if (root.failed.length > 4) lines[3] = "+ " + (root.failed.length - 3) + "…";
        root.restart = root.last.restart ?? root.restart;
        if (root.restartText !== "") lines.push(root.restartText);
        const title = root.failed.length === 0 ? I18n.t("UPD_DONE_X", [n]) : I18n.t("UPD_DONE_X", [n]) + " · " + I18n.t("UPD_FAILED_X", [root.failed.length]);
        // With failures it stays until it is read
        Quickshell.execDetached(["sh", "-c", 'c=$(notify-send -a "$1" -i "$2" -u "$3" -A default="$1" "$4" "$5"); [ "$c" = default ] && exec qs ipc call control open majs',
            "sh", I18n.t("UPDATES"), root.failed.length ? "dialog-warning" : "system-software-update", root.failed.length ? "critical" : "normal", title, lines.join("<br>")]);
        Quickshell.execDetached([root.helper, "told"]);
        root.last = Object.assign({}, root.last, { told: true });
        root.check();
    }

    // qs ipc call updates ask | check | start | count
    IpcHandler {
        target: "updates"
        function ask(): void { root.ask(); }
        function check(): void { root.check(); }
        function start(): void { root.start(); }
        function count(): int { return root.total; }
    }
}
