import QtQuick

// Bar page: the icons of the right island, dragged up or down to change their order, each with its switch.
CcCard {
    id: root
    title: I18n.t("BAR_ICONS")
    hint: I18n.t("BAR_ICONS_HINT")

    readonly property real step: Theme.touch ? 50 : 42
    property int from: -1       // the row being dragged, and the place it would take
    property int to: -1

    Item {
        width: parent.width
        height: BarIcons.order.length * root.step

        Repeater {
            model: BarIcons.order
            Item {
                id: line
                required property string modelData
                required property int index
                readonly property var about: BarIcons.about(modelData)
                readonly property bool on: !BarIcons.hidden.includes(modelData)
                readonly property bool held: root.from === index
                property real pulled: 0
                // The others make room where the dragged one would land
                readonly property int aside: root.from < 0 || held ? 0
                    : index > root.from && index <= root.to ? -1 : index < root.from && index >= root.to ? 1 : 0

                width: parent.width
                height: root.step
                y: held ? Math.max(0, Math.min((BarIcons.order.length - 1) * root.step, index * root.step + pulled)) : (index + aside) * root.step
                z: held ? 2 : 0
                Behavior on y { enabled: root.from >= 0 && !line.held; NumberAnimation { duration: Theme.fast; easing.type: Easing.OutCubic } }

                Rectangle {
                    anchors.fill: parent
                    anchors.leftMargin: -8
                    anchors.rightMargin: -8
                    radius: Theme.radius - 6
                    color: Theme.surfaceHi
                    border.width: line.held ? 1 : 0
                    border.color: Theme.accentLine
                    opacity: line.held || grip.containsMouse ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Theme.fast } }
                }
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 14
                    opacity: line.on ? 1 : 0.45
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "󰇙"
                        color: Theme.fgDim
                        font.family: Theme.iconFont
                        font.pixelSize: 16
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 22
                        horizontalAlignment: Text.AlignHCenter
                        text: line.about.icon
                        color: Theme.accent
                        font.family: Theme.iconFont
                        font.pixelSize: 17
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: I18n.t(line.about.label)
                        color: Theme.fg
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize
                    }
                }
                MouseArea {
                    id: grip
                    anchors.fill: parent
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: line.held ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    property real start: 0
                    onPressed: mouse => start = mapToItem(root, 0, mouse.y).y
                    onPositionChanged: mouse => {
                        if (!pressed) return;
                        const moved = mapToItem(root, 0, mouse.y).y - start;
                        if (!line.held && Math.abs(moved) < 6) return;
                        line.pulled = moved;
                        if (!line.held) root.to = root.from = line.index;
                        root.to = Math.max(0, Math.min(BarIcons.order.length - 1, Math.round(line.index + moved / root.step)));
                    }
                    onReleased: {
                        const id = line.modelData, to = root.to, moved = line.held && to !== line.index;
                        root.from = root.to = -1;
                        line.pulled = 0;
                        if (moved) BarIcons.move(id, to);      // last: the rows are made anew
                    }
                    onCanceled: { root.from = root.to = -1; line.pulled = 0; }
                }
                Toggle {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    checked: line.on
                    onToggled: BarIcons.show(line.modelData, !line.on)
                }
            }
        }
    }
    CcRow {
        visible: BarIcons.custom
        label: I18n.t("BAR_ICONS_DEFAULT")
        separator: false
        CcButton { text: I18n.t("RESET"); onClicked: BarIcons.reset() }
    }
}
