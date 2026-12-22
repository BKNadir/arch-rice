import QtQuick
import Quickshell
import Quickshell.Services.Pipewire
import Quickshell.Io

// Live peak visualizer for one audio node (output sink or microphone source).
// The PipeWire capture stream is only created while `active` is true, so nothing runs
// when the Sound settings page is not displayed.
Item {
    id: root

    property var node: null
    property string label: ""
    property string icon: "󰕾"
    property bool active: false
    property bool separator: false

    readonly property bool muted: root.node?.audio?.muted ?? false

    implicitHeight: 44
    width: parent ? parent.width : 400

    readonly property bool nativeMeter: root.node?.isSink ?? false
    property var micPeaks: [0]

    // Sorties : moniteur natif PipeWire (stéréo, fiable)
    PwNodePeakMonitor {
        id: monitor
        node: root.nativeMeter ? root.node : null
        enabled: root.active && root.nativeMeter && root.node !== null
    }

    // Micros : capture mono-safe via parec (PwNodePeakMonitor échoue sur les sources mono)
    Process {
        id: micMeter
        running: root.active && !root.nativeMeter && root.node !== null
        command: [Quickshell.env("HOME") + "/.local/bin/audio-meter", root.node?.name ?? ""]
        stdout: SplitParser {
            onRead: line => {
                try {
                    const o = JSON.parse(line);
                    if (o && o.peaks) root.micPeaks = o.peaks;
                } catch (e) {}
            }
        }
    }

    readonly property var peaks: root.nativeMeter ? monitor.peaks : root.micPeaks
    onActiveChanged: if (!root.active) root.micPeaks = [0]

    readonly property int channelCount: Math.max(1, root.peaks.length)
    readonly property real channelGap: 6
    readonly property real channelWidth: channelCount > 0
        ? Math.max(8, (meterArea.width - (channelCount - 1) * channelGap) / channelCount)
        : 8

    Row {
        anchors.fill: parent
        anchors.leftMargin: 4
        anchors.rightMargin: 4
        spacing: 10

        Text {
            id: ic
            anchors.verticalCenter: parent.verticalCenter
            width: 22
            horizontalAlignment: Text.AlignHCenter
            text: root.icon
            color: root.muted ? Theme.fgDim : (root.active ? Theme.accent : Theme.fg)
            font.family: Theme.iconFont
            font.pixelSize: 17
            Behavior on color { ColorAnimation { duration: Theme.med } }
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            width: 200
            elide: Text.ElideRight
            text: root.label
            color: Theme.fg
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
        }

        Item {
            id: meterArea
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - ic.width - 200 - 3 * parent.spacing
            height: 22

            Repeater {
                model: root.channelCount

                delegate: Item {
                    id: bar
                    required property int index
                    readonly property real target: root.peaks.length > index ? root.peaks[index] : 0
                    property real level: 0
                    property real hold: 0

                    x: index * (root.channelWidth + root.channelGap)
                    width: root.channelWidth
                    height: meterArea.height

                    onTargetChanged: if (target > level) level = target
                    Connections {
                        target: root
                        function onActiveChanged() {
                            if (!root.active) { bar.level = 0; bar.hold = 0; }
                        }
                    }

                    Timer {
                        interval: 33
                        repeat: true
                        running: root.active
                        onTriggered: {
                            bar.level = Math.max(bar.target, bar.level - 0.045);
                            bar.hold = Math.max(bar.target, bar.hold - 0.008);
                        }
                    }

                    // Piste de fond
                    Rectangle {
                        anchors.fill: parent
                        radius: height / 2
                        color: Theme.surfaceHi
                    }

                    // Niveau instantané (lissé)
                    Rectangle {
                        height: parent.height
                        width: Math.max(height, parent.width * Math.min(1, bar.level))
                        radius: height / 2
                        visible: bar.level > 0.005
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Theme.accent }
                            GradientStop { position: 1; color: Theme.accent2 }
                        }
                    }

                    // Crête maintenue brièvement
                    Rectangle {
                        visible: bar.hold > 0.01
                        x: Math.min(parent.width - width, parent.width * Math.min(1, bar.hold) - width)
                        width: 2
                        height: parent.height
                        radius: 1
                        color: Theme.fg
                        opacity: 0.85
                    }
                }
            }
        }
    }

    // Séparateur de ligne
    Rectangle {
        visible: root.separator
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: 4
        anchors.rightMargin: 4
        height: 1
        color: Theme.border
    }
}
