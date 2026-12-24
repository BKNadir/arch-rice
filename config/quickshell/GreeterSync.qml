pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Pushes the DE appearance (theme, wallpaper, translations, user) to the session manager
// through ~/.local/bin/simple-arch-greeter-sync (/var/lib/simple-arch-greeter/).
// Debounced: several settings changes in a row trigger a single sync.
Singleton {
    id: root

    function schedule(): void { timer.restart(); }

    Component.onCompleted: timer.restart()

    Timer {
        id: timer
        interval: 800
        onTriggered: proc.running = true
    }

    Process {
        id: proc
        command: ["sh", "-c", "\"$HOME/.local/bin/simple-arch-greeter-sync\" >/dev/null 2>&1"]
    }
}
