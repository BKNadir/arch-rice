import QtQuick

// Carte de réglages du centre de contrôle : titre facultatif puis lignes séparées.
Column {
    id: root
    property string title: ""
    property string hint: ""
    default property alias rows: body.data
    width: parent ? parent.width : 600
    spacing: 8

    Text {
        visible: root.title !== ""
        leftPadding: 4
        text: root.title
        color: Theme.fgDim
        font.family: Theme.font
        font.pixelSize: Theme.fontSize - 1
        font.weight: Font.DemiBold
        font.letterSpacing: 0.3
    }
    Rectangle {
        width: parent.width
        height: body.implicitHeight + 12
        radius: Theme.radius
        color: Theme.surface
        border.width: 1
        border.color: Theme.border
        Column {
            id: body
            x: 14
            y: 6
            width: parent.width - 28
        }
    }
    Text {
        visible: root.hint !== ""
        width: parent.width
        leftPadding: 4
        wrapMode: Text.WordWrap
        text: root.hint
        color: Theme.fgDim
        font.family: Theme.font
        font.pixelSize: Theme.fontSize - 2
    }
}
