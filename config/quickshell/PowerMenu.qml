import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

// Menu d'alimentation plein écran. Raccourcis : V(errouiller) D(éconnexion) S(veille) R(edémarrer) E(teindre), Échap.
// Fond assombri en fondu, boutons qui apparaissent en cascade avec un rebond.
PanelWindow {
    id: win

    readonly property bool open: ShellState.powerOpen

    visible: open || backdrop.opacity > 0.01
    screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "qs-power"

    readonly property var actions: [
        { key: Qt.Key_V, icon: "󰌾", label: I18n.t("Verrouiller"), run: () => ShellState.lock() },
        { key: Qt.Key_D, icon: "󰍃", label: I18n.t("Déconnexion"), run: () => Hyprland.dispatch("hl.dsp.exit()") },
        { key: Qt.Key_S, icon: "󰒲", label: I18n.t("Veille"), run: () => { ShellState.lock(); Quickshell.execDetached(["sh", "-c", "sleep 1; systemctl suspend"]); } },
        { key: Qt.Key_R, icon: "󰜉", label: I18n.t("Redémarrer"), run: () => Quickshell.execDetached(["systemctl", "reboot"]) },
        { key: Qt.Key_E, icon: "󰐥", label: I18n.t("Éteindre"), run: () => Quickshell.execDetached(["systemctl", "poweroff"]) }
    ]

    function trigger(a: var): void {
        ShellState.powerOpen = false;
        a.run();
    }

    Rectangle {
        id: backdrop
        anchors.fill: parent
        color: "#000000"
        opacity: win.open ? 0.55 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.slow; easing.type: Easing.OutCubic } }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: ShellState.powerOpen = false
    }

    Item {
        anchors.fill: parent
        focus: win.open
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape) {
                ShellState.powerOpen = false;
                event.accepted = true;
                return;
            }
            const a = win.actions.find(x => x.key === event.key);
            if (a) {
                win.trigger(a);
                event.accepted = true;
            }
        }
    }

    Row {
        anchors.centerIn: parent
        spacing: 18

        Repeater {
            model: win.actions

            delegate: MouseArea {
                id: btn
                required property var modelData
                required property int index

                width: 132
                height: 144
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: win.trigger(modelData)

                // Apparition en cascade
                property real appear: win.open ? 1 : 0
                Behavior on appear {
                    SequentialAnimation {
                        PauseAnimation { duration: win.open ? btn.index * 45 * Theme.tk : 0 }
                        NumberAnimation { duration: win.open ? 520 * Theme.tk : 140 * Theme.tk; easing.type: win.open ? Easing.OutBack : Easing.InCubic; easing.overshoot: 2.2 }
                    }
                }
                opacity: appear
                transform: Translate { y: (1 - btn.appear) * 40 }

                Glass {
                    anchors.fill: parent
                    strong: true
                    highlighted: btn.containsMouse
                    radius: Theme.radiusLg
                    scale: btn.pressed ? 0.94 : btn.containsMouse ? 1.06 : 1
                    Behavior on scale { SpringAnimation { spring: 4.5 * Theme.sk; damping: Math.min(1, 0.25 * Theme.dk) } }
                }

                Column {
                    anchors.centerIn: parent
                    spacing: 12

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 56
                        height: 56
                        radius: 28
                        color: btn.containsMouse ? Theme.accent : Theme.surface
                        Behavior on color { ColorAnimation { duration: Theme.med } }

                        Text {
                            anchors.centerIn: parent
                            text: btn.modelData.icon
                            color: btn.containsMouse ? Theme.accentInk : Theme.fg
                            font.family: Theme.iconFont
                            font.pixelSize: 26
                            Behavior on color { ColorAnimation { duration: Theme.med } }
                        }
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: btn.modelData.label
                        color: Theme.fg
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize + 1
                        font.weight: Font.Medium
                    }
                }
            }
        }
    }
}
