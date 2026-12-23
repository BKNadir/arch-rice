import QtQuick

// Liste de choix avec recherche, par-dessus le centre de contrôle (ShellState.pick).
// Entrée = premier résultat, Échap = fermer, flèches pour se déplacer.
Item {
    id: root

    readonly property var req: ShellState.pick
    property var shownReq: null
    onReqChanged: if (req) { shownReq = req; search.text = ""; list.currentIndex = -1; search.input.forceActiveFocus(); }

    readonly property var items: {
        const all = shownReq?.items ?? [];
        const q = search.text.trim().toLowerCase();
        if (q === "") return all;
        return all.filter(i => (i.label + " " + (i.hint ?? "") + " " + i.value).toLowerCase().includes(q));
    }

    visible: scrim.opacity > 0.01
    enabled: req !== null

    function close(): void { ShellState.pick = null; }
    function choose(item): void {
        const r = ShellState.pick;
        ShellState.pick = null;
        if (r && r.onPick && item) r.onPick(item.value);
    }

    Rectangle {
        id: scrim
        anchors.fill: parent
        radius: Theme.radiusLg
        color: Qt.rgba(0, 0, 0, 0.45)
        opacity: root.req ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.med; easing.type: Easing.OutCubic } }
        MouseArea { anchors.fill: parent; onClicked: root.close() }
    }

    Glass {
        id: box
        strong: true
        anchors.centerIn: parent
        width: Math.min(parent.width - 80, 560)
        height: Math.min(parent.height - 80, 620)
        radius: Theme.radiusLg
        opacity: root.req ? 1 : 0
        scale: root.req ? 1 : 0.92
        Behavior on opacity { NumberAnimation { duration: Theme.med; easing.type: Easing.OutCubic } }
        Behavior on scale { SpringAnimation { spring: 4.5 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk); epsilon: 0.005 } }
        MouseArea { anchors.fill: parent }

        Column {
            id: head
            x: 20
            y: 18
            width: parent.width - 40
            spacing: 12
            Text {
                text: root.shownReq?.title ?? ""
                color: Theme.fg
                font.family: Theme.font
                font.pixelSize: Theme.fontSize + 3
                font.weight: Font.DemiBold
            }
            CcField {
                id: search
                width: parent.width
                placeholder: I18n.t("SEARCH_PLACEHOLDER")
                onAccepted: root.choose(list.currentIndex >= 0 ? root.items[list.currentIndex] : root.items[0])
                input.Keys.onEscapePressed: root.close()
                input.Keys.onDownPressed: list.currentIndex = Math.min(root.items.length - 1, list.currentIndex + 1)
                input.Keys.onUpPressed: list.currentIndex = Math.max(0, list.currentIndex - 1)
            }
            Text {
                text: I18n.t("X_RESULTS", [root.items.length])
                color: Theme.fgDim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 2
            }
        }

        ListView {
            id: list
            anchors.top: head.bottom
            anchors.topMargin: 8
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 12
            x: 12
            width: parent.width - 24
            clip: true
            model: root.items
            boundsBehavior: Flickable.StopAtBounds
            highlightMoveDuration: 120
            delegate: MouseArea {
                id: d
                required property var modelData
                required property int index
                readonly property bool current: modelData.value === root.shownReq?.current
                width: list.width
                height: Theme.touch ? 52 : (modelData.hint ? 48 : 38)
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.choose(modelData)
                Rectangle {
                    anchors.fill: parent
                    radius: Theme.radius - 6
                    color: d.current ? Theme.accentSoft : Theme.surfaceHi
                    opacity: d.current || d.containsMouse || list.currentIndex === d.index ? 1 : 0
                }
                Column {
                    anchors.left: parent.left
                    anchors.leftMargin: 12
                    anchors.right: check.left
                    anchors.verticalCenter: parent.verticalCenter
                    Text {
                        width: parent.width
                        text: d.modelData.label
                        elide: Text.ElideRight
                        color: Theme.fg
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize
                        font.weight: d.current ? Font.DemiBold : Font.Normal
                    }
                    Text {
                        visible: !!d.modelData.hint
                        width: parent.width
                        text: d.modelData.hint ?? ""
                        elide: Text.ElideRight
                        color: Theme.fgDim
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize - 2
                    }
                }
                Text {
                    id: check
                    anchors.right: parent.right
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    visible: d.current
                    text: "󰄬"
                    color: Theme.accent
                    font.family: Theme.iconFont
                    font.pixelSize: Theme.fontSize + 2
                }
            }
        }
    }
}
