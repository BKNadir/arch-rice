import QtQuick
import QtQuick.Controls.Basic
import Quickshell
import Quickshell.Io

// Gestionnaire de fichiers Quickshell : onglets, double panneau côte à côte,
// opérations courantes, corbeille, et partages réseau (SMB, NFS, SFTP, FTP, WebDAV, DAVS)
// via le backend GIO ~/.local/bin/qs-files. Fenêtre gérée par Hyprland (déplaçable,
// redimensionnable, épinglable comme toute fenêtre).
//   Super + E   |   qs ipc call files toggle | open | openPath <chemin/uri> | close | split
FloatingWindow {
    id: win

    readonly property bool open: ShellState.fileManagerOpen
    title: I18n.t("Fichiers")
    implicitWidth: 1320
    implicitHeight: 860
    color: "transparent"
    readonly property string helper: Quickshell.env("HOME") + "/.local/bin/qs-files"
    readonly property string homeUri: Quickshell.env("HOME") !== "" ? "file://" + Quickshell.env("HOME") : "file:///"

    // onglets : [{ title, left: snapshot, right: snapshot|null, split: bool, active: "left"|"right" }]
    property var tabs: []
    property int tabIndex: -1
    readonly property bool isSplit: tabIndex >= 0 && tabIndex < tabs.length ? !!tabs[tabIndex].split : false
    readonly property var activePane: paneB.active ? paneB : paneA
    readonly property var otherPane: paneB.active ? paneA : paneB

    property var places: []
    property var mounts: []
    property var clipboard: []
    property string clipMode: ""      // "" | "copy" | "cut"
    property bool busy: false
    property string opLabel: ""
    property var opAfter: null
    property string toast: ""
    property bool toastBad: false

    property var dialog: null         // { mode: mkdir|touch|rename, title, value, parentUri, target }
    property var confirmReq: null     // { title, text, button, action }
    property var contextMenu: null    // { pane, entry, x, y }
    property bool shareOpen: false
    property var shareForm: ({ scheme: "smb", host: "", path: "", user: "", password: "", domain: "", anonymous: false })

    // ---- Fenêtre ------------------------------------------------------------
    visible: open || card.opacity > 0.01

    IpcHandler {
        target: "files"
        function toggle(): void {
            if (ShellState.fileManagerOpen) win.close();
            else { ShellState.closeAll(); ShellState.fileManagerOpen = true; }
        }
        function open(): void {
            ShellState.closeAll();
            ShellState.fileManagerOpen = true;
        }
        function openPath(path: string): void {
            ShellState.closeAll();
            ShellState.fileManagerOpen = true;
            if (path !== "") Qt.callLater(() => win.openPath(path));
        }
        function close(): void { win.close(); }
        function split(): void { win.toggleSplit(); }
    }

    function close(): void {
        win.dialog = null;
        win.confirmReq = null;
        win.contextMenu = null;
        win.shareOpen = false;
        ShellState.fileManagerOpen = false;
    }
    function openPath(path: string): void {
        if (!win.open) { ShellState.closeAll(); ShellState.fileManagerOpen = true; }
        if (win.tabs.length === 0) win.newTab(path);
        else win.activePane.navigate(path, true);
    }

    onClosed: if (ShellState.fileManagerOpen) {
        win.dialog = null; win.confirmReq = null; win.contextMenu = null; win.shareOpen = false;
        ShellState.fileManagerOpen = false;
    }
    onOpenChanged: {
        if (open) {
            placesCmd.run([helper, "places"]);
            if (tabs.length === 0) newTab(homeUri);
            focusTimer.restart();
        } else {
            dialog = null; confirmReq = null; contextMenu = null; shareOpen = false;
            if (paneA.uri !== "") snapshotTab();
        }
    }
    Timer { id: focusTimer; interval: 70; onTriggered: card.forceActiveFocus() }

    // ---- Utilitaires --------------------------------------------------------
    function formatLocation(uri: string): string {
        if (!uri) return "";
        if (uri.startsWith("file://")) {
            try { return decodeURIComponent(uri.slice(7)) || "/"; } catch (e) { return uri.slice(7); }
        }
        return uri;
    }
    function locationLabel(uri: string): string {
        if (!uri) return "";
        if (uri === homeUri || uri === "file://" + Quickshell.env("HOME")) return I18n.t("Accueil");
        if (uri === "trash:///") return I18n.t("Corbeille");
        if (uri.startsWith("file://")) {
            const p = formatLocation(uri);
            if (p === "/") return I18n.t("Système");
            return p.replace(/\/+$/, "").split("/").pop() || "/";
        }
        return uri;
    }
    function humanSize(b: real): string {
        if (!b || b < 0) return "—";
        const u = ["o", "Ko", "Mo", "Go", "To"];
        let i = 0, n = b;
        while (n >= 1024 && i < u.length - 1) { n /= 1024; i++; }
        return (i === 0 ? Math.round(n) : n.toFixed(1)) + " " + I18n.t(u[i]);
    }
    function formatDate(ts: real): string {
        if (!ts) return "—";
        const d = new Date(ts * 1000);
        const p = n => (n < 10 ? "0" : "") + n;
        return p(d.getDate()) + "/" + p(d.getMonth() + 1) + "/" + d.getFullYear() + " " + p(d.getHours()) + ":" + p(d.getMinutes());
    }
    function focusRoot(): void { card.forceActiveFocus(); }
    function showToast(msg: string, bad: bool): void {
        toast = msg; toastBad = bad; toastTimer.restart();
    }
    Timer { id: toastTimer; interval: 2800; onTriggered: win.toast = "" }

    function iconFor(e): string {
        if (!e) return "󰈔";
        if (e.isSymlink) return "󰌷";
        if (e.isDir) return "󰉋";
        const m = e.mime ?? "", n = (e.name ?? "").toLowerCase();
        if (m.startsWith("image/")) return "󰋩";
        if (m.startsWith("video/")) return "󰕧";
        if (m.startsWith("audio/")) return "󰝚";
        if (m === "application/pdf") return "󰈦";
        if (/\.(zip|tar|gz|xz|zst|7z|rar|bz2|tgz)$/.test(n)) return "󰗄";
        if (/\.(sh|bash|zsh|run|exe|appimage)$/.test(n)) return "󰆍";
        if (/\.(lua|js|ts|py|rs|c|cpp|h|hpp|java|kt|go|json|xml|yaml|yml|toml|conf|ini|css|html|qml)$/.test(n)) return "󰅩";
        if (m.startsWith("text/")) return "󰈙";
        return "󰈔";
    }
    function colorFor(e): color {
        if (!e) return Theme.fgDim;
        if (e.isDir) return Theme.accent;
        if (e.isSymlink) return Theme.accent2;
        const m = e.mime ?? "", n = (e.name ?? "").toLowerCase();
        if (m.startsWith("image/")) return "#7fdcf0";
        if (m.startsWith("video/")) return "#c4a7ff";
        if (m.startsWith("audio/")) return Theme.good;
        if (m === "application/pdf") return Theme.bad;
        if (/\.(zip|tar|gz|xz|zst|7z|rar|bz2|tgz)$/.test(n)) return Theme.warn;
        if (/\.(sh|bash|zsh|run|exe|appimage)$/.test(n)) return Theme.good;
        if (/\.(lua|js|ts|py|rs|c|cpp|h|hpp|java|kt|go|json|xml|yaml|yml|toml|conf|ini|css|html|qml)$/.test(n)) return Theme.warn;
        return Theme.fgDim;
    }

    // ---- Onglets ------------------------------------------------------------
    function snapshotTab(): void {
        if (tabIndex < 0 || tabIndex >= tabs.length) return;
        const t = tabs[tabIndex];
        t.left = paneA.snapshot();
        if (t.split) t.right = paneB.snapshot();
        t.title = locationLabel(t.left.uri);
        tabs = tabs.slice();
    }
    function loadTab(i: int): void {
        const t = tabs[i];
        if (!t) return;
        tabIndex = i;
        paneA.restore(t.left);
        if (t.split) {
            paneB.restore(t.right ?? t.left);
            paneA.active = t.active !== "right";
            paneB.active = t.active === "right";
        } else {
            paneB.clear();
            paneA.active = true;
        }
    }
    function newTab(uri: string): void {
        if (tabIndex >= 0 && tabIndex < tabs.length) snapshotTab();
        const u = (uri && uri !== "") ? uri : homeUri;
        const snap = { uri: u, history: [], histIndex: -1, showHidden: false, filterText: "" };
        tabs = tabs.concat([{ title: locationLabel(u), left: snap, right: null, split: false, active: "left" }]);
        loadTab(tabs.length - 1);
        Qt.callLater(() => card.forceActiveFocus());
    }
    function switchTab(i: int): void {
        if (i === tabIndex || i < 0 || i >= tabs.length) return;
        snapshotTab();
        loadTab(i);
    }
    function closeTab(i: int): void {
        if (i < 0 || i >= tabs.length) return;
        if (tabs.length === 1) { win.close(); return; }
        if (i === tabIndex) snapshotTab();
        const old = tabIndex;
        const arr = tabs.slice();
        arr.splice(i, 1);
        tabs = arr;
        let next = old;
        if (old > i) next = old - 1;
        else if (old === i) next = Math.min(i, arr.length - 1);
        tabIndex = -1;
        loadTab(next);
    }
    function toggleSplit(): void {
        if (tabIndex < 0 || tabIndex >= tabs.length) return;
        snapshotTab();
        const t = tabs[tabIndex];
        t.split = !t.split;
        if (t.split) {
            const u = homeUri;
            t.right = { uri: u, history: [], histIndex: -1, showHidden: false, filterText: "" };
            t.active = "left";
            tabs = tabs.slice();
            paneB.restore(t.right);
            paneB.active = false;
            paneA.active = true;
        } else {
            t.right = null;
            t.active = "left";
            tabs = tabs.slice();
            paneB.clear();
            paneA.active = true;
            paneB.active = false;
        }
    }
    function setActivePane(which: string): void {
        if (which === "right" && !isSplit) return;
        paneA.active = which === "left";
        paneB.active = which === "right";
        if (tabIndex >= 0 && tabIndex < tabs.length) {
            const t = tabs[tabIndex];
            if (t.active !== which) { t.active = which; }
        }
    }
    function onPaneNavigated(pane): void {
        if (tabIndex < 0 || tabIndex >= tabs.length) return;
        const t = tabs[tabIndex];
        if (pane === paneA) { t.left = paneA.snapshot(); t.title = locationLabel(paneA.uri); }
        else if (pane === paneB) t.right = paneB.snapshot();
        tabs = tabs.slice();
    }

    // ---- Opérations ---------------------------------------------------------
    Cmd {
        id: opCmd
        onDone: (out, code) => {
            win.busy = false;
            let res = {};
            try { res = JSON.parse(out.trim()); } catch (e) { res = { ok: false, error: out || I18n.t("Erreur inconnue") }; }
            if (!res.ok) win.showToast(res.error || I18n.t("Échec de l'opération"), true);
            else if (win.opLabel !== "") win.showToast(win.opLabel, false);
            const after = win.opAfter;
            win.opAfter = null;
            win.opLabel = "";
            if (after) after(res);
            if (paneA.uri !== "") paneA.refresh();
            if (win.isSplit && paneB.uri !== "") paneB.refresh();
            placesCmd.run([win.helper, "places"]);
        }
    }
    function runOp(args: var, stdinData: string, okMsg: string, after: var): void {
        if (win.busy) { win.showToast(I18n.t("Opération en cours…"), true); return; }
        win.busy = true;
        win.opLabel = okMsg ?? "";
        win.opAfter = after ?? null;
        opCmd.run(args, stdinData ?? "");
    }
    function selectedUris(): var {
        return win.activePane ? win.activePane.selectedUris.slice() : [];
    }
    function actionCopy(cut: bool): void {
        const sel = selectedUris();
        if (sel.length === 0) { win.showToast(I18n.t("Aucun fichier sélectionné"), true); return; }
        win.clipboard = sel;
        win.clipMode = cut ? "cut" : "copy";
        win.showToast(cut ? I18n.t("%1 élément(s) coupé(s)", [sel.length]) : I18n.t("%1 élément(s) copié(s)", [sel.length]), false);
    }
    function actionPaste(): void {
        if (clipboard.length === 0) { win.showToast(I18n.t("Presse-papiers vide"), true); return; }
        const dest = activePane.uri;
        const move = clipMode === "cut";
        const items = clipboard.slice();
        runOp([helper, move ? "move" : "copy", dest].concat(items), "", move ? I18n.t("Élément(s) déplacé(s)") : I18n.t("Élément(s) copié(s)"), res => {
            if (res.ok && move) { win.clipboard = []; win.clipMode = ""; }
        });
    }
    function actionTransfer(move: bool): void {
        if (!isSplit) { win.showToast(I18n.t("Activez deux panneaux d'abord"), true); return; }
        const sel = selectedUris();
        if (sel.length === 0) { win.showToast(I18n.t("Aucun fichier sélectionné"), true); return; }
        const dest = otherPane.uri;
        if (!dest) return;
        runOp([helper, move ? "move" : "copy", dest].concat(sel), "",
              move ? I18n.t("Élément(s) déplacé(s) vers l'autre panneau") : I18n.t("Élément(s) copié(s) vers l'autre panneau"));
    }
    function actionRefresh(): void {
        if (activePane && activePane.uri !== "") activePane.refresh();
    }
    function actionDelete(): void {
        const sel = selectedUris();
        if (sel.length === 0) { win.showToast(I18n.t("Aucun fichier sélectionné"), true); return; }
        const inTrash = activePane.uri.startsWith("trash:///");
        if (inTrash) {
            confirmReq = {
                title: I18n.t("Supprimer définitivement ?"),
                text: I18n.t("%1 élément(s) seront supprimés définitivement.", [sel.length]),
                button: I18n.t("Supprimer"),
                action: () => runOp([helper, "remove"].concat(sel), "", I18n.t("Élément(s) supprimé(s)"))
            };
            return;
        }
        runOp([helper, "trash"].concat(sel), "", I18n.t("Élément(s) placé(s) dans la corbeille"));
    }
    function actionOpenSelected(): void {
        const sel = selectedUris();
        if (sel.length === 0 || !activePane) return;
        const e = activePane.entries.find(x => x.uri === sel[0]);
        if (e) openEntry(e, activePane);
    }
    function openEntry(entry, pane): void {
        if (!entry) return;
        if (entry.isDir) { pane.navigate(entry.uri, true); return; }
        Quickshell.execDetached([helper, "open", entry.uri]);
    }

    // ---- Dialogues ----------------------------------------------------------
    function openDialog(d): void {
        dialog = d;
        dialogField.text = d.value ?? "";
        Qt.callLater(() => dialogField.input.forceActiveFocus());
    }
    function submitDialog(): void {
        const d = dialog;
        if (!d) return;
        const value = dialogField.text.trim();
        if (value === "") return;
        if (d.mode === "mkdir") runOp([helper, "mkdir", d.parentUri, value], "", I18n.t("Dossier créé"));
        else if (d.mode === "touch") runOp([helper, "touch", d.parentUri, value], "", I18n.t("Fichier créé"));
        else if (d.mode === "rename") runOp([helper, "rename", d.target, value], "", I18n.t("Renommé"));
        dialog = null;
    }
    function promptNewFolder(): void {
        if (!activePane || activePane.uri === "") return;
        openDialog({ mode: "mkdir", title: I18n.t("Nouveau dossier"), value: I18n.t("Nouveau dossier"), parentUri: activePane.uri });
    }
    function promptNewFile(): void {
        if (!activePane || activePane.uri === "") return;
        openDialog({ mode: "touch", title: I18n.t("Nouveau fichier"), value: "nouveau.txt", parentUri: activePane.uri });
    }
    function promptRename(): void {
        const sel = selectedUris();
        if (sel.length !== 1 || !activePane) { win.showToast(I18n.t("Sélectionnez un seul élément"), true); return; }
        const e = activePane.entries.find(x => x.uri === sel[0]);
        if (e) openDialog({ mode: "rename", title: I18n.t("Renommer"), value: e.name, target: e.uri });
    }

    // ---- Partage réseau -----------------------------------------------------
    function schemeUri(): string {
        const f = shareForm;
        const host = (f.host ?? "").trim();
        if (host === "") return "";
        const user = (f.user ?? "").trim();
        const auth = user !== "" ? encodeURIComponent(user) + "@" : "";
        let path = (f.path ?? "").trim().replace(/^\/+/, "").replace(/\/+$/, "");
        const encPath = path.split("/").filter(x => x !== "").map(x => encodeURIComponent(x)).join("/");
        return f.scheme + "://" + auth + host + (encPath !== "" ? "/" + encPath : "");
    }
    function setShare(key: string, value): void {
        const next = {};
        for (const k in shareForm) next[k] = shareForm[k];
        next[key] = value;
        shareForm = next;
    }
    function openShareDialog(): void {
        shareForm = { scheme: "smb", host: "", path: "", user: "", password: "", domain: "", anonymous: false };
        shareOpen = true;
        Qt.callLater(() => shareHost.input.forceActiveFocus());
    }
    function submitMount(): void {
        const uri = schemeUri();
        if (uri === "") { win.showToast(I18n.t("Indique un serveur"), true); return; }
        const opts = {
            user: (shareForm.user ?? "").trim(),
            password: shareForm.password ?? "",
            domain: (shareForm.domain ?? "").trim(),
            anonymous: !!shareForm.anonymous
        };
        runOp([helper, "mount", uri], JSON.stringify(opts), I18n.t("Partage monté"), res => {
            if (res.ok) {
                shareOpen = false;
                activePane.navigate(uri, true);
            }
        });
    }
    function unmount(uri: string): void {
        runOp([helper, "unmount", uri], "", I18n.t("Partage déconnecté"), () => {
            placesCmd.run([helper, "places"]);
        });
    }

    // ---- Menu contextuel ----------------------------------------------------
    function openContext(pane, entry, x: real, y: real): void {
        contextMenu = { pane: pane, entry: entry, x: Math.min(x, card.width - 220), y: Math.min(y, card.height - 360) };
    }

    // ---- Clavier ------------------------------------------------------------
    function handleKey(event): void {
        if (!open) return;
        if (contextMenu) {
            if (event.key === Qt.Key_Escape) { contextMenu = null; event.accepted = true; }
            return;
        }
        if (dialog) {
            if (event.key === Qt.Key_Escape) { dialog = null; event.accepted = true; }
            return;
        }
        if (confirmReq) {
            if (event.key === Qt.Key_Escape) { confirmReq = null; event.accepted = true; }
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { const a = confirmReq.action; confirmReq = null; if (a) a(); event.accepted = true; }
            return;
        }
        if (shareOpen) {
            if (event.key === Qt.Key_Escape) { shareOpen = false; event.accepted = true; }
            return;
        }
        if (paneA.editing || paneB.editing) return;
        const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
        const alt = (event.modifiers & Qt.AltModifier) !== 0;
        const shift = (event.modifiers & Qt.ShiftModifier) !== 0;
        const key = event.key;
        if (key === Qt.Key_Escape) { win.close(); event.accepted = true; return; }
        if (ctrl && key === Qt.Key_T) { win.newTab(activePane.uri || homeUri); event.accepted = true; return; }
        if (ctrl && key === Qt.Key_W) { win.closeTab(win.tabIndex); event.accepted = true; return; }
        if (ctrl && key === Qt.Key_L) { activePane.focusLocation(); event.accepted = true; return; }
        if (ctrl && key === Qt.Key_H) { activePane.showHidden = !activePane.showHidden; activePane.refresh(); event.accepted = true; return; }
        if (ctrl && key === Qt.Key_A) { activePane.selectAll(); event.accepted = true; return; }
        if (ctrl && key === Qt.Key_C) { win.actionCopy(false); event.accepted = true; return; }
        if (ctrl && key === Qt.Key_X) { win.actionCopy(true); event.accepted = true; return; }
        if (ctrl && key === Qt.Key_V) { win.actionPaste(); event.accepted = true; return; }
        if (ctrl && shift && key === Qt.Key_N) { win.promptNewFolder(); event.accepted = true; return; }
        if (ctrl && key === Qt.Key_N) { win.promptNewFile(); event.accepted = true; return; }
        if (key === Qt.Key_F2) { win.promptRename(); event.accepted = true; return; }
        if (key === Qt.Key_Delete) { win.actionDelete(); event.accepted = true; return; }
        if (key === Qt.Key_F5) { win.actionRefresh(); event.accepted = true; return; }
        if (alt && key === Qt.Key_Left) { activePane.goBack(); event.accepted = true; return; }
        if (alt && key === Qt.Key_Right) { activePane.goForward(); event.accepted = true; return; }
        if (alt && key === Qt.Key_Up) { activePane.goUp(); event.accepted = true; return; }
        if (key === Qt.Key_Up) { activePane.moveCursor(-1); event.accepted = true; return; }
        if (key === Qt.Key_Down) { activePane.moveCursor(1); event.accepted = true; return; }
        if (key === Qt.Key_Return || key === Qt.Key_Enter) { win.actionOpenSelected(); event.accepted = true; return; }
    }

    // ---- Composants ---------------------------------------------------------
    component NavButton: MouseArea {
        id: nb
        property string glyph: ""
        property string tip: ""
        property bool enabled: true
        width: 30; height: 30
        hoverEnabled: true
        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        opacity: enabled ? 1 : 0.35
        Rectangle {
            anchors.fill: parent
            radius: 8
            color: nb.containsMouse && nb.enabled ? Theme.surfaceHi : "transparent"
        }
        Text {
            anchors.centerIn: parent
            text: nb.glyph
            color: Theme.fg
            font.family: Theme.iconFont
            font.pixelSize: 16
        }
    }

    component ToolButton: MouseArea {
        id: tb
        property string icon: ""
        property string label: ""
        property bool primary: false
        property bool active: false
        property bool enabled: true
        implicitWidth: label !== "" ? row.implicitWidth + 20 : 34
        implicitHeight: 32
        hoverEnabled: true
        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        opacity: enabled ? 1 : 0.4
        Rectangle {
            anchors.fill: parent
            radius: 8
            color: tb.primary ? Theme.accent : (tb.active ? Theme.accentSoft : tb.containsMouse && tb.enabled ? Theme.surfaceHi : Theme.surface)
            border.width: 1
            border.color: tb.primary ? "transparent" : (tb.active ? Theme.accentLine : Theme.border)
            scale: tb.pressed ? 0.95 : 1
            Behavior on color { ColorAnimation { duration: Theme.fast } }
            Behavior on scale { SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }
        }
        Row {
            id: row
            anchors.centerIn: parent
            spacing: 6
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: tb.icon
                color: tb.primary ? Theme.accentInk : (tb.active ? Theme.accent : Theme.fg)
                font.family: Theme.iconFont
                font.pixelSize: 15
            }
            Text {
                visible: tb.label !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: tb.label
                color: tb.primary ? Theme.accentInk : Theme.fg
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 2
                font.weight: Font.DemiBold
            }
        }
    }

    component FilePane: Rectangle {
        id: pane
        property var manager: null
        property var overlay: null
        property string uri: ""
        property var history: []
        property int histIndex: -1
        property var entries: []
        property var selectedUris: []
        property int cursorIndex: -1
        property bool showHidden: false
        property string filterText: ""
        property bool loading: false
        property string errorText: ""
        property real fsSize: 0
        property real fsFree: 0
        property bool active: false
        property string side: "left"

        readonly property bool editing: locField.input.activeFocus || filterField.input.activeFocus
        readonly property string title: manager ? manager.locationLabel(uri) : ""
        readonly property string locationText: manager ? manager.formatLocation(uri) : ""
        readonly property var shown: {
            const q = filterText.trim().toLowerCase();
            if (q === "") return entries;
            return entries.filter(e => ((e.displayName || e.name || "").toLowerCase().includes(q)));
        }
        readonly property real selSize: {
            let s = 0;
            for (const e of entries) if (selectedUris.includes(e.uri) && !e.isDir) s += (e.size || 0);
            return s;
        }

        radius: Theme.radius
        color: active ? Theme.surfaceHi : Theme.surface
        border.width: 1
        border.color: active ? Theme.accentLine : Theme.border
        clip: true

        function snapshot(): var {
            return {
                uri: uri,
                history: history.slice(),
                histIndex: histIndex,
                showHidden: showHidden,
                filterText: filterText
            };
        }
        function restore(s): void {
            if (!s) return;
            uri = s.uri || "";
            history = (s.history ?? []).slice();
            histIndex = s.histIndex ?? 0;
            showHidden = !!s.showHidden;
            filterText = s.filterText ?? "";
            filterField.text = filterText;
            locField.text = locationText;
            selectedUris = [];
            cursorIndex = -1;
            errorText = "";
            if (history.length === 0 || histIndex < 0) navigate(uri, true);
            else refresh();
        }
        function clear(): void {
            uri = ""; history = []; histIndex = -1; entries = []; selectedUris = [];
            filterText = ""; filterField.text = ""; locField.text = ""; errorText = ""; loading = false;
        }
        function navigate(u: string, push: bool): void {
            if (!u || u === "") return;
            errorText = "";
            selectedUris = [];
            cursorIndex = -1;
            filterText = "";
            filterField.text = "";
            if (push) {
                history = history.slice(0, histIndex + 1);
                if (history[histIndex] !== u) {
                    history.push(u);
                    histIndex = history.length - 1;
                }
            }
            uri = u;
            locField.text = manager ? manager.formatLocation(u) : u;
            refresh();
            if (manager) manager.onPaneNavigated(pane);
        }
        function refresh(): void {
            if (uri === "" || !manager) return;
            loading = true;
            listProc.run([manager.helper, "list", uri].concat(showHidden ? ["--hidden"] : []));
        }
        function goBack(): void {
            if (histIndex <= 0) return;
            histIndex -= 1;
            navigate(history[histIndex], false);
        }
        function goForward(): void {
            if (histIndex >= history.length - 1) return;
            histIndex += 1;
            navigate(history[histIndex], false);
        }
        function goUp(): void {
            const parent = parentUri;
            if (parent && parent !== "trash:///") navigate(parent, true);
        }
        function focusLocation(): void {
            locField.input.forceActiveFocus();
            locField.input.selectAll();
        }
        function isSelected(u: string): bool {
            return selectedUris.includes(u);
        }
        function selectSingle(e): void {
            selectedUris = [e.uri];
            cursorIndex = shown.findIndex(x => x.uri === e.uri);
        }
        function selectAll(): void {
            selectedUris = shown.map(e => e.uri);
            cursorIndex = shown.length - 1;
        }
        function moveCursor(delta: int): void {
            if (shown.length === 0) return;
            let i = cursorIndex + delta;
            if (i < 0) i = 0;
            if (i >= shown.length) i = shown.length - 1;
            cursorIndex = i;
            selectedUris = [shown[i].uri];
        }
        function clickEntry(e, index: int, mods: int): void {
            if (manager) manager.setActivePane(pane.side);
            const ctrl = (mods & Qt.ControlModifier) !== 0;
            const shift = (mods & Qt.ShiftModifier) !== 0;
            if (shift && cursorIndex >= 0 && cursorIndex < shown.length) {
                const a = Math.min(cursorIndex, index), b = Math.max(cursorIndex, index);
                const set = new Set(selectedUris);
                for (let i = a; i <= b; i++) set.add(shown[i].uri);
                selectedUris = Array.from(set);
            } else if (ctrl) {
                const arr = selectedUris.slice();
                const pos = arr.indexOf(e.uri);
                if (pos >= 0) arr.splice(pos, 1); else arr.push(e.uri);
                selectedUris = arr;
                cursorIndex = index;
            } else {
                selectedUris = [e.uri];
                cursorIndex = index;
            }
        }

        property string parentUri: ""

        Process {
            id: listProc
            property var targetPane: pane
            function run(args) {
                if (running) running = false;
                command = args;
                running = true;
            }
            stdout: StdioCollector {
                onStreamFinished: {
                    pane.loading = false;
                    let res = {};
                    try { res = JSON.parse(text.trim()); } catch (e) { res = { ok: false, error: I18n.t("Réponse invalide du gestionnaire de fichiers") }; }
                    if (!res.ok) {
                        pane.errorText = res.error || I18n.t("Impossible d'ouvrir ce dossier");
                        pane.entries = [];
                        return;
                    }
                    pane.errorText = "";
                    pane.uri = res.uri || pane.uri;
                    pane.parentUri = res.parent || "";
                    pane.entries = res.entries || [];
                    pane.fsSize = res.fsSize || 0;
                    pane.fsFree = res.fsFree || 0;
                    pane.locField.text = pane.manager ? pane.manager.formatLocation(pane.uri) : pane.uri;
                    // garde seulement les sélections encore présentes
                    const alive = new Set(pane.entries.map(e => e.uri));
                    pane.selectedUris = pane.selectedUris.filter(u => alive.has(u));
                    if (pane.cursorIndex >= pane.shown.length) pane.cursorIndex = pane.shown.length - 1;
                    if (pane.manager) pane.manager.onPaneNavigated(pane);
                }
            }
        }

        onActiveChanged: if (active) { /* l'anneau de bord suffit */ }

        // Barre de navigation
        Item {
            id: navBar
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: 8
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            height: 36

            NavButton { id: backBtn; glyph: "󰁍"; enabled: pane.histIndex > 0; onClicked: pane.goBack() }
            NavButton { id: fwdBtn; anchors.left: backBtn.right; glyph: "󰁔"; enabled: pane.histIndex < pane.history.length - 1; onClicked: pane.goForward() }
            NavButton { id: upBtn; anchors.left: fwdBtn.right; glyph: "󰁝"; enabled: pane.parentUri !== ""; onClicked: pane.goUp() }

            NavButton {
                id: hiddenBtn
                anchors.right: parent.right
                glyph: pane.showHidden ? "󰈉" : "󰈈"
                onClicked: { pane.showHidden = !pane.showHidden; pane.refresh(); }
            }
            CcField {
                id: filterField
                anchors.right: hiddenBtn.left
                anchors.rightMargin: 4
                width: 128
                height: 30
                placeholder: I18n.t("Filtrer…")
                input.onTextChanged: if (pane.filterText !== input.text) pane.filterText = input.text
            }
            CcField {
                id: locField
                anchors.left: upBtn.right
                anchors.leftMargin: 6
                anchors.right: filterField.left
                anchors.rightMargin: 6
                height: 30
                placeholder: I18n.t("Chemin ou adresse (smb://, nfs://, sftp://…)")
                onAccepted: t => { pane.navigate(t.trim(), true); if (pane.manager) pane.manager.focusRoot(); }
            }
        }

        // En-tête des colonnes
        Rectangle {
            id: columns
            anchors.top: navBar.bottom
            anchors.topMargin: 6
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            height: 24
            radius: 6
            color: Qt.rgba(1, 1, 1, 0.03)
            Text { x: 8; anchors.verticalCenter: parent.verticalCenter; text: I18n.t("Nom"); color: Theme.fgDim; font.family: Theme.font; font.pixelSize: Theme.fontSize - 3; font.weight: Font.DemiBold }
            Text { width: 78; horizontalAlignment: Text.AlignRight; anchors.right: dateCol.left; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; text: I18n.t("Taille"); color: Theme.fgDim; font.family: Theme.font; font.pixelSize: Theme.fontSize - 3; font.weight: Font.DemiBold }
            Text { id: dateCol; width: 126; horizontalAlignment: Text.AlignRight; anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; text: I18n.t("Modifié"); color: Theme.fgDim; font.family: Theme.font; font.pixelSize: Theme.fontSize - 3; font.weight: Font.DemiBold }
        }

        // Liste des fichiers
        ListView {
            id: list
            anchors.top: columns.bottom
            anchors.topMargin: 4
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: statusBar.top
            anchors.leftMargin: 6
            anchors.rightMargin: 6
            clip: true
            model: pane.shown
            spacing: 2
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: list.contentHeight > list.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }

            delegate: MouseArea {
                id: entryRow
                required property var modelData
                required property int index
                readonly property bool sel: pane.isSelected(modelData.uri)
                width: list.width
                height: 34
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onClicked: mouse => {
                    if (mouse.button === Qt.RightButton) {
                        if (!pane.isSelected(modelData.uri)) pane.selectSingle(modelData);
                        if (pane.manager) pane.manager.setActivePane(pane.side);
                        const p = entryRow.mapToItem(pane.overlay, mouse.x, mouse.y);
                        if (pane.manager) pane.manager.openContext(pane, modelData, p.x, p.y);
                    } else {
                        pane.clickEntry(modelData, index, mouse.modifiers);
                    }
                }
                onDoubleClicked: {
                    if (pane.manager) pane.manager.setActivePane(pane.side);
                    pane.manager.openEntry(modelData, pane);
                }
                Rectangle {
                    anchors.fill: parent
                    radius: 6
                    color: entryRow.sel ? Theme.accentSoft : entryRow.containsMouse ? Theme.surfaceHi : "transparent"
                    border.width: entryRow.sel && pane.active ? 1 : 0
                    border.color: Theme.accentLine
                    Behavior on color { ColorAnimation { duration: Theme.fast } }
                }
                Row {
                    anchors.left: parent.left
                    anchors.leftMargin: 8
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 22
                        text: pane.manager.iconFor(entryRow.modelData)
                        color: pane.manager.colorFor(entryRow.modelData)
                        font.family: Theme.iconFont
                        font.pixelSize: 17
                        horizontalAlignment: Text.AlignHCenter
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 22 - 8 - 78 - 126 - 32
                        text: entryRow.modelData.displayName || entryRow.modelData.name
                        elide: Text.ElideMiddle
                        color: Theme.fg
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize - 1
                    }
                    Text {
                        id: sizeCol
                        anchors.verticalCenter: parent.verticalCenter
                        width: 78
                        horizontalAlignment: Text.AlignRight
                        text: entryRow.modelData.isDir ? "" : pane.manager.humanSize(entryRow.modelData.size)
                        color: Theme.fgDim
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize - 2
                    }
                    Text {
                        id: dateColCell
                        anchors.verticalCenter: parent.verticalCenter
                        width: 126
                        horizontalAlignment: Text.AlignRight
                        text: pane.manager.formatDate(entryRow.modelData.mtime)
                        color: Theme.fgDim
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize - 3
                    }
                }
            }
        }

        // Vide / chargement / erreur
        Text {
            anchors.centerIn: parent
            visible: pane.loading
            text: "󰑓"
            color: Theme.accent
            font.family: Theme.iconFont
            font.pixelSize: 26
            RotationAnimation on rotation { running: pane.loading; loops: Animation.Infinite; from: 0; to: 360; duration: 900 }
        }
        Column {
            anchors.centerIn: parent
            width: Math.min(parent.width - 48, 360)
            spacing: 10
            visible: !pane.loading && pane.errorText !== ""
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "󰅖"; color: Theme.bad; font.family: Theme.iconFont; font.pixelSize: 28 }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: pane.errorText; color: Theme.fgDim; font.family: Theme.font; font.pixelSize: Theme.fontSize - 1; wrapMode: Text.WordWrap }
            CcButton { anchors.horizontalCenter: parent.horizontalCenter; text: I18n.t("Réessayer"); onClicked: pane.refresh() }
        }
        Text {
            anchors.centerIn: parent
            visible: !pane.loading && pane.errorText === "" && pane.entries.length === 0
            text: I18n.t("Dossier vide")
            color: Theme.fgDim
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
        }

        // Clic sur le fond du panneau : désélectionne et active le panneau
        MouseArea {
            anchors.fill: parent
            z: -1
            acceptedButtons: Qt.LeftButton
            onClicked: {
                pane.selectedUris = [];
                if (pane.manager) pane.manager.setActivePane(pane.side);
            }
        }

        // Barre d'état du panneau
        Item {
            id: statusBar
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            height: 26
            Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: pane.loading ? I18n.t("Chargement…")
                    : (pane.shown.length + " " + (pane.shown.length === 1 ? I18n.t("élément") : I18n.t("éléments")))
                      + (pane.selectedUris.length > 0 ? " · " + pane.selectedUris.length + " " + I18n.t("sélectionné(s)") + (pane.selSize > 0 ? " (" + pane.manager.humanSize(pane.selSize) + ")" : "") : "")
                color: Theme.fgDim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 3
            }
            Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: pane.fsSize > 0 ? I18n.t("%1 libres sur %2", [pane.manager.humanSize(pane.fsFree), pane.manager.humanSize(pane.fsSize)]) : ""
                color: Theme.fgDim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 3
            }
        }
    }

    // ---- Interface ------------------------------------------------------------
    Glass {
        id: card
        strong: true
        anchors.fill: parent
        radius: Theme.radiusLg
        focus: true
        opacity: win.open ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.med; easing.type: Easing.OutCubic } }
        Keys.onPressed: event => win.handleKey(event)

        // ---- En-tête
        Item {
            id: header
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 18
            anchors.rightMargin: 14
            height: 48

            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10
                Rectangle {
                    width: 30; height: 30; radius: 15
                    color: Theme.accentSoft
                    Text { anchors.centerIn: parent; text: "󰉋"; color: Theme.accent; font.family: Theme.iconFont; font.pixelSize: 16 }
                }
                Text { anchors.verticalCenter: parent.verticalCenter; text: I18n.t("Fichiers"); color: Theme.fg; font.family: Theme.font; font.pixelSize: Theme.fontSize + 3; font.weight: Font.DemiBold }
                Text { anchors.verticalCenter: parent.verticalCenter; visible: win.busy; text: "󰑓"; color: Theme.accent; font.family: Theme.iconFont; font.pixelSize: 15; RotationAnimation on rotation { running: win.busy; loops: Animation.Infinite; from: 0; to: 360; duration: 900 } }
                Text { anchors.verticalCenter: parent.verticalCenter; visible: win.busy && win.opLabel !== ""; text: win.opLabel; color: Theme.fgDim; font.family: Theme.font; font.pixelSize: Theme.fontSize - 2 }
            }

            MouseArea {
                id: closeBtn
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: 34; height: 34
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: win.close()
                Rectangle { anchors.fill: parent; radius: 17; color: closeBtn.containsMouse ? Theme.surfaceHi : "transparent" }
                Text { anchors.centerIn: parent; text: "󰅖"; color: Theme.fg; font.family: Theme.iconFont; font.pixelSize: 17 }
            }
        }

        // ---- Onglets
        Item {
            id: tabBar
            anchors.top: header.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            height: 38

            ListView {
                id: tabList
                anchors.left: parent.left
                anchors.right: newTabBtn.left
                anchors.rightMargin: 6
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                orientation: ListView.Horizontal
                spacing: 4
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: win.tabs
                delegate: Rectangle {
                    id: tabItem
                    required property var modelData
                    required property int index
                    readonly property bool current: index === win.tabIndex
                    width: Math.min(220, tabLabel.implicitWidth + 56)
                    height: 34
                    radius: 9
                    color: current ? Theme.accentSoft : tabMouse.containsMouse ? Theme.surfaceHi : Theme.surface
                    border.width: 1
                    border.color: current ? Theme.accentLine : Theme.border
                    MouseArea {
                        id: tabMouse
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: mouse => {
                            if (mouse.button === Qt.MiddleButton) win.closeTab(index);
                            else win.switchTab(index);
                        }
                    }
                    Row {
                        anchors.left: parent.left
                        anchors.leftMargin: 10
                        anchors.right: tabClose.left
                        anchors.rightMargin: 2
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        Text { anchors.verticalCenter: parent.verticalCenter; text: "󰉋"; color: current ? Theme.accent : Theme.fgDim; font.family: Theme.iconFont; font.pixelSize: 14 }
                        Text {
                            id: tabLabel
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, 150)
                            text: modelData.title || I18n.t("Fichiers")
                            elide: Text.ElideMiddle
                            color: Theme.fg
                            font.family: Theme.font
                            font.pixelSize: Theme.fontSize - 1
                            font.weight: current ? Font.DemiBold : Font.Normal
                        }
                    }
                    MouseArea {
                        id: tabClose
                        anchors.right: parent.right
                        anchors.rightMargin: 4
                        anchors.verticalCenter: parent.verticalCenter
                        width: 22; height: 22
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: win.closeTab(index)
                        Rectangle { anchors.fill: parent; radius: 11; color: tabClose.containsMouse ? Theme.surfaceHi : "transparent" }
                        Text { anchors.centerIn: parent; text: "󰅖"; color: Theme.fgDim; font.family: Theme.iconFont; font.pixelSize: 11 }
                    }
                }
            }
            ToolButton {
                id: newTabBtn
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                icon: "󰐕"
                label: ""
                onClicked: win.newTab(win.activePane && win.activePane.uri !== "" ? win.activePane.uri : win.homeUri)
            }
        }

        // ---- Barre d'outils
        Item {
            id: toolbar
            anchors.top: tabBar.bottom
            anchors.topMargin: 8
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            implicitHeight: flow.implicitHeight
            height: implicitHeight

            Flow {
                id: flow
                width: parent.width
                spacing: 6
                ToolButton { icon: "󰕘"; label: I18n.t("Deux panneaux"); active: win.isSplit; primary: win.isSplit; onClicked: win.toggleSplit() }
                ToolButton { icon: "󰉋"; label: I18n.t("Nouveau dossier"); onClicked: win.promptNewFolder() }
                ToolButton { icon: "󰈔"; label: I18n.t("Nouveau fichier"); onClicked: win.promptNewFile() }
                ToolButton { icon: "󰆏"; label: I18n.t("Copier"); onClicked: win.actionCopy(false) }
                ToolButton { icon: "󰆐"; label: I18n.t("Couper"); onClicked: win.actionCopy(true) }
                ToolButton { icon: "󰆒"; label: I18n.t("Coller"); enabled: win.clipboard.length > 0; onClicked: win.actionPaste() }
                ToolButton { icon: "󰁔"; label: I18n.t("Copier vers l'autre"); enabled: win.isSplit; onClicked: win.actionTransfer(false) }
                ToolButton { icon: "󰑮"; label: I18n.t("Déplacer vers l'autre"); enabled: win.isSplit; onClicked: win.actionTransfer(true) }
                ToolButton { icon: "󰏫"; label: I18n.t("Renommer"); onClicked: win.promptRename() }
                ToolButton { icon: "󰩹"; label: I18n.t("Supprimer"); onClicked: win.actionDelete() }
                ToolButton { icon: "󰖟"; label: I18n.t("Partage réseau"); onClicked: win.openShareDialog() }
                ToolButton { icon: "󰑓"; label: I18n.t("Actualiser"); onClicked: win.actionRefresh() }
            }
        }

        // ---- Contenu : barre latérale + panneaux
        Item {
            id: content
            anchors.top: toolbar.bottom
            anchors.topMargin: 8
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: statusRoot.top
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            anchors.bottomMargin: 6

            // Barre latérale
            Rectangle {
                id: sidebar
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 194
                radius: Theme.radius
                color: Theme.surface
                border.width: 1
                border.color: Theme.border

                Flickable {
                    anchors.fill: parent
                    anchors.margins: 6
                    contentHeight: sideCol.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    Column {
                        id: sideCol
                        width: parent.width
                        spacing: 2

                        Text { leftPadding: 8; topPadding: 4; bottomPadding: 4; text: I18n.t("Accès rapide"); color: Theme.fgDim; font.family: Theme.font; font.pixelSize: Theme.fontSize - 3; font.weight: Font.DemiBold; font.capitalization: Font.AllUppercase; font.letterSpacing: 0.5 }
                        Repeater {
                            model: win.places
                            delegate: Rectangle {
                                id: sideItem
                                required property var modelData
                                readonly property bool cur: win.activePane && win.activePane.uri === modelData.uri
                                width: sideCol.width
                                height: 32
                                radius: 7
                                color: cur ? Theme.accentSoft : sideMouse.containsMouse ? Theme.surfaceHi : "transparent"
                                border.width: cur ? 1 : 0
                                border.color: Theme.accentLine
                                Row {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 8
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 18
                                        horizontalAlignment: Text.AlignHCenter
                                        text: ({ home: "󰋜", desktop: "󰍹", documents: "󰈙", download: "󰇚", music: "󰝚", pictures: "󰋩", videos: "󰕧", root: "󰋊", trash: "󰩹" })[modelData.id] ?? "󰉋"
                                        color: cur ? Theme.accent : Theme.fgDim
                                        font.family: Theme.iconFont
                                        font.pixelSize: 14
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: I18n.t(modelData.label)
                                        color: Theme.fg
                                        font.family: Theme.font
                                        font.pixelSize: Theme.fontSize - 1
                                        font.weight: cur ? Font.DemiBold : Font.Normal
                                    }
                                }
                                MouseArea {
                                    id: sideMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: if (win.activePane) win.activePane.navigate(modelData.uri, true)
                                }
                            }
                        }

                        Rectangle { width: parent.width; height: 1; color: Theme.border; visible: win.mounts.length > 0 || true }
                        ToolButton {
                            width: sideCol.width
                            icon: "󰖟"
                            label: I18n.t("Partages réseau…")
                            onClicked: win.openShareDialog()
                        }
                        Repeater {
                            model: win.mounts
                            delegate: Rectangle {
                                id: mountItem
                                required property var modelData
                                width: sideCol.width
                                height: 32
                                radius: 7
                                color: mountMouse.containsMouse ? Theme.surfaceHi : "transparent"
                                Row {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 8
                                    anchors.right: parent.right
                                    anchors.rightMargin: 4
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 6
                                    Text { anchors.verticalCenter: parent.verticalCenter; text: "󰖟"; color: Theme.accent2; font.family: Theme.iconFont; font.pixelSize: 14 }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - 18 - 6 - unmountBtn.width - 10
                                        text: modelData.label
                                        elide: Text.ElideRight
                                        color: Theme.fg
                                        font.family: Theme.font
                                        font.pixelSize: Theme.fontSize - 1
                                    }
                                    MouseArea {
                                        id: unmountBtn
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 22; height: 22
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        opacity: mountMouse.containsMouse ? 1 : 0
                                        Text { anchors.centerIn: parent; text: "󰗽"; color: Theme.fgDim; font.family: Theme.iconFont; font.pixelSize: 13 }
                                        onClicked: win.unmount(modelData.uri)
                                    }
                                }
                                MouseArea {
                                    id: mountMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: if (win.activePane) win.activePane.navigate(modelData.uri, true)
                                }
                            }
                        }
                    }
                }
            }

            // Panneaux
            Row {
                id: panesRow
                anchors.left: sidebar.right
                anchors.leftMargin: 8
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.right: parent.right
                spacing: 8

                FilePane {
                    id: paneA
                    manager: win
                    overlay: overlayLayer
                    side: "left"
                    width: win.isSplit ? (panesRow.width - panesRow.spacing) / 2 : panesRow.width
                    height: panesRow.height
                    active: true
                }
                FilePane {
                    id: paneB
                    manager: win
                    overlay: overlayLayer
                    side: "right"
                    visible: win.isSplit
                    width: win.isSplit ? (panesRow.width - panesRow.spacing) / 2 : 0
                    height: panesRow.height
                    active: false
                }
            }
        }

        // ---- Barre d'état générale
        Item {
            id: statusRoot
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            height: 26
            Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: win.toast
                visible: win.toast !== ""
                color: win.toastBad ? Theme.bad : Theme.good
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 2
                elide: Text.ElideRight
                width: parent.width - clipLabel.width - 16
            }
            Text {
                id: clipLabel
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: win.clipboard.length > 0 ? (win.clipMode === "cut" ? I18n.t("Presse-papiers : %1 à déplacer", [win.clipboard.length]) : I18n.t("Presse-papiers : %1 à copier", [win.clipboard.length])) : ""
                color: Theme.fgDim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 3
            }
        }

        // ---- Couche des menus/dialogues
        Item {
            id: overlayLayer
            anchors.fill: parent
            z: 50

            // Menu contextuel
            Item {
                visible: win.contextMenu !== null
                anchors.fill: parent
                MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton; onClicked: win.contextMenu = null }
                Rectangle {
                    visible: win.contextMenu !== null
                    x: win.contextMenu ? win.contextMenu.x : 0
                    y: win.contextMenu ? win.contextMenu.y : 0
                    width: 210
                    height: menuCol.implicitHeight + 12
                    radius: 10
                    color: Theme.oled ? "#16161c" : "#22232e"
                    border.width: 1
                    border.color: Theme.borderHi
                    Column {
                        id: menuCol
                        x: 6; y: 6
                        width: parent.width - 12
                        spacing: 1
                        component MenuItem: Rectangle {
                            id: mi
                            property string icon: ""
                            property string label: ""
                            property bool danger: false
                            property bool enabled: true
                            width: menuCol.width
                            height: 30
                            radius: 6
                            color: miMouse.containsMouse && enabled ? Theme.surfaceHi : "transparent"
                            opacity: enabled ? 1 : 0.35
                            Row {
                                anchors.left: parent.left; anchors.leftMargin: 8; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                                Text { anchors.verticalCenter: parent.verticalCenter; text: mi.icon; color: mi.danger ? Theme.bad : Theme.fg; font.family: Theme.iconFont; font.pixelSize: 13 }
                                Text { anchors.verticalCenter: parent.verticalCenter; text: mi.label; color: mi.danger ? Theme.bad : Theme.fg; font.family: Theme.font; font.pixelSize: Theme.fontSize - 2 }
                            }
                            MouseArea {
                                id: miMouse
                                anchors.fill: parent
                                enabled: mi.enabled
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    const e = win.contextMenu ? win.contextMenu.entry : null;
                                    win.contextMenu = null;
                                    if (e) mi.activated(e);
                                }
                            }
                            signal activated(var entry)
                        }
                        MenuItem { icon: "󰈑"; label: I18n.t("Ouvrir"); onActivated: e => win.openEntry(e, win.activePane) }
                        MenuItem { icon: "󰆏"; label: I18n.t("Copier"); onActivated: e => { win.activePane.selectSingle(e); win.actionCopy(false); } }
                        MenuItem { icon: "󰆐"; label: I18n.t("Couper"); onActivated: e => { win.activePane.selectSingle(e); win.actionCopy(true); } }
                        MenuItem { icon: "󰆒"; label: I18n.t("Coller"); enabled: win.clipboard.length > 0; onActivated: e => { win.actionPaste(); } }
                        Rectangle { width: menuCol.width; height: 1; color: Theme.border }
                        MenuItem { icon: "󰁔"; label: I18n.t("Copier vers l'autre panneau"); enabled: win.isSplit; onActivated: e => { win.activePane.selectSingle(e); win.actionTransfer(false); } }
                        MenuItem { icon: "󰑮"; label: I18n.t("Déplacer vers l'autre panneau"); enabled: win.isSplit; onActivated: e => { win.activePane.selectSingle(e); win.actionTransfer(true); } }
                        Rectangle { width: menuCol.width; height: 1; color: Theme.border }
                        MenuItem { icon: "󰏫"; label: I18n.t("Renommer"); onActivated: e => { win.activePane.selectSingle(e); win.promptRename(); } }
                        MenuItem { icon: "󰩹"; label: I18n.t("Supprimer"); danger: true; onActivated: e => { win.activePane.selectSingle(e); win.actionDelete(); } }
                        Rectangle { width: menuCol.width; height: 1; color: Theme.border }
                        MenuItem { icon: "󰉋"; label: I18n.t("Nouveau dossier"); onActivated: e => win.promptNewFolder() }
                        MenuItem { icon: "󰈔"; label: I18n.t("Nouveau fichier"); onActivated: e => win.promptNewFile() }
                        MenuItem { icon: "󰑓"; label: I18n.t("Actualiser"); onActivated: e => win.actionRefresh() }
                    }
                }
            }

            // Dialogue nouveau dossier / fichier / renommer
            Rectangle {
                visible: win.dialog !== null
                anchors.fill: parent
                color: Qt.rgba(0, 0, 0, 0.45)
                MouseArea { anchors.fill: parent }
                Glass {
                    anchors.centerIn: parent
                    width: Math.min(parent.width - 60, 460)
                    height: dialogCol.implicitHeight + 36
                    strong: true
                    radius: Theme.radius + 4
                    Column {
                        id: dialogCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 18
                        spacing: 12
                        Text {
                            text: win.dialog ? win.dialog.title : ""
                            color: Theme.fg
                            font.family: Theme.font
                            font.pixelSize: Theme.fontSize + 2
                            font.weight: Font.DemiBold
                        }
                        CcField {
                            id: dialogField
                            width: parent.width
                            placeholder: I18n.t("Nom")
                            onAccepted: win.submitDialog()
                        }
                        Row {
                            anchors.right: parent.right
                            spacing: 8
                            CcButton { text: I18n.t("Annuler"); onClicked: win.dialog = null }
                            CcButton { text: I18n.t("Valider"); primary: true; onClicked: win.submitDialog() }
                        }
                    }
                }
            }

            // Confirmation suppression définitive
            Rectangle {
                visible: win.confirmReq !== null
                anchors.fill: parent
                color: Qt.rgba(0, 0, 0, 0.45)
                MouseArea { anchors.fill: parent }
                Glass {
                    anchors.centerIn: parent
                    width: Math.min(parent.width - 60, 440)
                    height: confirmCol.implicitHeight + 36
                    strong: true
                    radius: Theme.radius + 4
                    Column {
                        id: confirmCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 18
                        spacing: 12
                        Text { text: win.confirmReq ? win.confirmReq.title : ""; color: Theme.fg; font.family: Theme.font; font.pixelSize: Theme.fontSize + 2; font.weight: Font.DemiBold }
                        Text { width: parent.width; wrapMode: Text.WordWrap; text: win.confirmReq ? win.confirmReq.text : ""; color: Theme.fgDim; font.family: Theme.font; font.pixelSize: Theme.fontSize - 1 }
                        Row {
                            anchors.right: parent.right
                            spacing: 8
                            CcButton { text: I18n.t("Annuler"); onClicked: win.confirmReq = null }
                            CcButton { text: win.confirmReq ? win.confirmReq.button : I18n.t("Supprimer"); danger: true; onClicked: { const a = win.confirmReq ? win.confirmReq.action : null; win.confirmReq = null; if (a) a(); } }
                        }
                    }
                }
            }

            // Dialogue partage réseau
            Rectangle {
                visible: win.shareOpen
                anchors.fill: parent
                color: Qt.rgba(0, 0, 0, 0.45)
                MouseArea { anchors.fill: parent }
                Glass {
                    anchors.centerIn: parent
                    width: Math.min(parent.width - 60, 560)
                    height: shareCol.implicitHeight + 36
                    strong: true
                    radius: Theme.radius + 4
                    Column {
                        id: shareCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 18
                        spacing: 10
                        Text { text: I18n.t("Monter un partage réseau"); color: Theme.fg; font.family: Theme.font; font.pixelSize: Theme.fontSize + 2; font.weight: Font.DemiBold }
                        Row {
                            spacing: 6
                            Repeater {
                                model: ["smb", "nfs", "sftp", "ftp", "dav", "davs"]
                                delegate: MouseArea {
                                    required property string modelData
                                    width: 62; height: 30
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: win.setShare("scheme", modelData)
                                    Rectangle {
                                        anchors.fill: parent
                                        radius: 8
                                        color: win.shareForm.scheme === modelData ? Theme.accent : Theme.surface
                                        border.width: 1
                                        border.color: win.shareForm.scheme === modelData ? "transparent" : Theme.border
                                        Text { anchors.centerIn: parent; text: modelData.toUpperCase(); color: win.shareForm.scheme === modelData ? Theme.accentInk : Theme.fg; font.family: Theme.font; font.pixelSize: Theme.fontSize - 2; font.weight: Font.DemiBold }
                                    }
                                }
                            }
                        }
                        Row {
                            width: parent.width
                            spacing: 8
                            CcField { id: shareHost; width: parent.width * 0.52; placeholder: I18n.t("Serveur (ex. nas.local)"); text: win.shareForm.host; onTextChanged: if (win.shareForm.host !== text) win.setShare("host", text) }
                            CcField { width: parent.width * 0.48 - 8; placeholder: I18n.t("Partage / chemin (ex. public)"); text: win.shareForm.path; onTextChanged: if (win.shareForm.path !== text) win.setShare("path", text) }
                        }
                        Row {
                            width: parent.width
                            spacing: 8
                            CcField { width: parent.width * 0.31; placeholder: I18n.t("Utilisateur"); text: win.shareForm.user; onTextChanged: if (win.shareForm.user !== text) win.setShare("user", text) }
                            CcField { width: parent.width * 0.38; placeholder: I18n.t("Mot de passe"); password: true; text: win.shareForm.password; onTextChanged: if (win.shareForm.password !== text) win.setShare("password", text) }
                            CcField { width: parent.width * 0.31 - 16; placeholder: I18n.t("Domaine"); text: win.shareForm.domain; onTextChanged: if (win.shareForm.domain !== text) win.setShare("domain", text) }
                        }
                        Row {
                            width: parent.width
                            spacing: 8
                            Toggle { anchors.verticalCenter: parent.verticalCenter; checked: win.shareForm.anonymous; onToggled: win.setShare("anonymous", !win.shareForm.anonymous) }
                            Text { anchors.verticalCenter: parent.verticalCenter; text: I18n.t("Connexion anonyme"); color: Theme.fg; font.family: Theme.font; font.pixelSize: Theme.fontSize - 1 }
                            Text { anchors.verticalCenter: parent.verticalCenter; text: win.schemeUri(); color: Theme.fgDim; font.family: Theme.iconFont; font.pixelSize: Theme.fontSize - 3; elide: Text.ElideMiddle; width: Math.min(implicitWidth, parent.width * 0.5) }
                        }
                        Row {
                            anchors.right: parent.right
                            spacing: 8
                            CcButton { text: I18n.t("Annuler"); onClicked: win.shareOpen = false }
                            CcButton { text: I18n.t("Monter"); primary: true; busy: win.busy; onClicked: win.submitMount() }
                        }
                    }
                }
            }
        }
    }

    // ---- Processus auxiliaires ------------------------------------------------
    Process {
        id: placesCmd
        function run(args) {
            if (running) running = false;
            command = args;
            running = true;
        }
        stdout: StdioCollector {
            onStreamFinished: {
                let res = {};
                try { res = JSON.parse(text.trim()); } catch (e) { return; }
                if (!res.ok) return;
                win.places = res.places || [];
                win.mounts = res.mounts || [];
                if (win.tabs.length === 0 && win.open) {
                    const home = win.places.find(p => p.id === "home");
                    win.newTab(home ? home.uri : win.homeUri);
                }
            }
        }
    }
}
