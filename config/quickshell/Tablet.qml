pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Mode tablette des portables convertibles / à clavier détachable.
//  - Écran replié / clavier détaché : ~/.local/bin/tablet-switch-watch (interrupteur SW_TABLET_MODE),
//    avec les raccourcis « switch » de Hyprland en secours (qs ipc call tablet hardware true|false).
//  - Orientation : ~/.local/bin/accel-watch lit l'accéléromètre (gravité x, y, z) ; la position est
//    reconnue en comparant la gravité aux positions enregistrées par l'assistant d'étalonnage
//    (Calibration.qml), ou à des valeurs par défaut tant qu'aucun étalonnage n'existe.
//  - Application : qs_tablet({...}) dans hyprland.lua via `hyprctl eval` ; l'état est enregistré
//    dans ~/.config/hypr/qs-tablet-state.lua pour survivre aux rechargements de Hyprland.
Singleton {
    id: root

    readonly property var s: Settings.data

    // --- Matériel ------------------------------------------------------------
    property bool folded: false             // écran replié / clavier détaché
    property string switchStatus: "inconnu"  // ok | noaccess | absent | inconnu
    property bool hasAccel: false
    property string accelName: ""
    property real gx: 0                      // gravité mesurée (m/s²)
    property real gy: 0
    property real gz: 0
    property bool rotationLocked: false      // verrou temporaire (bouton de la barre)

    // Le PC a-t-il de quoi faire une tablette ? (sinon la catégorie Réglages → Tablette est masquée)
    readonly property bool hasSwitch: switchStatus === "ok" || switchStatus === "noaccess"
    readonly property bool supported: hasAccel || hasSwitch

    // --- Étalonnage ------------------------------------------------------------
    property bool calibrating: false         // assistant ouvert : il impose la rotation affichée
    property int previewTransform: 0
    property var testPoses: null             // essai libre de l'assistant : positions pas encore enregistrées
    readonly property bool calibTesting: calibrating && testPoses !== null
    signal sampled()                         // nouvelle mesure de l'accéléromètre (pour l'assistant)

    // Positions de référence : gravité normalisée dans le plan de l'écran → rotation Hyprland
    readonly property var defaultPoses: [
        { x: 0, y: -1, t: 0 }, { x: 0, y: 1, t: 2 }, { x: -1, y: 0, t: 1 }, { x: 1, y: 0, t: 3 }
    ]
    readonly property var poses: {
        if (testPoses) return testPoses;
        try {
            const p = JSON.parse(s.rotationCalib || "[]");
            if (Array.isArray(p) && p.length >= 2) return p;
        } catch (e) {}
        return defaultPoses;
    }
    readonly property bool calibrated: (s.rotationCalib || "") !== ""

    // Position reconnue : -1 = indéterminée (à plat ou entre deux positions)
    function classify(x: real, y: real, z: real): int {
        const inPlane = Math.hypot(x, y), total = Math.hypot(x, y, z);
        if (total < 2 || inPlane / total < 0.5) return -1;      // posée à plat (< 30° d'inclinaison)
        let best = -1, bestDot = 0.82;                          // à moins de ~35° d'une position connue
        for (const p of poses) {
            const n = Math.hypot(p.x, p.y) || 1;
            const d = (x * p.x + y * p.y) / (inPlane * n);
            if (d > bestDot) { bestDot = d; best = p.t; }
        }
        return best;
    }
    readonly property int currentPose: classify(gx, gy, gz)

    // Changement validé seulement après quelques mesures identiques (évite les basculements intempestifs)
    property int sensorTransform: 0
    property int candidate: -1
    property int stableCount: 0
    onCurrentPoseChanged: { candidate = currentPose; stableCount = 0; }
    function onSample(): void {
        if (candidate < 0 || candidate === sensorTransform) return;
        if (++stableCount >= 3) sensorTransform = candidate;
    }

    // --- État dérivé ---------------------------------------------------------
    readonly property bool active: s.tabletMode === "tablette" || (s.tabletMode === "auto" && folded)
    readonly property bool rotating: !rotationLocked && !Lid.closed && hasAccel
                                     && (s.autoRotate === "toujours" || (s.autoRotate === "tablette" && active))
    readonly property int transform: calibTesting ? sensorTransform
                                   : calibrating ? previewTransform
                                   : rotating ? sensorTransform : 0
    readonly property bool portrait: transform === 1 || transform === 3
    // Clavier intégré coupé seulement si l'écran est réellement replié (jamais sur simple forçage),
    // et jamais pendant l'étalonnage (pour pouvoir répondre au clavier si le tactile est mal orienté)
    readonly property bool inputsOff: folded && s.tabletMode !== "pc" && s.tabletDisableInputs && !calibrating

    onTransformChanged: applyTimer.restart()
    onInputsOffChanged: { applyTimer.restart(); applyLight(); }
    // Its backlight goes with it, and comes back as it was
    function applyLight(): void {
        Quickshell.execDetached([Quickshell.env("HOME") + "/.local/bin/qs-kbd-light", inputsOff ? "off" : "restore"]);
    }
    onActiveChanged: {
        if (!active) ShellState.oskOpen = false;
        // Première utilisation en tablette sans étalonnage : proposer l'assistant (une seule fois)
        else if (hasAccel && !calibrated && !s.calibrationAsked && !calibrating) {
            s.calibrationAsked = true;
            ShellState.closeAll();
            ShellState.calibrationOpen = true;
        }
    }

    Timer {
        id: applyTimer
        interval: 80
        onTriggered: root.apply()
    }

    property bool appliedPortrait: false
    function apply(): void {
        const lua = "{ transform = " + transform + ", inputs_off = " + inputsOff + " }";
        stateFile.setText("-- Généré par Quickshell (Tablet.qml). Ne pas modifier à la main.\nreturn " + lua + "\n");
        const evalLua = "qs_tablet(" + lua + ")";
        const rotate = portrait !== appliedPortrait;
        appliedPortrait = portrait;
        // « Garder la disposition » : on autorise le recalcul du sens des divisions
        // uniquement pendant la rotation, puis on rétablit preserve_split pour que
        // les fenêtres restent stables lors des redimensionnements normaux.
        if (rotate && Settings.data.tabletKeepLayout && !calibrating) {
            Quickshell.execDetached(["sh", "-c",
                "hyprctl eval 'hl.config({dwindle={preserve_split=false}})' >/dev/null; " +
                "hyprctl eval '" + evalLua + "' >/dev/null; " +
                "sleep 0.35; " +
                "hyprctl eval 'hl.config({dwindle={preserve_split=true}})' >/dev/null"]);
        } else {
            Quickshell.execDetached(["hyprctl", "eval", evalLua]);
        }
    }

    FileView {
        id: stateFile
        path: Quickshell.env("HOME") + "/.config/hypr/qs-tablet-state.lua"
        printErrors: false
        blockLoading: false
    }

    // Au démarrage, repartir d'un état cohérent (écran droit, clavier actif) avant les capteurs
    Component.onCompleted: applyTimer.restart()

    // --- Interrupteur « écran replié » -----------------------------------------
    Process {
        id: switchWatch
        running: true
        command: [Quickshell.env("HOME") + "/.local/bin/tablet-switch-watch"]
        stdout: SplitParser {
            onRead: line => {
                if (line.startsWith("tablet ")) {
                    const first = root.switchStatus !== "ok";
                    root.switchStatus = "ok";
                    root.folded = line.trim().endsWith("1");
                    if (first && !root.inputsOff) root.applyLight();      // shut down folded, started open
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

    // --- Accéléromètre -----------------------------------------------------------
    Process {
        id: accelProbe
        running: true
        command: [Quickshell.env("HOME") + "/.local/bin/accel-watch", "--probe"]
        stdout: StdioCollector {
            onStreamFinished: {
                const t = text.trim();
                root.hasAccel = t.startsWith("present");
                root.accelName = root.hasAccel ? t.slice(8) : "";
            }
        }
    }

    // Lu seulement quand il sert : rotation active, ou assistant d'étalonnage ouvert
    Process {
        id: accel
        running: root.hasAccel && (root.calibrating || root.rotating)
        // QS_ACCEL_CMD : capteur simulé pour les tests (sinon le vrai lecteur)
        command: [Quickshell.env("QS_ACCEL_CMD") || (Quickshell.env("HOME") + "/.local/bin/accel-watch"),
                  root.calibrating ? "100" : "250"]
        stdout: SplitParser {
            onRead: line => {
                const p = line.split(" ");
                if (p[0] !== "accel" || p.length < 4) return;
                root.gx = parseFloat(p[1]);
                root.gy = parseFloat(p[2]);
                root.gz = parseFloat(p[3]);
                root.onSample();
                root.sampled();
            }
        }
    }

    // qs ipc call tablet toggle | auto | set true|false | hardware true|false | lock | keyboard | calibrate | status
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
        function calibrate(): void {
            const reopen = !ShellState.calibrationOpen;
            ShellState.closeAll();
            ShellState.calibrationOpen = reopen;
        }
        function status(): string {
            return "actif=" + root.active + " replié=" + root.folded + " interrupteur=" + root.switchStatus
                 + " accéléromètre=" + (root.hasAccel ? root.accelName : "absent")
                 + " gravité=" + root.gx.toFixed(2) + "," + root.gy.toFixed(2) + "," + root.gz.toFixed(2)
                 + " position=" + root.currentPose + " rotation=" + root.transform
                 + " étalonné=" + root.calibrated + " clavier-coupé=" + root.inputsOff;
        }
    }
}
