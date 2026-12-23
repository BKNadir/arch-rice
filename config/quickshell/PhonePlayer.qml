import QtQuick

// One media player of the phone: cover, song and buttons.
Rectangle {
    id: root
    required property var player     // key ("" over Bluetooth), app, title, artist, playing, image
    height: 84
    radius: Theme.radius
    color: Theme.surface

    PhonePicture {
        id: cover
        anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
        width: 64
        height: 64
        corner: 10
        icon: "󰎈"
        source: root.player.image ?? ""
    }
    Column {
        anchors { left: cover.right; leftMargin: 12; right: buttons.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
        spacing: 2
        Text {
            width: parent.width
            visible: text !== ""
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: root.player.app ?? ""
            color: root.player.playing ? Theme.accent : Theme.fgDim
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 3
        }
        Text {
            width: parent.width
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: root.player.title ?? ""
            color: Theme.fg
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
            font.weight: Font.DemiBold
        }
        Text {
            width: parent.width
            visible: text !== ""
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: root.player.artist ?? ""
            color: Theme.fgDim
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 2
        }
    }
    Row {
        id: buttons
        anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
        BarItem { icon: "󰒮"; onClicked: Phone.press(root.player, "previous") }
        BarItem { icon: root.player.playing ? "󰏤" : "󰐊"; onClicked: Phone.press(root.player, root.player.playing ? "pause" : "play") }
        BarItem { icon: "󰒭"; onClicked: Phone.press(root.player, "next") }
    }
}
