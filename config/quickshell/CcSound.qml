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
    function chooseSound(): void {
        const items = NotifySound.builtins.map(b => ({
            value: b.id, label: I18n.t(b.label), hint: I18n.t("Son inclus")
        }));
        if (NotifySound.isCustom(Settings.data.notifySoundFile)) {
            const f = Settings.data.notifySoundFile;
            items.unshift({ value: f, label: f.split("/").pop(), hint: I18n.t("Son personnalisé") });
        }
        items.push({
            value: "__custom__",
            label: I18n.t("Choisir mon propre son…"),
            hint: I18n.t("Fichier audio .ogg, .oga, .wav, .mp3, .flac")
        });
        ShellState.askPick(I18n.t("Son de notification"), items, Settings.data.notifySoundFile, v => {
            if (v === "__custom__") root.pickCustomSound();
            else {
                Settings.data.notifySoundFile = v;
                NotifySound.play();
            }
        });
    }
    function pickCustomSound(): void {
        soundFiles.run(["sh", "-c",
            'find "$(xdg-user-dir MUSIC)" "$(xdg-user-dir DOWNLOAD)" "$HOME/Music" "$HOME/Downloads" ' +
            '"$HOME/.local/share/sounds" /usr/share/sounds -maxdepth 3 -type f ' +
            '\( -iname "*.ogg" -o -iname "*.oga" -o -iname "*.opus" -o -iname "*.wav" -o -iname "*.mp3" -o -iname "*.flac" \) ' +
            '2>/dev/null | sort -u | head -200']);
    }
    Cmd {
        id: soundFiles
        onDone: out => {
            const files = out.split("\n").filter(f => f.length > 0);
            ShellState.askPick(I18n.t("Choisir un son"),
                files.map(f => ({ value: f, label: f.split("/").pop(), hint: f })),
                NotifySound.isCustom(Settings.data.notifySoundFile) ? Settings.data.notifySoundFile : "",
                f => {
                    Settings.data.notifySoundFile = f;
                    NotifySound.play();
                });
        }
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
            hint: (root.sink ? (root.sink.description || root.sink.name) + " · " : "") + I18n.t("Gauche → Droite → Stéréo")
            CcButton {
                text: I18n.t("Jouer un son")
                icon: "󰐊"
                onClicked: Quickshell.execDetached(["sh", "-c",
                    'pw-play --channel-map FL "$1"; pw-play --channel-map FR "$2"; pw-play "$3"',
                    "sh",
                    "/usr/share/sounds/freedesktop/stereo/audio-channel-front-left.oga",
                    "/usr/share/sounds/freedesktop/stereo/audio-channel-front-right.oga",
                    Quickshell.shellPath("sounds/chime.oga")])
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
            Toggle { checked: Settings.data.notifySound; onToggled: Settings.data.notifySound = !Settings.data.notifySound }
        }
        CcRow {
            icon: "󰓃"
            label: I18n.t("Son de notification")
            hint: I18n.t("Plusieurs sons inclus ou ton propre fichier audio.")
            value: NotifySound.labelOf(Settings.data.notifySoundFile)
            separator: false
            Row {
                spacing: 8
                CcButton {
                    icon: "󰐊"
                    text: I18n.t("Écouter")
                    onClicked: NotifySound.play()
                }
                CcButton {
                    icon: "󰉏"
                    text: I18n.t("Choisir")
                    onClicked: root.chooseSound()
                }
            }
        }
    }
}
