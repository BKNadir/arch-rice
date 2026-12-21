import QtQuick

// Petit égaliseur : barres qui ondulent selon le niveau sonore réel (Media.level).
// Chaque barre a sa propre phase pour un mouvement organique ; immobiles en pause.
Item {
    id: root

    property int bars: 4
    property real barWidth: 3
    property real level: Media.level
    property bool running: Media.soundActive

    implicitWidth: bars * barWidth + (bars - 1) * 2
    implicitHeight: 14

    property real t: 0
    NumberAnimation on t {
        from: 0
        to: Math.PI * 2
        duration: 1200
        loops: Animation.Infinite
        running: root.running && root.visible && Theme.tk > 0
    }

    Row {
        anchors.centerIn: parent
        spacing: 2

        Repeater {
            model: root.bars

            delegate: Rectangle {
                required property int index
                readonly property real wave: 0.5 + 0.5 * Math.sin(root.t * (1 + index * 0.37) + index * 1.7)
                readonly property real target: root.running
                    ? 0.22 + 0.78 * Math.min(1, Math.sqrt(root.level) * 1.2) * (0.25 + 0.75 * wave)
                    : 0.2

                property real h: target
                Behavior on h { SpringAnimation { spring: 6 * Theme.sk; damping: Math.min(1, 0.35 * Theme.dk) } }

                anchors.verticalCenter: parent.verticalCenter
                width: root.barWidth
                height: Math.max(3, root.implicitHeight * h)
                radius: width / 2
                gradient: Gradient {
                    GradientStop { position: 0; color: Theme.accent2 }
                    GradientStop { position: 1; color: Theme.accent }
                }
            }
        }
    }
}
