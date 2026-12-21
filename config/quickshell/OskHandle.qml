import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

// Mode tablette : petite barre en bas de l'écran. Glisser vers le haut fait monter le clavier
// tactile en suivant le doigt (relâché au-delà d'un tiers, il s'ouvre) ; un simple toucher l'ouvre.
PanelWindow {
    id: win

    readonly property bool shown: Tablet.active && !ShellState.oskOpen && !ShellState.locked

    visible: shown || pill.opacity > 0.01
    screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
    anchors.bottom: true
    implicitWidth: 220
    implicitHeight: 28
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "qs-osk-handle"

    // Hauteur de glissement correspondant au clavier entièrement sorti
    readonly property real travel: 320

    MouseArea {
        id: area
        anchors.fill: parent
        property real startY: 0
        property bool moved: false

        onPressed: mouse => {
            startY = mouse.y;
            moved = false;
            ShellState.oskDrag = 0;
            ShellState.oskDragging = true;
        }
        onPositionChanged: mouse => {
            const dy = startY - mouse.y;
            if (Math.abs(dy) > 6) moved = true;
            ShellState.oskDrag = Math.max(0, Math.min(1, dy / win.travel));
        }
        onReleased: {
            const open = !moved || ShellState.oskDrag > 0.33;
            ShellState.oskDragging = false;
            if (open) ShellState.oskOpen = true;
            ShellState.oskDrag = 0;
        }
        onCanceled: { ShellState.oskDragging = false; ShellState.oskDrag = 0; }
    }

    // La barre : pilule en verre qui s'élargit et monte légèrement quand on la tire
    Rectangle {
        id: pill
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - 12 - ShellState.oskDrag * 8
        width: 110 + ShellState.oskDrag * 60 + (area.pressed ? 10 : 0)
        height: 6
        radius: 3
        color: area.pressed ? Theme.accent : Theme.fg
        opacity: win.shown ? (area.pressed ? 1 : 0.55) : 0
        Behavior on opacity { NumberAnimation { duration: Theme.med } }
        Behavior on width { SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }
        Behavior on color { ColorAnimation { duration: Theme.fast } }
    }
}
