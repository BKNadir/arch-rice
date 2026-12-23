import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Mpris

// What this computer does by itself for the phone: quiet during calls, low battery, lock when it leaves.
Scope {
    id: root

    // ---- The music of this computer stops for a call; the phone sees to its own.
    readonly property bool inCall: Phone.calls.length > 0
    // Followed from the start: asked for only at the first call, the list would still be empty.
    readonly property var players: Mpris.players.values
    property var paused: []
    onInCallChanged: {
        if (inCall) {
            resume.stop();
            if (!Settings.data.phoneCallPause) return;
            const playing = players.filter(p => p.isPlaying && p.canPause);
            playing.forEach(p => p.pause());
            paused = paused.concat(playing);
        } else if (paused.length > 0) resume.restart();
    }
    Timer {
        id: resume
        interval: 1200      // the call's sound has to be gone first
        onTriggered: {
            const here = root.players;
            root.paused.filter(p => here.includes(p) && !p.isPlaying && p.canPlay).forEach(p => p.play());
            root.paused = [];
        }
    }

    // ---- Battery: told once at 20 %, once at 10 %, and again only after a charge.
    readonly property var level: Phone.connected && Phone.battery !== null ? Phone.battery
                               : Phone.linked ? Phone.topics.status?.batteryPercent ?? null : null
    readonly property bool charging: Phone.linked && (Phone.topics.status?.charging ?? false)
    property int told: 100
    function checkBattery(): void {
        if (level === null) return;
        if (charging || level > 25) { told = 100; return; }
        const step = level <= 10 ? 10 : level <= 20 ? 20 : 100;
        if (step >= told) return;
        told = step;
        if (Settings.data.phoneBatteryAlert)
            Phone.tell(I18n.t("PHONE_BATTERY_LOW_X", [level]), I18n.t("PHONE_BATTERY_LOW_HINT"));
    }
    onLevelChanged: settle.restart()
    onChargingChanged: settle.restart()
    // The level and the charge come one after the other.
    Timer { id: settle; interval: 3000; onTriggered: root.checkBattery() }

    // ---- Out of reach: locks once, when nobody touches this computer. Someone who does is there without the phone.
    readonly property bool lost: Phone.topics.lost ?? false
    property bool armed: false
    onLostChanged: {
        armed = lost && Settings.data.phoneAwayLock && !ShellState.locked;
        if (!armed) return;
        grace.restart();
        Phone.tell(I18n.t("PHONE_LOST"), I18n.t("PHONE_LOST_HINT"));
    }
    IdleMonitor {
        id: idle
        enabled: root.armed
        timeout: 20
        respectInhibitors: false
        onIsIdleChanged: root.lockAway()
    }
    function lockAway(): void {
        if (!armed || !idle.isIdle || grace.running) return;
        armed = false;
        if (!ShellState.locked) ShellState.lock();
    }
    // A short cut is not a departure.
    Timer { id: grace; interval: 20000; onTriggered: root.lockAway() }
    // Still in use long after: the phone was left somewhere, or its battery is empty.
    Timer { running: root.armed; interval: 600000; onTriggered: root.armed = false }
}
