import QtQuick

// The screen in small, with a button at each place notifications can come out of.
Item {
    id: root
    property string place: "right"
    signal picked(string place)
    implicitWidth: 260
    implicitHeight: 150

    Rectangle {
        id: screen
        anchors.fill: parent
        anchors.margins: 12
        radius: 12
        color: Theme.surface
        border.width: 2
        border.color: Theme.borderHi
        // The bar
        Rectangle { x: 14; y: 8; width: parent.width - 28; height: 5; radius: 2.5; color: Theme.surfaceHi }
        // Where the notification would be
        Rectangle {
            readonly property bool toLeft: root.place.endsWith("left")
            width: 66; height: 26; radius: 7
            color: Theme.accentSoft
            border.width: 1
            border.color: Theme.accentLine
            x: toLeft ? 18 : parent.width - width - 18
            y: root.place.startsWith("top") ? 20 : root.place.startsWith("bottom") ? parent.height - height - 12 : (parent.height - height) / 2
            Behavior on x { SpringAnimation { spring: 4 * Theme.sk; damping: Math.min(1, 0.34 * Theme.dk) } }
            Behavior on y { SpringAnimation { spring: 4 * Theme.sk; damping: Math.min(1, 0.34 * Theme.dk) } }
        }
    }
    Repeater {
        model: Notes.places
        MouseArea {
            id: point
            required property string modelData
            readonly property bool chosen: root.place === modelData
            width: 34; height: 34
            x: (modelData.endsWith("left") ? 12 : root.width - 12) - width / 2
            y: (modelData.startsWith("top") ? 12 : modelData.startsWith("bottom") ? root.height - 12 : root.height / 2) - height / 2
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.picked(modelData)
            Rectangle {
                anchors.centerIn: parent
                width: point.chosen ? 20 : 16
                height: width
                radius: width / 2
                color: point.chosen ? Theme.accent : point.containsMouse ? Theme.accentLine : Theme.glassOn(true, true)
                border.width: 2
                border.color: point.chosen || point.containsMouse ? Theme.accent : Theme.fgDim
                Behavior on width { SpringAnimation { spring: 6 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }
            }
        }
    }
}
