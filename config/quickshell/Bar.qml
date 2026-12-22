import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Services.SystemTray
import Quickshell.Networking
import Quickshell.Bluetooth

// Barre flottante en trois îlots de verre : [lanceur + workspaces] [horloge + média] [tray + statut]
PanelWindow {
    id: bar

    anchors { top: true; left: true; right: true }
    implicitHeight: Theme.barHeight + 12
    exclusiveZone: Theme.barHeight + 12
    color: "transparent"
    WlrLayershell.namespace: "qs-bar"

    // OLED : décalage de quelques pixels toutes les 2 minutes pour éviter le marquage
    property real shiftX: 0
    property real shiftY: 0
    Timer {
        interval: 120000
        repeat: true
        running: Settings.data.oled && Settings.data.pixelShift
        onRunningChanged: if (!running) { bar.shiftX = 0; bar.shiftY = 0; }
        onTriggered: {
            bar.shiftX = Math.round(Math.random() * 6 - 3);
            bar.shiftY = Math.round(Math.random() * 2 - 1);
        }
    }

    // Seuls les îlots captent la souris ; les espaces entre eux laissent passer les clics.
    mask: Region {
        Region { item: leftIsland }
        Region { item: centerIsland }
        Region { item: rightIsland }
    }

    // =================================================================
    //  Îlot gauche : lanceur + workspaces avec indicateur liquide
    // =================================================================
    Glass {
        id: leftIsland
        property bool shown: true
        property bool hiddenFlag: ShellState.leftIslandHidden
        visible: shown
        onHiddenFlagChanged: {
            if (hiddenFlag) {
                leftRow.grabToImage(function(result) {
                    if (leftIsland.hiddenFlag) {
                        ShellState.leftIslandShot = result;
                        ShellState.leftIslandShotW = leftRow.width;
                        ShellState.leftIslandShotH = leftRow.height;
                        leftIsland.shown = false;
                    }
                });
            } else {
                shown = true;
                ShellState.leftIslandShot = null;
            }
        }
        transform: Translate { x: bar.shiftX; y: bar.shiftY }
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.leftMargin: Theme.gap
        anchors.topMargin: 6
        height: Theme.barHeight
        width: leftRow.implicitWidth + 12
        radius: height / 2
        Behavior on width { SpringAnimation { spring: 4 * Theme.sk; damping: Math.min(1, 0.32 * Theme.dk) } }

        Row {
            id: leftRow
            width: implicitWidth
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 6
            spacing: 6

            BarItem {
                icon: "󰣇"
                iconColor: Theme.accent
                active: ShellState.launcherOpen && ShellState.launcherMode === "apps"
                onClicked: ShellState.toggleLauncher("apps")
            }

            Item {
                id: wsBox
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: wsRow.implicitWidth
                implicitHeight: cell

                readonly property int cell: Math.round(24 * Theme.ts)
                readonly property var workspaces: Hyprland.workspaces.values
                    .filter(w => w.id > 0)
                    .sort((a, b) => a.id - b.id)
                readonly property int focusedIndex: Math.max(0, workspaces.findIndex(w => w.id === Hyprland.focusedWorkspace?.id))

                // --- Goutte : les bords gauche et droit suivent la cible à des vitesses différentes,
                //     ce qui étire l'indicateur pendant le déplacement puis le laisse se rétracter.
                property real targetL: focusedIndex * (cell + wsRow.spacing)
                property real targetR: targetL + cell
                property bool goingRight: true
                onTargetLChanged: goingRight = targetL > blob.l

                Rectangle {
                    id: blob
                    property real l: wsBox.targetL
                    property real r: wsBox.targetR
                    Behavior on l { NumberAnimation { duration: wsBox.goingRight ? 420 * Theme.tk : 200 * Theme.tk; easing.type: Easing.OutCubic } }
                    Behavior on r { NumberAnimation { duration: wsBox.goingRight ? 200 * Theme.tk : 420 * Theme.tk; easing.type: Easing.OutCubic } }

                    x: l
                    width: Math.max(wsBox.cell, r - l)
                    height: wsBox.cell
                    radius: height / 2
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: Theme.accent }
                        GradientStop { position: 1; color: Theme.accent2 }
                    }
                }

                Row {
                    id: wsRow
                    spacing: 4

                    Repeater {
                        model: wsBox.workspaces

                        delegate: MouseArea {
                            id: ws
                            required property var modelData
                            required property int index
                            readonly property bool isFocused: index === wsBox.focusedIndex

                            width: wsBox.cell
                            height: wsBox.cell
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Hyprland.dispatch(`hl.dsp.focus({ workspace = "${modelData.id}" })`)

                            Rectangle {
                                anchors.centerIn: parent
                                width: parent.width
                                height: parent.height
                                radius: height / 2
                                color: ws.modelData.urgent ? Theme.bad : Theme.surfaceHi
                                opacity: !ws.isFocused && (ws.containsMouse || ws.modelData.urgent) ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: Theme.med } }
                            }

                            Text {
                                anchors.centerIn: parent
                                text: ws.modelData.id
                                color: ws.isFocused ? Theme.accentInk : Theme.fgDim
                                font.family: Theme.font
                                font.pixelSize: Theme.fontSize - 1
                                font.weight: ws.isFocused ? Font.Bold : Font.Medium
                                scale: ws.isFocused ? 1.08 : 1
                                Behavior on color { ColorAnimation { duration: Theme.med } }
                                Behavior on scale { SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }
                            }
                        }
                    }
                }
            }

            // Minimized windows in the bar (Super + Shift + M): click to restore
            Rectangle {
                visible: MinimizedState.windows.length > 0
                anchors.verticalCenter: parent.verticalCenter
                width: 1
                height: 18
                color: Theme.border
            }

            Row {
                id: minBox
                visible: MinimizedState.windows.length > 0
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4

                Repeater {
                    model: MinimizedState.windows

                    delegate: MouseArea {
                        id: minWin
                        required property var modelData
                        readonly property string cls: modelData.lastIpcObject?.class ?? ""
                        readonly property string title: modelData.title ?? ""

                        width: 26
                        height: 26
                        anchors.verticalCenter: parent.verticalCenter
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: MinimizedState.restore(minWin.modelData)
                        scale: pressed ? 0.88 : containsMouse ? 1.1 : 1
                        Behavior on scale { SpringAnimation { spring: 6 * Theme.sk; damping: Math.min(1, 0.28 * Theme.dk) } }

                        Rectangle {
                            anchors.fill: parent
                            radius: height / 2
                            color: minWin.containsMouse ? Theme.surfaceHi : Theme.surface
                            border.width: 1
                            border.color: minWin.containsMouse ? Theme.borderHi : Theme.border
                            Behavior on color { ColorAnimation { duration: Theme.med } }
                        }

                        Image {
                            id: minIcon
                            anchors.centerIn: parent
                            width: 16
                            height: 16
                            source: MinimizedState.iconFor(minWin.modelData)
                            sourceSize.width: 32
                            sourceSize.height: 32
                            smooth: true
                            visible: status === Image.Ready
                        }

                        Text {
                            anchors.centerIn: parent
                            visible: minIcon.status !== Image.Ready
                            text: ((minWin.title || minWin.cls || "?").trim().charAt(0) || "?").toUpperCase()
                            color: Theme.fg
                            font.family: Theme.font
                            font.pixelSize: Theme.fontSize - 2
                            font.weight: Font.DemiBold
                        }
                    }
                }
            }
        }
    }

    // =================================================================
    //  Îlot central : horloge (+ morceau en cours)
    // =================================================================
    SystemClock {
        id: clock
        precision: Settings.data.clockSeconds ? SystemClock.Seconds : SystemClock.Minutes
    }

    // En portrait (tablette tournée), pas de place pour le titre du morceau
    readonly property bool showMedia: Settings.data.showMedia && Media.active && !Tablet.portrait

    Glass {
        id: centerIsland
        property bool shown: true
        property bool hiddenFlag: ShellState.centerIslandHidden
        visible: shown
        onHiddenFlagChanged: {
            if (hiddenFlag) {
                centerRow.grabToImage(function(result) {
                    if (centerIsland.hiddenFlag) {
                        ShellState.centerIslandShot = result;
                        ShellState.centerIslandShotW = centerRow.width;
                        ShellState.centerIslandShotH = centerRow.height;
                        centerIsland.shown = false;
                    }
                });
            } else {
                shown = true;
                ShellState.centerIslandShot = null;
            }
        }
        transform: Translate { x: bar.shiftX; y: bar.shiftY }
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: 6
        height: Theme.barHeight
        width: centerRow.implicitWidth + 32
        radius: height / 2
        Behavior on width { SpringAnimation { spring: 4 * Theme.sk; damping: Math.min(1, 0.32 * Theme.dk) } }

        highlighted: ShellState.panel === "media"

        // Clic : lecteur (si lecture) ou menu Système · clic molette : lecture/pause · molette : piste suivante/précédente
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
            onClicked: mouse => {
                if (mouse.button === Qt.MiddleButton) Media.togglePlaying();
                else if (mouse.button === Qt.RightButton) ShellState.togglePanel("system");
                else ShellState.togglePanel("media");
            }
            onWheel: wheel => {
                if (!bar.showMedia) return;
                if (wheel.angleDelta.y < 0) Media.next(); else Media.previous();
            }
        }

        Row {
            id: centerRow
            width: implicitWidth
            anchors.centerIn: parent
            spacing: 10

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: clock.date.toLocaleString(Qt.locale(I18n.locale), (Settings.data.clock24h ? "HH:mm" : "h:mm") + (Settings.data.clockSeconds ? ":ss" : "") + (Settings.data.clock24h ? "" : " AP"))
                color: Theme.fg
                font.family: Theme.font
                font.pixelSize: Theme.fontSize + 1
                font.weight: Font.Bold
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: clock.date.toLocaleString(Qt.locale(I18n.locale), "ddd d MMM")
                color: Theme.fgDim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize
            }

            // Média en lecture : égaliseur animé + titre
            Row {
                id: media
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                clip: true
                opacity: bar.showMedia ? 1 : 0
                width: bar.showMedia ? implicitWidth : 0
                visible: width > 1
                Behavior on opacity { NumberAnimation { duration: Theme.med } }
                Behavior on width { SpringAnimation { spring: 4 * Theme.sk; damping: Math.min(1, 0.32 * Theme.dk) } }

                Rectangle { width: 1; height: 14; color: Theme.border; anchors.verticalCenter: parent.verticalCenter }

                Equalizer { anchors.verticalCenter: parent.verticalCenter }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, 280)
                    elide: Text.ElideRight
                    text: Media.title + (Media.artist !== "" ? " · " + Media.artist : "")
                    color: Media.playing || Media.fallbackActive ? Theme.fg : Theme.fgDim
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize - 1
                    Behavior on color { ColorAnimation { duration: Theme.med } }
                }
            }
        }
    }

    // =================================================================
    //  Îlot droit : tray + réseau + bluetooth + son + batterie + alimentation
    // =================================================================
    Glass {
        id: rightIsland
        property bool shown: true
        property bool hiddenFlag: ShellState.rightIslandHidden
        visible: shown
        function refreshShot(): void {
            shown = true;
            rightRow.grabToImage(function(result) {
                if (rightIsland.hiddenFlag) {
                    ShellState.rightIslandShot = result;
                    ShellState.rightIslandShotW = rightRow.width;
                    ShellState.rightIslandShotH = rightRow.height;
                    rightIsland.shown = false;
                }
            });
        }
        onHiddenFlagChanged: {
            if (hiddenFlag) {
                refreshShot();
            } else {
                shown = true;
                ShellState.rightIslandShot = null;
            }
        }
        transform: Translate { x: bar.shiftX; y: bar.shiftY }
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.rightMargin: Theme.gap
        anchors.topMargin: 6
        height: Theme.barHeight
        width: rightRow.implicitWidth + 12
        radius: height / 2
        Behavior on width { SpringAnimation { spring: 4 * Theme.sk; damping: Math.min(1, 0.32 * Theme.dk) } }

        Row {
            id: rightRow
            width: implicitWidth
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: 6
            spacing: 2

            // Tray : réorganisable, icônes cachables dans un tiroir
            Tray {
                anchors.verticalCenter: parent.verticalCenter
                barWindow: bar
            }

            Rectangle {
                visible: SystemTray.items.values.length > 0
                anchors.verticalCenter: parent.verticalCenter
                width: 1
                height: 14
                color: Theme.border
            }

            // Mode tablette : clavier tactile
            BarItem {
                anchors.verticalCenter: parent.verticalCenter
                visible: Tablet.active
                icon: "󰌌"
                active: ShellState.oskOpen
                onClicked: ShellState.oskOpen = !ShellState.oskOpen
            }

            // Mode tablette : verrou de la rotation automatique
            BarItem {
                anchors.verticalCenter: parent.verticalCenter
                visible: Tablet.active && Tablet.hasAccel && Settings.data.autoRotate !== "jamais"
                icon: Tablet.rotationLocked ? "󰑸" : "󰑵"
                active: Tablet.rotationLocked
                onClicked: Tablet.rotationLocked = !Tablet.rotationLocked
            }

            // Réseau
            BarItem {
                anchors.verticalCenter: parent.verticalCenter
                readonly property var devices: Networking.devices.values
                readonly property var wired: devices.find(d => d.type === DeviceType.Wired && d.connected) ?? null
                readonly property var wifiDev: devices.find(d => d.type === DeviceType.Wifi) ?? null
                readonly property var wifi: wifiDev ? (wifiDev.networks.values.find(n => n.connected) ?? null) : null
                readonly property real strength: wifi ? (wifi.signalStrength > 1 ? wifi.signalStrength / 100 : wifi.signalStrength) : 0

                icon: wired ? "󰈀"
                    : !Networking.wifiEnabled ? "󰤮"
                    : !wifi ? "󰤯"
                    : strength > 0.75 ? "󰤨"
                    : strength > 0.5 ? "󰤥"
                    : strength > 0.25 ? "󰤢" : "󰤟"
                iconColor: (wired || wifi) ? Theme.fg : Theme.fgDim
                active: ShellState.panel === "wifi"
                onClicked: mouse => mouse.button === Qt.RightButton ? ShellState.openControl("reseau") : ShellState.togglePanel("wifi")
            }

            // Bluetooth
            BarItem {
                anchors.verticalCenter: parent.verticalCenter
                readonly property var adapter: Bluetooth.defaultAdapter
                readonly property int connectedCount: Bluetooth.devices.values.filter(d => d.connected).length

                visible: adapter !== null
                icon: !adapter?.enabled ? "󰂲" : connectedCount > 0 ? "󰂱" : "󰂯"
                iconColor: adapter?.enabled ? Theme.fg : Theme.fgDim
                active: ShellState.panel === "bluetooth"
                onClicked: mouse => mouse.button === Qt.RightButton ? ShellState.openControl("bluetooth") : ShellState.togglePanel("bluetooth")
            }

            // Son
            BarItem {
                id: vol
                anchors.verticalCenter: parent.verticalCenter
                readonly property var sink: Pipewire.defaultAudioSink
                readonly property real level: sink?.audio?.volume ?? 0
                readonly property bool muted: sink?.audio?.muted ?? true

                PwObjectTracker { objects: [vol.sink] }

                icon: muted ? "󰝟" : level > 0.66 ? "󰕾" : level > 0.33 ? "󰖀" : "󰕿"
                iconColor: muted ? Theme.fgDim : Theme.fg
                active: ShellState.panel === "audio"
                onClicked: mouse => {
                    if (mouse.button === Qt.MiddleButton && sink?.audio)
                        sink.audio.muted = !sink.audio.muted;
                    else if (mouse.button === Qt.RightButton)
                        ShellState.openControl("son");
                    else
                        ShellState.togglePanel("audio");
                }
                onWheel: wheel => {
                    if (!sink?.audio) return;
                    const step = wheel.angleDelta.y > 0 ? 0.05 : -0.05;
                    sink.audio.volume = Math.max(0, Math.min(1, sink.audio.volume + step));
                }
            }

            // Batterie
            BarItem {
                anchors.verticalCenter: parent.verticalCenter
                readonly property var dev: UPower.displayDevice
                readonly property real pct: dev ? (dev.percentage > 1 ? dev.percentage : dev.percentage * 100) : 0
                readonly property bool charging: dev?.state === UPowerDeviceState.Charging
                                              || dev?.state === UPowerDeviceState.FullyCharged

                visible: dev?.isLaptopBattery ?? false
                icon: charging ? "󰂄"
                    : pct > 90 ? "󰁹" : pct > 70 ? "󰂁" : pct > 50 ? "󰁿"
                    : pct > 30 ? "󰁽" : pct > 15 ? "󰁻" : "󰂃"
                iconColor: charging ? Theme.good : pct <= 15 ? Theme.bad : pct <= 30 ? Theme.warn : Theme.fg
                label: Settings.data.batteryPercent ? Math.round(pct) + "%" : ""
                active: ShellState.panel === "system"
                onClicked: mouse => mouse.button === Qt.RightButton ? ShellState.openControl("energie") : ShellState.togglePanel("system")
            }

            // Alimentation
            BarItem {
                anchors.verticalCenter: parent.verticalCenter
                icon: "⏻"
                iconColor: Theme.bad
                active: ShellState.powerOpen
                onClicked: ShellState.togglePower()
            }
        }
    }

    Connections {
        target: ShellState
        function onRightIslandShotSeqChanged() {
            if (rightIsland.hiddenFlag) rightIsland.refreshShot();
        }
    }

    // Largeurs des îlots exposées aux menus pour qu'ils grandissent depuis l'îlot cliqué
    Binding { target: ShellState; property: "barLeftWidth"; value: leftIsland.width }
    Binding { target: ShellState; property: "barCenterWidth"; value: centerIsland.width }
    Binding { target: ShellState; property: "barRightWidth"; value: rightIsland.width }
}
