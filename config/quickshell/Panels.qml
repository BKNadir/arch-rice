import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

// Menus déroulants sous la barre : Wi-Fi, Bluetooth, Son, Système, Réglages (îlot droit)
// et Calendrier + Lecteur (îlot central).
// Chaque carte est initialement superposée à son îlot (même rectangle, même rayon, même verre)
// puis se déploie vers sa taille de menu : l'îlot semble se transformer en menu.
PanelWindow {
    id: win

    readonly property bool open: ShellState.panel !== ""
    property string current: "wifi"   // dernier menu affiché (conservé pendant la fermeture)
    property bool closing: false
    Connections {
        target: ShellState
        function onPanelChanged() { if (ShellState.panel !== "") win.current = ShellState.panel; }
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
    margins { top: 6 }
    implicitHeight: 720
    color: "transparent"
    mask: !open ? emptyMask : (win.current === "media" ? mediaMask : sideMask)
    Region { id: emptyMask }
    Region { id: sideMask; Region { item: sideCard } }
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
        readonly property real innerH: Math.min(win.height - 32, sideLoader.item?.implicitHeight ?? 0)
        readonly property real finalH: innerH + 32
        readonly property real islandW: ShellState.barRightWidth > 1 ? ShellState.barRightWidth : 200
        readonly property real islandH: Theme.barHeight

        property bool collapsing: false
        visible: active || collapsing
        strong: false
        clip: true
        onActiveChanged: {
            if (active) {
                collapsing = false;
                sideUnhide.stop();
                ShellState.rightIslandHidden = true;
            } else {
                collapsing = true;
                sideUnhide.restart();
            }
        }
        Component.onCompleted: if (active) ShellState.rightIslandHidden = true
        Timer {
            id: sideUnhide
            interval: 450
            onTriggered: {
                sideCard.collapsing = false;
                ShellState.rightIslandHidden = false;
            }
        }
        // Replié : rectangle exact de l'îlot droit. Déployé : carte de menu.
        width: active ? finalW : islandW
        height: active ? finalH : islandH
        x: win.width - Theme.gap - width
        y: 0
        radius: active ? Theme.radiusLg : islandH / 2

        Behavior on width { SpringAnimation { spring: 4 * Theme.sk; damping: Math.min(1, 0.34 * Theme.dk); epsilon: 0.5 } }
        Behavior on height { SpringAnimation { spring: 4 * Theme.sk; damping: Math.min(1, 0.34 * Theme.dk); epsilon: 0.5 } }
        Behavior on radius { NumberAnimation { duration: Theme.med; easing.type: Easing.OutCubic } }

        ConfirmDialog {
            z: 10
            anchors.fill: parent
        }

        Item {
            width: sideCard.finalW - 32
            height: sideCard.innerH
            x: sideCard.width - width - 16
            y: 16
            opacity: sideCard.active ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: sideCard.active ? Theme.med : 80; easing.type: Easing.OutCubic } }

            Flickable {
                anchors.fill: parent
                contentHeight: sideLoader.item?.implicitHeight ?? 0
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Loader {
                    id: sideLoader
                    width: parent.width
                    focus: true
                    Keys.onEscapePressed: ShellState.panel = ""
                    sourceComponent: {
                        switch (win.current) {
                        case "bluetooth": return bluetooth;
                        case "audio": return audio;
                        case "system": return system;
                        case "settings": return settings;
                        default: return wifi;
                        }
                    }
                    // Fondu + glissement du contenu quand on change de menu
                    onLoaded: { item.opacity = 0; item.y = 8; appear.restart(); }
                }

                ParallelAnimation {
                    id: appear
                    NumberAnimation { target: sideLoader.item; property: "opacity"; to: 1; duration: Theme.med; easing.type: Easing.OutCubic }
                    SpringAnimation { target: sideLoader.item; property: "y"; to: 0; spring: 4 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) }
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
        readonly property real innerH: Math.min(win.height - 32, mediaRow.implicitHeight)
        readonly property real finalH: innerH + 32
        readonly property real islandW: ShellState.barCenterWidth > 1 ? ShellState.barCenterWidth : 260
        readonly property real islandH: Theme.barHeight

        property bool collapsing: false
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
        // Replié : rectangle exact de l'îlot central. Déployé : carte de menu.
        width: active ? finalW : islandW
        height: active ? finalH : islandH
        x: (win.width - width) / 2
        y: 0
        radius: active ? Theme.radiusLg : islandH / 2

        Behavior on width { SpringAnimation { spring: 4 * Theme.sk; damping: Math.min(1, 0.34 * Theme.dk); epsilon: 0.5 } }
        Behavior on height { SpringAnimation { spring: 4 * Theme.sk; damping: Math.min(1, 0.34 * Theme.dk); epsilon: 0.5 } }
        Behavior on radius { NumberAnimation { duration: Theme.med; easing.type: Easing.OutCubic } }

        Item {
            width: mediaCard.finalW - 32
            height: mediaCard.innerH
            x: (mediaCard.width - width) / 2
            y: 16
            opacity: mediaCard.active ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: mediaCard.active ? Theme.med : 80; easing.type: Easing.OutCubic } }

            Flickable {
                anchors.fill: parent
                contentWidth: mediaRow.width
                contentHeight: mediaRow.implicitHeight
                clip: true
                focus: true
                boundsBehavior: Flickable.StopAtBounds
                Keys.onEscapePressed: ShellState.panel = ""

                Row {
                    id: mediaRow
                    width: 672
                    spacing: 24
                    CalendarPanel { width: 288 }
                    MediaPanel { width: 360 }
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
}
