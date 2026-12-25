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
//   qs ipc call calculator toggle | open | close
ShellRoot {
    id: root
    // The wallpaper and the bar show up first: loading everything took over half a second more
    property bool shown: false
    readonly property var surfaces: [
        "Launcher", "PowerMenu", "Idle", "Notifications", "PolkitDialog", "Osd", "KeyboardOsd",
        "Panels", "Help", "WallpaperPicker", "FileManager", "TaskManager", "Calculator", "FilePicker", "Osk",
        "OskHandle", "PhoneCare", "PluggedScreen", "LidPrompt", "ScreenIdentify", "ControlCenter", "NightLight", "Calibration"
    ]
    Timer { interval: 1; running: true; onTriggered: root.shown = true }

    Variants {
        model: Quickshell.screens

        Scope {
            id: perScreen
            required property var modelData

            Wallpaper { screen: perScreen.modelData }
            Bar { screen: perScreen.modelData }
        }
    }

    Lock {}      // never late: a reload must not leave the screen unlocked

    // Everything else comes right after the first picture, without holding it back
    Variants {
        model: root.surfaces
        LazyLoader {
            required property string modelData
            source: Qt.resolvedUrl(modelData + ".qml")
            loading: root.shown
        }
    }

    IpcHandler {
        target: "panel"
        function toggle(name: string): void { ShellState.togglePanel(name); }
    }

    // At the end of an update (bin/simple-arch)
    IpcHandler {
        target: "shell"
        function reload(): string { again.start(); return "reloading"; }
    }
    Timer { id: again; interval: 100; onTriggered: Quickshell.reload(false) }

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
        target: "remote"
        function came(): void { root.tellRemote("REMOTE_CAME", "critical"); }
        function left(): void { root.tellRemote("REMOTE_LEFT", "normal"); }
    }
    function tellRemote(key: string, urgency: string): void {
        Quickshell.execDetached(["notify-send", "-a", I18n.t("REMOTE_DESKTOP"), "-i", "preferences-desktop-remote-desktop", "-u", urgency, I18n.t(key)]);
    }
    IpcHandler {
        target: "lock"
        function lock(): void { ShellState.lock(); }
    }
}
