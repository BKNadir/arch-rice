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
    // The compositor adds the same gap under the reserved zone; the window is a little taller for the pixel shift.
    implicitHeight: Theme.barHeight + Theme.gap + 4
    exclusiveZone: Theme.barHeight + Theme.gap
    color: "transparent"
    WlrLayershell.namespace: "qs-bar"

    // OLED : décalage de quelques pixels toutes les 2 minutes pour éviter le marquage
    property real shiftX: 0
    property real shiftY: 0
    Timer {
        interval: 120000
        repeat: true
        running: Settings.oledOn(bar.screen?.name ?? "") && Settings.oledOption(bar.screen?.name ?? "", "pixelShift")
        onRunningChanged: if (!running) { bar.shiftX = 0; bar.shiftY = 0; }
        onTriggered: {
            bar.shiftX = Math.round(Math.random() * 6 - 3);
            bar.shiftY = Math.round(Math.random() * 2 - 1);
        }
    }

    // A full screen app covers the bar: the clicks are for the app, not for the hidden islands.
    // Read on the window itself: a maximized one leaves the bar visible.
    readonly property bool covered: Hyprland.monitorFor(bar.screen)?.activeWorkspace?.toplevels.values.some(t => t.wayland?.fullscreen ?? false) ?? false
    Region { id: noMask }
    // Hyprland hides the bar when an app goes full screen, but not one that comes later: the interface started
    // again, or a screen plugged in, while the app was already there
    Binding { target: bar.contentItem; property: "opacity"; value: bar.covered ? 0 : 1 }

    // Seuls les îlots captent la souris ; les espaces entre eux laissent passer les clics.
    // The whole bar while a tray icon is dragged: it would be let go as soon as the pointer leaves the island.
    property bool trayDragging: false
    mask: covered ? noMask : trayDragging ? null : islandsMask
    Region {
        id: islandsMask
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
        anchors.topMargin: Theme.gap
        height: Theme.barHeight
        width: leftRow.implicitWidth + 14
        radius: height / 2
        Behavior on width { SpringAnimation { spring: 4 * Theme.sk; damping: Math.min(1, 0.32 * Theme.dk) } }

        Row {
            id: leftRow
            width: implicitWidth
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 4       // the launcher has its own room around it, the badge has none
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

                readonly property int cell: Math.round(21 * Theme.ts)     // same badge as the hidden icons (Tray.qml)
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
                    color: Theme.accent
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
                                anchors.horizontalCenterOffset: -0.75 * Theme.ts
                                text: ws.modelData.id
                                color: ws.isFocused ? Theme.accentInk : Theme.fgDim
                                font.family: Theme.font
                                font.pixelSize: Math.round(11 * Theme.ts)
                                font.weight: ws.isFocused ? Font.Bold : Font.Medium
                                Behavior on color { ColorAnimation { duration: Theme.med } }
                            }
                        }
                    }
                }
            }

            // Minimized windows in the bar (Super + X): click to restore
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
                        readonly property string cls: MinimizedState.classOf(modelData)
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
        anchors.topMargin: Theme.gap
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
                if (wheel.angleDelta.y === 0) { turned = 0; return; }      // the fingers left the touchpad
                if (!bar.showMedia || skipped.running) return;
                turned += wheel.angleDelta.y;
                if (Math.abs(turned) < 120) return;
                if (turned < 0) Media.next(); else Media.previous();
                turned = 0;
                skipped.restart();      // one song per move
            }
            property real turned: 0
            Timer { id: skipped; interval: 400 }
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

            // The weather outside
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                visible: Weather.ready
                WeatherIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 24
                    height: 24
                    kind: Weather.kind(Weather.now?.code ?? 0)
                    day: Weather.now?.day ?? true
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Weather.degrees(Weather.now?.temperature ?? 0)
                    color: Theme.fg
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize
                    font.weight: Font.DemiBold
                }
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

                // A song: its cover, or a note. A video: the icon of its app, or a play button
                Item {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 24
                    height: 24

                    Image {
                        id: appImage
                        visible: Media.isVideo && status === Image.Ready
                        anchors.fill: parent
                        source: Media.isVideo ? Media.appIcon : ""
                        sourceSize: Qt.size(48, 48)
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                    }
                    Rectangle {
                        visible: Media.isVideo && appImage.status !== Image.Ready
                        anchors.fill: parent
                        radius: width / 2
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Theme.accent }
                            GradientStop { position: 1; color: Theme.accent2 }
                        }
                        Text {
                            anchors.centerIn: parent
                            anchors.horizontalCenterOffset: 1
                            text: "󰐊"
                            color: Theme.accentInk
                            font.family: Theme.iconFont
                            font.pixelSize: 14
                        }
                    }

                    ClippingRectangle {
                        id: albumThumb
                        visible: !Media.isVideo && Media.artUrl !== "" && artImage.status === Image.Ready
                        anchors.fill: parent
                        radius: 5
                        color: Theme.surface
                        Image {
                            id: artImage
                            anchors.fill: parent
                            source: Media.isVideo ? "" : Media.artUrl
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            smooth: true
                            mipmap: true   // much larger than its place
                        }
                    }

                    Text {
                        visible: !Media.isVideo && !(Media.artUrl !== "" && artImage.status === Image.Ready)
                        anchors.centerIn: parent
                        text: "󰝚"
                        color: Media.playing || Media.fallbackActive ? Theme.accent : Theme.fgDim
                        font.family: Theme.iconFont
                        font.pixelSize: 17
                    }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, 280)
                    elide: Text.ElideRight
                    text: Media.isVideo ? Media.app?.name || Media.source : Media.title      // a video: its app, a song: its title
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
        opacity: rightRow.implicitWidth > 0 ? 1 : 0     // nothing left of it when every icon is hidden
        transform: Translate { x: bar.shiftX; y: bar.shiftY }
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.rightMargin: Theme.gap
        anchors.topMargin: Theme.gap
        height: Theme.barHeight
        width: rightRow.implicitWidth + 12
        radius: height / 2
        Behavior on width { SpringAnimation { spring: 4 * Theme.sk; damping: Math.min(1, 0.32 * Theme.dk) } }

        RightIslandContent {
            id: rightRow
            width: implicitWidth
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: 6
            barWindow: bar
        }
    }

    // Largeurs des îlots exposées aux menus pour qu'ils grandissent depuis l'îlot cliqué
    Binding { target: ShellState; property: "barLeftWidth"; value: leftIsland.width }
    Binding { target: ShellState; property: "barCenterWidth"; value: centerIsland.width }
    Binding { target: ShellState; property: "barRightWidth"; value: rightIsland.width }
}
