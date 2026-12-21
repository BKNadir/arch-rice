import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

// Menu Son : volume de sortie / entrée, choix des périphériques, volume par application.
Column {
    id: root
    property bool embedded: false   // affiché dans le centre de contrôle

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var source: Pipewire.defaultAudioSource
    readonly property var nodes: Pipewire.nodes.values.filter(n => n.audio !== null)
    // Sorties dont le port est « not available » (ex. HDMI sans écran branché) : masquées.
    property var unavailable: []
    readonly property var sinks: nodes.filter(n => n.isSink && !n.isStream && !unavailable.includes(n.name))
    readonly property var sources: nodes.filter(n => !n.isSink && !n.isStream && !(n.name ?? "").includes(".monitor"))
    readonly property var streams: nodes.filter(n => n.isSink && n.isStream)

    spacing: 8

    PwObjectTracker { objects: root.nodes }

    Process {
        id: listSinks
        running: true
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

    // Rafraîchit la liste quand une carte son / sortie change (branchement HDMI, casque…)
    Process {
        running: true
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
    function appName(n): string {
        const p = n.properties ?? {};
        return p["application.name"] || p["media.name"] || n.name || I18n.t("Application");
    }
    function volIcon(n): string {
        const v = n?.audio?.volume ?? 0;
        return n?.audio?.muted ? "󰝟" : v > 0.66 ? "󰕾" : v > 0.33 ? "󰖀" : "󰕿";
    }

    component VolumeLine: Row {
        id: line
        property var node: null
        property string icon: ""
        width: root.width
        spacing: 10

        MouseArea {
            width: 26
            height: 26
            cursorShape: Qt.PointingHandCursor
            onClicked: if (line.node?.audio) line.node.audio.muted = !line.node.audio.muted
            Text {
                anchors.centerIn: parent
                text: line.icon
                color: line.node?.audio?.muted ? Theme.fgDim : Theme.fg
                font.family: Theme.iconFont
                font.pixelSize: 18
            }
        }
        Slider {
            width: line.width - 26 - 48 - 20
            anchors.verticalCenter: parent.verticalCenter
            value: line.node?.audio?.volume ?? 0
            dimmed: line.node?.audio?.muted ?? false
            onMoved: v => { if (line.node?.audio) line.node.audio.volume = v; }
        }
        Text {
            width: 48
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignRight
            text: Math.round((line.node?.audio?.volume ?? 0) * 100) + "%"
            color: Theme.fg
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
        }
    }

    component SectionTitle: Text {
        width: root.width
        topPadding: 6
        color: Theme.fgDim
        font.family: Theme.font
        font.pixelSize: Theme.fontSize - 2
        font.bold: true
        font.capitalization: Font.AllUppercase
    }

    PanelHeader { icon: "󰕾"; title: I18n.t("Son"); controlPage: "son"; embedded: root.embedded }

    // ---- Sortie ----
    SectionTitle { text: I18n.t("Sortie") }
    VolumeLine { node: root.sink; icon: root.volIcon(root.sink) }

    Repeater {
        model: root.sinks.length > 1 ? root.sinks : []
        delegate: PanelRow {
            required property var modelData
            implicitHeight: 38
            icon: "󰓃"
            title: root.nodeName(modelData)
            active: modelData === root.sink
            trailing: modelData === root.sink ? "󰄬" : ""
            onClicked: Pipewire.preferredDefaultAudioSink = modelData
        }
    }

    // ---- Entrée ----
    SectionTitle { text: I18n.t("Microphone"); visible: root.source !== null }
    VolumeLine {
        visible: root.source !== null
        node: root.source
        icon: root.source?.audio?.muted ? "󰍭" : "󰍬"
    }

    Repeater {
        model: root.sources.length > 1 ? root.sources : []
        delegate: PanelRow {
            required property var modelData
            implicitHeight: 38
            icon: "󰍬"
            title: root.nodeName(modelData)
            active: modelData === root.source
            trailing: modelData === root.source ? "󰄬" : ""
            onClicked: Pipewire.preferredDefaultAudioSource = modelData
        }
    }

    // ---- Applications ----
    SectionTitle { text: I18n.t("Applications"); visible: root.streams.length > 0 }

    Repeater {
        model: root.streams
        delegate: Column {
            required property var modelData
            width: root.width
            spacing: 2
            Text {
                text: root.appName(modelData)
                color: Theme.fg
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 1
                elide: Text.ElideRight
                width: parent.width
            }
            VolumeLine { node: modelData; icon: root.volIcon(modelData) }
        }
    }
}
