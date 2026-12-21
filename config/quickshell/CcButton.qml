import QtQuick

// Bouton du centre de contrôle. `primary` = accent, `danger` = rouge.
MouseArea {
    id: root
    property string text: ""
    property string icon: ""
    property bool primary: false
    property bool danger: false
    property bool busy: false

    implicitWidth: row.implicitWidth + 28
    implicitHeight: Theme.touch ? 42 : 34
    hoverEnabled: true
    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    opacity: enabled ? 1 : 0.45

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: root.danger ? Theme.bad : root.primary ? Theme.accent : (root.containsMouse ? Theme.surfaceHi : Theme.surface)
        border.width: root.primary || root.danger ? 0 : 1
        border.color: Theme.border
        opacity: (root.primary || root.danger) && !root.containsMouse ? 0.9 : 1
        scale: root.pressed ? 0.95 : 1
        Behavior on scale { SpringAnimation { spring: 6 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }
        Behavior on color { ColorAnimation { duration: Theme.fast } }
    }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: 7
        Text {
            visible: root.icon !== "" || root.busy
            anchors.verticalCenter: parent.verticalCenter
            text: root.busy ? "󰑓" : root.icon
            color: label.color
            font.family: Theme.iconFont
            font.pixelSize: Theme.fontSize
            RotationAnimation on rotation { running: root.busy; loops: Animation.Infinite; from: 0; to: 360; duration: 900 }
        }
        Text {
            id: label
            anchors.verticalCenter: parent.verticalCenter
            text: root.text
            color: root.primary || root.danger ? Theme.accentInk : Theme.fg
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 1
            font.weight: Font.DemiBold
        }
    }
}
