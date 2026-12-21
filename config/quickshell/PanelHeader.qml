import QtQuick

// En-tête d'un menu : icône + titre, interrupteur optionnel à droite.
Item {
    id: root

    property string icon: ""
    property string title: ""
    property bool hasToggle: false
    property bool checked: false
    property string controlPage: ""     // page du centre de contrôle ouverte par le bouton ⚙
    // Dans le centre de contrôle, l'en-tête du menu est inutile (la page a déjà son titre)
    property bool embedded: false
    visible: !embedded
    height: embedded ? 0 : implicitHeight
    signal toggled()

    width: parent ? parent.width : 300
    implicitHeight: 36

    Text {
        id: ic
        anchors.left: parent.left
        anchors.leftMargin: 4
        anchors.verticalCenter: parent.verticalCenter
        text: root.icon
        color: Theme.accent
        font.family: Theme.iconFont
        font.pixelSize: 20
    }

    Text {
        anchors.left: ic.right
        anchors.leftMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        text: root.title
        color: Theme.fg
        font.family: Theme.font
        font.pixelSize: Theme.fontSize + 3
        font.bold: true
    }

    // Ouvre la page complète dans le centre de contrôle
    MouseArea {
        id: more
        visible: root.controlPage !== ""
        anchors.right: root.hasToggle ? toggle.left : parent.right
        anchors.rightMargin: root.hasToggle ? 10 : 4
        anchors.verticalCenter: parent.verticalCenter
        width: 32
        height: 32
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: ShellState.openControl(root.controlPage)
        Rectangle {
            anchors.fill: parent
            radius: 16
            color: more.containsMouse ? Theme.surfaceHi : "transparent"
            scale: more.pressed ? 0.9 : 1
            Behavior on scale { SpringAnimation { spring: 6 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }
        }
        Text {
            anchors.centerIn: parent
            text: "󰒓"
            color: more.containsMouse ? Theme.accent : Theme.fgDim
            font.family: Theme.iconFont
            font.pixelSize: 16
        }
    }

    Toggle {
        id: toggle
        visible: root.hasToggle
        anchors.right: parent.right
        anchors.rightMargin: 4
        anchors.verticalCenter: parent.verticalCenter
        checked: root.checked
        onToggled: root.toggled()
    }
}
