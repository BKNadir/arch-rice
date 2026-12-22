import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

// Clavier à l'écran (mode tablette). Tape dans l'application active avec wtype, sans jamais
// prendre le focus clavier. Réserve sa hauteur pour que les fenêtres remontent au-dessus.
// Ouverture : bouton clavier de la barre, ou automatiquement avec le lanceur (réglage oskAuto).
PanelWindow {
    id: win

    readonly property bool open: ShellState.oskOpen
    Component.onCompleted: ShellState.oskWindow = win

    visible: open || slide.y < panel.height - 1
    screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
    anchors { bottom: true; left: true; right: true }
    implicitHeight: panel.height + 8
    exclusiveZone: open ? implicitHeight : 0
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "qs-osk"

    // Lanceur ouvert en mode tablette : clavier automatique, refermé avec le lanceur
    property bool autoOpened: false
    property real closeDrag: 0
    Connections {
        target: ShellState
        function onLauncherOpenChanged() {
            if (!Tablet.active || !Settings.data.oskAuto) return;
            if (ShellState.launcherOpen && !ShellState.oskOpen) {
                win.autoOpened = true;
                ShellState.oskOpen = true;
            } else if (!ShellState.launcherOpen && win.autoOpened) {
                win.autoOpened = false;
                ShellState.oskOpen = false;
            }
        }
    }

    function send(args: var): void {
        Quickshell.execDetached(["wtype"].concat(args));
    }

    function mods(ctrl: bool, alt: bool, meta: bool, altgr: bool, down: bool): var {
        const m = [];
        const flag = down ? "-M" : "-m";
        if (ctrl) m.push(flag, "ctrl");
        if (alt) m.push(flag, "alt");
        if (meta) m.push(flag, "logo");
        if (altgr) m.push(flag, "altgr");
        return m;
    }

    Glass {
        id: panel
        strong: true
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width - 2 * Theme.gap, 1180)
        height: kb.implicitHeight + 28 + 14
        radius: Theme.radiusLg

        // Ouverture : suit le doigt tiré depuis la barre du bas (ShellState.oskDrag) ;
        // fermeture : suit le doigt tiré vers le bas depuis la poignée (closeDrag)
        transform: Translate {
            id: slide
            y: win.open ? win.closeDrag : (panel.height + 12) * (1 - ShellState.oskDrag)
            Behavior on y {
                enabled: !ShellState.oskDragging && !grab.pressed
                SpringAnimation { spring: 3.6 * Theme.sk; damping: Math.min(1, 0.32 * Theme.dk); epsilon: 0.5 }
            }
        }

        // Poignée : glisser vers le bas pour ranger le clavier
        MouseArea {
            id: grab
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: 26
            property real startY: 0
            function sceneY(y: real): real { return mapToItem(null, 0, y).y; }
            onPressed: mouse => { startY = sceneY(mouse.y); }
            onPositionChanged: mouse => { win.closeDrag = Math.max(0, sceneY(mouse.y) - startY); }
            onReleased: {
                if (win.closeDrag > 60) { win.autoOpened = false; ShellState.oskOpen = false; }
                win.closeDrag = 0;
            }
            onCanceled: win.closeDrag = 0

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 9
                width: grab.pressed ? 130 : 110
                height: 6
                radius: 3
                color: grab.pressed ? Theme.accent : Theme.fg
                opacity: grab.pressed ? 1 : 0.45
                Behavior on width { SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }
            }
        }

        Keyboard {
            id: kb
            anchors.fill: parent
            anchors.margins: 14
            anchors.topMargin: 28

            onTextKey: (text, ctrl, alt, meta, altgr) => {
                // wtype lit « -x » comme une option : passer ces caractères par leur nom de touche
                const body = text === "-" ? ["-k", "minus"] : [text];
                win.send(win.mods(ctrl, alt, meta, false, true).concat(body, win.mods(ctrl, alt, meta, false, false)));
            }
            onSpecialKey: (keysym, ctrl, alt, meta, altgr) => {
                win.send(win.mods(ctrl, alt, meta, altgr, true).concat(["-k", keysym], win.mods(ctrl, alt, meta, altgr, false)));
            }
            onHideRequested: { win.autoOpened = false; ShellState.oskOpen = false; }
        }
    }
}
