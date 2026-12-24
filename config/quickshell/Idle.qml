import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

// Gestion de l'inactivité (remplace hypridle). Respecte les inhibiteurs (vidéo plein écran, etc.).
// Délais en minutes, réglables dans le centre de contrôle (Énergie) ; 0 = jamais.
Scope {
    readonly property var s: Settings.data

    IdleMonitor {
        enabled: s.idleLock > 0 && !ShellState.stayAwake
        timeout: Math.max(1, s.idleLock) * 60
        respectInhibitors: true
        onIsIdleChanged: if (isIdle) ShellState.lock()
    }

    IdleMonitor {
        enabled: s.idleScreenOff > 0 && !ShellState.stayAwake
        timeout: Math.max(1, s.idleScreenOff) * 60
        respectInhibitors: true
        onIsIdleChanged: Hyprland.dispatch(`hl.dsp.dpms({ action = "${isIdle ? "disable" : "enable"}" })`)
    }

    IdleMonitor {
        enabled: s.idleSuspend > 0 && !ShellState.stayAwake
        timeout: Math.max(1, s.idleSuspend) * 60
        respectInhibitors: true
        onIsIdleChanged: if (isIdle) {
            if (s.lockOnSuspend) ShellState.lock();
            Quickshell.execDetached(["sh", "-c", "sleep 1; systemctl suspend"]);
        }
    }
}
