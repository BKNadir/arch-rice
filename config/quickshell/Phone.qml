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
    // What plays on the phone. Bluetooth tells of one player, when the phone's own list is not there.
    readonly property var players: {
        const known = topics.players ?? [], media = topics.media;
        if (known.length > 0) return known;
        return connected && media?.title ? [{ key: "", title: media.title, artist: media.artist, playing: media.playing }] : [];
    }
    // Whether its music is heard on this computer rather than on the phone or its headset.
    readonly property bool soundHere: topics.sound?.here ?? false
    property bool soundMoving: false
    readonly property var battery: topics.battery ?? null
    readonly property string hotspot: topics.hotspot?.state ?? "off"      // off, asking, joining, on
    readonly property bool hotspotBusy: hotspot === "asking" || hotspot === "joining"

    // Messages, notifications, photos… come through the internet, unlike the rest.
    readonly property bool linked: topics.linked ?? false
    readonly property var settings: topics.settings ?? ({})
    // Linking this computer to the phone: none, linked, or the step in progress.
    readonly property var setup: topics.setup ?? ({})
    readonly property bool unlinked: setup.state !== undefined && setup.state !== "linked"
    property bool ringing: false
    property string tab: "home"     // the panel's: home, messages, notifications, people, photos, apps
    onLinkedChanged: if (!linked) ringing = false

    // The phone's screen and apps in windows: closed, connecting, accept (on the phone), open, failed.
    readonly property var screen: topics.screen ?? ({})
    readonly property bool screenBusy: screen.state === "connecting" || screen.state === "accept"
    readonly property var transfer: topics.transfer ?? null
    // Where the daemon puts what comes from the phone.
    readonly property string folder: Quickshell.env("HOME") + "/myphone"
    readonly property bool sending: transfer?.state === "running"
    // Files the phone shares come without the panel: say how it went.
    readonly property string received: transfer && !transfer.sending ? transfer.state : ""
    property bool receiving: false   // what ended before the shell started is no news
    onReceivedChanged: {
        const news = receiving;
        receiving = received === "running";
        if (!news) return;
        if (received === "done") tellFile(I18n.t("Reçu du téléphone"), (transfer.names ?? []).join(", "), transfer.paths?.[0] ?? "");
        else if (received === "failed") tell(I18n.t("Fichiers du téléphone non reçus"), explain(transfer.error ?? ""));
    }
    // A click on this one opens the folder the file is in.
    function tellFile(title: string, text: string, path: string): void {
        const script = 'choice=$(notify-send -a "My Phone" -i "$4" -A default="$3" "$1" "$2"); '
            + '[ "$choice" = default ] && exec qs ipc call files openPath "$(dirname "$5")"';
        const picture = /\.(jpe?g|png|webp|gif)$/i.test(path);
        Quickshell.execDetached(["sh", "-c", script, "sh", title, text + "\n" + I18n.t("Cliquer pour ouvrir le dossier"),
            I18n.t("Ouvrir le dossier"), picture ? path : "smartphone", path]);
    }
    function tell(title: string, text: string): void {
        Quickshell.execDetached(["notify-send", "-a", "My Phone", "-i", "smartphone", title, text]);
    }

    // The calls that go through this computer, when its hands-free part is on.
    readonly property bool canCall: topics.telephony?.available ?? false
    readonly property var calls: topics.telephony?.calls ?? []
    readonly property bool called: calls.some(call => call.state === "incoming")
    onCalledChanged: if (called) { tab = "home"; ShellState.panel = "phone"; }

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
        ["sign-in was declined", "La connexion a été refusée sur la page Microsoft"],
        ["sign-in code has expired", "Le code Microsoft a expiré : recommencez"],
        ["Microsoft sign-in has expired", "La connexion Microsoft a expiré : refaites la liaison dans les réglages"],
        ["Microsoft account refused", "Microsoft a refusé la connexion"],
        ["another Microsoft account", "Le téléphone utilise un autre compte Microsoft"],
        ["code to scan has expired", "Le code QR a expiré : recommencez"],
        ["linking has already started", "La liaison est déjà en cours"],
        ["DeviceUnlinked", "Ce PC a été retiré du compte : déliez-le ici, puis refaites la liaison"],
        ["the relay refused", "Le service de Microsoft a refusé la demande"],
        ["nobody accepted", "Personne n'a accepté sur le téléphone"],
        ["over 500 MB", "Le téléphone n'accepte pas les fichiers de plus de 500 Mo"],
        ["100 files at a time", "Le téléphone accepte 100 fichiers à la fois au plus"],
        ["did not confirm the file", "Le téléphone n'a pas confirmé le fichier"],
        ["could not keep the file", "Le téléphone n'a pas pu enregistrer le fichier"],
        ["screen was closed", "L'écran du téléphone a été fermé"],
        ["agree on a direct line", "Le téléphone n'a pas ouvert de connexion directe"],
        ["direct line", "La connexion directe avec le téléphone est coupée"],
        ["closed the line", "La connexion directe avec le téléphone est coupée"],
        ["closed its screen", "Le téléphone a fermé son écran"],
        ["its screen in time", "Le téléphone n'a pas ouvert son écran"],
        ["not set up on this computer", "Les appels ne sont pas activés sur ce PC"],
        ["the call is over", "L'appel est terminé"],
        ["did not delete", "Le téléphone n'a pas supprimé la photo"],
        ["is in airplane mode", "Le mode avion du téléphone est activé"],
        ["no SIM card", "Le téléphone n'a pas de carte SIM"],
        ["no network", "Le téléphone n'a pas de réseau"],
        ["was not sent", "Le message n'a pas été envoyé"],
        ["refused on the phone", "Refusé sur le téléphone"],
        ["did not press the button", "Le téléphone n'a pas exécuté le bouton (défaut de son application de liaison) : faites-le sur le téléphone"],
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
        ["org.bluez.Error", "Le téléphone ne répond pas en Bluetooth"],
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

    // An app of the phone in a window, or its whole screen for "".
    function openScreen(app: string): void {
        run("screen.open", app);
    }

    function press(player: var, command: string): void {
        // Over Bluetooth only one player can be reached, so it has no key.
        if (player?.key) run("player." + command, player.key);
        else run("media." + command);
    }

    // Moves the phone's music here or back. Android pauses it when its way out disappears.
    function moveSound(here: bool): void {
        const playing = players.find(p => p.playing) ?? null;
        soundMoving = true;
        run(here ? "sound.here" : "sound.away", null, reason => {
            root.soundMoving = false;
            if (reason === "" && playing?.key) { resume.key = playing.key; resume.restart(); }
        });
    }
    Timer {
        id: resume
        property string key: ""
        interval: 1500
        onTriggered: {
            const player = root.players.find(p => p.key === key);
            if (player && !player.playing) root.press(player, "play");
        }
    }

    function pickFiles(): void {
        ShellState.panel = "";
        picker.running = true;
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

    Process {
        id: picker
        command: ["zenity", "--file-selection", "--multiple", "--separator=\n", "--title=" + I18n.t("Envoyer au téléphone")]
        stdout: StdioCollector {
            onStreamFinished: {
                const files = text.split("\n").filter(file => file !== "");
                if (files.length > 0) { root.tab = "home"; ShellState.panel = "phone"; root.run("files.send", files); }
            }
        }
    }

    Socket {
        id: socket
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/my-phone.sock"
        connected: true
        parser: SplitParser { onRead: line => root.receive(line) }
        onConnectedChanged: if (!connected) { root.soundMoving = false; root.topics = {}; root.waiting = {}; }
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

    // qs ipc call phone hotspot | status | open <tab> | sound <here>
    IpcHandler {
        target: "phone"
        function hotspot(): void { root.toggleHotspot(); }
        function sound(here: bool): void { root.moveSound(here); }
        function open(tab: string): void { root.tab = tab; ShellState.panel = "phone"; }
        function status(): string { return JSON.stringify({ online: root.online, connected: root.connected, hotspot: root.hotspot }); }
    }
}
