pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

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
        // Bluetooth has a better cover than the notification's, for the song it tells of.
        const cover = topics.cover, same = title => cover?.image && (cover.title ?? "").trim() === (title ?? "").trim();
        if (known.length > 0) return known.map(p => same(p.title) ? Object.assign({}, p, { image: cover.image }) : p);
        return connected && media?.title ? [{ key: "", title: media.title, artist: media.artist, playing: media.playing, image: same(media.title) ? cover.image : "" }] : [];
    }
    // Whether its music is heard on this computer rather than on the phone or its headset.
    readonly property bool soundHere: topics.sound?.here ?? false
    property bool soundMoving: false

    // One media volume for both, while its music is heard here: each follows the other. Bluetooth counts to 127.
    readonly property var pcSink: Pipewire.defaultAudioSink
    readonly property int pcVolume: pcSink?.ready && pcSink.audio ? Math.round(Math.min(1, pcSink.audio.volume) * 127) : -1
    readonly property int phoneVolume: topics.sound?.volume ?? -1
    readonly property bool oneVolume: soundHere && phoneVolume >= 0 && pcVolume >= 0
    property real toldAt: 0         // when the phone was told a volume, and when it changed its own
    property real heardAt: 0
    // The phone comes with the volume it had last time: at first this computer's is the right one.
    onOneVolumeChanged: if (oneVolume) { arriving.restart(); tellVolume.restart(); }
    onPcVolumeChanged: if (oneVolume && !tellVolume.running) tellVolume.restart()
    onPhoneVolumeChanged: {
        const gap = Math.abs(phoneVolume - pcVolume);
        if (!oneVolume || gap <= 1) return;
        // One step of the phone is up to 9: it rounds what it is told
        if (arriving.running) { if (gap > 9) tellVolume.restart(); return; }
        if (Date.now() - toldAt < 700) return;
        heardAt = Date.now();
        pcSink.audio.volume = phoneVolume / 127;
        if (phoneVolume > 0) pcSink.audio.muted = false;
    }
    Timer { id: arriving; interval: 3000 }
    Timer {
        id: tellVolume
        interval: 120
        onTriggered: {
            if (!root.oneVolume || Math.abs(root.phoneVolume - root.pcVolume) <= 1) return;
            if (Date.now() - root.heardAt < 400) { restart(); return; }
            root.toldAt = Date.now();
            root.runQuietly("sound.volume", root.pcVolume);
        }
    }
    PwObjectTracker { objects: root.pcSink ? [root.pcSink] : [] }
    // Its sound was also lowered by its own volume, and WirePlumber remembers it: that would count twice.
    // wireplumber/ stops this from the next session on; until then it is put right after each change.
    readonly property var soundNode: soundHere ? Pipewire.nodes.values.find(n => (n.name ?? "").startsWith("bluez_input." + (phone?.address ?? "?").replace(/:/g, "_"))) ?? null : null
    readonly property string soundLowered: soundNode && oneVolume && calls.length === 0 ? soundNode.id + " " + phoneVolume : ""
    onSoundLoweredChanged: if (soundLowered !== "") fullSound.restart()
    Timer {
        id: fullSound
        interval: 60
        onTriggered: if (root.soundNode) Quickshell.execDetached(["pw-cli", "set-param", String(root.soundNode.id), "Props", "{ volume: 1.0 }"])
    }

    readonly property var battery: topics.battery ?? null
    readonly property string hotspot: topics.hotspot?.state ?? "off"      // off, asking, joining, on
    readonly property bool hotspotBusy: hotspot === "asking" || hotspot === "joining"

    // Messages, notifications, photos… come through the internet, unlike the rest.
    readonly property bool linked: topics.linked ?? false
    readonly property var settings: topics.settings ?? ({})
    // Linking this computer to the phone: none, linked, or the step in progress.
    readonly property var setup: topics.setup ?? ({})
    // Paired over Bluetooth, or linked over the internet: one can be lost without the other.
    readonly property bool known: phone !== null || setup.state === "linked"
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
        if (received === "done") tellFile(I18n.t("FILES_RECEIVED"), (transfer.names ?? []).join(", "), transfer.paths?.[0] ?? "");
        else if (received === "failed") tell(I18n.t("ERR_FILES_NOT_RECEIVED"), explain(transfer.error ?? ""));
    }
    // A click on this one opens the folder the file is in.
    function tellFile(title: string, text: string, path: string): void {
        const script = 'choice=$(notify-send -a "My Phone" -i "$4" -A default="$3" "$1" "$2"); '
            + '[ "$choice" = default ] && exec qs ipc call files openPath "$(dirname "$5")"';
        const picture = /\.(jpe?g|png|webp|gif)$/i.test(path);
        Quickshell.execDetached(["sh", "-c", script, "sh", title, text + "\n" + I18n.t("CLICK_TO_OPEN_FOLDER"),
            I18n.t("OPEN_FOLDER"), picture ? path : "smartphone", path]);
    }
    function tell(title: string, text: string): void {
        Quickshell.execDetached(["notify-send", "-a", "My Phone", "-i", "smartphone", title, text]);
    }

    // The calls that go through this computer, when its hands-free part is on.
    readonly property bool canCall: topics.telephony?.available ?? false
    readonly property var calls: topics.telephony?.calls ?? []
    readonly property bool called: calls.some(call => call.state === "incoming")
    // Whether the calls are heard and spoken here rather than on the phone.
    readonly property bool callHere: topics.telephony?.here ?? false
    property bool callMoving: false
    function moveCall(here: bool): void {
        callMoving = true;
        run("call.sound", here, () => root.callMoving = false);
    }
    // The microphone towards the phone: it comes and goes with the sound, so what was chosen is put back.
    property bool callMuted: false
    readonly property var callMic: Pipewire.nodes.values.find(n => (n.name ?? "").startsWith("bluez_output." + (phone?.address ?? "?").replace(/:/g, "_"))) ?? null
    PwObjectTracker { objects: root.calls.length > 0 && root.callMic ? [root.callMic] : [] }
    Binding {
        when: root.calls.length > 0 && (root.callMic?.ready ?? false) && root.callMic.audio !== null
        target: root.callMic?.audio ?? null
        property: "muted"
        value: root.callMuted
        restoreMode: Binding.RestoreNone
    }
    onCallsChanged: if (calls.length === 0) callMuted = false
    onCalledChanged: if (called) { tab = "home"; ShellState.panel = "phone"; }

    property string error: ""
    property int lastId: 0
    property var waiting: ({})      // request id → callback(error)

    // Runs a daemon command; `done` gets "" or the localized reason of the failure.
    function run(name: string, value: var, done: var): void {
        root.error = "";
        if (!socket.connected) {
            root.error = I18n.t("ERR_PHONE_SERVICE_DOWN");
            return;
        }
        const id = ++root.lastId;
        root.waiting[id] = done ?? null;
        socket.write(JSON.stringify({ id: id, do: name, value: value ?? null }) + "\n");
        socket.flush();
    }

    // What the user did not ask for has no error to show.
    function runQuietly(name: string, value: var): void {
        if (!socket.connected) return;
        socket.write(JSON.stringify({ id: 0, do: name, value: value }) + "\n");
        socket.flush();
    }

    // The daemon speaks English; its usual refusals are shown in the interface's language.
    readonly property var reasons: [
        ["sign-in was declined", "ERR_MS_SIGN_IN_DECLINED"],
        ["sign-in code has expired", "ERR_MS_CODE_EXPIRED"],
        ["Microsoft sign-in has expired", "ERR_MS_SIGN_IN_EXPIRED"],
        ["Microsoft account refused", "ERR_MS_SIGN_IN_REFUSED"],
        ["another Microsoft account", "ERR_MS_OTHER_ACCOUNT"],
        ["code to scan has expired", "ERR_QR_EXPIRED"],
        ["linking has already started", "ERR_LINK_IN_PROGRESS"],
        ["DeviceUnlinked", "ERR_PC_REMOVED_FROM_ACCOUNT"],
        ["the relay refused", "ERR_MS_REQUEST_REFUSED"],
        ["nobody accepted", "ERR_PHONE_NOBODY_ACCEPTED"],
        ["over 500 MB", "ERR_FILE_TOO_BIG"],
        ["100 files at a time", "ERR_FILES_TOO_MANY"],
        ["did not confirm the file", "ERR_FILE_NOT_CONFIRMED"],
        ["could not keep the file", "ERR_FILE_NOT_SAVED"],
        ["screen was closed", "ERR_PHONE_SCREEN_CLOSED"],
        ["agree on a direct line", "ERR_PHONE_NO_DIRECT_LINE"],
        ["direct line", "ERR_PHONE_DIRECT_LINE_LOST"],
        ["closed the line", "ERR_PHONE_DIRECT_LINE_LOST"],
        ["closed its screen", "ERR_PHONE_CLOSED_SCREEN"],
        ["its screen in time", "ERR_PHONE_SCREEN_NOT_OPENED"],
        ["not set up on this computer", "ERR_CALLS_DISABLED"],
        ["the call is over", "ERR_CALL_OVER"],
        ["did not delete", "ERR_PHOTO_NOT_DELETED"],
        ["is in airplane mode", "ERR_PHONE_AIRPLANE_MODE"],
        ["no SIM card", "ERR_PHONE_NO_SIM"],
        ["no network", "ERR_PHONE_NO_NET"],
        ["was not sent", "ERR_MSG_NOT_SENT"],
        ["refused on the phone", "ERR_PHONE_DECLINED"],
        ["did not press the button", "ERR_PHONE_BUTTON_NOT_RUN"],
        ["needs a permission", "ERR_PHONE_NEEDS_PERMISSION"],
        ["over mobile data", "ERR_PHONE_NO_MOBILE_SYNC"],
        ["phone is locked", "ERR_PHONE_LOCKED"],
        ["not on the relay", "ERR_PHONE_OFFLINE"],
        ["could not do it", "ERR_PHONE_FAILED"],
        ["does not offer this", "ERR_PHONE_UNSUPPORTED"],
        ["did not send the photo", "ERR_PHOTO_NOT_RECEIVED"],
        ["airplane mode", "ERR_PHONE_AIRPLANE_MODE"],
        ["data saver", "ERR_PHONE_DATA_SAVER"],
        ["mobile plan", "ERR_PHONE_PLAN_NO_HOTSPOT"],
        ["SIM card", "ERR_PHONE_SIM_NOT_READY"],
        ["may be on already", "ERR_HOTSPOT_NOT_STARTED"],
        ["not trust", "ERR_PHONE_PC_NOT_ALLOWED"],
        ["not linked", "ERR_PHONE_NOT_LINKED"],
        ["keyring is locked", "ERR_KEYRING_LOCKED"],
        ["did not show up", "ERR_PHONE_NET_NOT_FOUND"],
        ["refused the connection", "ERR_PHONE_NET_REFUSED"],
        ["org.bluez.Error", "ERR_PHONE_BT_NO_ANSWER"],
        ["BLUETOOTH", "ERR_PHONE_BT_NO_ANSWER"],
        ["did not answer", "ERR_PHONE_NO_ANSWER"],
        ["no phone", "PHONE_NONE_PAIRED"]
    ]
    function explain(text: string): string {
        const known = reasons.find(r => text.includes(r[0]));
        return known ? I18n.t(known[1]) : I18n.t("PHONE_ANSWERED_X", [text]);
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
        ShellState.askFiles(I18n.t("PHONE_SEND_TO"), I18n.t("FILES_SEND"), files => {
            root.tab = "home";
            ShellState.panel = "phone";
            root.run("files.send", files);
        });
    }

    function toggleRinging(): void {
        const on = !ringing;
        const ring = () => run("phone.ring", on, reason => {
            if (reason === "") root.ringing = on;
            // Its sound comes back here once it is quiet.
            if (!root.ringing) run("sound.back");
        });
        if (on && connected) run("sound.hush", null, ring); else ring();
    }
    // Stopped on the phone itself, nobody tells: it is not left waiting for ever.
    Timer { running: root.ringing; interval: 120000; onTriggered: root.toggleRinging() }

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
        return seconds < 60 ? I18n.t("X_SEC", [seconds]) : I18n.t("X_MIN", [Math.round(seconds / 60)]);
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
            if (reason !== "" && message.id !== 0) error = reason;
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
        onConnectedChanged: if (!connected) { root.soundMoving = false; root.topics = {}; root.waiting = {}; }
    }

    // Starts the daemon when nobody answers. It is detached: restarting the shell must not cut the hotspot.
    // The session started by the login screen does not have ~/.local/bin in its PATH.
    Timer {
        interval: 3000
        running: !socket.connected
        repeat: true
        onTriggered: {
            Quickshell.execDetached(["sh", "-c", "PATH=\"$HOME/.local/bin:$PATH\"; command -v my-phone >/dev/null && exec my-phone >/dev/null 2>&1"]);
            retry.restart();
        }
    }
    Timer { id: retry; interval: 700; onTriggered: if (!socket.connected) socket.connected = true }

    // qs ipc call phone hotspot | status | open <tab> | sound <here> | send
    IpcHandler {
        target: "phone"
        function hotspot(): void { root.toggleHotspot(); }
        function sound(here: bool): void { root.moveSound(here); }
        function open(tab: string): void { root.tab = tab; ShellState.panel = "phone"; }
        function send(): void { root.pickFiles(); }
        function status(): string { return JSON.stringify({ online: root.online, connected: root.connected, hotspot: root.hotspot }); }
    }
}
