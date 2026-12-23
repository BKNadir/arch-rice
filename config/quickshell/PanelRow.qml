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
    property bool removable: false       // poubelle à droite : suppression en deux appuis
    signal removeRequested()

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

        // Centred on what is drawn: the font leaves uneven room around its icons.
        TextMetrics {
            id: ink
            font: glyph.font
            text: root.icon
        }
        Text {
            id: glyph
            x: (parent.width - ink.tightBoundingRect.width) / 2 - ink.tightBoundingRect.x
            y: (parent.height - ink.tightBoundingRect.height) / 2 - ink.tightBoundingRect.y - baselineOffset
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
        anchors.right: trash.visible ? trash.left : trailingText.left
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
            text: root.busy ? I18n.t("CONNECTING") : root.subtitle
            color: Theme.fgDim
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 2
        }
    }

    // Poubelle : demande la suppression (confirmée par une petite fenêtre)
    MouseArea {
        id: trash
        visible: root.removable
        anchors.right: trailingText.left
        anchors.rightMargin: root.trailing !== "" ? 6 : 0
        anchors.verticalCenter: parent.verticalCenter
        width: Theme.touch ? 38 : 30
        height: width
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.removeRequested()

        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: trash.containsMouse || trash.pressed ? Qt.rgba(1, 0.56, 0.64, 0.18) : "transparent"
            scale: trash.pressed ? 0.88 : 1
            Behavior on color { ColorAnimation { duration: Theme.fast } }
            Behavior on scale { SpringAnimation { spring: 6 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }
        }
        Text {
            anchors.centerIn: parent
            text: "󰩹"
            color: trash.containsMouse || trash.pressed ? Theme.bad : Theme.fgDim
            font.family: Theme.iconFont
            font.pixelSize: 15
            Behavior on color { ColorAnimation { duration: Theme.fast } }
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
