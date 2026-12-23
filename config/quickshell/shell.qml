//@ pragma UseQApplication
import QtQuick
import Quickshell
import Quickshell.Io

// Point d'entrée Quickshell : barre + fond d'écran par écran, et les surfaces globales.
// Contrôle depuis Hyprland ou un terminal :
//   qs ipc call launcher toggle | clipboard
//   qs ipc call power toggle
//   qs ipc call help toggle
//   qs ipc call tablet toggle | auto | lock | keyboard | calibrate | status
//   qs ipc call panel toggle wifi|bluetooth|audio|system|media|settings
//   qs ipc call lock lock
//   qs ipc call wallpaper toggle | open | close | next | prev | random | set <chemin>
//   qs ipc call files toggle | open [chemin/uri] | close
ShellRoot {
    Variants {
        model: Quickshell.screens

        Scope {
            id: perScreen
            required property var modelData

            Wallpaper { screen: perScreen.modelData }
            Bar { screen: perScreen.modelData }
        }
    }

    Launcher {}
    PowerMenu {}
    Lock {}
    Idle {}
    Welcome {}
    Notifications {}
    PolkitDialog {}
    Osd {}
    Panels {}
    Help {}
    WallpaperPicker {}
    FileManager {}
    FilePicker {}
    Osk {}
    OskHandle {}
    ControlCenter {}
    NightLight {}
    Calibration {}

    IpcHandler {
        target: "panel"
        function toggle(name: string): void { ShellState.togglePanel(name); }
    }

    // Interface texts for scripts: qs ipc call i18n text KEY
    IpcHandler {
        target: "i18n"
        function text(key: string): string { return I18n.t(key); }
    }
    IpcHandler {
        target: "launcher"
        function toggle(): void { ShellState.toggleLauncher("apps"); }
        function clipboard(): void { ShellState.toggleLauncher("clip"); }
    }

    IpcHandler {
        target: "power"
        function toggle(): void { ShellState.togglePower(); }
    }

    IpcHandler {
        target: "help"
        function toggle(): void { ShellState.toggleHelp(); }
    }

    IpcHandler {
        target: "lock"
        function lock(): void { ShellState.lock(); }
    }
}
