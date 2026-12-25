import QtQuick

// The clipboard history of the launcher: the lines of `cliphist list`.
ListView {
    id: list
    property var lines: []
    property alias index: list.currentIndex
    signal paste(int index)
    function step(by: int): void { if (by > 0) incrementCurrentIndex(); else decrementCurrentIndex(); }
    function reset(): void { currentIndex = 0; }
    clip: true
    model: lines
    spacing: 2
    boundsBehavior: Flickable.StopAtBounds
    highlightFollowsCurrentItem: false

    // Surbrillance « liquide » : suit l'élément courant avec un ressort
    highlight: Rectangle {
        width: list.width
        height: list.currentItem?.height ?? 0
        y: list.currentItem?.y ?? 0
        radius: Theme.radius
        color: Theme.accentSoft
        border.width: 1
        border.color: Theme.accentLine
        Behavior on y { SpringAnimation { spring: 4.5 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk); epsilon: 0.3 } }
    }

    // Apparition des éléments en cascade
    populate: Transition {
        id: pop
        SequentialAnimation {
            PropertyAction { property: "opacity"; value: 0 }
            PauseAnimation { duration: Math.min(pop.ViewTransition.index, 10) * 18 }
            NumberAnimation { property: "opacity"; to: 1; duration: Theme.med; easing.type: Easing.OutCubic }
        }
    }

    delegate: MouseArea {
        id: row
        required property var modelData
        required property int index
        readonly property bool isCurrent: ListView.isCurrentItem

        width: ListView.view.width
        height: 38
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: list.currentIndex = index
        onClicked: list.paste(index)

        Text {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            text: row.modelData.replace(/^\d+\t/, "")
            textFormat: Text.PlainText
            color: Theme.fg
            font.family: Theme.font
            font.pixelSize: Theme.fontSize + 1
            font.weight: row.isCurrent ? Font.DemiBold : Font.Normal
        }
    }
}
