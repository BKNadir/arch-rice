import QtQuick

// The screens as they stand on the desk: drag one to move it, click one to choose it.
Rectangle {
    id: root
    property string chosen: ""
    signal choose(string id)
    signal drop(string id, real x, real y)

    readonly property var rects: Displays.rects(Displays.layout.screens)
    readonly property real leftmost: Math.min(...rects.map(r => r.x))
    readonly property real topmost: Math.min(...rects.map(r => r.y))
    readonly property real wide: Math.max(1, Math.max(...rects.map(r => r.x + r.w)) - leftmost)
    readonly property real tall: Math.max(1, Math.max(...rects.map(r => r.y + r.h)) - topmost)
    // Room is left around, to drag a screen to any side.
    readonly property real ratio: Math.min(width * 0.62 / wide, height * 0.62 / tall)
    readonly property real startX: (width - wide * ratio) / 2
    readonly property real startY: (height - tall * ratio) / 2

    height: 260
    radius: Theme.radius - 6
    color: Qt.rgba(0, 0, 0, 0.25)
    clip: true

    Repeater {
        model: Displays.live
        delegate: Rectangle {
            id: box
            required property var modelData
            readonly property var rect: root.rects.find(r => r.id === modelData.id) ?? { x: 0, y: 0, w: 1, h: 1 }
            readonly property bool picked: root.chosen === modelData.id
            readonly property bool off: Displays.layout.use.startsWith("only ") && Displays.layout.use !== "only " + modelData.id
            property real pulledX: 0
            property real pulledY: 0

            x: root.startX + (rect.x - root.leftmost) * root.ratio + pulledX
            y: root.startY + (rect.y - root.topmost) * root.ratio + pulledY
            z: area.drag ? 2 : picked ? 1 : 0
            width: rect.w * root.ratio - 4
            height: rect.h * root.ratio - 4
            radius: 8
            opacity: off ? 0.4 : area.drag ? 0.85 : 1
            color: picked ? Theme.accentSoft : Theme.surfaceHi
            border.width: picked ? 2 : 1
            border.color: picked ? Theme.accent : Theme.borderHi

            Column {
                anchors.centerIn: parent
                width: parent.width - 8
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: Displays.layout.use === "mirror" ? Displays.live.map(m => m.number).join(" | ") : box.modelData.number
                    color: box.picked ? Theme.accent : Theme.fg
                    font.family: Theme.font
                    font.pixelSize: Math.max(14, Math.min(34, box.height * 0.34))
                    font.weight: Font.DemiBold
                }
                Text {
                    width: parent.width
                    visible: box.height > 70
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: box.modelData.internal ? I18n.t("SCREEN_BUILT_IN") : box.modelData.label
                    color: Theme.fgDim
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize - 3
                }
            }
            MouseArea {
                id: area
                property bool drag: false
                property point from
                anchors.fill: parent
                preventStealing: true       // the page must not scroll instead
                cursorShape: drag ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                onPressed: mouse => { from = mapToItem(root, mouse.x, mouse.y); root.choose(box.modelData.id); }
                onPositionChanged: mouse => {
                    if (!pressed || Displays.live.length < 2 || Displays.layout.use !== "extend") return;
                    const at = mapToItem(root, mouse.x, mouse.y);
                    if (!drag && Math.hypot(at.x - from.x, at.y - from.y) < 6) return;
                    drag = true;
                    box.pulledX = at.x - from.x;
                    box.pulledY = at.y - from.y;
                }
                onReleased: {
                    const x = box.rect.x + box.pulledX / root.ratio, y = box.rect.y + box.pulledY / root.ratio, moved = drag;
                    drag = false;
                    box.pulledX = box.pulledY = 0;
                    if (moved) root.drop(box.modelData.id, x, y);
                }
                onCanceled: { drag = false; box.pulledX = box.pulledY = 0; }
            }
        }
    }
}
