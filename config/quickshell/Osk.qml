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

    function mods(ctrl: bool, alt: bool, down: bool): var {
        const m = [];
        if (ctrl) m.push(down ? "-M" : "-m", "ctrl");
        if (alt) m.push(down ? "-M" : "-m", "alt");
        return m;
    }

    Glass {
        id: panel
        strong: true
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width - 2 * Theme.gap, 1180)
        height: kb.implicitHeight + 28
        radius: Theme.radiusLg

        transform: Translate {
            id: slide
            y: win.open ? 0 : panel.height + 12
            Behavior on y { SpringAnimation { spring: 3.6 * Theme.sk; damping: Math.min(1, 0.32 * Theme.dk); epsilon: 0.5 } }
        }

        Keyboard {
            id: kb
            anchors.fill: parent
            anchors.margins: 14

            onTextKey: (text, ctrl, alt) => {
                // wtype lit « -x » comme une option : passer ces caractères par leur nom de touche
                const body = text === "-" ? ["-k", "minus"] : [text];
                win.send(win.mods(ctrl, alt, true).concat(body, win.mods(ctrl, alt, false)));
            }
            onSpecialKey: (keysym, ctrl, alt) => {
                win.send(win.mods(ctrl, alt, true).concat(["-k", keysym], win.mods(ctrl, alt, false)));
            }
            onHideRequested: { win.autoOpened = false; ShellState.oskOpen = false; }
        }
    }
}
