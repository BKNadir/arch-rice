import QtQuick

// Interrupteur on/off : la pastille glisse avec un ressort et s'étire pendant le mouvement.
MouseArea {
    id: root

    property bool checked: false
    signal toggled()

    implicitWidth: 44
    implicitHeight: 24
    cursorShape: Qt.PointingHandCursor
    onClicked: root.toggled()

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: root.checked ? Theme.accent : Theme.surfaceHi
        border.width: 1
        border.color: root.checked ? "transparent" : Theme.border
        Behavior on color { ColorAnimation { duration: Theme.med } }

        Rectangle {
            id: knob
            property real pos: root.checked ? 1 : 0
            Behavior on pos { SpringAnimation { spring: 4.5 * Theme.sk; damping: Math.min(1, 0.32 * Theme.dk) } }
            // s'étire au milieu de la course
            readonly property real stretch: 1 - Math.abs(pos - 0.5) * 2

            height: 18
            width: 18 + stretch * 8
            radius: 9
            y: 3
            x: 3 + pos * (parent.width - 24)
            color: root.checked ? Theme.accentInk : Theme.fg
            Behavior on color { ColorAnimation { duration: Theme.med } }
        }
    }
}
