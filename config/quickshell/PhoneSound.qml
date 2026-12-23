import QtQuick

// Where the phone's music is heard: on the phone (or the headset it is paired with), or on this computer.
Row {
    id: root
    spacing: 6
    visible: Phone.phone !== null

    Repeater {
        model: [
            { here: false, icon: "󰄜", name: I18n.t("Téléphone ou son casque") },
            { here: true, icon: "󰌢", name: I18n.t("Ce PC") }
        ]
        delegate: MouseArea {
            id: chip
            required property var modelData
            readonly property bool current: Phone.soundHere === modelData.here
            width: label.implicitWidth + 24
            height: 28
            hoverEnabled: true
            enabled: !Phone.soundMoving
            opacity: Phone.soundMoving ? 0.5 : 1
            cursorShape: Qt.PointingHandCursor
            onClicked: if (!current) Phone.moveSound(modelData.here)

            Rectangle {
                anchors.fill: parent
                radius: 14
                color: chip.current ? Theme.accentSoft : (chip.containsMouse ? Theme.surfaceHi : Theme.surface)
                border.width: 1
                border.color: chip.current ? Theme.accentLine : Theme.border
                Behavior on color { ColorAnimation { duration: Theme.med } }
            }
            Text {
                id: label
                anchors.centerIn: parent
                text: chip.modelData.icon + "  " + chip.modelData.name
                color: chip.current ? Theme.accent : Theme.fg
                font.family: Theme.iconFont
                font.pixelSize: Theme.fontSize - 2
            }
        }
    }
}
