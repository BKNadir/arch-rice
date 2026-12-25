import QtQuick
import Quickshell
import Quickshell.Widgets

// The launcher before anything is typed: the applications used most in large, then all of them.
Item {
    id: root
    property var usual: []
    property var apps: []
    property var running: ({})
    property int index: 0
    readonly property int columns: Math.max(4, Math.floor(width / (Theme.touch ? 128 : 112)))
    readonly property int count: usual.length + apps.length
    readonly property real wanted: column.height
    signal launch(var entry)
    signal ask(var entry)

    function entryAt(i: int): var { return i < usual.length ? usual[i] : apps[i - usual.length]; }
    // Arrows: from one row to the next, the large ones being the first row
    function move(key: int): void {
        const t = usual.length;
        let i = index;
        if (key === Qt.Key_Right) i++;
        else if (key === Qt.Key_Left) i--;
        else if (key === Qt.Key_Down) i = i < t ? t + Math.min(i, apps.length - 1) : i + columns < count ? i + columns
            : Math.floor((i - t) / columns) < Math.floor((apps.length - 1) / columns) ? count - 1 : i;
        else if (key === Qt.Key_Up) i = i < t ? i : i - t < columns ? (t > 0 ? Math.min(i - t, t - 1) : i) : i - columns;
        index = Math.max(0, Math.min(count - 1, i));
        show();
    }
    function show(): void {
        if (index < columns + usual.length && (usual.length === 0 || index < usual.length)) { flick.contentY = 0; return; }
        const c = cells.itemAt(index - usual.length);
        if (!c) return;
        const y = c.mapToItem(column, 0, 0).y;
        if (y < flick.contentY + 8) flick.contentY = Math.max(0, y - 8);
        else if (y + c.height > flick.contentY + flick.height) flick.contentY = y + c.height - flick.height;
    }
    function reset(): void { index = 0; flick.contentY = 0; }

    component Head: Text {
        color: Theme.fgDim
        font.family: Theme.font
        font.pixelSize: Theme.fontSize - 2
        font.weight: Font.DemiBold
        leftPadding: 8
    }

    component Tile: MouseArea {
        id: tile
        required property var modelData
        property int place: 0
        property bool large: false
        readonly property bool current: root.index === place
        width: root.width / root.columns
        height: large ? 112 : 96
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        // Only a pointer that moves chooses, not one the tiles slide under
        onPositionChanged: root.index = place
        onClicked: mouse => { root.index = place; if (mouse.button === Qt.RightButton) root.ask(modelData); else root.launch(modelData); }
        onPressAndHold: mouse => { if (mouse.button === Qt.LeftButton) root.ask(modelData); }

        Rectangle {
            anchors.fill: parent
            anchors.margins: 3
            radius: Theme.radius
            color: Theme.accentSoft
            border.width: 1
            border.color: Theme.accentLine
            opacity: tile.current ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.fast } }
        }
        Column {
            anchors.centerIn: parent
            width: parent.width - 14
            spacing: 7
            IconImage {
                anchors.horizontalCenter: parent.horizontalCenter
                implicitSize: tile.large ? 54 : 40
                asynchronous: true
                source: Quickshell.iconPath(tile.modelData.icon, "application-x-executable")
                scale: tile.pressed ? 0.92 : tile.current ? 1.1 : 1
                Behavior on scale { SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.28 * Theme.dk) } }
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                text: tile.modelData.name
                color: Theme.fg
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - (tile.large ? 1 : 2)
                font.weight: tile.current ? Font.DemiBold : Font.Normal
            }
        }
        // It has a window open
        Rectangle {
            visible: root.running[tile.modelData.id] === true
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 6
            width: 14; height: 3; radius: 1.5
            color: Theme.accent
        }
    }

    Flickable {
        id: flick
        anchors.fill: parent
        clip: true
        contentHeight: column.height
        boundsBehavior: Flickable.StopAtBounds
        Behavior on contentY { enabled: !flick.moving; NumberAnimation { duration: Theme.med; easing.type: Easing.OutCubic } }

        Column {
            id: column
            width: parent.width
            spacing: 6
            Head { visible: root.usual.length > 0; text: I18n.t("LAUNCH_MOST_USED") }
            Row {
                visible: root.usual.length > 0
                Repeater {
                    model: root.usual
                    Tile { required property int index; place: index; large: true }
                }
            }
            Head { topPadding: root.usual.length > 0 ? 6 : 0; text: I18n.t("LAUNCH_ALL") }
            Grid {
                columns: root.columns
                Repeater {
                    id: cells
                    model: root.apps
                    Tile { required property int index; place: root.usual.length + index }
                }
            }
        }
    }
}
