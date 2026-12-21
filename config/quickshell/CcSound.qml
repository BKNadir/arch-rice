import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

// Centre de contrôle : son (sorties, entrées, volume par application, test).
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var source: Pipewire.defaultAudioSource
    PwObjectTracker { objects: [root.sink, root.source] }

    CcCard {
        width: root.w
        title: I18n.t("Sorties, entrées et applications")
        AudioPanel { width: parent.width; embedded: true }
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
