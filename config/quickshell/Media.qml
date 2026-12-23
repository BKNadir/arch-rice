pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire

// Détection de la lecture audio :
//  1. MPRIS (Spotify, Firefox, VLC, mpv…) : titre, artiste, pochette, commandes.
//  2. En secours, PipeWire : n'importe quelle application qui émet du son (nom de l'appli).
// Fournit aussi le niveau sonore en temps réel (pour l'égaliseur animé de la barre).
Singleton {
    id: root

    // ---- MPRIS ----
    readonly property var players: Mpris.players.values
    property var pinned: null    // lecteur choisi à la main dans le panneau
    readonly property var player: {
        if (pinned && players.includes(pinned)) return pinned;
        return players.find(p => p.isPlaying)
            ?? players.find(p => (p.trackTitle ?? "") !== "")
            ?? null;
    }
    readonly property bool playing: player?.isPlaying ?? false

    // ---- PipeWire : flux de lecture et niveau sonore ----
    readonly property var sink: Pipewire.defaultAudioSink

    // Les sons de notification (pw-play) ne doivent pas apparaître dans l'îlot central.
    function isNotificationStream(n): bool {
        const p = n?.properties ?? {};
        const vals = [n?.name, p["node.name"], p["application.name"], p["application.process.binary"],
                      p["media.name"], p["media.filename"]];
        for (let i = 0; i < vals.length; i++) {
            const v = (vals[i] ?? "").toString().toLowerCase();
            if (v.includes("pw-play") || v.includes("qs-notify") || v.includes("/quickshell/sounds/")
                || v.includes("phone link") || v.includes("phonelink"))
                return true;
        }
        return false;
    }
    readonly property var streams: Pipewire.nodes.values.filter(n => n.isStream && n.isSink && n.audio !== null && !isNotificationStream(n))

    PwObjectTracker { objects: [root.sink].concat(root.streams) }

    PwNodePeakMonitor {
        id: sinkPeak
        node: root.sink
        enabled: root.sink !== null
    }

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

    readonly property real level: sinkPeak.peak
    readonly property bool soundActive: level > 0.002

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
    readonly property bool active: (player !== null && (playing || (player.trackTitle ?? "") !== "")) || fallbackActive

    readonly property string title: player ? (player.trackTitle || player.identity || "Lecture") : fallbackApp
    readonly property string artist: player ? (player.trackArtist ?? "") : I18n.t("Lecture audio")
    readonly property string artUrl: player?.trackArtUrl ?? ""
    readonly property string source: player ? (player.identity ?? "") : fallbackApp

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

    function togglePlaying(): void { if (player?.canTogglePlaying) player.togglePlaying(); }
    function next(): void { if (player?.canGoNext) player.next(); }
    function previous(): void { if (player?.canGoPrevious) player.previous(); }
}
