import QtQuick

// Petite fenêtre de confirmation affichée par-dessus un menu (ShellState.confirm).
// Entrée = confirmer, Échap = annuler ; un clic à côté annule aussi.
Item {
    id: root

    // Une seule fenêtre répond : celle du centre de contrôle quand il est ouvert, sinon celle des menus
    property string host: "panel"
    readonly property var req: (ShellState.controlOpen ? "control" : "panel") === host ? ShellState.confirm : null
    property var shownReq: null           // conservé pendant l'animation de fermeture
    onReqChanged: if (req) { shownReq = req; box.forceActiveFocus(); }

    visible: scrim.opacity > 0.01
    enabled: req !== null

    function cancel(): void {
        const r = ShellState.confirm;
        ShellState.confirm = null;
        if (r && r.cancel) r.cancel();
    }
    function accept(): void {
        const r = ShellState.confirm;
        ShellState.confirm = null;
        if (r && r.action) r.action();
    }

    // Voile sur le menu
    Rectangle {
        id: scrim
        anchors.fill: parent
        radius: Theme.radiusLg
        color: Qt.rgba(0, 0, 0, 0.6)
        opacity: root.req ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.med; easing.type: Easing.OutCubic } }
        MouseArea { anchors.fill: parent; onClicked: root.cancel() }
    }

    Glass {
        id: box
        // Glass over glass cannot be read: this one is solid, whatever the transparency chosen.
        color: Theme.oled ? "#0b0b10" : "#1b1c28"
        border.color: Theme.borderHi
        anchors.centerIn: parent
        width: parent.width - 40
        height: col.implicitHeight + 36
        radius: Theme.radius + 4
        focus: true
        opacity: root.req ? 1 : 0
        scale: root.req ? 1 : 0.9
        Behavior on opacity { NumberAnimation { duration: Theme.med; easing.type: Easing.OutCubic } }
        Behavior on scale { SpringAnimation { spring: 4.5 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk); epsilon: 0.005 } }
        Keys.onReturnPressed: root.accept()
        Keys.onEnterPressed: root.accept()
        Keys.onEscapePressed: root.cancel()
        MouseArea { anchors.fill: parent }   // ne pas annuler en cliquant dans la fenêtre

        Column {
            id: col
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 18
            spacing: 10

            Row {
                width: parent.width
                spacing: 10
                Rectangle {
                    width: 30; height: 30; radius: 15
                    color: Qt.rgba(1, 0.56, 0.64, 0.18)
                    Text {
                        anchors.centerIn: parent
                        text: "󰩹"
                        color: Theme.bad
                        font.family: Theme.iconFont
                        font.pixelSize: 15
                    }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 40
                    wrapMode: Text.Wrap
                    text: root.shownReq?.title ?? ""
                    color: Theme.fg
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize + 1
                    font.weight: Font.DemiBold
                }
            }
            Text {
                width: parent.width
                visible: text !== ""
                wrapMode: Text.Wrap     // file names have no space to break at
                maximumLineCount: 6
                elide: Text.ElideRight
                text: root.shownReq?.text ?? ""
                color: Theme.fgDim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 1
            }
            Row {
                anchors.right: parent.right
                spacing: 8
                topPadding: 4

                Repeater {
                    model: [
                        { label: I18n.t("CANCEL"), danger: false },
                        { label: root.shownReq?.button ?? I18n.t("DELETE"), danger: true }
                    ]
                    delegate: MouseArea {
                        id: btn
                        required property var modelData
                        width: lbl.implicitWidth + 28
                        height: Theme.touch ? 42 : 34
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: modelData.danger ? root.accept() : root.cancel()
                        Rectangle {
                            anchors.fill: parent
                            radius: height / 2
                            color: btn.modelData.danger ? Theme.bad : (btn.containsMouse ? Theme.surfaceHi : Theme.surface)
                            opacity: btn.modelData.danger && !btn.containsMouse ? 0.88 : 1
                            scale: btn.pressed ? 0.95 : 1
                            Behavior on scale { SpringAnimation { spring: 6 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }
                        }
                        Text {
                            id: lbl
                            anchors.centerIn: parent
                            text: btn.modelData.label
                            color: btn.modelData.danger ? "#1a0a0e" : Theme.fg
                            font.family: Theme.font
                            font.pixelSize: Theme.fontSize - 1
                            font.weight: Font.DemiBold
                        }
                    }
                }
            }
        }
    }
}
