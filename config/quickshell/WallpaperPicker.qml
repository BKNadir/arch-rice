import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

// Wallpaper picker: an endless ring of slanted cards over the desktop, the chosen one wide open in the middle.
// The cards are placed from one number, `ring`, that glides to the chosen place: nothing else is animated.
//   Super + W   |   qs ipc call wallpaper toggle
PanelWindow {
    id: win

    readonly property bool open: ShellState.wallpaperPickerOpen
    readonly property var files: WallpaperState.files
    readonly property int count: files.length

    // `goal` runs on without end, so that the ring always turns the short way; `index` is the picture it falls on.
    property int goal: 0
    readonly property int index: count > 0 ? wrap(goal, count) : -1
    readonly property string current: index >= 0 ? files[index] : ""
    property real ring: goal
    property bool gliding: false
    Behavior on ring {
        enabled: win.gliding && Theme.tk > 0
        SmoothedAnimation { velocity: -1; duration: Theme.slow }
    }

    // Everything follows the height of the screen
    readonly property real cardHeight: Math.round(height * 0.42)
    readonly property real wide: Math.min(width * 0.7, cardHeight * 1.6)
    readonly property real narrow: cardHeight * 0.38
    readonly property real gapWidth: Theme.gap + 4
    readonly property real slant: 0.28

    function wrap(i: int, n: int): int { return ((i % n) + n) % n; }

    function choose(steps: int): void {
        if (count === 0 || steps === 0) return;
        gliding = true;
        goal += steps;
        settle.restart();
    }
    function chooseAny(): void {
        if (count > 1) choose(1 + Math.floor(Math.random() * (count - 1)));
    }
    // Straight to the wallpaper in use
    function rest(): void {
        gliding = false;
        goal = Math.max(0, files.indexOf(WallpaperState.path));
    }
    function use(): void {
        settle.stop();
        if (current !== "" && current !== WallpaperState.path) WallpaperState.set(current);
    }
    function finish(): void {
        use();
        ShellState.wallpaperPickerOpen = false;
    }

    onOpenChanged: {
        if (!open) { settle.stop(); return; }
        WallpaperState.scan();
        rest();
        keys.forceActiveFocus();
    }
    onFilesChanged: if (open) rest()

    // The desktop changes once the ring stops, not at each card passed
    Timer { id: settle; interval: 220; onTriggered: if (win.open) win.use() }

    visible: open || stage.opacity > 0
    screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    mask: Region { item: win.open ? stage : null }
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "qs-wallpaper-picker"

    Item {
        id: keys
        focus: true
        Keys.onLeftPressed: win.choose(-1)
        Keys.onUpPressed: win.choose(-1)
        Keys.onRightPressed: win.choose(1)
        Keys.onDownPressed: win.choose(1)
        Keys.onReturnPressed: win.finish()
        Keys.onEnterPressed: win.finish()
        Keys.onSpacePressed: win.finish()
        Keys.onEscapePressed: win.finish()
        Keys.onPressed: event => {
            if (event.key !== Qt.Key_R) return;
            win.chooseAny();
            event.accepted = true;
        }
    }

    Item {
        id: stage
        anchors.fill: parent
        opacity: win.open ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.med } }

        // Above or below the cards: done. Between two of them, a click that missed.
        MouseArea {
            anchors.fill: parent
            onClicked: mouse => { if (Math.abs(mouse.y - height / 2) > win.cardHeight * 0.55) win.finish(); }
        }

        WheelHandler {
            property real turned: 0
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            orientation: Qt.Vertical
            onWheel: event => {
                turned += event.angleDelta.y !== 0 ? event.angleDelta.y : event.angleDelta.x;
                const steps = Math.trunc(turned / 120);
                turned -= steps * 120;
                win.choose(-steps);
            }
        }
        // A finger pulls the ring along
        DragHandler {
            property int passed: 0
            target: null
            yAxis.enabled: false
            onActiveChanged: passed = 0
            onActiveTranslationChanged: {
                const now = Math.round(activeTranslation.x / (win.narrow + win.gapWidth));
                if (active && now !== passed) { win.choose(passed - now); passed = now; }
            }
        }

        Repeater {
            model: win.visible ? win.files : []

            Item {
                id: card
                required property int index
                required property string modelData

                // Places away from the middle, counted the short way round, and how far open (1 in the middle)
                readonly property real away: {
                    const n = win.count, d = card.index - win.ring;
                    return d - n * Math.round(d / n);
                }
                readonly property real opened: Math.max(0, 1 - Math.abs(away))
                readonly property real centre: away * (win.narrow + win.gapWidth)
                    + Math.max(-1, Math.min(1, away)) * (win.wide - win.narrow) / 2

                width: win.narrow + (win.wide - win.narrow) * opened
                height: win.cardHeight * (1 + 0.08 * opened)
                x: (stage.width - width) / 2 + centre
                y: (stage.height - height) / 2
                opacity: 0.55 + 0.45 * opened
                visible: x + width > -height && x < stage.width + height

                transform: Shear { origin.y: card.height / 2; xFactor: -win.slant }

                Rectangle {
                    anchors.fill: parent
                    color: Theme.glassStrong
                    clip: true

                    Loader {
                        anchors.centerIn: parent
                        active: card.visible
                        // Leant back the other way, the picture stands straight inside the slanted card
                        sourceComponent: Image {
                            readonly property string whole: "file://" + card.modelData
                            width: win.wide + win.cardHeight * 1.08 * win.slant
                            height: win.cardHeight * 1.08
                            transform: Shear { origin.y: win.cardHeight * 0.54; xFactor: win.slant }
                            asynchronous: true
                            fillMode: Image.PreserveAspectCrop
                            sourceSize: Qt.size(width, height)
                            source: "file://" + WallpaperState.thumb(card.modelData)
                            onStatusChanged: if (status === Image.Error && source != whole) source = whole
                        }
                    }
                }
                Rectangle {
                    anchors.fill: parent
                    color: "transparent"
                    antialiasing: true
                    border { width: 2; color: card.opened > 0.5 ? Theme.accent : Theme.borderHi }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: card.opened > 0.5 ? win.finish() : win.choose(Math.round(card.away))
                }
            }
        }

        // What is chosen, and the same actions for the mouse and the finger
        Rectangle {
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Theme.gap * 3 }
            width: actions.width + 20
            height: actions.height + 16
            radius: height / 2
            color: Theme.glassStrong
            border { width: 1; color: Theme.border }

            MouseArea { anchors.fill: parent }
            Row {
                id: actions
                anchors.centerIn: parent
                spacing: 8
                CcButton { icon: "󰁍"; onClicked: win.choose(-1) }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, 320)
                    elide: Text.ElideMiddle
                    text: win.count > 0 ? win.current.split("/").pop() + "   " + (win.index + 1) + " / " + win.count : "…"
                    color: Theme.fg
                    font { family: Theme.font; pixelSize: Theme.fontSize }
                }
                CcButton { icon: "󰁔"; onClicked: win.choose(1) }
                CcButton { icon: "󰒝"; onClicked: win.chooseAny() }
                CcButton { icon: "󰅖"; onClicked: win.finish() }
            }
        }
    }
}
