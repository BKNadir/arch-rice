import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

// Appels entrants Phone Link : la fenêtre « Incoming Call » de Phone Link est transformée
// en petite carte flottante en haut à droite (comme une notification), et une vraie
// sonnerie est jouée à la place du bip interne de Phone Link.
QtObject {
    id: root

    readonly property var incoming: Hyprland.toplevels.values.filter(t => {
        const title = t.title ?? t.lastIpcObject?.title ?? "";
        const cls = t.lastIpcObject?.class ?? t.lastIpcObject?.initialClass ?? "";
        if (!/^(Incoming Call|Appel entrant)$/i.test(title)) return false;
        return cls === "" || cls === "phonelink-linux";
    })
    readonly property bool ringing: incoming.length > 0
    property var arranged: ({})
    property var lastCalls: []

    onRingingChanged: {
        ringProc.command = ["sh", "-c",
            Quickshell.env("HOME") + "/.local/bin/qs-call-ring " + (ringing ? "start" : "stop")];
        ringProc.running = true;
        if (!ringing) arranged = ({});
    }
    onIncomingChanged: arrangeTimer.restart()

    property var ringProc: Process {
        id: ringProc
        running: false
    }

    function arrange(): void {
        const screen = Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name)
            ?? Quickshell.screens[0];
        const sw = screen ? screen.width : 1920;
        const x = sw - 376 - 8;
        const y = Theme.barHeight + 12;
        const present = ({});
        for (const t of incoming) {
            const addr = String(t.address).startsWith("0x") ? String(t.address) : "0x" + String(t.address);
            present[addr] = true;
            if (arranged[addr]) continue;
            Quickshell.execDetached(["sh", Quickshell.env("HOME") + "/.local/bin/qs-call-window", addr, String(x), String(y)]);
            arranged[addr] = true;
        }
        for (const addr in arranged) {
            if (!present[addr]) delete arranged[addr];
        }
    }

    property Timer arrangeTimer: Timer {
        interval: 70
        repeat: false
        onTriggered: root.arrange()
    }
}
