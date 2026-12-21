import QtQuick

// En-tête d'un menu : icône + titre, interrupteur optionnel à droite.
Item {
    id: root

    property string icon: ""
    property string title: ""
    property bool hasToggle: false
    property bool checked: false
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

    Toggle {
        visible: root.hasToggle
        anchors.right: parent.right
        anchors.rightMargin: 4
        anchors.verticalCenter: parent.verticalCenter
        checked: root.checked
        onToggled: root.toggled()
    }
}
