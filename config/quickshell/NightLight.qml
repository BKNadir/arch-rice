import QtQuick
import Quickshell
import Quickshell.Io

// Éclairage nocturne : filtre chaud de l'écran avec hyprsunset (Settings.nightLight / nightTemp).
// Le processus est recréé quand la température change.
Scope {
    id: root
    property bool available: false
    property bool restarting: false

    Process {
        running: true
        command: ["sh", "-c", "command -v hyprsunset"]
        onExited: code => root.available = code === 0
    }

    Connections {
        target: Settings.data
        function onNightTempChanged() { root.restarting = true; restartTimer.restart(); }
    }
    Timer { id: restartTimer; interval: 250; onTriggered: root.restarting = false }

    LazyLoader {
        active: root.available && Settings.data.nightLight && !root.restarting
        component: Process {
            running: true
            command: ["hyprsunset", "-t", String(Settings.data.nightTemp)]
        }
    }
}
