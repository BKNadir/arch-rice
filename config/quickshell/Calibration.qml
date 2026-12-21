import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

// Assistant d'étalonnage de la rotation automatique (Réglages → Tablette, ou qs ipc call tablet calibrate).
// Pour chaque position : l'utilisateur tient la tablette, on mesure la gravité, on fait pivoter
// l'écran et l'utilisateur confirme (ou fait tourner l'affichage) jusqu'à ce qu'il soit à l'endroit.
// Résultat : Settings.data.rotationCalib = [{ x, y, t }] (gravité normalisée → rotation Hyprland).
// Sécurités : le clavier physique reste actif (Entrée / Espace / Échap), et sans réponse en 30 s
// l'écran revient à l'endroit.
PanelWindow {
    id: win

    readonly property bool open: ShellState.calibrationOpen

    visible: open || backdrop.opacity > 0.01
    screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "qs-calibration"

    readonly property var steps: [
        { name: "Paysage",          hint: "Tiens la tablette droite devant toi, comme l'écran d'un portable (webcam en haut).", turn: 0 },
        { name: "Portrait",         hint: "Tourne la tablette d'un quart de tour vers la gauche, puis tiens-la droite.",        turn: -90 },
        { name: "Paysage inversé",  hint: "Encore un quart de tour vers la gauche : la webcam est maintenant en bas.",          turn: -180 },
        { name: "Portrait inversé", hint: "Encore un quart de tour vers la gauche.",                                            turn: -270 }
    ]

    property string phase: "intro"     // intro | capture | measuring | verify | done
    property int step: 0
    property var captured: []          // [{ x, y, t }]
    property string error: ""
    property var samples: []

    readonly property real g: Math.hypot(Tablet.gx, Tablet.gy, Tablet.gz) || 1

    onOpenChanged: {
        if (open) {
            phase = "intro";
            step = 0;
            captured = [];
            error = "";
            Tablet.previewTransform = 0;
            Tablet.calibrating = true;
            focusItem.forceActiveFocus();
        } else {
            Tablet.calibrating = false;
        }
    }

    function close(): void { ShellState.calibrationOpen = false; }

    function start(): void {
        phase = "capture";
        step = 0;
        captured = [];
        error = "";
    }

    function measure(): void {
        error = "";
        samples = [];
        phase = "measuring";
        sampler.restart();
    }

    function finishMeasure(): void {
        let x = 0, y = 0, z = 0;
        for (const p of samples) { x += p[0]; y += p[1]; z += p[2]; }
        const n = Math.max(1, samples.length);
        x /= n; y /= n; z /= n;
        const inPlane = Math.hypot(x, y), total = Math.hypot(x, y, z);
        if (total < 2 || inPlane / total < 0.5) {
            error = "La tablette est trop à plat : tiens-la plus droite, puis recommence.";
            phase = "capture";
            return;
        }
        const nx = x / inPlane, ny = y / inPlane;
        for (const c of captured) {
            if (nx * c.x + ny * c.y > 0.7) {
                error = "Position identique à une position déjà mesurée : as-tu bien tourné la tablette ?";
                phase = "capture";
                return;
            }
        }
        pending = { x: Math.round(nx * 1000) / 1000, y: Math.round(ny * 1000) / 1000 };
        // Première hypothèse : un quart de tour d'affichage par quart de tour de tablette
        Tablet.previewTransform = step;
        phase = "verify";
        safety.restart();
    }
    property var pending: null

    function rotatePreview(): void {
        Tablet.previewTransform = (Tablet.previewTransform + 1) % 4;
        safety.restart();
    }

    function confirm(): void {
        safety.stop();
        captured = captured.concat([{ x: pending.x, y: pending.y, t: Tablet.previewTransform }]);
        if (step < steps.length - 1) {
            step++;
            phase = "capture";
        } else {
            Settings.data.rotationCalib = JSON.stringify(captured);
            Tablet.previewTransform = 0;
            phase = "done";
        }
    }

    function resetCalibration(): void {
        Settings.data.rotationCalib = "";
        close();
    }

    Timer {
        id: sampler
        interval: 100
        repeat: true
        property int count: 0
        onRunningChanged: if (running) count = 0
        onTriggered: {
            win.samples.push([Tablet.gx, Tablet.gy, Tablet.gz]);
            if (++count >= 12) { stop(); win.finishMeasure(); }
        }
    }

    // Sécurité : sans réponse, l'écran revient à l'endroit
    Timer {
        id: safety
        interval: 30000
        onTriggered: {
            Tablet.previewTransform = 0;
            win.error = "Pas de réponse : affichage remis à l'endroit. Recommence la mesure de cette position.";
            win.phase = "capture";
        }
    }

    // --- Fond ----------------------------------------------------------------
    Rectangle {
        id: backdrop
        anchors.fill: parent
        color: "#000000"
        opacity: win.open ? 0.6 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.slow; easing.type: Easing.OutCubic } }
    }
    MouseArea { anchors.fill: parent }

    Item {
        id: focusItem
        focus: win.open
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape) win.close();
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                if (win.phase === "intro") win.start();
                else if (win.phase === "capture") win.measure();
                else if (win.phase === "verify") win.confirm();
                else if (win.phase === "done") win.close();
            } else if ((event.key === Qt.Key_Space || event.key === Qt.Key_R) && win.phase === "verify") {
                win.rotatePreview();
            } else return;
            event.accepted = true;
        }
    }

    // --- Carte ---------------------------------------------------------------
    component Button: MouseArea {
        id: btn
        property string text: ""
        property string icon: ""
        property bool primary: false
        width: Math.max(150, label.implicitWidth + 40) * Theme.ts
        height: 48 * Theme.ts
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: btn.primary ? "transparent" : (btn.containsMouse ? Theme.surfaceHi : Theme.surface)
            border.width: btn.primary ? 0 : 1
            border.color: Theme.border
            gradient: btn.primary ? grad : null
            scale: btn.pressed ? 0.94 : 1
            Behavior on scale { SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.28 * Theme.dk) } }
            Gradient {
                id: grad
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Theme.accent }
                GradientStop { position: 1; color: Theme.accent2 }
            }
        }
        Text {
            id: label
            anchors.centerIn: parent
            text: (btn.icon !== "" ? btn.icon + "  " : "") + btn.text
            color: btn.primary ? Theme.accentInk : Theme.fg
            font.family: Theme.font
            font.pixelSize: Theme.fontSize + 1
            font.weight: Font.DemiBold
        }
    }

    Popout {
        id: card
        open: win.open
        anchors.centerIn: parent
        width: Math.min(parent.width - 48, 620 * Theme.ts)
        height: body.implicitHeight + 56
        originY: height / 2
        Behavior on height { SpringAnimation { spring: 4 * Theme.sk; damping: Math.min(1, 0.34 * Theme.dk); epsilon: 0.5 } }

        Column {
            id: body
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 28
            spacing: 18

            // En-tête
            Row {
                spacing: 12
                Rectangle {
                    width: 42; height: 42; radius: 21
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: Theme.accent }
                        GradientStop { position: 1; color: Theme.accent2 }
                    }
                    Text {
                        anchors.centerIn: parent
                        text: "󰑓"
                        color: Theme.accentInk
                        font.family: Theme.iconFont
                        font.pixelSize: 20
                    }
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    Text {
                        text: "Étalonnage de la rotation"
                        color: Theme.fg
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize + 5
                        font.weight: Font.DemiBold
                    }
                    Text {
                        text: "Capteur : " + Tablet.accelName
                        color: Theme.fgDim
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize - 2
                    }
                }
            }

            // Progression : une pastille par position
            Row {
                visible: win.phase !== "intro"
                spacing: 8
                Repeater {
                    model: win.steps
                    delegate: Rectangle {
                        required property int index
                        required property var modelData
                        readonly property bool doneStep: index < win.captured.length
                        readonly property bool current: index === win.step && win.phase !== "done"
                        width: current ? 120 : 34
                        height: 30
                        radius: 15
                        color: doneStep ? Theme.accentSoft : current ? Theme.surfaceHi : Theme.surface
                        border.width: 1
                        border.color: current ? Theme.accentLine : Theme.border
                        Behavior on width { SpringAnimation { spring: 4 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }
                        Text {
                            anchors.centerIn: parent
                            text: parent.doneStep ? "󰄬" : parent.current ? parent.modelData.name : (parent.index + 1)
                            color: parent.doneStep ? Theme.accent : Theme.fg
                            font.family: parent.doneStep ? Theme.iconFont : Theme.font
                            font.pixelSize: Theme.fontSize - 1
                            elide: Text.ElideRight
                        }
                    }
                }
            }

            // Corps : illustration + niveau à bulle + texte
            Row {
                width: parent.width
                spacing: 22

                // Illustration : tablette tournée vers la position demandée
                Item {
                    width: 120; height: 120
                    visible: win.phase === "capture" || win.phase === "measuring"
                    Rectangle {
                        anchors.centerIn: parent
                        width: 92; height: 62; radius: 10
                        color: Theme.surface
                        border.width: 2
                        border.color: Theme.accent
                        rotation: win.steps[win.step].turn
                        Behavior on rotation { SpringAnimation { spring: 3 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }
                        // Webcam : repère du haut de la tablette
                        Rectangle { width: 8; height: 8; radius: 4; color: Theme.accent; anchors.horizontalCenter: parent.horizontalCenter; y: 5 }
                    }
                }

                // Niveau à bulle : direction de la gravité mesurée en direct
                Item {
                    width: 120; height: 120
                    visible: win.phase !== "done"
                    Rectangle {
                        anchors.fill: parent
                        radius: 60
                        color: Theme.surface
                        border.width: 1
                        border.color: Theme.border
                    }
                    Rectangle { anchors.centerIn: parent; width: 1; height: 100; color: Theme.border }
                    Rectangle { anchors.centerIn: parent; height: 1; width: 100; color: Theme.border }
                    Rectangle {
                        width: 18; height: 18; radius: 9
                        color: Theme.accent
                        x: 60 - 9 + Math.max(-1, Math.min(1, Tablet.gx / win.g)) * 48
                        y: 60 - 9 - Math.max(-1, Math.min(1, Tablet.gy / win.g)) * 48
                        Behavior on x { SpringAnimation { spring: 4; damping: 0.4 } }
                        Behavior on y { SpringAnimation { spring: 4; damping: 0.4 } }
                    }
                }

                Column {
                    width: parent.width - 120 * (win.phase === "capture" || win.phase === "measuring" ? 2 : (win.phase === "done" ? 0 : 1)) - parent.spacing * 2
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    Text {
                        width: parent.width
                        wrapMode: Text.WordWrap
                        color: Theme.fg
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize + 2
                        font.weight: Font.Medium
                        text: win.phase === "intro"
                              ? "Cet assistant apprend comment ton capteur est monté, pour que l'écran tourne dans le bon sens."
                            : win.phase === "capture" ? win.steps[win.step].name
                            : win.phase === "measuring" ? "Mesure en cours… ne bouge plus"
                            : win.phase === "verify" ? "L'écran est-il à l'endroit ?"
                            : "Rotation étalonnée !"
                    }
                    Text {
                        width: parent.width
                        wrapMode: Text.WordWrap
                        color: Theme.fgDim
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize
                        text: win.phase === "intro"
                              ? "Replie l'écran en mode tablette si tu peux. Tu tiendras la tablette dans 4 positions ; après chaque mesure, l'écran pivote et tu confirmes qu'il est lisible.\nClavier : Entrée = valider, Espace = tourner l'affichage, Échap = quitter."
                            : win.phase === "capture" || win.phase === "measuring" ? win.steps[win.step].hint
                            : win.phase === "verify" ? "Si le texte est de travers ou à l'envers, touche « Tourner l'affichage » jusqu'à ce qu'il soit droit, puis valide."
                            : "La rotation automatique utilise maintenant tes 4 positions. Tu peux relancer l'assistant à tout moment depuis Réglages → Tablette."
                    }
                    Text {
                        visible: win.error !== ""
                        width: parent.width
                        wrapMode: Text.WordWrap
                        color: Theme.warn
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize - 1
                        text: win.error
                    }
                    // Barre de progression de la mesure
                    Rectangle {
                        visible: win.phase === "measuring"
                        width: parent.width; height: 6; radius: 3
                        color: Theme.surface
                        Rectangle {
                            height: parent.height; radius: 3
                            width: parent.width * sampler.count / 12
                            color: Theme.accent
                            Behavior on width { NumberAnimation { duration: 100 } }
                        }
                    }
                }
            }

            // Boutons
            Row {
                anchors.right: parent.right
                spacing: 10

                Button {
                    visible: win.phase === "intro" && Tablet.calibrated
                    text: "Effacer l'étalonnage"
                    onClicked: win.resetCalibration()
                }
                Button {
                    visible: win.phase !== "done"
                    text: "Annuler"
                    onClicked: win.close()
                }
                Button {
                    visible: win.phase === "verify"
                    icon: "󰑓"
                    text: "Tourner l'affichage"
                    onClicked: win.rotatePreview()
                }
                Button {
                    primary: true
                    visible: win.phase !== "measuring"
                    text: win.phase === "intro" ? "Commencer"
                        : win.phase === "capture" ? "Mesurer"
                        : win.phase === "verify" ? "Oui, c'est à l'endroit"
                        : "Terminer"
                    onClicked: {
                        if (win.phase === "intro") win.start();
                        else if (win.phase === "capture") win.measure();
                        else if (win.phase === "verify") win.confirm();
                        else win.close();
                    }
                }
            }
        }
    }
}
