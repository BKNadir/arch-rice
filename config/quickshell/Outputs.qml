pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import "SpeakerRank.js" as SpeakerRank

// Which outputs can be heard: a screen's one stays listed without its screen, only its port tells.
Singleton {
    id: root

    property var unavailable: []        // names of the outputs with nothing plugged in
    property string speakers: ""        // the name of the best ones to fall back to: SpeakerRank.js

    // The sound server goes back to the output chosen before when this one goes away: the speakers, so, rather
    // than whichever was used last.
    function choose(output: var): void {
        const own = Pipewire.nodes.values.find(n => n.name === speakers);
        if (own && own !== output) Pipewire.preferredDefaultAudioSink = own;
        Pipewire.preferredDefaultAudioSink = output;
    }

    Process {
        id: list
        running: true
        command: ["pactl", "-f", "json", "list", "sinks"]
        environment: ({ LC_ALL: "C" })
        stdout: StdioCollector {
            onStreamFinished: {
                let all;
                try { all = JSON.parse(text); } catch (e) { return; }
                const port = s => (s.ports ?? []).find(p => p.name === s.active_port);
                const none = all.filter(s => port(s)?.availability === "not available").map(s => s.name);
                if (JSON.stringify(none) !== JSON.stringify(root.unavailable)) root.unavailable = none;
                root.speakers = SpeakerRank.best(all);
            }
        }
    }
    // HDMI plugged, headset, output added
    Process {
        running: true
        command: ["pactl", "subscribe"]
        environment: ({ LC_ALL: "C" })
        stdout: SplitParser { onRead: line => { if (/ on (card|sink) #/.test(line)) again.restart(); } }
    }
    Timer { id: again; interval: 150; onTriggered: if (list.running) restart(); else list.running = true }
}
