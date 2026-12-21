import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Pipewire

// Indicateur de volume : une pastille en verre monte du bas de l'écran avec un rebond.
Scope {
    id: root

    property bool shown: false
    property bool armed: false
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property real level: sink?.audio?.volume ?? 0
    readonly property bool muted: sink?.audio?.muted ?? false

    PwObjectTracker { objects: [root.sink] }

    function show(): void {
        if (!armed) return;
        shown = true;
        hideTimer.restart();
    }

    onLevelChanged: show()
    onMutedChanged: show()

    // Évite un affichage au démarrage / à la reconnexion de PipeWire.
    Timer { interval: 2000; running: true; onTriggered: root.armed = true }
    Timer { id: hideTimer; interval: 1400; onTriggered: root.shown = false }

    PanelWindow {
        visible: pill.opacity > 0.01 || root.shown
        anchors.bottom: true
        exclusionMode: ExclusionMode.Ignore
        implicitWidth: 320
        implicitHeight: 140
        color: "transparent"
        mask: Region {}
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "qs-osd"

        Glass {
            id: pill
            strong: true
            width: 300
            height: 56
            radius: 28
            anchors.horizontalCenter: parent.horizontalCenter
            y: root.shown ? parent.height - height - 60 : parent.height
            opacity: root.shown ? 1 : 0
            scale: root.shown ? 1 : 0.8
            Behavior on y { SpringAnimation { spring: 3.5 * Theme.sk; damping: Math.min(1, 0.28 * Theme.dk) } }
            Behavior on opacity { NumberAnimation { duration: Theme.med } }
            Behavior on scale { SpringAnimation { spring: 4 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }

            Rectangle {
                id: bubble
                anchors.left: parent.left
                anchors.leftMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                width: 36
                height: 36
                radius: 18
                color: root.muted ? Theme.surfaceHi : Theme.accent
                Behavior on color { ColorAnimation { duration: Theme.med } }

                Text {
                    anchors.centerIn: parent
                    text: root.muted ? "󰝟" : root.level > 0.66 ? "󰕾" : root.level > 0.33 ? "󰖀" : "󰕿"
                    color: root.muted ? Theme.fg : Theme.accentInk
                    font.family: Theme.iconFont
                    font.pixelSize: 18
                }
            }

            Slider {
                anchors.left: bubble.right
                anchors.right: pct.left
                anchors.leftMargin: 14
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                value: root.level
                dimmed: root.muted
            }

            Text {
                id: pct
                anchors.right: parent.right
                anchors.rightMargin: 18
                anchors.verticalCenter: parent.verticalCenter
                width: 38
                horizontalAlignment: Text.AlignRight
                text: Math.round(root.level * 100) + "%"
                color: Theme.fg
                font.family: Theme.font
                font.pixelSize: Theme.fontSize
                font.weight: Font.DemiBold
            }
        }
    }
}
