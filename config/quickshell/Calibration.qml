import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

// Assistant d'étalonnage du mode tablette (Réglages → Tablette, qs ipc call tablet calibrate,
// ou automatiquement la première fois que l'écran est replié sans étalonnage).
//
//  1. Clavier  : replier l'écran / détacher le clavier → on attend la détection de l'interrupteur.
//  2. Rotation : 4 positions (un quart de tour vers la gauche à chaque fois). La mesure se fait
//                seule quand la tablette est immobile, et on vérifie que le quart de tour est correct.
//  3. Sens     : une seule question en portrait (« l'écran est-il à l'endroit ? ») ; le reste s'en déduit.
//  4. Essai    : rotation libre avec le nouvel étalonnage, puis enregistrer ou recommencer.
//  5. Clavier  : déplier l'écran → on vérifie le retour en mode PC.
//
// Sécurités : le clavier physique reste actif (Entrée / Espace / Échap) et, sans réponse à la question
// du sens pendant 30 s, l'écran revient à l'endroit.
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

    // --- Étapes de rotation -----------------------------------------------------
    readonly property var steps: [
        { name: "Paysage",          turn: 0,    hint: I18n.t("Tiens la tablette droite devant toi, webcam en haut, comme pour lire.") },
        { name: "Portrait",         turn: -90,  hint: I18n.t("Tourne-la d'un quart de tour vers la gauche (sens inverse des aiguilles d'une montre).") },
        { name: I18n.t("Paysage inversé"),  turn: -180, hint: I18n.t("Encore un quart de tour vers la gauche : la webcam est maintenant en bas.") },
        { name: I18n.t("Portrait inversé"), turn: -270, hint: I18n.t("Encore un quart de tour vers la gauche.") }
    ]

    // intro | fold | rotate | direction | test | unfold | done
    property string phase: "intro"
    property int step: 0
    property var captured: []          // [{ x, y }] dans l'ordre des étapes
    property int direction: 1          // rotation Hyprland pour « un quart de tour à gauche » (1 ou 3)
    property string message: ""
    property bool messageIsError: false

    // Mesure automatique : la tablette doit rester immobile dans une position valide
    property var recent: []            // dernières mesures normalisées [x, y]
    property int stableCount: 0
    readonly property int stableNeeded: 12   // ~1,2 s à 100 ms par mesure
    property bool justCaptured: false

    readonly property real g: Math.hypot(Tablet.gx, Tablet.gy, Tablet.gz) || 1

    onOpenChanged: {
        if (open) {
            reset();
            Tablet.previewTransform = 0;
            Tablet.testPoses = null;
            Tablet.calibrating = true;
            focusItem.forceActiveFocus();
        } else {
            safety.stop();
            Tablet.testPoses = null;
            Tablet.previewTransform = 0;
            Tablet.calibrating = false;
        }
    }

    function reset(): void {
        phase = "intro";
        step = 0;
        captured = [];
        direction = 1;
        message = "";
        clearStability();
    }

    function close(): void { ShellState.calibrationOpen = false; }

    function setMessage(text: string, isError: bool): void {
        message = text;
        messageIsError = isError;
    }

    function clearStability(): void {
        recent = [];
        stableCount = 0;
    }

    function begin(): void {
        setMessage("", false);
        if (Tablet.hasSwitch) phase = "fold";
        else startRotation();
    }

    function startRotation(): void {
        if (!Tablet.hasAccel) { phase = "done"; return; }
        phase = "rotate";
        step = 0;
        captured = [];
        Tablet.previewTransform = 0;
        setMessage("", false);
        clearStability();
    }

    // --- Étape 1 et 5 : interrupteur du clavier -----------------------------------
    Connections {
        target: Tablet
        function onFoldedChanged() {
            if (win.phase === "fold" && Tablet.folded) foldDone.restart();
            if (win.phase === "unfold" && !Tablet.folded) unfoldDone.restart();
        }
        function onSampled() { win.handleSample(); }
    }
    Timer { id: foldDone; interval: 900; onTriggered: if (win.phase === "fold") win.startRotation() }
    Timer { id: unfoldDone; interval: 900; onTriggered: if (win.phase === "unfold") win.phase = "done" }

    // --- Étape 2 : mesure automatique -------------------------------------------------
    function vectorOk(x: real, y: real, z: real): bool {
        const inPlane = Math.hypot(x, y), total = Math.hypot(x, y, z);
        return total > 2 && inPlane / total >= 0.5;
    }

    // Vérifie que la position correspond au quart de tour demandé par rapport aux précédentes
    function checkTurn(nx: real, ny: real): string {
        if (step === 0) return "";
        const a = captured[0];
        const dot0 = nx * a.x + ny * a.y;
        if (step === 1 || step === 3) {
            if (dot0 > 0.6) return I18n.t("Tu es encore dans la position de départ : tourne d'un quart de tour vers la gauche.");
            if (dot0 < -0.6) return I18n.t("C'est un demi-tour : reviens d'un quart de tour.");
            if (step === 3) {
                const b = captured[1];
                if (nx * b.x + ny * b.y > 0.6) return I18n.t("C'est la position « Portrait » déjà mesurée : continue de tourner vers la gauche.");
            }
            return "";
        }
        // step 2 : à l'opposé de la première position
        if (dot0 > -0.6) return I18n.t("Continue de tourner vers la gauche jusqu'à avoir la webcam en bas.");
        return "";
    }

    function handleSample(): void {
        if (phase !== "rotate" || justCaptured) return;
        const x = Tablet.gx, y = Tablet.gy, z = Tablet.gz;
        if (!vectorOk(x, y, z)) {
            clearStability();
            setMessage(I18n.t("Tiens la tablette plus droite (pas à plat)."), false);
            return;
        }
        const ip = Math.hypot(x, y), nx = x / ip, ny = y / ip;
        const problem = checkTurn(nx, ny);
        if (problem !== "") {
            clearStability();
            setMessage(problem, false);
            return;
        }
        // Immobilité : les dernières mesures doivent rester proches les unes des autres
        const w = recent.concat([[nx, ny]]).slice(-6);
        recent = w;
        const moving = w.some(v => v[0] * nx + v[1] * ny < 0.995);
        if (moving) {
            stableCount = 0;
            setMessage(I18n.t("Tiens la tablette immobile…"), false);
            return;
        }
        stableCount++;
        setMessage(I18n.t("Ne bouge plus…"), false);
        if (stableCount >= stableNeeded) capture(nx, ny);
    }

    function capture(nx: real, ny: real): void {
        captured = captured.concat([{ x: Math.round(nx * 1000) / 1000, y: Math.round(ny * 1000) / 1000 }]);
        clearStability();
        setMessage(I18n.t("Position « %1 » enregistrée", [I18n.t(steps[step].name)]), false);
        justCaptured = true;
        afterCapture.restart();
    }

    Timer {
        id: afterCapture
        interval: 700
        onTriggered: {
            win.justCaptured = false;
            if (win.step === 1) {
                // Seule question : le sens de rotation, vérifié en portrait
                win.direction = 1;
                Tablet.previewTransform = 1;
                win.phase = "direction";
                win.setMessage("", false);
                safety.restart();
            } else if (win.step < win.steps.length - 1) {
                win.step++;
                win.setMessage("", false);
            } else {
                win.startTest();
            }
        }
    }

    // --- Étape 3 : sens de rotation ----------------------------------------------------
    function answerDirection(upright: bool): void {
        safety.restart();
        if (upright) {
            safety.stop();
            Tablet.previewTransform = 0;
            step = 2;
            phase = "rotate";
            setMessage("", false);
            clearStability();
        } else {
            // Mauvais sens : on essaie l'autre ; si l'utilisateur dit encore non, on revient au premier
            direction = direction === 1 ? 3 : 1;
            Tablet.previewTransform = direction;
            setMessage(I18n.t("J'ai tourné l'affichage dans l'autre sens."), false);
        }
    }

    Timer {
        id: safety
        interval: 30000
        onTriggered: {
            Tablet.previewTransform = 0;
            win.setMessage(I18n.t("Pas de réponse : affichage remis à l'endroit. Mesure à nouveau la position Portrait."), true);
            win.step = 1;
            win.captured = win.captured.slice(0, 1);
            win.phase = "rotate";
            win.clearStability();
        }
    }

    // --- Étape 4 : essai libre -----------------------------------------------------------
    function buildPoses(): var {
        const t = [0, direction, 2, (direction + 2) % 4];
        return captured.map((c, i) => ({ x: c.x, y: c.y, t: t[i] }));
    }

    function startTest(): void {
        Tablet.testPoses = buildPoses();
        Tablet.previewTransform = 0;
        phase = "test";
        setMessage("", false);
    }

    function save(): void {
        Settings.data.rotationCalib = JSON.stringify(buildPoses());
        Tablet.testPoses = null;
        Tablet.previewTransform = 0;
        if (Tablet.hasSwitch && Tablet.folded) phase = "unfold";
        else phase = "done";
    }

    function restart(): void {
        Tablet.testPoses = null;
        startRotation();
    }

    // --- Fond --------------------------------------------------------------------------------
    Rectangle {
        id: backdrop
        anchors.fill: parent
        color: "#000000"
        opacity: win.open ? 0.6 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.slow; easing.type: Easing.OutCubic } }
    }
    MouseArea { anchors.fill: parent }

    function primaryAction(): void {
        switch (phase) {
        case "intro": begin(); break;
        case "fold": startRotation(); break;
        case "unfold": phase = "done"; break;
        case "direction": answerDirection(true); break;
        case "test": save(); break;
        case "done": close(); break;
        }
    }

    Item {
        id: focusItem
        focus: win.open
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape) win.close();
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) win.primaryAction();
            else if ((event.key === Qt.Key_Space || event.key === Qt.Key_N) && win.phase === "direction") win.answerDirection(false);
            else return;
            event.accepted = true;
        }
    }

    // --- Composants ----------------------------------------------------------------------------
    component Button: MouseArea {
        id: btn
        property string text: ""
        property string icon: ""
        property bool primary: false
        width: Math.max(140, label.implicitWidth + 40) * Theme.ts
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

    // Illustration : un portable (écran + clavier) qui se replie, ou une tablette qui tourne
    component Illustration: Item {
        width: 140
        height: 140

        // Portable qui se replie / se déplie (étapes clavier)
        Item {
            anchors.centerIn: parent
            width: 110
            height: 100
            visible: win.phase === "fold" || win.phase === "unfold"

            Rectangle {      // clavier (base)
                id: base
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 18
                width: 96; height: 8; radius: 3
                color: Theme.surfaceHi
                border.width: 1
                border.color: Theme.borderHi
            }
            Rectangle {      // écran qui pivote autour de la charnière
                width: 96; height: 6; radius: 3
                color: Theme.accent
                x: base.x
                y: base.y - height
                transformOrigin: Item.Right
                property real angle: 0
                rotation: angle
                SequentialAnimation on angle {
                    running: win.open && (win.phase === "fold" || win.phase === "unfold")
                    loops: Animation.Infinite
                    NumberAnimation { from: win.phase === "fold" ? 80 : 180; to: win.phase === "fold" ? 180 : 80; duration: 1400 * Math.max(0.3, Theme.tk); easing.type: Easing.InOutCubic }
                    PauseAnimation { duration: 700 }
                }
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                text: (win.phase === "fold" ? Tablet.folded : !Tablet.folded) ? "󰄬 " + I18n.t("détecté") : I18n.t("en attente…")
                color: (win.phase === "fold" ? Tablet.folded : !Tablet.folded) ? Theme.good : Theme.fgDim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 2
            }
        }

        // Tablette qui tourne vers la position demandée
        Item {
            anchors.centerIn: parent
            width: 120; height: 120
            visible: win.phase === "rotate" || win.phase === "direction"
            Rectangle {
                anchors.centerIn: parent
                width: 96; height: 64; radius: 10
                color: Theme.surface
                border.width: 2
                border.color: Theme.accent
                rotation: win.steps[Math.min(win.step, 3)].turn
                Behavior on rotation { SpringAnimation { spring: 2.5 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }
                Rectangle { width: 8; height: 8; radius: 4; color: Theme.accent; anchors.horizontalCenter: parent.horizontalCenter; y: 5 }
                Text {
                    anchors.centerIn: parent
                    text: "↑"
                    color: Theme.fgDim
                    font.pixelSize: 22
                }
            }
            // Flèche de rotation (quart de tour vers la gauche)
            Text {
                visible: win.step > 0 && win.phase === "rotate"
                anchors.top: parent.top
                anchors.left: parent.left
                text: "↺"
                color: Theme.accent2
                font.pixelSize: 28
                SequentialAnimation on rotation {
                    running: win.open && win.phase === "rotate"
                    loops: Animation.Infinite
                    NumberAnimation { from: 0; to: -40; duration: 900; easing.type: Easing.InOutSine }
                    NumberAnimation { from: -40; to: 0; duration: 900; easing.type: Easing.InOutSine }
                }
            }
        }

        // Essai libre et fin
        Text {
            anchors.centerIn: parent
            visible: win.phase === "intro" || win.phase === "test" || win.phase === "done"
            text: win.phase === "done" ? "󰄬" : win.phase === "test" ? "󰑵" : "󰓶"
            color: win.phase === "done" ? Theme.good : Theme.accent
            font.family: Theme.iconFont
            font.pixelSize: 64
        }
    }

    // --- Carte --------------------------------------------------------------------------------
    Popout {
        id: card
        open: win.open
        anchors.centerIn: parent
        width: Math.min(parent.width - 48, 660 * Theme.ts)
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
                        text: "󰓶"
                        color: Theme.accentInk
                        font.family: Theme.iconFont
                        font.pixelSize: 20
                    }
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    Text {
                        text: I18n.t("Étalonnage du mode tablette")
                        color: Theme.fg
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize + 5
                        font.weight: Font.DemiBold
                    }
                    Text {
                        text: (Tablet.hasSwitch ? I18n.t("Clavier repliable détecté") : I18n.t("Pas de détection du clavier"))
                              + " · " + (Tablet.hasAccel ? I18n.t("accéléromètre %1", [Tablet.accelName]) : I18n.t("pas d'accéléromètre"))
                        color: Theme.fgDim
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize - 2
                    }
                }
            }

            // Progression
            Row {
                visible: win.phase !== "intro"
                spacing: 6
                Repeater {
                    model: [
                        { id: "fold", label: I18n.t("Clavier"), show: Tablet.hasSwitch },
                        { id: "rotate", label: I18n.t("Positions"), show: Tablet.hasAccel },
                        { id: "test", label: I18n.t("Essai"), show: Tablet.hasAccel },
                        { id: "unfold", label: I18n.t("Clavier"), show: Tablet.hasSwitch }
                    ].filter(p => p.show)
                    delegate: Rectangle {
                        id: pill
                        required property var modelData
                        readonly property var order: ["intro", "fold", "rotate", "direction", "test", "unfold", "done"]
                        readonly property int myIdx: order.indexOf(modelData.id)
                        readonly property int curIdx: order.indexOf(win.phase === "direction" ? "rotate" : win.phase)
                        readonly property bool current: curIdx === myIdx
                        readonly property bool passed: curIdx > myIdx
                        width: pillText.implicitWidth + 28
                        height: 30
                        radius: 15
                        color: passed ? Theme.accentSoft : current ? Theme.surfaceHi : Theme.surface
                        border.width: 1
                        border.color: current ? Theme.accentLine : Theme.border
                        Text {
                            id: pillText
                            anchors.centerIn: parent
                            text: (pill.passed ? "󰄬 " : "") + pill.modelData.label
                                  + (pill.modelData.id === "rotate" && pill.current ? " " + Math.min(win.captured.length + 1, 4) + "/4" : "")
                            color: pill.passed ? Theme.accent : Theme.fg
                            font.family: Theme.font
                            font.pixelSize: Theme.fontSize - 1
                        }
                    }
                }
            }

            // Illustration + niveau à bulle + textes
            Row {
                width: parent.width
                spacing: 20

                Illustration {}

                Item {
                    id: bubble
                    width: 120; height: 120
                    visible: Tablet.hasAccel && (win.phase === "rotate" || win.phase === "test")
                    Rectangle { anchors.fill: parent; radius: 60; color: Theme.surface; border.width: 1; border.color: Theme.border }
                    // Anneau de progression de la mesure automatique
                    Rectangle {
                        anchors.centerIn: parent
                        width: 120 * win.stableCount / win.stableNeeded
                        height: width
                        radius: width / 2
                        color: Theme.accentSoft
                        visible: win.phase === "rotate"
                        Behavior on width { NumberAnimation { duration: 100 } }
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
                    width: parent.width - 140 - parent.spacing - (bubble.visible ? 120 + parent.spacing : 0)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    Text {
                        width: parent.width
                        wrapMode: Text.WordWrap
                        color: Theme.fg
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize + 3
                        font.weight: Font.Medium
                        text: {
                            switch (win.phase) {
                            case "intro": return I18n.t("Apprenons comment ton PC se replie et tourne.");
                            case "fold": return Tablet.folded ? I18n.t("Écran replié détecté !") : I18n.t("Replie l'écran complètement derrière le clavier");
                            case "rotate": return I18n.t(win.steps[win.step].name);
                            case "direction": return I18n.t("L'écran est-il à l'endroit ?");
                            case "test": return I18n.t("Essaie : tourne la tablette dans tous les sens");
                            case "unfold": return Tablet.folded ? I18n.t("Déplie l'écran pour revenir en mode PC") : I18n.t("Retour en mode PC détecté !");
                            default: return I18n.t("Étalonnage terminé !");
                            }
                        }
                    }
                    Text {
                        width: parent.width
                        wrapMode: Text.WordWrap
                        color: Theme.fgDim
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize
                        text: {
                            switch (win.phase) {
                            case "intro": return I18n.t("Je vais te demander de replier l'écran, puis de tenir la tablette dans 4 positions. Les mesures se font toutes seules quand tu ne bouges plus.") + I18n.t("\n")
                                               + I18n.t("Clavier : Entrée = valider ou passer, Espace = non, Échap = quitter.");
                            case "fold": return I18n.t("Ou détache le clavier si ton PC le permet. L'étape se valide dès que c'est détecté.");
                            case "rotate": return win.steps[win.step].hint;
                            case "direction": return I18n.t("Tu tiens la tablette en portrait (tournée d'un quart de tour vers la gauche). Si le texte est de travers ou à l'envers, réponds « Non ».");
                            case "test": return I18n.t("L'écran doit rester à l'endroit dans toutes les positions. Posée à plat, la rotation ne change pas.");
                            case "unfold": return I18n.t("Je vérifie que le PC détecte aussi le retour du clavier.");
                            default: return I18n.t("Tout fonctionne. Tu peux relancer cet assistant depuis Réglages → Tablette.");
                            }
                        }
                    }
                    Text {
                        visible: win.message !== ""
                        width: parent.width
                        wrapMode: Text.WordWrap
                        color: win.messageIsError ? Theme.bad : Theme.accent
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize - 1
                        font.weight: Font.Medium
                        text: win.message
                    }
                }
            }

            // Boutons
            Row {
                anchors.right: parent.right
                spacing: 10

                Button {
                    visible: win.phase === "intro" && Tablet.calibrated
                    text: I18n.t("Effacer l'étalonnage")
                    onClicked: { Settings.data.rotationCalib = ""; win.close(); }
                }
                Button {
                    visible: win.phase !== "done"
                    text: I18n.t("Annuler")
                    onClicked: win.close()
                }
                Button {
                    visible: win.phase === "fold" || win.phase === "unfold"
                    text: I18n.t("Passer")
                    onClicked: win.phase === "fold" ? win.startRotation() : (win.phase = "done")
                }
                Button {
                    visible: win.phase === "test"
                    icon: "󰑓"
                    text: I18n.t("Recommencer")
                    onClicked: win.restart()
                }
                Button {
                    visible: win.phase === "direction"
                    text: I18n.t("Non")
                    onClicked: win.answerDirection(false)
                }
                Button {
                    primary: true
                    visible: ["intro", "direction", "test", "done"].includes(win.phase)
                    text: win.phase === "intro" ? "Commencer"
                        : win.phase === "direction" ? I18n.t("Oui, à l'endroit")
                        : win.phase === "test" ? "Enregistrer"
                        : "Terminer"
                    onClicked: win.primaryAction()
                }
            }
        }
    }
}
