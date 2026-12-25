import QtQuick
import Quickshell
import Quickshell.Widgets

// What was found: the best one in large, then by kind.
Item {
    id: root
    property var rows: []
    property alias index: list.currentIndex
    property string armed: ""          // the row that waits for a second Enter
    signal activate(int index)
    signal ask(var entry)

    readonly property int bestH: 76
    readonly property int rowH: Theme.touch ? 54 : 46
    readonly property int headH: 28
    function heightOf(r: var): int { return (r.best ? bestH : rowH) + (r.head ? headH : 0); }
    // Known without the list, which only guesses it: the card takes this size
    readonly property real wanted: rows.length === 0 ? 120 : rows.reduce((h, r) => h + heightOf(r) + 2, 0)

    function step(by: int): void { list.currentIndex = Math.max(0, Math.min(rows.length - 1, list.currentIndex + by)); }
    function reset(): void { list.currentIndex = 0; list.positionViewAtBeginning(); }

    Column {
        anchors.centerIn: parent
        visible: root.rows.length === 0
        spacing: 8
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "󰍉"; color: Theme.fgDim; font.family: Theme.iconFont; font.pixelSize: 28
        }
        Text {
            text: I18n.t("LAUNCH_NOTHING"); color: Theme.fgDim; font.family: Theme.font; font.pixelSize: Theme.fontSize
        }
    }

    ListView {
        id: list
        anchors.fill: parent
        clip: true
        spacing: 2
        boundsBehavior: Flickable.StopAtBounds
        highlightFollowsCurrentItem: false
        model: ScriptModel { values: root.rows; objectProp: "key" }

        // Surbrillance « liquide » : suit l'élément courant avec un ressort
        highlight: Rectangle {
            readonly property var row: root.rows[list.currentIndex]
            visible: row !== undefined && list.currentItem !== null
            width: list.width
            height: row?.best ? root.bestH : root.rowH
            y: (list.currentItem?.y ?? 0) + (row?.head ? root.headH : 0)
            radius: Theme.radius
            color: Theme.accentSoft
            border.width: 1
            border.color: Theme.accentLine
            Behavior on y { SpringAnimation { spring: 4.5 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk); epsilon: 0.3 } }
            Behavior on height { NumberAnimation { duration: Theme.fast } }
        }

        delegate: Item {
            id: row
            required property var modelData
            required property int index
            readonly property bool current: ListView.isCurrentItem
            readonly property bool best: modelData.best === true
            width: ListView.view.width
            height: root.heightOf(modelData)

            NumberAnimation on opacity { from: 0; to: 1; duration: Theme.med; easing.type: Easing.OutCubic }

            Text {
                visible: text !== ""
                height: root.headH
                verticalAlignment: Text.AlignVCenter
                leftPadding: 8
                text: row.modelData.head
                color: Theme.fgDim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 2
                font.weight: Font.DemiBold
            }
            MouseArea {
                id: area
                anchors.bottom: parent.bottom
                width: parent.width
                height: row.best ? root.bestH : root.rowH
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onPositionChanged: list.currentIndex = row.index
                onClicked: mouse => {
                    list.currentIndex = row.index;
                    if (mouse.button === Qt.LeftButton) root.activate(row.index);
                    else if (row.modelData.entry) root.ask(row.modelData.entry);
                }
                onPressAndHold: mouse => { if (mouse.button === Qt.LeftButton && row.modelData.entry) root.ask(row.modelData.entry); }

                Item {
                    id: picture
                    anchors.left: parent.left
                    anchors.leftMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    width: row.best ? 48 : 28
                    height: width
                    scale: row.current ? 1.08 : 1
                    Behavior on scale { SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.28 * Theme.dk) } }
                    IconImage {
                        visible: (row.modelData.icon ?? "") !== ""
                        anchors.fill: parent
                        source: row.modelData.icon ?? ""
                    }
                    Rectangle {
                        visible: (row.modelData.icon ?? "") === ""
                        anchors.fill: parent
                        radius: width / 3.4
                        color: Theme.surfaceHi
                        Text {
                            anchors.centerIn: parent
                            text: row.modelData.glyph ?? ""
                            color: Theme.accent
                            font.family: Theme.iconFont
                            font.pixelSize: row.best ? 24 : 15
                        }
                    }
                }
                Column {
                    anchors.left: picture.right
                    anchors.right: enter.left
                    anchors.leftMargin: 14
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 1
                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        text: row.modelData.title
                        textFormat: Text.PlainText
                        color: Theme.fg
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize + (row.best ? 4 : 0)
                        font.weight: row.best || row.current ? Font.DemiBold : Font.Normal
                    }
                    Text {
                        readonly property bool again: root.armed === row.modelData.key
                        width: parent.width
                        visible: text !== ""
                        elide: Text.ElideMiddle
                        text: again ? I18n.t("LAUNCH_AGAIN") : row.modelData.sub
                        textFormat: Text.PlainText
                        color: again ? Theme.bad : Theme.fgDim
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize - 2
                    }
                }
                Text {
                    id: enter
                    anchors.right: parent.right
                    anchors.rightMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    text: "󰌑"
                    opacity: row.current ? 0.8 : 0
                    color: Theme.fgDim
                    font.family: Theme.iconFont
                    font.pixelSize: 15
                    Behavior on opacity { NumberAnimation { duration: Theme.fast } }
                }
            }
        }
    }
}
