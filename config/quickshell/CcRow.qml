import QtQuick

// Ligne de réglage : icône, libellé, explication, contrôle à droite (enfants de la ligne).
// `clickable` : toute la ligne réagit (flèche ›) et émet clicked().
Item {
    id: root
    property string icon: ""
    property string label: ""
    property string hint: ""
    property string value: ""          // texte à droite (avant le contrôle)
    property bool clickable: false
    property bool separator: true      // trait sous la ligne (sauf la dernière)
    default property alias control: slot.data
    signal clicked()

    width: parent ? parent.width : 500
    implicitHeight: Math.max(Theme.touch ? 58 : 50, texts.implicitHeight + 18)

    Rectangle {
        anchors.fill: parent
        anchors.leftMargin: -8
        anchors.rightMargin: -8
        radius: Theme.radius - 6
        color: Theme.surfaceHi
        opacity: root.clickable && area.containsMouse ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.fast } }
    }
    MouseArea {
        id: area
        anchors.fill: parent
        enabled: root.clickable
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }

    Text {
        id: ic
        visible: root.icon !== ""
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: visible ? 30 : 0
        text: root.icon
        color: Theme.accent
        font.family: Theme.iconFont
        font.pixelSize: 17
    }
    Column {
        id: texts
        anchors.left: ic.right
        anchors.leftMargin: ic.visible ? 8 : 0
        anchors.right: right.left
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2
        Text {
            width: parent.width
            text: root.label
            horizontalAlignment: Text.AlignLeft   // explicit: Latin names would not follow a mirrored layout
            elide: Text.ElideRight
            color: Theme.fg
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
        }
        Text {
            visible: root.hint !== ""
            width: parent.width
            text: root.hint
            horizontalAlignment: Text.AlignLeft
            wrapMode: Text.WordWrap
            maximumLineCount: 5
            elide: Text.ElideRight
            color: Theme.fgDim
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 2
        }
    }
    Row {
        id: right
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 10
        Text {
            visible: root.value !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: root.value
            color: Theme.fgDim
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 1
            elide: Text.ElideMiddle
            width: Math.min(implicitWidth, root.width * 0.45)
        }
        Item {
            id: slot
            anchors.verticalCenter: parent.verticalCenter
            width: childrenRect.width
            height: childrenRect.height
        }
        Text {
            visible: root.clickable
            anchors.verticalCenter: parent.verticalCenter
            text: I18n.rtl ? "󰅁" : "󰅂"
            color: Theme.fgDim
            font.family: Theme.iconFont
            font.pixelSize: 14
        }
    }
    Rectangle {
        visible: root.separator
        anchors.bottom: parent.bottom
        width: parent.width
        height: 1
        color: Theme.border
    }
}
