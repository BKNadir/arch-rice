import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

// A screen plugged in again may stay silent: its sound is checked when the outputs or the screens change.
Scope {
    id: root
    readonly property string present: JSON.stringify([
        Pipewire.nodes.values.filter(n => n.isSink && !n.isStream && !Channels.own(n)).map(n => n.id + n.name),
        Pipewire.defaultAudioSink?.name ?? "", Quickshell.screens.map(s => s.name)])
    onPresentChanged: { soon.restart(); later.restart(); }

    // The sound server sets the outputs up in the meantime, sometimes twice
    Timer { id: soon; interval: 1500; onTriggered: check.run([Quickshell.env("HOME") + "/.local/bin/qs-screen-sound"]) }
    Timer { id: later; interval: 6000; onTriggered: soon.triggered() }
    Cmd {
        id: check
        onDone: (out, code) => { if (code !== 0 || out !== "") console.info("screen sound:", (out + err).trim()); }
    }
}
