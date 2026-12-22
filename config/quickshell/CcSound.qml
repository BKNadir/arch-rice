import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

// Centre de contrôle : son (sorties, entrées, volume par application, test).
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var source: Pipewire.defaultAudioSource

    // Audio devices for the visualizers (enabled only on this page)
    readonly property var audioNodes: Pipewire.nodes.values.filter(n => n.audio !== null && !n.isStream)
    // Outputs whose active port is not available (unplugged HDMI/DisplayPort) are hidden
    property var unavailable: []
    readonly property var sinks: audioNodes.filter(n => n.isSink && !root.unavailable.includes(n.name))
    readonly property var sources: audioNodes.filter(n => !n.isSink && !(n.name ?? "").includes(".monitor"))
    property bool pageActive: false
    Component.onCompleted: {
        pageActive = true;
        listSinks.running = true;
    }
    Component.onDestruction: pageActive = false

    PwObjectTracker { objects: root.audioNodes }

    Process {
        id: listSinks
        command: ["pactl", "-f", "json", "list", "sinks"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.unavailable = JSON.parse(text)
                        .filter(s => (s.ports ?? []).some(p => p.name === s.active_port && p.availability === "not available"))
                        .map(s => s.name);
                } catch (e) {}
            }
        }
    }

    // Refresh when a sound card / output changes (HDMI plugged, headset…)
    Process {
        id: sinksWatch
        running: root.pageActive
        command: ["pactl", "subscribe"]
        stdout: SplitParser {
            onRead: line => {
                if ((line.includes("'change'") || line.includes("'new'") || line.includes("'remove'"))
                        && (line.includes("card") || line.includes("sink #")))
                    listSinks.running = true;
            }
        }
    }

    function nodeName(n): string {
        const p = n.properties ?? {};
        const nick = p["node.nick"] || n.nickname || "";
        const pretty = { "Speaker": I18n.t("Haut-parleurs"), "Headphones": I18n.t("Casque"), "Mic": I18n.t("Microphone") };
        if (nick !== "") return pretty[nick] ?? nick;
        return p["device.profile.description"] || n.description || n.name || I18n.t("Inconnu");
    }
    function meterIcon(n): string {
        if (!n.isSink) return (n.audio?.muted ?? false) ? "󰍭" : "󰍬";
        if ((n.name ?? "").includes("HDMI")) return "󰍹";
        const nick = n.properties?.["node.nick"] ?? "";
        if (nick === "Headphones") return "󰋋";
        return (n.audio?.muted ?? false) ? "󰝟" : "󰓃";
    }

    CcCard {
        width: root.w
        title: I18n.t("Sorties, entrées et applications")
        AudioPanel { width: parent.width; embedded: true }
    }

    // ---- Live visualizers (outputs, then microphones)
    CcCard {
        width: root.w
        visible: root.sinks.length > 0
        title: I18n.t("Sortie")

        Repeater {
            model: root.sinks
            delegate: AudioMeter {
                required property var modelData
                required property int index
                width: parent.width
                node: modelData
                label: root.nodeName(modelData)
                icon: root.meterIcon(modelData)
                active: root.pageActive
                separator: index < root.sinks.length - 1
            }
        }
    }

    CcCard {
        width: root.w
        visible: root.sources.length > 0
        title: I18n.t("Microphone")

        Repeater {
            model: root.sources
            delegate: AudioMeter {
                required property var modelData
                required property int index
                width: parent.width
                node: modelData
                label: root.nodeName(modelData)
                icon: root.meterIcon(modelData)
                active: root.pageActive
                separator: index < root.sources.length - 1
            }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("Tester")
        CcRow {
            icon: "󰓃"
            label: I18n.t("Tester la sortie")
            hint: root.sink ? (root.sink.description || root.sink.name) : ""
            CcButton {
                text: I18n.t("Jouer un son")
                icon: "󰐊"
                onClicked: Quickshell.execDetached(["pw-play", "/usr/share/sounds/freedesktop/stereo/audio-channel-front-left.oga"])
            }
        }
        CcRow {
            icon: "󰍬"
            label: I18n.t("Micro")
            hint: root.source ? (root.source.description || root.source.name) : I18n.t("Aucun micro")
            separator: false
            Toggle {
                checked: !(root.source?.audio?.muted ?? true)
                onToggled: if (root.source?.audio) root.source.audio.muted = !root.source.audio.muted
            }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("Sons du système")
        CcRow {
            icon: "󰂞"
            label: I18n.t("Son des notifications")
            hint: I18n.t("Un son discret à l'arrivée d'une notification.")
            separator: false
            Toggle { checked: Settings.data.notifySound; onToggled: Settings.data.notifySound = !Settings.data.notifySound }
        }
    }
}
