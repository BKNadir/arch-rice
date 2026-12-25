import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

// Gestion de l'inactivité (remplace hypridle). Respecte les inhibiteurs (vidéo plein écran, etc.).
// Délais en minutes, réglables dans le centre de contrôle (Énergie) ; 0 = jamais.
Scope {
    readonly property var s: Settings.data

    // Loaded again while the screens are off, nothing here remembers having put them out: light them, they rest again later.
    Component.onCompleted: rested(false)

    function rested(on: bool): void {
        if (!on) ShellState.wokeAt = Date.now();
        Hyprland.dispatch(`hl.dsp.dpms({ action = "${on ? "disable" : "enable"}" })`);
    }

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
        onIsIdleChanged: rested(isIdle)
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

    // Kept awake (coffee in the bar): a still picture would mark an OLED screen. It gets dark after
    // 3 minutes and is switched off after 10, while the PC goes on. A video being played prevents both.
    IdleMonitor {
        id: rest
        enabled: ShellState.stayAwake
        timeout: 180
        respectInhibitors: true
    }
    IdleMonitor {
        enabled: ShellState.stayAwake && s.idleScreenOff > 0
        timeout: 600
        respectInhibitors: true
        onIsIdleChanged: rested(isIdle)
    }

    // A black veil, not the brightness: it works on every screen and leaves nothing to put back
    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: veil
            required property var modelData
            readonly property bool dark: rest.isIdle && ShellState.stayAwake
            screen: modelData
            visible: dark || shade.opacity > 0
            color: "transparent"
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "simple-arch-veil"
            mask: Region {}      // clicks go through
            Rectangle {
                id: shade
                anchors.fill: parent
                color: "black"
                opacity: veil.dark ? 0.88 : 0
                Behavior on opacity { NumberAnimation { duration: veil.dark ? 1500 : 150 } }
            }
        }
    }
}
