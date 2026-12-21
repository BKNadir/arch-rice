import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

// Menus déroulants sous la barre (Wi-Fi, Bluetooth, Son, Système).
//   qs ipc call panel toggle wifi|bluetooth|audio|system|settings|media
// La fenêtre a une taille fixe et transparente ; seule la carte capte la souris (mask)
// et la carte s'ouvre / change de hauteur avec un ressort.
PanelWindow {
    id: win

    readonly property bool open: ShellState.panel !== ""
    property string current: "wifi"   // dernier menu affiché (conservé pendant la fermeture)
    Connections {
        target: ShellState
        function onPanelChanged() { if (ShellState.panel !== "") win.current = ShellState.panel; }
    }

    visible: card.shown
    screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
    anchors { top: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore   // ne pas réserver d'espace : les fenêtres restent collées à la barre
    margins { top: 4 }
    implicitHeight: 720
    color: "transparent"
    mask: Region { item: card }
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    WlrLayershell.namespace: "qs-panel"

    HyprlandFocusGrab {
        // Le clavier tactile fait partie de la zone : le toucher ne ferme pas ce menu
        windows: ShellState.oskOpen && ShellState.oskWindow ? [win, ShellState.oskWindow] : [win]
        active: win.open
        onCleared: ShellState.panel = ""
    }

    Popout {
        id: card
        open: win.open
        readonly property bool centered: win.current === "media"
        y: 0
        x: centered ? (win.width - width) / 2 : win.width - width - Theme.gap
        Behavior on x { SpringAnimation { spring: 3.5 * Theme.sk; damping: Math.min(1, 0.32 * Theme.dk) } }
        width: Theme.touch ? 440 : 380
        height: Math.min(win.height, (loader.item?.implicitHeight ?? 0) + 32)
        originX: centered ? width / 2 : width - 60
        originY: 0
        Behavior on height { SpringAnimation { spring: 4 * Theme.sk; damping: Math.min(1, 0.34 * Theme.dk); epsilon: 0.5 } }

        ConfirmDialog {
            z: 10
            anchors.fill: parent
        }

        Flickable {
            anchors.fill: parent
            anchors.margins: 16
            contentHeight: loader.item?.implicitHeight ?? 0
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Loader {
                id: loader
                width: parent.width
                focus: true
                Keys.onEscapePressed: ShellState.panel = ""
                sourceComponent: {
                    switch (win.current) {
                    case "bluetooth": return bluetooth;
                    case "audio": return audio;
                    case "system": return system;
                    case "settings": return settings;
                    case "media": return media;
                    default: return wifi;
                    }
                }
                // Fondu + glissement du contenu quand on change de menu
                onLoaded: { item.opacity = 0; item.y = 8; appear.restart(); }
            }

            ParallelAnimation {
                id: appear
                NumberAnimation { target: loader.item; property: "opacity"; to: 1; duration: Theme.med; easing.type: Easing.OutCubic }
                SpringAnimation { target: loader.item; property: "y"; to: 0; spring: 4 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) }
            }
        }
    }

    // Fermer le menu annule une confirmation en cours
    Connections {
        target: ShellState
        function onPanelChanged() { if (ShellState.panel === "") ShellState.confirm = null; }
    }

    Component { id: wifi; WifiPanel {} }
    Component { id: bluetooth; BluetoothPanel {} }
    Component { id: audio; AudioPanel {} }
    Component { id: system; SystemPanel {} }
    Component { id: settings; SettingsPanel {} }
    Component { id: media; MediaPanel {} }
}
