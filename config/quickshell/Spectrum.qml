import QtQuick
import Quickshell
import Quickshell.Io

// A long bar that dances to the music: its spectrum, low notes on the left. Music heard on the phone itself does not
// reach this computer: waves run along the bar instead.
Item {
    id: root

    property bool running: Media.moving
    property real barWidth: 3
    property real gap: 2
    readonly property int bars: Math.max(8, Math.floor((width + gap) / (barWidth + gap)))
    readonly property string sink: Media.sink?.name ?? ""

    implicitHeight: 28

    property var heights: []
    // Whether the heights come from the sound; a short silence between two notes does not count.
    property bool heard: false
    Timer { id: silence; interval: 1200; onTriggered: root.heard = false }

    Process {
        id: listener
        running: root.running && root.visible && root.sink !== "" && root.width > 0
        command: [Quickshell.env("HOME") + "/.local/bin/audio-spectrum", root.sink + ".monitor", String(root.bars)]
        stdout: SplitParser {
            onRead: line => {
                const heights = line.split(" ").map(h => h / 100);
                if (heights.some(h => h > 0.02)) { root.heard = true; silence.restart(); }
                root.heights = heights;
            }
        }
        onRunningChanged: if (!running) root.heard = false
    }
    // Another output or width: listen again.
    onSinkChanged: again.restart()
    onBarsChanged: again.restart()
    Timer {
        id: again
        interval: 300
        onTriggered: if (listener.running) {
            listener.running = false;
            listener.running = Qt.binding(() => root.running && root.visible && root.sink !== "" && root.width > 0);
        }
    }

    property real t: 0
    NumberAnimation on t {
        from: 0
        to: Math.PI * 2
        duration: 2600
        loops: Animation.Infinite
        running: root.running && !root.heard && root.visible && Theme.tk > 0
    }

    Row {
        anchors.centerIn: parent
        height: parent.height
        spacing: root.gap

        Repeater {
            model: root.bars

            delegate: Rectangle {
                required property int index
                readonly property real place: index / root.bars
                // Whole turns only, so that the waves loop without a jump.
                readonly property real wave: 0.18 + 0.36 * (0.5 + 0.5 * Math.sin(root.t * 2 - place * 14)) * (0.5 + 0.5 * Math.sin(root.t + place * 9))
                property real h: !root.running ? 0 : root.heard ? root.heights[index] ?? 0 : wave
                // The waves are smooth already, and a target that moves at each frame would restart this for ever.
                Behavior on h { enabled: root.heard; NumberAnimation { duration: 70 } }

                anchors.verticalCenter: parent.verticalCenter
                width: root.barWidth
                height: Math.max(root.barWidth, root.height * Math.min(1, h))
                radius: width / 2
                color: Qt.tint(Theme.accent, Qt.alpha(Theme.accent2, place))
            }
        }
    }
}
