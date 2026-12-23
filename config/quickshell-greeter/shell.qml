//@ pragma UseQApplication
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Greetd

// Entry point of the arch-rice session manager (greeter).
// Preview in the current session (floating window, simulated sign-in):
//   qs -p ~/dotfiles/config/quickshell-greeter
// or the helper: ~/.local/bin/qs-greeter-demo
// Under greetd it runs inside a minimal Hyprland session (hyprland.lua) as a fullscreen
// wlr-layer-shell surface (no window, no frame), and authenticates through
// Quickshell.Services.Greetd.
ShellRoot {
    Component {
        id: previewGreeter
        Greeter { live: false }
    }
    Component {
        id: liveGreeter
        Greeter { live: true }
    }

    // Preview window: usable from the current Hyprland session without logging out
    FloatingWindow {
        id: preview
        visible: !GreeterInfo.live
        title: "arch-rice — gestionnaire de session (aperçu)"
        implicitWidth: 1120
        implicitHeight: 760
        minimumSize: Qt.size(860, 620)
        color: "#07080f"

        Loader {
            anchors.fill: parent
            active: !GreeterInfo.live
            sourceComponent: previewGreeter
        }
    }

    // Real greeter: fullscreen overlay layer surface, no window at all.
    // Under greetd the greeter runs inside a minimal Hyprland session (hyprland.lua),
    // which provides wlr-layer-shell and the display scale: the surface covers every
    // output edge to edge, with no border, decoration or white frame around it.
    PanelWindow {
        id: liveWin
        visible: GreeterInfo.live
        readonly property var scr: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
        screen: scr
        anchors { top: true; bottom: true; left: true; right: true }
        color: "#000000"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
        WlrLayershell.namespace: "arch-rice-greeter"

        Loader {
            anchors.fill: parent
            active: GreeterInfo.live
            sourceComponent: liveGreeter
        }
    }
}
