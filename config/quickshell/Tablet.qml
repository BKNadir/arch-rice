pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Mode tablette du portable convertible.
//  - Écran replié : lu par ~/.local/bin/tablet-switch-watch (interrupteur SW_TABLET_MODE),
//    avec les raccourcis « switch » de Hyprland en secours (qs ipc call tablet hardware true|false).
//  - Orientation : accéléromètre via iio-sensor-proxy (`monitor-sensor --accel`).
//  - Application : qs_tablet({...}) dans hyprland.lua via `hyprctl eval`, et l'état est enregistré
//    dans ~/.config/hypr/qs-tablet-state.lua pour survivre aux rechargements de Hyprland.
Singleton {
    id: root

    readonly property var s: Settings.data

    // --- État matériel -----------------------------------------------------
    property bool folded: false            // écran replié derrière le clavier
    property string switchStatus: "inconnu" // ok | noaccess | absent | inconnu
    property bool hasAccel: false
    property string orientation: "normal"   // normal | left-up | right-up | bottom-up
    property bool rotationLocked: false     // verrou temporaire (bouton de la barre)

    // --- État dérivé -------------------------------------------------------
    readonly property bool active: s.tabletMode === "tablette" || (s.tabletMode === "auto" && folded)
    readonly property bool rotating: !rotationLocked && hasAccel
                                     && (s.autoRotate === "toujours" || (s.autoRotate === "tablette" && active))
    readonly property int transform: rotating ? ({ "normal": 0, "left-up": 1, "bottom-up": 2, "right-up": 3 }[orientation] ?? 0) : 0
    readonly property bool portrait: transform === 1 || transform === 3
    // On ne coupe le clavier intégré que si l'écran est réellement replié (jamais sur simple forçage)
    readonly property bool inputsOff: folded && s.tabletMode !== "pc" && s.tabletDisableInputs

    onTransformChanged: applyTimer.restart()
    onInputsOffChanged: applyTimer.restart()
    onActiveChanged: if (!active) ShellState.oskOpen = false

    Timer {
        id: applyTimer
        interval: 120
        onTriggered: root.apply()
    }

    function apply(): void {
        const lua = "{ transform = " + transform + ", inputs_off = " + inputsOff + " }";
        stateFile.setText("-- Généré par Quickshell (Tablet.qml). Ne pas modifier à la main.\nreturn " + lua + "\n");
        Quickshell.execDetached(["hyprctl", "eval", "qs_tablet(" + lua + ")"]);
    }

    FileView {
        id: stateFile
        path: Quickshell.env("HOME") + "/.config/hypr/qs-tablet-state.lua"
        printErrors: false
        blockLoading: false
    }

    // Au démarrage, repartir d'un état cohérent (écran droit, clavier actif) avant les capteurs
    Component.onCompleted: applyTimer.restart()

    // --- Interrupteur « écran replié » ------------------------------------
    Process {
        id: switchWatch
        running: true
        command: [Quickshell.env("HOME") + "/.local/bin/tablet-switch-watch"]
        stdout: SplitParser {
            onRead: line => {
                if (line.startsWith("tablet ")) {
                    root.switchStatus = "ok";
                    root.folded = line.trim().endsWith("1");
                } else if (line === "noaccess" || line === "absent") {
                    root.switchStatus = line;
                }
            }
        }
        // Relance si le script s'arrête de façon inattendue (pas en cas d'accès refusé ou d'absence)
        onExited: code => { if (code !== 1 && code !== 2) switchRestart.restart(); }
    }
    Timer {
        id: switchRestart
        interval: 3000
        onTriggered: switchWatch.running = true
    }

    // --- Accéléromètre -----------------------------------------------------
    Process {
        id: sensor
        running: true
        command: ["monitor-sensor", "--accel"]
        stdout: SplitParser {
            onRead: line => {
                // « === Has accelerometer (orientation: normal) » puis
                // « Accelerometer orientation changed: left-up »
                const m = line.match(/orientation(?: changed)?: ([a-z-]+)/);
                if (m) {
                    root.hasAccel = true;
                    root.orientation = m[1];
                } else if (line.includes("No accelerometer")) {
                    root.hasAccel = false;
                }
            }
        }
        // Relance seulement si le capteur fonctionnait (sinon iio-sensor-proxy n'est pas installé)
        onExited: if (root.hasAccel) sensorRestart.restart()
    }
    Timer {
        id: sensorRestart
        interval: 10000
        onTriggered: sensor.running = true
    }

    // qs ipc call tablet toggle | set true|false | hardware true|false | lock
    IpcHandler {
        target: "tablet"
        function toggle(): void { Settings.data.tabletMode = root.active ? "pc" : "tablette"; }
        function set(on: bool): void { Settings.data.tabletMode = on ? "tablette" : "pc"; }
        function auto(): void { Settings.data.tabletMode = "auto"; }
        function hardware(isFolded: bool): void {
            // Secours depuis Hyprland : ignoré si le script lit déjà l'interrupteur directement
            if (root.switchStatus !== "ok") root.folded = isFolded;
        }
        function lock(): void { root.rotationLocked = !root.rotationLocked; }
        function keyboard(): void { ShellState.oskOpen = !ShellState.oskOpen; }
        function status(): string {
            return "actif=" + root.active + " replié=" + root.folded + " interrupteur=" + root.switchStatus
                 + " accéléromètre=" + root.hasAccel + " orientation=" + root.orientation
                 + " rotation=" + root.transform + " clavier-coupé=" + root.inputsOff;
        }
    }
}
