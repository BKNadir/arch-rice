import QtQuick

// One line of a phone list: picture, title, subtitle, and a small text on the right.
MouseArea {
    id: root
    property string source: ""
    property string icon: "󰀄"
    property string title: ""
    property string subtitle: ""
    property string trailing: ""
    property color subtitleColor: Theme.fgDim
    property bool strong: false
    property int badge: 0
    property real corner: 17

    width: parent ? parent.width : 300
    implicitHeight: 50
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor

    Rectangle {
        anchors.fill: parent
        radius: Theme.radius
        color: Theme.surfaceHi
        opacity: root.containsMouse ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.fast } }
    }
    PhonePicture {
        id: picture
        x: 8
        anchors.verticalCenter: parent.verticalCenter
        source: root.source
        icon: root.icon
        corner: root.corner
    }
    Column {
        anchors { left: picture.right; right: side.left; leftMargin: 10; rightMargin: 8; verticalCenter: parent.verticalCenter }
        spacing: 1
        Text {
            width: parent.width
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: root.title
            color: Theme.fg
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
            font.weight: root.strong ? Font.DemiBold : Font.Normal
        }
        Text {
            width: parent.width
            visible: text !== ""
            elide: Text.ElideRight
            maximumLineCount: 1
            textFormat: Text.PlainText
            text: root.subtitle.replace(/\s+/g, " ")
            color: root.strong ? Theme.fg : root.subtitleColor
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 2
        }
    }
    Column {
        id: side
        anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
        spacing: 3
        Text {
            anchors.right: parent.right
            text: root.trailing
            color: Theme.fgDim
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 3
        }
        Rectangle {
            anchors.right: parent.right
            visible: root.badge > 0
            width: Math.max(18, count.implicitWidth + 10)
            height: 18
            radius: 9
            color: Theme.accent
            Text {
                id: count
                anchors.centerIn: parent
                text: root.badge
                color: Theme.accentInk
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 3
                font.weight: Font.DemiBold
            }
        }
    }
}
