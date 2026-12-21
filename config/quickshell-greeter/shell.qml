//@ pragma UseQApplication
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Greetd

// Entry point of the arch-rice session manager (greeter).
// Preview in the current session (floating window, simulated sign-in):
//   qs -p ~/dotfiles/config/quickshell-greeter
// or the helper: ~/.local/bin/qs-greeter-demo
// Under greetd it runs fullscreen and authenticates through Quickshell.Services.Greetd.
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

    // Real greeter: fullscreen layer surface with exclusive keyboard focus
    PanelWindow {
        id: liveWin
        visible: GreeterInfo.live
        anchors { top: true; bottom: true; left: true; right: true }
        color: "#07080f"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: GreeterInfo.live ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        WlrLayershell.namespace: "arch-rice-greeter"

        Loader {
            anchors.fill: parent
            active: GreeterInfo.live
            sourceComponent: liveGreeter
        }
    }
}
