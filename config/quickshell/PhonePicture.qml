import QtQuick
import Quickshell.Widgets

// Round picture of a contact or an app; an icon when there is none.
Item {
    id: root
    property string source: ""
    property string icon: "󰀄"
    property real corner: width / 2
    implicitWidth: 34
    implicitHeight: 34

    Rectangle {
        anchors.fill: parent
        radius: root.corner
        color: Theme.surface
        visible: picture.status !== Image.Ready
        Text {
            anchors.centerIn: parent
            text: root.icon
            color: Theme.fgDim
            font.family: Theme.iconFont
            font.pixelSize: root.width * 0.5
        }
    }
    ClippingRectangle {
        anchors.fill: parent
        radius: root.corner
        color: "transparent"
        Image {
            id: picture
            anchors.fill: parent
            source: root.source !== "" ? "file://" + root.source : ""
            sourceSize: Qt.size(root.width * 2, root.height * 2)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
        }
    }
}
