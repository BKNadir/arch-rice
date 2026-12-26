pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// The lid of a laptop. With another screen on, closing it turns the built-in screen and the rotation off, and asks
// on the other one (LidPrompt.qml): without an answer the PC is locked and sleeps, as it does with no other screen.
// Settings.data.lidDelay is the time to answer, in seconds; 0 asks nothing and the PC stays on.
Singleton {
    id: root

    property bool closed: false
    property bool asking: false
    readonly property int delay: Math.max(0, Math.min(60, Settings.data.lidDelay)) * 1000
    property double until: 0
    readonly property bool sleeps: !ShellState.stayAwake      // kept awake: it is only locked
    // Another screen shows something
    readonly property bool other: Displays.live.some(m => !m.internal && !m.disabled)

    function set(on: bool): void {
        if (on === closed) return;
        closed = on;
        tell();
        asking = false;
        if (!on) return;
        if (!other) leave(false);                       // systemd puts it to sleep by itself
        else if (delay === 0) return;                   // turned off in the settings: it goes on with the other screen
        else if (ShellState.locked) leave(true);        // nobody there to answer
        else { until = Date.now() + delay; asking = true; }
    }
    function keep(): void { asking = false; }
    function leave(sleep: bool): void {
        asking = false;
        if (Settings.data.lockOnSuspend || !sleep || !sleeps) ShellState.lock();
        if (sleep && sleeps) Quickshell.execDetached(["sh", "-c", "sleep 1; systemctl suspend"]);
    }
    Timer { interval: root.delay; running: root.asking; onTriggered: root.leave(true) }

    // The other screen is unplugged, the lid still closed: systemd puts the PC to sleep, never unlocked. Many screens
    // vanish for a moment when they wake up, so systemd is held back until it is sure that the screen is gone.
    property bool guarded: false
    onOtherChanged: look()
    onClosedChanged: look()
    function look(): void {
        if (closed && !other && guarded) { gone.start(); return; }
        gone.stop();
        guarded = closed && other;
    }
    Timer { id: gone; interval: 10000; onTriggered: { root.leave(false); release.restart(); } }
    Timer { id: release; interval: 1000; onTriggered: if (!root.other) root.guarded = false }
    Process {
        running: root.guarded
        command: ["systemd-inhibit", "--what=handle-lid-switch", "--mode=block", "--who=simple-arch-lid",
            "--why=Another screen is on", "tail", "--pid=" + Quickshell.processId, "-f", "/dev/null"]      // gone with the shell, even killed
    }

    // screens.lua reads it, also when Hyprland reloads
    function tell(): void {
        Quickshell.execDetached(["sh", "-c", 'f="$XDG_RUNTIME_DIR/qs-lid"; [ "$(cat "$f" 2>/dev/null)" = "$1" ] && exit; '
            + 'echo "$1" > "$f"; hyprctl eval "qs_screens()" >/dev/null', "sh", closed ? "closed" : "open"]);
    }

    // Started, or reloaded, with the lid closed: it was meant, nothing is asked
    Process {
        running: true
        command: ["busctl", "get-property", "org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.login1.Manager", "LidClosed"]
        stdout: StdioCollector { onStreamFinished: { root.closed = text.trim() === "b true"; root.tell(); } }
    }

    // hyprland.lua calls it when the lid moves.  qs ipc call lid set true | false,  keep,  status
    IpcHandler {
        target: "lid"
        function set(on: bool): void { root.set(on); }
        function keep(): void { root.keep(); }
        function status(): string { return (root.closed ? "closed" : "open") + (root.asking ? " asking" : ""); }
    }
}
