import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Pipewire

// A screen plugged in again, through a hub mostly, may stay black or silent while everything looks right here.
Scope {
    id: root

    // ---- Picture: its signal is cut for a second once it has settled, so that it takes it again
    property var fresh: []
    Connections {
        target: Hyprland
        function onRawEvent(event: var): void {
            if (event.name !== "monitoraddedv2") return;
            const name = event.data.split(",")[1] ?? "";
            // Screens that wake up often vanish for a moment: they were not plugged in, and would go dark again
            if (Date.now() - ShellState.wokeAt < 20000) return;
            if (!/^[A-Za-z][A-Za-z0-9-]*$/.test(name) || /^(eDP|DSI|LVDS|HEADLESS|FALLBACK|Virtual)/.test(name)) return;
            root.fresh = root.fresh.filter(n => n !== name).concat([name]);
            settled.restart();
        }
    }
    Timer {
        id: settled
        interval: 4000
        onTriggered: {
            const there = root.fresh.filter(n => Hyprland.monitors.values.some(m => m.name === n));
            root.fresh = [];
            if (there.length) ShellState.wokeAt = Date.now();      // the cut itself may make them vanish
            // In one go, the interface may start again meanwhile. Not while the screens are asleep, nor when the PC just woke up.
            for (const name of there)
                Quickshell.execDetached(["sh", "-c", 'hyprctl monitors | grep -q "dpmsStatus: 0" && exit; '
                    + 'woke=$(systemctl show -P InactiveEnterTimestamp --timestamp=unix systemd-suspend.service); woke=${woke#@}; '
                    + '[ $(($(date +%s) - ${woke:-0})) -lt 30 ] && exit; '
                    + 'set_to() { hyprctl dispatch "hl.dsp.dpms({ action = \\"$1\\", monitor = \\"$2\\" })"; }; '
                    + 'set_to disable "$1"; sleep 1; set_to enable "$1"', "sh", name]);
        }
    }

    // ---- Sound: bin/qs-screen-sound turns it back on
    readonly property string present: JSON.stringify([
        Pipewire.nodes.values.filter(n => n.isSink && !n.isStream && !Channels.own(n)).map(n => n.id + n.name),
        Outputs.unavailable, Pipewire.defaultAudioSink?.name ?? "", Quickshell.screens.map(s => s.name)])
    onPresentChanged: { soon.restart(); later.restart(); }

    // The sound server sets the outputs up in the meantime, sometimes twice
    Timer { id: soon; interval: 1500; onTriggered: check.run([Quickshell.env("HOME") + "/.local/bin/qs-screen-sound"]) }
    Timer { id: later; interval: 6000; onTriggered: soon.triggered() }
    Cmd {
        id: check
        onDone: (out, code) => { if (code !== 0 || out !== "") console.info("screen sound:", (out + err).trim()); }
    }
}
