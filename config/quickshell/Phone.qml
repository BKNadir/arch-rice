pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// The phone, as the my-phone daemon publishes it (JSON lines on its socket).
Singleton {
    id: root

    property var topics: ({})
    readonly property bool online: socket.connected
    readonly property var phone: topics.phone ?? null
    readonly property bool connected: phone?.connected ?? false
    readonly property var media: topics.media ?? null
    readonly property var battery: topics.battery ?? null
    readonly property string hotspot: topics.hotspot?.state ?? "off"      // off, asking, joining, on
    readonly property bool hotspotBusy: hotspot === "asking" || hotspot === "joining"

    // Messages, notifications, photos… come through the internet, unlike the rest.
    readonly property bool linked: topics.linked ?? false
    readonly property var settings: topics.settings ?? ({})
    property bool ringing: false
    property string tab: "home"     // the panel's: home, messages, notifications, people, photos
    onLinkedChanged: if (!linked) ringing = false

    property string error: ""
    property int lastId: 0
    property var waiting: ({})      // request id → callback(error)

    // Runs a daemon command; `done` gets "" or the localized reason of the failure.
    function run(name: string, value: var, done: var): void {
        root.error = "";
        if (!socket.connected) {
            root.error = I18n.t("Le service My Phone ne répond pas");
            return;
        }
        const id = ++root.lastId;
        root.waiting[id] = done ?? null;
        socket.write(JSON.stringify({ id: id, do: name, value: value ?? null }) + "\n");
        socket.flush();
    }

    // The daemon speaks English; its usual refusals are shown in the interface's language.
    readonly property var reasons: [
        ["is in airplane mode", "Le mode avion du téléphone est activé"],
        ["no SIM card", "Le téléphone n'a pas de carte SIM"],
        ["no network", "Le téléphone n'a pas de réseau"],
        ["was not sent", "Le message n'a pas été envoyé"],
        ["refused on the phone", "Refusé sur le téléphone"],
        ["needs a permission", "Le téléphone demande une autorisation : ouvrez l'application de liaison sur le téléphone"],
        ["over mobile data", "Le téléphone ne synchronise pas en données mobiles"],
        ["phone is locked", "Le téléphone est verrouillé"],
        ["not on the relay", "Le téléphone est hors ligne"],
        ["could not do it", "Le téléphone n'a pas pu le faire"],
        ["does not offer this", "Le téléphone ne propose pas cette fonction"],
        ["did not send the photo", "Le téléphone n'a pas envoyé la photo"],
        ["airplane mode", "Le mode avion du téléphone est activé"],
        ["data saver", "L'économiseur de données du téléphone est activé"],
        ["mobile plan", "Le forfait mobile n'autorise pas le partage"],
        ["SIM card", "La carte SIM du téléphone n'est pas prête"],
        ["may be on already", "Le partage n'a pas démarré : il est peut-être déjà allumé sur le téléphone"],
        ["not trust", "Le téléphone n'a pas autorisé ce PC"],
        ["not linked", "Ce PC n'est pas encore lié au téléphone"],
        ["keyring is locked", "Le trousseau de clés est verrouillé"],
        ["did not show up", "Le réseau du téléphone est introuvable"],
        ["refused the connection", "Le réseau du téléphone a refusé la connexion"],
        ["Bluetooth", "Le téléphone ne répond pas en Bluetooth"],
        ["did not answer", "Le téléphone ne répond pas"],
        ["no phone", "Aucun téléphone appairé"]
    ]
    function explain(text: string): string {
        const known = reasons.find(r => text.includes(r[0]));
        return known ? I18n.t(known[1]) : I18n.t("Le téléphone a répondu : %1", [text]);
    }

    function toggleHotspot(): void {
        if (!hotspotBusy) run(hotspot === "on" ? "hotspot.off" : "hotspot.on");
    }

    function toggleRinging(): void {
        const on = !ringing;
        run("phone.ring", on, reason => { if (reason === "") root.ringing = on; });
    }

    // The same number, written the national or the international way.
    function sameNumber(a: string, b: string): bool {
        const end = n => n.replace(/\D/g, "").slice(-9);
        return a === b || (end(a).length >= 7 && end(a) === end(b));
    }
    // "14:05" today, "12/03" this year, "12/03/25" before.
    function when(time: var): string {
        const date = new Date(time ?? 0), now = new Date();
        if (date.toDateString() === now.toDateString()) return Qt.formatTime(date, "HH:mm");
        return Qt.formatDate(date, date.getFullYear() === now.getFullYear() ? "dd/MM" : "dd/MM/yy");
    }
    function lasting(seconds: int): string {
        return seconds < 60 ? I18n.t("%1 s", [seconds]) : I18n.t("%1 min", [Math.round(seconds / 60)]);
    }

    function receive(line: string): void {
        let message;
        try { message = JSON.parse(line); } catch (e) { return; }
        if (message.state !== undefined) {
            topics = message.state;
        } else if (message.topic !== undefined) {
            topics = Object.assign({}, topics, { [message.topic]: message.value });
        } else if (message.id !== undefined) {
            const reason = message.error ? explain(message.error) : "";
            if (reason !== "") error = reason;
            const done = waiting[message.id];
            delete waiting[message.id];
            if (done) done(reason);
        }
    }

    Socket {
        id: socket
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/my-phone.sock"
        connected: true
        parser: SplitParser { onRead: line => root.receive(line) }
        onConnectedChanged: if (!connected) { root.topics = {}; root.waiting = {}; }
    }

    // Starts the daemon when nobody answers. It is detached: restarting the shell must not cut the hotspot.
    Timer {
        interval: 3000
        running: !socket.connected
        repeat: true
        onTriggered: {
            Quickshell.execDetached(["sh", "-c", "command -v my-phone >/dev/null && exec my-phone >/dev/null 2>&1"]);
            retry.restart();
        }
    }
    Timer { id: retry; interval: 700; onTriggered: if (!socket.connected) socket.connected = true }

    // qs ipc call phone hotspot | status | open <tab>
    IpcHandler {
        target: "phone"
        function hotspot(): void { root.toggleHotspot(); }
        function open(tab: string): void { root.tab = tab; ShellState.panel = "phone"; }
        function status(): string { return JSON.stringify({ online: root.online, connected: root.connected, hotspot: root.hotspot }); }
    }
}
