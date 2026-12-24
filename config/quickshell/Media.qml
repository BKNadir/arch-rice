pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire

// What plays, for the central island: media apps only (their menu category, or placed by hand in a media
// channel) and the phone. Browsers, games and chats are left out.
//  1. MPRIS (Spotify, VLC, mpv…): title, artist, cover, controls.
//  2. Otherwise PipeWire: a media app that makes sound without telling what (its name).
// Also gives the live level of that sound, for the bar's equalizer.
Singleton {
    id: root

    // ---- MPRIS ----
    readonly property var players: Mpris.players.values.filter(p => mediaPlayers[p.dbusName] !== undefined)
    property var pinned: null    // lecteur choisi à la main dans le panneau
    readonly property var local: {
        if (pinned && players.includes(pinned)) return pinned;
        return players.find(p => p.isPlaying)
            ?? players.find(p => (p.trackTitle ?? "") !== "")
            ?? null;
    }

    // ---- Which are media apps: bin/qs-channels knows, from the program behind each player and stream
    property var mediaPlayers: ({})     // their D-Bus names: the names of the app
    property var mediaStreams: []       // their PipeWire ids
    readonly property string catalog: JSON.stringify({ apps: DesktopEntries.applications.values
        .map(e => ({ match: Channels.names(e), kind: Channels.kindOf(e.categories ?? []) })).filter(a => a.kind !== "") })
    readonly property string present: JSON.stringify([Mpris.players.values.map(p => p.dbusName), allStreams.map(n => n.id + n.name), Channels.conf])
    onPresentChanged: sort.restart()
    onCatalogChanged: sort.restart()
    Timer { id: sort; interval: 250; onTriggered: if (sorter.running) restart(); else sorter.run([Channels.helper, "media", root.catalog]) }
    Cmd {
        id: sorter
        onDone: (out, code) => {
            if (code !== 0) { console.warn("media:", err); return; }
            const found = JSON.parse(out);
            root.mediaPlayers = found.players;
            root.mediaStreams = found.streams;
        }
    }

    // ---- Phone ---- its player is shown when it plays and nothing here does, or when it is picked.
    property string pinnedPhone: ""
    // A paused one stays a minute, to be started again from here.
    property string recentPhone: ""
    readonly property string playingPhone: Phone.players.find(p => p.playing)?.key ?? ""
    readonly property bool phonePlays: Phone.players.some(p => p.playing)
    onPlayingPhoneChanged: if (phonePlays) recentPhone = playingPhone
    onPhonePlaysChanged: if (phonePlays) { recentPhone = playingPhone; forget.stop(); } else forget.restart()
    Timer {
        id: forget
        interval: 60000
        onTriggered: if (ShellState.panel === "media") restart(); else { root.recentPhone = ""; root.pinnedPhone = ""; }
    }
    readonly property var phone: {
        const all = Phone.players;
        const picked = pinnedPhone !== "" ? all.find(p => p.key === pinnedPhone) : null;
        if (picked) return picked;
        if (pinned && players.includes(pinned) || local?.isPlaying) return null;
        return all.find(p => p.playing) ?? (recentPhone !== "" ? all.find(p => p.key === recentPhone) : null) ?? null;
    }
    // The player of this computer, unless the phone's is shown.
    readonly property var player: phone ? null : local
    readonly property bool playing: phone ? phone.playing : player?.isPlaying ?? false
    function pick(choice: var): void { pinnedPhone = ""; pinned = choice; }
    function pickPhone(key: string): void { pinned = null; pinnedPhone = key; }

    // ---- PipeWire : flux de lecture et niveau sonore ----
    readonly property var sink: Pipewire.defaultAudioSink

    // Les sons de notification (pw-play) ne doivent pas apparaître dans l'îlot central.
    function isNotificationStream(n): bool {
        const p = n?.properties ?? {};
        const vals = [n?.name, p["node.name"], p["application.name"], p["application.process.binary"],
                      p["media.name"], p["media.filename"]];
        for (let i = 0; i < vals.length; i++) {
            const v = (vals[i] ?? "").toString().toLowerCase();
            if (v.includes("pw-play") || v.includes("qs-notify") || v.includes("/quickshell/sounds/"))
                return true;
        }
        return false;
    }
    readonly property var allStreams: Pipewire.nodes.values.filter(n => n.isStream && n.isSink && n.audio !== null && !isNotificationStream(n) && !Channels.own(n))
    // The phone's sound, when it comes out here; not its calls
    function fromPhone(n: var): bool { return (n?.name ?? "").startsWith("bluez_input."); }
    readonly property var streams: allStreams.filter(n => fromPhone(n) ? Phone.calls.length === 0 : mediaStreams.includes(n.id))

    PwObjectTracker { objects: [root.sink].concat(root.allStreams) }

    // Un moniteur par flux pour savoir quelle application joue réellement
    Variants {
        id: streamPeaks
        model: root.streams
        PwNodePeakMonitor {
            required property var modelData
            node: modelData
            enabled: true
        }
    }

    readonly property real level: {
        const inst = streamPeaks.instances ?? [];
        let max = 0;
        for (let i = 0; i < inst.length; i++) max = Math.max(max, inst[i]?.peak ?? 0);
        return max;
    }
    readonly property bool soundActive: level > 0.002
    // What the phone plays on itself cannot be measured, nor a mono stream: the bars move at an even height.
    readonly property bool moving: soundActive || (phone?.playing ?? false) || playing && streams.some(n => n.audio?.channels.length === 1)
    readonly property real shownLevel: soundActive ? level : 0.2

    function loudestStream() {
        let best = null, max = 0.002;
        const inst = streamPeaks.instances;
        for (let i = 0; i < inst.length; i++) {
            const m = inst[i];
            if (m && m.peak > max) { max = m.peak; best = m.modelData; }
        }
        return best;
    }

    function appName(n): string {
        const p = n?.properties ?? {};
        if (fromPhone(n)) return Phone.phone?.name ?? I18n.t("PHONE");
        return p["application.name"] || p["media.name"] || n?.name || "Audio";
    }

    // Lecture « sans MPRIS » : du son sort, mais aucun lecteur MPRIS ne joue
    property bool fallbackActive: false
    property string fallbackApp: ""
    // Petit délai pour ne pas clignoter entre deux sons courts
    Timer {
        interval: 700
        running: true
        repeat: true
        onTriggered: {
            const s = root.soundActive ? root.loudestStream() : null;
            if (!root.playing && s) {
                root.fallbackActive = true;
                root.fallbackApp = root.appName(s);
                root.fallbackNode = s;
            } else if (!root.soundActive || root.playing) {
                root.fallbackActive = false;
            }
        }
    }
    property var fallbackNode: null

    // Quelque chose à afficher dans la barre ?
    readonly property bool active: phone !== null || (player !== null && (playing || (player.trackTitle ?? "") !== "")) || fallbackActive

    readonly property string title: phone ? (phone.title ?? "") : player ? (player.trackTitle || player.identity || I18n.t("PLAYBACK")) : fallbackApp
    readonly property string artist: phone ? (phone.artist ?? "") : player ? (player.trackArtist ?? "") : I18n.t("AUDIO_PLAYBACK")
    readonly property string artUrl: phone ? (phone.image ? "file://" + phone.image : "") : player?.trackArtUrl ?? ""
    readonly property string source: phone ? (Phone.phone?.name ?? I18n.t("PHONE")) + (phone.app ? " · " + phone.app : "") : player ? (player.identity ?? "") : fallbackApp

    // Détection simplifiée des vidéos (lecteurs vidéo, ou navigateur sans métadonnées musicales)
    readonly property bool isVideo: {
        const p = player;
        if (!p) return false;
        const id = ((p.desktopEntry ?? "") + " " + (p.identity ?? "")).toLowerCase();
        if (/(vlc|mpv|celluloid|haruna|totem|kodi|smplayer|mpc|parole|dragonplayer|clapper|showtime|video)/.test(id))
            return true;
        const browser = /(firefox|chromium|chrome|brave|zen|vivaldi|opera)/.test(id);
        return browser && (p.trackArtist ?? "") === "" && (p.trackAlbum ?? "") === "";
    }

    // The app of the player, for its name and icon: a web app is itself, not its browser
    readonly property var app: {
        const names = mediaPlayers[player?.dbusName] ?? [];
        return DesktopEntries.applications.values.find(e => Channels.names(e).some(n => names.includes(n)))
            ?? (player?.desktopEntry ? DesktopEntries.heuristicLookup(player.desktopEntry) : null);
    }
    readonly property string appIcon: app?.icon ? Quickshell.iconPath(app.icon, true) : ""

    function togglePlaying(): void { if (phone) Phone.press(phone, phone.playing ? "pause" : "play"); else if (player?.canTogglePlaying) player.togglePlaying(); }
    function next(): void { if (phone) Phone.press(phone, "next"); else if (player?.canGoNext) player.next(); }
    function previous(): void { if (phone) Phone.press(phone, "previous"); else if (player?.canGoPrevious) player.previous(); }
}
