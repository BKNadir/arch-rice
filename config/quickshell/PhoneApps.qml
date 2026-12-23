import QtQuick

// The phone's apps; a click opens one in a window of this computer.
Item {
    id: root
    readonly property var found: {
        const wanted = search.text.trim().toLowerCase();
        const apps = Phone.topics.apps ?? [];
        return wanted === "" ? apps : apps.filter(app => (app.name ?? "").toLowerCase().includes(wanted));
    }

    CcField {
        id: search
        width: parent.width
        placeholder: I18n.t("Chercher une application")
        onAccepted: if (root.found.length > 0) Phone.openScreen(root.found[0].package)
    }
    GridView {
        id: grid
        anchors { left: parent.left; right: parent.right; top: search.bottom; bottom: parent.bottom; topMargin: 8 }
        clip: true
        cellWidth: width / 4
        cellHeight: 84
        boundsBehavior: Flickable.StopAtBounds
        model: root.found
        delegate: MouseArea {
            id: app
            required property var modelData
            readonly property bool open: (Phone.topics.screen?.windows ?? []).includes(modelData.package)
            width: grid.cellWidth
            height: grid.cellHeight
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: Phone.openScreen(modelData.package)

            Rectangle {
                anchors.fill: parent
                anchors.margins: 2
                radius: Theme.radius
                color: app.open ? Theme.accentSoft : Theme.surfaceHi
                opacity: app.containsMouse || app.open ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.fast } }
            }
            PhonePicture {
                id: picture
                y: 10
                anchors.horizontalCenter: parent.horizontalCenter
                source: app.modelData.image ?? ""
                icon: "󰀻"
                corner: 9
            }
            Text {
                anchors { top: picture.bottom; topMargin: 6; left: parent.left; right: parent.right; leftMargin: 4; rightMargin: 4 }
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: app.modelData.name ?? ""
                color: Theme.fg
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 3
            }
        }
    }
}
