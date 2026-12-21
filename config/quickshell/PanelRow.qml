import QtQuick

// Ligne cliquable d'un menu : icône, titre, sous-titre, texte à droite.
MouseArea {
    id: root

    property string icon: ""
    property string title: ""
    property string subtitle: ""
    property string trailing: ""
    property bool active: false
    property bool busy: false

    width: parent ? parent.width : 300
    implicitHeight: 46
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton

    Rectangle {
        anchors.fill: parent
        radius: Theme.radius
        color: root.active ? Theme.accentSoft : Theme.surfaceHi
        border.width: root.active ? 1 : 0
        border.color: Theme.accentLine
        opacity: root.active || root.containsMouse ? 1 : 0
        scale: root.pressed ? 0.97 : 1
        Behavior on opacity { NumberAnimation { duration: Theme.med; easing.type: Easing.OutCubic } }
        Behavior on scale { SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }
    }

    // Icône dans une pastille
    Rectangle {
        id: iconBubble
        anchors.left: parent.left
        anchors.leftMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        width: 30
        height: 30
        radius: 15
        color: root.active ? Theme.accent : Theme.surface
        Behavior on color { ColorAnimation { duration: Theme.med } }

        Text {
            anchors.centerIn: parent
            text: root.icon
            color: root.active ? Theme.accentInk : Theme.fg
            font.family: Theme.iconFont
            font.pixelSize: 15
            Behavior on color { ColorAnimation { duration: Theme.med } }
        }

        // Anneau pulsé pendant une connexion
        Rectangle {
            anchors.centerIn: parent
            width: parent.width + 6
            height: width
            radius: width / 2
            color: "transparent"
            border.width: 2
            border.color: Theme.accent
            visible: root.busy
            SequentialAnimation on opacity {
                running: root.busy
                loops: Animation.Infinite
                NumberAnimation { from: 0.9; to: 0.15; duration: 700; easing.type: Easing.InOutSine }
                NumberAnimation { from: 0.15; to: 0.9; duration: 700; easing.type: Easing.InOutSine }
            }
        }
    }

    Column {
        anchors.left: iconBubble.right
        anchors.right: trailingText.left
        anchors.leftMargin: 12
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        spacing: 1

        Text {
            width: parent.width
            elide: Text.ElideRight
            text: root.title
            color: Theme.fg
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
            font.weight: root.active ? Font.DemiBold : Font.Normal
        }
        Text {
            width: parent.width
            visible: text !== ""
            elide: Text.ElideRight
            text: root.busy ? "Connexion…" : root.subtitle
            color: Theme.fgDim
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 2
        }
    }

    Text {
        id: trailingText
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        text: root.trailing
        color: root.active ? Theme.accent : Theme.fgDim
        font.family: Theme.iconFont
        font.pixelSize: Theme.fontSize
    }
}
