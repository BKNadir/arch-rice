//@ pragma UseQApplication
import QtQuick
import Quickshell
import Quickshell.Services.Greetd

// Entry point of the arch-rice session manager (greeter).
// Preview in the current session (floating window, simulated sign-in):
//   qs -p ~/dotfiles/config/quickshell-greeter
// or the helper: ~/.local/bin/qs-greeter-demo
// Under greetd it runs inside cage (kiosk compositor), which fullscreens the window,
// and authenticates through Quickshell.Services.Greetd.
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

    // Real greeter: a regular toplevel window covering the whole output.
    // (cage has no wlr-layer-shell, so a layer surface would not be mapped.)
    // Its size follows the screen explicitly: relying on cage to maximize it left a
    // small 1280x800 window in the middle of large (4K) outputs.
    FloatingWindow {
        id: liveWin
        visible: GreeterInfo.live
        title: "arch-rice — gestionnaire de session"
        readonly property var scr: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
        screen: scr
        implicitWidth: scr ? scr.width : 1280
        implicitHeight: scr ? scr.height : 800
        color: "#07080f"

        Loader {
            anchors.fill: parent
            active: GreeterInfo.live
            sourceComponent: liveGreeter
        }
    }
}
