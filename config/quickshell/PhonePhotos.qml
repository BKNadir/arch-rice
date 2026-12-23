import QtQuick

// The phone's latest photos; a click fetches a larger version and opens it, the arrow saves it here, the bin deletes it on the phone.
GridView {
    id: root
    property int fetching: -1
    property int saved: -1
    clip: true
    cellWidth: width / 3
    cellHeight: cellWidth
    boundsBehavior: Flickable.StopAtBounds
    model: Phone.topics.photos ?? []
    delegate: Item {
        id: photo
        required property var modelData
        width: root.cellWidth
        height: root.cellHeight

        PhonePicture {
            anchors.fill: parent
            anchors.margins: 3
            corner: 10
            icon: "󰋩"
            source: photo.modelData.image ?? ""
            opacity: root.fetching === photo.modelData.id ? 0.4 : area.containsMouse ? 0.85 : 1
            Behavior on opacity { NumberAnimation { duration: Theme.fast } }
        }
        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                root.fetching = photo.modelData.id;
                Phone.run("photos.open", photo.modelData.id, () => { if (root) root.fetching = -1; });
            }

            BarItem {
                anchors { right: parent.right; top: parent.top; margins: 5 }
                visible: area.containsMouse || containsMouse
                icon: "󰩹"
                iconColor: Theme.bad
                active: true
                onClicked: ShellState.confirm = {
                    title: I18n.t("Supprimer cette photo du téléphone ?"),
                    text: photo.modelData.name ?? "",
                    button: I18n.t("Supprimer"),
                    action: () => Phone.run("photos.delete", photo.modelData.id)
                }
            }
            BarItem {
                anchors { left: parent.left; top: parent.top; margins: 5 }
                visible: area.containsMouse || containsMouse || root.saved === photo.modelData.id
                icon: root.saved === photo.modelData.id ? "󰄬" : "󰇚"
                active: true
                onClicked: {
                    const id = photo.modelData.id;
                    root.fetching = id;
                    Phone.run("photos.save", id, reason => {
                        if (reason === "") Phone.tellFile(I18n.t("Version réduite enregistrée"), photo?.modelData?.name ?? "", Phone.folder + "/" + (photo?.modelData?.name ?? ""));
                        else Phone.tell(I18n.t("Photo non enregistrée"), Phone.explain(reason));
                        if (!root) return;
                        root.fetching = -1;
                        if (reason === "") root.saved = id;
                    });
                }
            }
        }
    }
}
