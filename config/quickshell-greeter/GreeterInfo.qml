pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Greetd

// Runtime information for the greeter: user, host name, wallpaper and power actions.
// In preview mode it reads the live session values; under greetd it reads the files
// prepared by simple-arch-greeter-sync in /var/lib/simple-arch-greeter/.
Singleton {
    id: root

    // Live under greetd (GREETD_SOCK is set); QS_GREETER_FORCE_LIVE is a debugging aid.
    readonly property bool live: (Greetd.available || Quickshell.env("QS_GREETER_FORCE_LIVE") === "1")
                                 && Quickshell.env("QS_GREETER_DEMO") !== "1"
    property string user: ""
    property string hostname: ""
    property string wallpaper: ""

    // Emitted in preview mode instead of executing a real power action
    signal simulated(string action)

    function power(action: string): void {
        if (root.live) {
            const cmd = action === "suspend" ? "suspend" : action;
            Quickshell.execDetached(["systemctl", cmd]);
        } else {
            root.simulated(action);
        }
    }

    Process {
        id: info
        command: ["sh", "-c",
            'set -u\n' +
            'home="${HOME:-/root}"\n' +
            'dir="${QS_GREETER_STATE_DIR:-/var/lib/simple-arch-greeter}"\n' +
            'live="${QS_GREETER_LIVE:-0}"\n' +
            'if [ "$live" = 1 ]; then\n' +
            '  user=""\n' +
            '  [ -r "$dir/last-user" ] && user=$(head -n1 "$dir/last-user")\n' +
            '  wall=""\n' +
            '  for f in "$dir/wallpaper" "$dir"/wallpaper.*; do [ -f "$f" ] && wall="$f" && break; done\n' +
            'else\n' +
            '  user=$(id -un 2>/dev/null || true)\n' +
            '  wall=""\n' +
            '  f=$(ls -t "$home"/.local/state/quickshell/by-shell/*/wallpaper.txt 2>/dev/null | head -n1)\n' +
            '  [ -n "$f" ] && wall=$(head -n1 "$f")\n' +
            'fi\n' +
            '[ -n "${QS_GREETER_USER:-}" ] && user="$QS_GREETER_USER"\n' +
            '[ -n "${QS_GREETER_WALLPAPER:-}" ] && wall="$QS_GREETER_WALLPAPER"\n' +
            'host=$(hostname 2>/dev/null || cat /etc/hostname 2>/dev/null || true)\n' +
            'printf "%s\\n%s\\n%s\\n" "$user" "$host" "$wall"\n']
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.split("\n");
                root.user = (lines[0] ?? "").trim();
                root.hostname = (lines[1] ?? "").trim();
                root.wallpaper = (lines[2] ?? "").trim();
            }
        }
    }

    Component.onCompleted: info.running = true
}
