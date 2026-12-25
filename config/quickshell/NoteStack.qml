import QtQuick
import Quickshell

// The notifications of one application: the last one in front of the others, a click unfolds them.
// Pushed towards its side of the screen, with the mouse or a finger, it is closed.
Item {
    id: root
    property var notes: []             // the newest first
    property bool flat: false
    property int side: Notes.side
    property bool open: false
    readonly property int count: notes.length
    readonly property alias hovered: hover.hovered
    readonly property bool held: hover.hovered || drag.active || notes.includes(Notes.replying)
    onCountChanged: if (count < 2) open = false

    implicitHeight: column.height + (open ? 0 : Math.min(count - 1, 2) * 6)
    Behavior on implicitHeight { NumberAnimation { duration: Theme.med; easing.type: Easing.OutCubic } }

    // It leaves first, and what comes next is done after: a timer does it, animations stop while the screen is off
    property var after: null
    function leave(then: var): void {
        if (after) return;
        after = then;
        arrival.stop();
        departure.start();
        closing.start();
    }
    function enter(): void { departure.stop(); arrival.restart(); }
    Component.onCompleted: if (!flat) enter()
    Timer {
        id: closing
        interval: Theme.med
        onTriggered: {
            const then = root.after;
            root.after = null;
            again.start();      // before: what follows may take this stack away
            then();
        }
    }
    // Another one came in the meantime
    Timer { id: again; interval: 1; onTriggered: if (root.count > 0) root.enter() }
    transform: Translate { id: slide }
    ParallelAnimation {
        id: arrival
        NumberAnimation { target: root; property: "opacity"; from: 0; to: 1; duration: Theme.med; easing.type: Easing.OutCubic }
        NumberAnimation { target: slide; property: "x"; from: root.flat ? 0 : root.side * (root.width + 20); to: 0; duration: Theme.slow * 1.3; easing.type: Easing.OutBack; easing.overshoot: 1.1 }
    }
    ParallelAnimation {
        id: departure
        NumberAnimation { target: root; property: "opacity"; to: 0; duration: Theme.med; easing.type: Easing.InCubic }
        NumberAnimation { target: slide; property: "x"; to: root.side * (root.width + 20); duration: Theme.med; easing.type: Easing.InCubic }
    }
    SpringAnimation { id: back; target: slide; property: "x"; to: 0; spring: 4 * Theme.sk; damping: Math.min(1, 0.34 * Theme.dk) }

    HoverHandler { id: hover }
    DragHandler {
        id: drag
        target: null
        yAxis.enabled: false
        property real gone: 0
        onActiveTranslationChanged: if (active) {
            const x = activeTranslation.x;
            gone = x * root.side;
            slide.x = gone > 0 ? x : x / 5;        // it holds on the other way
            root.opacity = Math.max(0.25, 1 - Math.max(0, gone) / root.width);
        }
        onActiveChanged: {
            if (active) { arrival.stop(); back.stop(); gone = 0; }
            else if (gone > 90) root.leave(() => Notes.close(root.notes));
            else { root.opacity = 1; back.start(); }
        }
    }

    // The edges of those behind
    Repeater {
        model: root.open ? 0 : Math.min(root.count - 1, 2)
        Item {
            required property int index
            readonly property int inset: 14 * (index + 1)
            x: inset
            y: column.height + index * 6
            width: root.width - 2 * inset
            height: 6
            clip: true
            opacity: 0.8 - index * 0.25
            Glass { visible: !root.flat; y: -44; width: parent.width; height: 50; radius: 16; strong: true }
            Rectangle { visible: root.flat; y: -44; width: parent.width; height: 50; radius: 16; color: Theme.surfaceHi }
        }
    }

    Column {
        id: column
        width: root.width
        spacing: 6

        // Unfolded: the name, folding again, closing them all
        Item {
            visible: root.open
            width: parent.width
            height: 32
            Glass { visible: !root.flat; anchors.fill: parent; radius: 16; strong: true }
            Text {
                anchors { left: parent.left; leftMargin: 14; verticalCenter: parent.verticalCenter }
                text: (root.notes[0]?.app ?? "") + " · " + root.count
                textFormat: Text.PlainText
                color: Theme.fg
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 1
                font.weight: Font.DemiBold
            }
            Row {
                anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                spacing: 4
                CcButton { height: 24; icon: "󰅃"; onClicked: root.open = false }
                CcButton { height: 24; icon: "󰅖"; onClicked: root.leave(() => Notes.close(root.notes)) }
            }
        }
        Repeater {
            model: ScriptModel { values: root.open ? root.notes : root.notes.slice(0, 1) }
            NoteCard {
                required property var modelData
                note: modelData
                width: column.width
                height: implicitHeight
                flat: root.flat
                count: root.open ? 1 : root.count
                NumberAnimation on opacity { from: 0.3; to: 1; duration: Theme.med }
                onUnfold: root.open = true
                onCloseAsked: {
                    if (root.open && root.count > 1) Notes.close([note]);
                    else root.leave(() => Notes.close(root.notes));
                }
            }
        }
    }
}
