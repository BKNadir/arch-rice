import QtQuick
import Quickshell
import Quickshell.Wayland

// The notifications on the screen: on the one in use when they come, at the place chosen in the settings.
// They slide in from their side, stay a few seconds, and go behind the bell of the bar. Critical ones stay.
Variants {
    model: Quickshell.screens

    PanelWindow {
        id: win
        required property var modelData
        // Those of a screen that was unplugged come to the first one
        readonly property bool first: Quickshell.screens[0]?.name === modelData.name
        readonly property var notes: Notes.all.filter(x => x.popup && (x.screen === modelData.name
            || first && !Quickshell.screens.some(s => s.name === x.screen)))
        readonly property bool up: Notes.place.startsWith("top")
        readonly property bool down: Notes.place.startsWith("bottom")
        readonly property int most: 4
        // The newest beside its corner
        readonly property var keys: { const k = Notes.keysOf(notes); return down ? k.reverse() : k; }
        onKeysChanged: Qt.callLater(crowd)
        // Too many applications at once: the oldest go behind the bell
        function crowd(): void {
            const soft = Notes.keysOf(notes).filter(k => !k.endsWith("!"));
            for (const k of soft.slice(most)) Notes.rest(notes.filter(x => x.key === k));
        }

        screen: modelData
        visible: notes.length > 0 && ShellState.panel !== "notes"      // that menu shows them too
        anchors { top: true; bottom: true; left: Notes.side < 0; right: Notes.side > 0 }
        exclusionMode: ExclusionMode.Ignore
        implicitWidth: 420 + 2 * Theme.gap
        color: "transparent"
        mask: Region { item: area }
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "qs-notifications"
        WlrLayershell.keyboardFocus: notes.includes(Notes.replying) ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        // In place at once when the first one comes, gently afterwards
        property bool settled: false
        onVisibleChanged: { settled = false; if (visible) settle.restart(); }
        Timer { id: settle; interval: 120; onTriggered: win.settled = true }

        Item {
            id: area
            readonly property real topEdge: Theme.barHeight + 2 * Theme.gap
            readonly property real room: win.height - topEdge - Theme.gap
            x: Theme.gap
            width: win.width - 2 * Theme.gap
            height: Math.min(cards.height, room)
            y: win.up ? topEdge : win.down ? win.height - Theme.gap - height : Math.max(topEdge, (win.height - height) / 2)
            Behavior on y { enabled: win.settled; NumberAnimation { duration: Theme.med; easing.type: Easing.OutCubic } }

            Flickable {
                id: flick
                anchors.fill: parent
                contentHeight: cards.height
                interactive: contentHeight > height + 1
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: cards
                    width: area.width
                    spacing: Theme.gap
                    move: Transition { NumberAnimation { property: "y"; duration: Theme.med; easing.type: Easing.OutCubic } }

                    Repeater {
                        model: ScriptModel { values: win.keys }
                        NoteStack {
                            id: stack
                            required property string modelData
                            width: cards.width
                            height: implicitHeight
                            notes: win.notes.filter(x => x.key === modelData)
                            readonly property var last: notes[0] ?? null

                            Timer {
                                id: life
                                readonly property real asked: stack.last?.n?.expireTimeout ?? 0      // some give seconds
                                interval: stack.open ? 12000 : asked > 0 ? Math.min(Math.max(asked * (asked < 100 ? 1000 : 1), 2000), 15000) : 6000
                                running: stack.last !== null && !stack.last.critical && !stack.held && !stack.after
                                onTriggered: { const shown = stack.notes.slice(); stack.leave(() => Notes.rest(shown)); }
                            }
                            // One more: its time starts again
                            readonly property double newest: last?.time ?? 0
                            onNewestChanged: if (life.running) life.restart()
                        }
                    }

                    CcButton {
                        visible: win.keys.length > 1
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: I18n.t("CLEAR_ALL")
                        icon: "󰎟"
                        onClicked: Notes.close(win.notes)
                        Glass { z: -1; anchors.fill: parent; radius: height / 2; strong: true }
                    }
                }
            }
        }
    }
}
