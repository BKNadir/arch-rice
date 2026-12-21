import QtQuick

// Sélecteur à segments ; la pastille active glisse d'un segment à l'autre en s'étirant (effet goutte).
Rectangle {
    id: root

    property var options: []       // [{ icon, label }]
    property int currentIndex: 0
    signal selected(int index)

    implicitHeight: 52
    radius: Theme.radius
    color: Theme.surface
    border.width: 1
    border.color: Theme.border

    readonly property real cellW: (width - 8) / Math.max(1, options.length)

    property real targetL: 4 + currentIndex * cellW
    property bool goingRight: true
    onTargetLChanged: goingRight = targetL > pill.l

    Rectangle {
        id: pill
        property real l: root.targetL
        property real r: root.targetL + root.cellW
        Behavior on l { NumberAnimation { duration: root.goingRight ? 420 * Theme.tk : 220 * Theme.tk; easing.type: Easing.OutCubic } }
        Behavior on r { NumberAnimation { duration: root.goingRight ? 220 * Theme.tk : 420 * Theme.tk; easing.type: Easing.OutCubic } }

        x: l
        y: 4
        width: r - l
        height: root.height - 8
        radius: Theme.radius - 4
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Theme.accent }
            GradientStop { position: 1; color: Theme.accent2 }
        }
    }

    Row {
        anchors.fill: parent
        anchors.margins: 4

        Repeater {
            model: root.options

            delegate: MouseArea {
                id: seg
                required property var modelData
                required property int index
                readonly property bool isCurrent: index === root.currentIndex

                width: root.cellW
                height: parent.height
                cursorShape: Qt.PointingHandCursor
                onClicked: root.selected(index)

                Column {
                    anchors.centerIn: parent
                    spacing: 1
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: seg.modelData.icon ?? ""
                        visible: text !== ""
                        color: seg.isCurrent ? Theme.accentInk : Theme.fg
                        font.family: Theme.iconFont
                        font.pixelSize: 15
                        Behavior on color { ColorAnimation { duration: Theme.med } }
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: seg.modelData.label
                        color: seg.isCurrent ? Theme.accentInk : Theme.fgDim
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize - 3
                        font.weight: seg.isCurrent ? Font.DemiBold : Font.Normal
                        Behavior on color { ColorAnimation { duration: Theme.med } }
                    }
                }
            }
        }
    }
}
