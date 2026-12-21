import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

// Gestion de l'inactivité (remplace hypridle). Respecte les inhibiteurs (vidéo plein écran, etc.).
//   10 min : verrouillage  |  11 min : écran éteint  |  30 min : mise en veille
Scope {
    IdleMonitor {
        timeout: 600
        respectInhibitors: true
        onIsIdleChanged: if (isIdle) ShellState.lock()
    }

    IdleMonitor {
        timeout: 660
        respectInhibitors: true
        onIsIdleChanged: Hyprland.dispatch(`hl.dsp.dpms({ action = "${isIdle ? "disable" : "enable"}" })`)
    }

    IdleMonitor {
        timeout: 1800
        respectInhibitors: true
        onIsIdleChanged: if (isIdle) Quickshell.execDetached(["systemctl", "suspend"])
    }
}
