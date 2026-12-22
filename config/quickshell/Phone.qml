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

    // qs ipc call phone hotspot | status
    IpcHandler {
        target: "phone"
        function hotspot(): void { root.toggleHotspot(); }
        function status(): string { return JSON.stringify({ online: root.online, connected: root.connected, hotspot: root.hotspot }); }
    }
}
