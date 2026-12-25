import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

// Menus déroulants sous la barre : Wi-Fi, Bluetooth, Son, Système, Réglages (îlot droit)
// et Calendrier + Lecteur (îlot central).
// Chaque carte est initialement superposée à son îlot (même rectangle, même rayon, même verre)
// puis se déploie vers sa taille de menu : l'îlot se transforme en menu, et le contenu
// se rassemble en une boule qui redevient le nouveau contenu quand on change de menu.
PanelWindow {
    id: win

    readonly property bool open: ShellState.panel !== ""
    property string current: "wifi"   // dernier menu affiché (conservé pendant la fermeture)
    property bool closing: false
    Connections {
        target: ShellState
        function onPanelChanged() {
            const np = ShellState.panel;
            if (np === "") return;
            const animate = sideCard.active && sideCard.cardProgress > 0.5;
            win.current = np;
            if (np !== "media") sideCard.showSide(np, animate);
        }
    }

    visible: open || closing
    onOpenChanged: {
        if (open) {
            closing = false;
            closingTimer.stop();
        } else {
            closing = true;
            closingTimer.restart();
        }
    }
    Timer {
        id: closingTimer
        interval: 450
        onTriggered: win.closing = false
    }

    screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
    anchors { top: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore   // ne pas réserver d'espace : les fenêtres restent collées à la barre
    margins { top: Theme.gap }
    implicitHeight: 720
    color: "transparent"
    mask: !open ? emptyMask : (win.current === "media" ? mediaMask : sideMask)
    Region { id: emptyMask }
    Region {
        id: sideMask
        x: (win.screen ? win.screen.width : 1920) - 470
        y: Theme.barHeight + Theme.gap
        width: 470
        height: 720
    }
    Region { id: mediaMask; Region { item: mediaCard } }
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    WlrLayershell.namespace: "qs-panel"

    HyprlandFocusGrab {
        // Le clavier tactile fait partie de la zone : le toucher ne ferme pas ce menu
        windows: ShellState.oskOpen && ShellState.oskWindow ? [win, ShellState.oskWindow] : [win]
        active: win.open
        onCleared: ShellState.panel = ""
    }

    // =================================================================
    //  Carte de droite : Wi-Fi, Bluetooth, Son, Système, Réglages
    // =================================================================
    Glass {
        id: sideCard
        readonly property bool active: win.open && win.current !== "media"
        readonly property real finalW: Theme.touch ? 440 : 380
        readonly property real activeContentH: (sideSlot === 0 ? sideLoaderA.item?.implicitHeight
                                                               : sideLoaderB.item?.implicitHeight) ?? 0
        readonly property real innerH: Math.min(win.height - Theme.barHeight - Theme.gap - 32, activeContentH)
        readonly property real finalH: innerH + 32
        readonly property real islandW: ShellState.barRightWidth > 1 ? ShellState.barRightWidth : 200
        readonly property real islandH: Theme.barHeight
        property bool collapsing: false
        property int sideSlot: 0
        property string sideShown: ""
        readonly property int slideOutMs: Math.round(Theme.slow * 0.75)
        readonly property int slideInMs: Math.round(Theme.slow * 0.9)
        // Progression d'ouverture/fermeture de la carte (0 = îlot, 1 = menu déployé)
        property real cardProgress: active ? 1 : 0

        visible: active || collapsing
        strong: false
        clip: true
        onActiveChanged: {
            if (active) {
                collapsing = false;
                sideUnhide.stop();
            } else {
                collapsing = true;
                sideUnhide.restart();
            }
        }
        Component.onCompleted: {
            showSide(win.current === "media" ? "wifi" : win.current, false);
        }
        Timer {
            id: sideUnhide
            interval: 450
            onTriggered: sideCard.collapsing = false
        }
        Behavior on cardProgress {
            NumberAnimation {
                duration: sideCard.active ? Math.round(Theme.slow * 0.85) : Theme.med
                easing.type: sideCard.active ? Easing.OutCubic : Easing.InCubic
            }
        }
        // L'îlot droit reste intact : la fenêtre sort de dessous et se déroule comme un voile.
        width: active ? finalW : islandW
        height: active ? finalH : 0
        x: win.width - Theme.gap - width
        y: islandH + Theme.gap
        radius: Theme.radiusLg

        Behavior on width { SpringAnimation { spring: 4 * Theme.sk; damping: Math.min(1, 0.34 * Theme.dk); epsilon: 0.5 } }
        Behavior on height { SpringAnimation { spring: 4 * Theme.sk; damping: Math.min(1, 0.34 * Theme.dk); epsilon: 0.5 } }

        function sideComponentFor(key: string): Component {
            switch (key) {
            case "bluetooth": return bluetooth;
            case "audio": return audio;
            case "system": return system;
            case "settings": return settings;
            case "phone": return phone;
            case "notes": return notes;
            default: return wifi;
            }
        }

        // Bascule le contenu : l'ancien monte hors de la carte, le nouveau monte du bas.
        function showSide(key: string, animate: bool): void {
            if (key === "" || key === "media" || key === sideShown) return;
            sideShown = key;
            const oldA = sideSlot === 0;
            const oldSlot = oldA ? sideSlotA : sideSlotB;
            const newSlot = oldA ? sideSlotB : sideSlotA;
            const oldLoader = oldA ? sideLoaderA : sideLoaderB;
            const newLoader = oldA ? sideLoaderB : sideLoaderA;
            const oldTimer = oldA ? sideCleanA : sideCleanB;
            sideSlot = oldA ? 1 : 0;
            sideCleanA.stop();
            sideCleanB.stop();

            newSlot.animate = false;
            newSlot.outgoing = false;
            newSlot.y = sideContent.height + 24;
            newSlot.angle = -90;
            newLoader.sourceComponent = sideComponentFor(key);

            const hadOld = animate && oldLoader.item !== null && oldSlot.y > -oldSlot.height + 1;
            if (hadOld) {
                oldSlot.outgoing = true;
                oldSlot.animate = true;
                oldSlot.y = -oldSlot.height;
                oldSlot.angle = 90;
                oldTimer.restart();
                newSlot.outgoing = false;
                newSlot.animate = true;
                newSlot.y = 0;
                newSlot.angle = 0;
            } else {
                oldSlot.animate = false;
                oldSlot.y = 0;
                oldSlot.angle = 0;
                oldLoader.sourceComponent = null;
                newSlot.y = 0;
                newSlot.angle = 0;
            }
        }

        ConfirmDialog {
            z: 10
            anchors.fill: parent
        }

        Item {
            id: sideContent
            width: sideCard.finalW - 32
            height: sideCard.innerH
            x: sideCard.width - width - 16
            y: 16
            opacity: 1
            clip: true

            Flickable {
                anchors.fill: parent
                contentWidth: width
                contentHeight: sideCard.activeContentH
                clip: true
                focus: true
                boundsBehavior: Flickable.StopAtBounds
                Keys.onEscapePressed: ShellState.panel = ""

                Item {
                    id: sideSlotA
                    width: sideContent.width
                    height: sideLoaderA.item ? sideLoaderA.item.implicitHeight : 0
                    visible: sideLoaderA.item !== null
                    y: 0
                    property real angle: 0
                    property bool animate: false
                    property bool outgoing: false
                    transform: Rotation {
                        origin.x: sideSlotA.width / 2
                        origin.y: sideSlotA.height / 2
                        axis { x: 0; y: 1; z: 0 }
                        angle: sideSlotA.angle
                    }

                    Behavior on y {
                        enabled: sideSlotA.animate
                        NumberAnimation {
                            duration: sideSlotA.outgoing ? sideCard.slideOutMs : sideCard.slideInMs
                            easing.type: sideSlotA.outgoing ? Easing.InCubic : Easing.OutCubic
                        }
                    }
                    Behavior on angle {
                        enabled: sideSlotA.animate
                        NumberAnimation {
                            duration: sideSlotA.outgoing ? sideCard.slideOutMs : sideCard.slideInMs
                            easing.type: sideSlotA.outgoing ? Easing.InCubic : Easing.OutCubic
                        }
                    }
                    Loader {
                        id: sideLoaderA
                        width: parent.width
                    }
                    Timer {
                        id: sideCleanA
                        interval: sideCard.slideOutMs + 200
                        onTriggered: if (sideCard.sideSlot !== 0) sideLoaderA.sourceComponent = null
                    }
                }

                Item {
                    id: sideSlotB
                    width: sideContent.width
                    height: sideLoaderB.item ? sideLoaderB.item.implicitHeight : 0
                    visible: sideLoaderB.item !== null
                    y: 0
                    property real angle: 0
                    property bool animate: false
                    property bool outgoing: false
                    transform: Rotation {
                        origin.x: sideSlotB.width / 2
                        origin.y: sideSlotB.height / 2
                        axis { x: 0; y: 1; z: 0 }
                        angle: sideSlotB.angle
                    }

                    Behavior on y {
                        enabled: sideSlotB.animate
                        NumberAnimation {
                            duration: sideSlotB.outgoing ? sideCard.slideOutMs : sideCard.slideInMs
                            easing.type: sideSlotB.outgoing ? Easing.InCubic : Easing.OutCubic
                        }
                    }
                    Behavior on angle {
                        enabled: sideSlotB.animate
                        NumberAnimation {
                            duration: sideSlotB.outgoing ? sideCard.slideOutMs : sideCard.slideInMs
                            easing.type: sideSlotB.outgoing ? Easing.InCubic : Easing.OutCubic
                        }
                    }
                    Loader {
                        id: sideLoaderB
                        width: parent.width
                    }
                    Timer {
                        id: sideCleanB
                        interval: sideCard.slideOutMs + 200
                        onTriggered: if (sideCard.sideSlot !== 1) sideLoaderB.sourceComponent = null
                    }
                }
            }
        }
    }

    // =================================================================
    //  Carte centrale : Calendrier + Lecteur côte à côte
    // =================================================================
    Glass {
        id: mediaCard
        readonly property bool active: win.open && win.current === "media"
        readonly property real finalW: 704
        readonly property real innerH: Math.min(win.height - 32, mediaMenu.implicitHeight)
        readonly property real finalH: innerH + 32
        readonly property real islandW: ShellState.barCenterWidth > 1 ? ShellState.barCenterWidth : 260
        readonly property real islandH: Theme.barHeight
        property bool collapsing: false
        property real cardProgress: active ? 1 : 0

        visible: active || collapsing
        strong: false
        clip: true
        onActiveChanged: {
            if (active) {
                collapsing = false;
                mediaUnhide.stop();
                ShellState.centerIslandHidden = true;
            } else {
                collapsing = true;
                mediaUnhide.restart();
            }
        }
        Component.onCompleted: if (active) ShellState.centerIslandHidden = true
        Timer {
            id: mediaUnhide
            interval: 450
            onTriggered: {
                mediaCard.collapsing = false;
                ShellState.centerIslandHidden = false;
            }
        }
        Behavior on cardProgress {
            NumberAnimation {
                duration: mediaCard.active ? Math.round(Theme.slow * 0.85) : Theme.med
                easing.type: mediaCard.active ? Easing.OutCubic : Easing.InCubic
            }
        }
        // Replié : rectangle exact de l'îlot central. Déployé : carte de menu.
        width: active ? finalW : islandW
        height: active ? finalH : islandH
        x: (win.width - width) / 2
        y: 0
        radius: active ? Theme.radiusLg : islandH / 2

        Behavior on width { SpringAnimation { spring: 4 * Theme.sk; damping: Math.min(1, 0.34 * Theme.dk); epsilon: 0.5 } }
        Behavior on height { SpringAnimation { spring: 4 * Theme.sk; damping: Math.min(1, 0.34 * Theme.dk); epsilon: 0.5 } }
        Behavior on radius { NumberAnimation { duration: Theme.med; easing.type: Easing.OutCubic } }

        // Ancien contenu de l'îlot : glisse vers le haut à l'intérieur de la carte.
        Image {
            id: mediaOldContent
            z: 1
            visible: ShellState.centerIslandShot !== null && width > 0
            width: ShellState.centerIslandShotW
            height: ShellState.centerIslandShotH
            source: ShellState.centerIslandShot ? ShellState.centerIslandShot.url : ""
            x: (mediaCard.width - width) / 2
            y: mediaCard.islandH / 2 - height / 2
                - mediaCard.cardProgress * (mediaCard.islandH / 2 + height)
            smooth: true
        }

        Item {
            width: mediaCard.finalW - 32
            height: Math.max(0, mediaCard.height - 32)
            x: (mediaCard.width - width) / 2
            // Le contenu monte du bas à l'ouverture, et redescend pour revenir à l'îlot.
            y: 16 + (1 - mediaCard.cardProgress) * (height + 16)
            opacity: 1
            clip: true

            Flickable {
                anchors.fill: parent
                contentWidth: mediaMenu.width
                contentHeight: mediaMenu.implicitHeight
                clip: true
                focus: true
                boundsBehavior: Flickable.StopAtBounds
                Keys.onEscapePressed: ShellState.panel = ""

                Column {
                    id: mediaMenu
                    width: 672
                    spacing: 18
                    Row {
                        id: mediaRow
                        width: parent.width
                        spacing: 24
                        CalendarPanel { width: 288 }
                        MediaPanel { width: 360 }
                    }
                    WeatherStrip {
                        width: parent.width
                        visible: Weather.ready
                    }
                }
            }
        }
    }

    // Fermer le menu annule une confirmation en cours
    Connections {
        target: ShellState
        function onPanelChanged() { if (ShellState.panel === "") ShellState.confirm = null; }
    }

    Component { id: wifi; WifiPanel {} }
    Component { id: bluetooth; BluetoothPanel {} }
    Component { id: audio; AudioPanel {} }
    Component { id: system; SystemPanel {} }
    Component { id: settings; SettingsPanel {} }
    Component { id: phone; PhonePanel {} }
    Component { id: notes; NotePanel {} }
}
