import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

// Sélecteur de fond d'écran flottant (sans fenêtre), inspiré de qs-wallpaper-picker :
// bande de cartes inclinées en plein écran transparent, la sélection s'agrandit et les
// voisines rétrécissent en douceur ; barre d'actions flottante en bas.
//   Super + W   |   qs ipc call wallpaper toggle
PanelWindow {
    id: win

    readonly property bool open: ShellState.wallpaperPickerOpen
    readonly property var files: WallpaperState.files
    property int index: 0
    property real scrollAccum: 0
    readonly property real scrollThreshold: 240
    readonly property string current: (index >= 0 && index < files.length) ? files[index] : ""

    // Proportions et durées du sélecteur de référence
    readonly property real itemWidth: 400
    readonly property real itemHeight: 420
    readonly property real extraHeight: 30
    readonly property real itemSpacing: 10
    readonly property real skewFactor: -0.35
    readonly property real borderWidth: 3
    readonly property real imgWidth: itemWidth * 1.5 + (itemHeight + extraHeight) * Math.abs(skewFactor) + 60
    readonly property real imgHeight: itemHeight + extraHeight

    function anim(ms: real): int {
        return Math.max(1, Math.round(ms * Math.max(0.4, Theme.tk)));
    }

    visible: open || view.opacity > 0.01 || bar.opacity > 0.01
    screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    mask: Region {
        Region { item: carousel }
        Region { item: bar }
    }
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "qs-wallpaper-picker"

    function syncIndex(): void {
        const i = win.files.indexOf(WallpaperState.path);
        win.index = i >= 0 ? i : 0;
    }

    // Applique le fond d'écran seulement quand la navigation se pose (anti-freeze)
    function applyCurrent(): void {
        if (win.current === "" || WallpaperState.path === win.current) return;
        WallpaperState.set(win.current);
    }

    function select(i: int): void {
        const n = win.files.length;
        if (n === 0) return;
        const j = ((i % n) + n) % n;
        if (j !== win.index) win.index = j;
        applyTimer.restart();
        focusTimer.restart();
    }

    function step(delta: int): void {
        if (win.files.length === 0 || navThrottle.running) return;
        navThrottle.restart();
        win.select(win.index + delta);
    }

    function randomPick(): void {
        const n = win.files.length;
        if (n === 0) return;
        let i = Math.floor(Math.random() * n);
        if (n > 1 && i === win.index) i = (i + 1) % n;
        win.select(i);
    }

    function close(): void {
        applyTimer.stop();
        applyCurrent();
        ShellState.wallpaperPickerOpen = false;
    }

    onOpenChanged: {
        if (open) {
            scrollAccum = 0;
            if (WallpaperState.files.length === 0) WallpaperState.scan();
            syncIndex();
            focusTimer.restart();
        } else {
            applyTimer.stop();
            scrollAccum = 0;
        }
    }
    onIndexChanged: {
        if (view.currentIndex !== win.index) view.currentIndex = win.index;
    }

    Connections {
        target: WallpaperState
        function onFilesChanged() {
            if (!win.open) return;
            win.syncIndex();
            focusTimer.restart();
        }
    }

    Timer {
        id: navThrottle
        interval: 110
    }

    Timer {
        id: applyTimer
        interval: 160
        onTriggered: if (win.open) win.applyCurrent()
    }

    Timer {
        id: focusTimer
        interval: 100
        onTriggered: {
            keyCatcher.forceActiveFocus();
            if (view.count > 0) {
                view.currentIndex = win.index;
                view.positionViewAtIndex(win.index, ListView.Center);
            }
        }
    }

    // Clavier : flèches pour parcourir, Entrée / Échap pour fermer, R aléatoire
    FocusScope {
        id: keyCatcher
        anchors.fill: parent
        focus: win.open
        Keys.onPressed: event => {
            if (!win.open) return;
            if (event.isAutoRepeat) { event.accepted = true; return; }
            const k = event.key;
            if (k === Qt.Key_Left || k === Qt.Key_Up) { win.step(-1); event.accepted = true; }
            else if (k === Qt.Key_Right || k === Qt.Key_Down) { win.step(1); event.accepted = true; }
            else if (k === Qt.Key_Escape || k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) {
                win.close();
                event.accepted = true;
            } else if (k === Qt.Key_R) { win.randomPick(); event.accepted = true; }
        }
    }

    // ---- Bande de cartes inclinées, pleine largeur, centrée verticalement
    Item {
        id: carousel
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
        height: 650

        ListView {
            id: view
            anchors.fill: parent
            orientation: ListView.Horizontal
            spacing: 0
            clip: false
            interactive: false
            cacheBuffer: 1000

            opacity: win.open ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: win.anim(600); easing.type: Easing.OutQuart } }

            model: win.open ? win.files : []
            highlightRangeMode: ListView.StrictlyEnforceRange
            preferredHighlightBegin: (width / 2) - ((win.itemWidth * 1.5 + win.itemSpacing) / 2)
            preferredHighlightEnd: (width / 2) + ((win.itemWidth * 1.5 + win.itemSpacing) / 2)
            highlightMoveDuration: win.anim(500)

            onCountChanged: {
                if (win.open && count > 0 && win.index >= 0 && win.index < count) {
                    currentIndex = win.index;
                    positionViewAtIndex(win.index, ListView.Center);
                }
            }

            header: Item { width: Math.max(0, (view.width / 2) - (win.itemWidth * 1.5 / 2)) }
            footer: Item { width: Math.max(0, (view.width / 2) - (win.itemWidth * 1.5 / 2)) }

            add: Transition {
                ParallelAnimation {
                    NumberAnimation { property: "opacity"; from: 0; to: 1; duration: win.anim(400); easing.type: Easing.OutCubic }
                    NumberAnimation { property: "scale"; from: 0.5; to: 1; duration: win.anim(400); easing.type: Easing.OutBack }
                }
            }
            addDisplaced: Transition {
                NumberAnimation { property: "x"; duration: win.anim(400); easing.type: Easing.OutCubic }
            }

            delegate: Item {
                id: cardItem
                required property int index
                required property string modelData
                readonly property bool selected: index === win.index
                readonly property real targetWidth: selected ? win.itemWidth * 1.5 : win.itemWidth * 0.5
                readonly property real targetHeight: selected ? win.itemHeight + win.extraHeight : win.itemHeight
                property real pressScale: 1.0

                width: targetWidth + win.itemSpacing
                height: targetHeight
                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                opacity: selected ? 1.0 : 0.6
                z: selected ? 10 : 1

                Behavior on width { NumberAnimation { duration: win.anim(500); easing.type: Easing.InOutQuad } }
                Behavior on height { NumberAnimation { duration: win.anim(500); easing.type: Easing.InOutQuad } }
                Behavior on opacity { NumberAnimation { duration: win.anim(500); easing.type: Easing.InOutQuad } }

                Timer {
                    id: clickPulseReset
                    interval: 120
                    onTriggered: cardItem.pressScale = 1.0
                }

                Item {
                    id: skewed
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: ((win.itemHeight - height) / 2) * win.skewFactor
                    width: cardItem.width > 0
                        ? cardItem.width * (cardItem.targetWidth / (cardItem.targetWidth + win.itemSpacing))
                        : 0
                    height: parent.height
                    scale: cardItem.pressScale

                    Behavior on scale {
                        NumberAnimation {
                            duration: win.anim(180)
                            easing.type: Easing.OutBack
                        }
                    }

                    transform: Matrix4x4 {
                        property real s: win.skewFactor
                        matrix: Qt.matrix4x4(1, s, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1)
                    }

                    Rectangle {
                        anchors.fill: parent
                        color: "#05060c"
                        clip: true

                        Image {
                            id: cardImage
                            readonly property string originalSource: "file://" + cardItem.modelData
                            anchors.centerIn: parent
                            anchors.horizontalCenterOffset: -(win.itemWidth * 0.125)
                            width: win.imgWidth
                            height: win.imgHeight
                            fillMode: Image.PreserveAspectCrop
                            source: "file://" + WallpaperState.thumb(cardItem.modelData)
                            onStatusChanged: {
                                if (status === Image.Error && source !== originalSource)
                                    source = originalSource;
                            }
                            sourceSize.width: Math.round(win.imgWidth)
                            sourceSize.height: Math.round(win.imgHeight)
                            asynchronous: true
                            cache: true

                            // Contre-inclinaison : l'image reste droite dans la fenêtre inclinée
                            transform: Matrix4x4 {
                                property real s: -win.skewFactor
                                matrix: Qt.matrix4x4(1, s, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1)
                            }
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            cardItem.pressScale = 0.94;
                            clickPulseReset.restart();
                            win.select(cardItem.index);
                        }
                    }
                }
            }
        }

        // Molette : parcourir comme dans le sélecteur de référence
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.NoButton
            onWheel: wheel => {
                if (!win.open || navThrottle.running) { wheel.accepted = true; return; }
                const dx = wheel.angleDelta.x;
                const dy = wheel.angleDelta.y;
                const d = Math.abs(dx) > Math.abs(dy) ? dx : dy;
                win.scrollAccum += d;
                if (Math.abs(win.scrollAccum) >= win.scrollThreshold) {
                    win.step(win.scrollAccum > 0 ? -1 : 1);
                    win.scrollAccum = 0;
                    navThrottle.restart();
                }
                wheel.accepted = true;
            }
        }
    }

    // ---- Barre flottante en bas, style pilule sombre du dépôt de référence
    Rectangle {
        id: bar
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottomMargin: win.open ? 24 : -120
        height: 56
        width: barRow.implicitWidth + 24
        radius: 14
        color: Qt.rgba(0.09, 0.09, 0.14, 0.90)
        border.width: 1
        border.color: Theme.border
        opacity: win.open ? 1.0 : 0.0
        z: 20
        Behavior on anchors.bottomMargin { NumberAnimation { duration: win.anim(600); easing.type: Easing.OutExpo } }
        Behavior on opacity { NumberAnimation { duration: win.anim(500); easing.type: Easing.OutCubic } }

        Row {
            id: barRow
            anchors.centerIn: parent
            spacing: 12

            // Précédent
            Rectangle {
                width: 36; height: 36; radius: 10
                anchors.verticalCenter: parent.verticalCenter
                color: prevMouse.containsMouse ? Theme.surfaceHi : "transparent"
                border.width: 1
                border.color: prevMouse.containsMouse ? Theme.borderHi : "transparent"
                scale: prevMouse.containsMouse ? 1.15 : 1.0
                Behavior on scale { NumberAnimation { duration: win.anim(400); easing.type: Easing.OutBack; easing.overshoot: 1.2 } }
                Behavior on color { ColorAnimation { duration: win.anim(400) } }
                Text {
                    anchors.centerIn: parent
                    text: "󰁍"
                    color: Theme.fg
                    font.family: Theme.iconFont
                    font.pixelSize: 16
                }
                MouseArea {
                    id: prevMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: win.step(-1)
                }
            }

            // Suivant
            Rectangle {
                width: 36; height: 36; radius: 10
                anchors.verticalCenter: parent.verticalCenter
                color: nextMouse.containsMouse ? Theme.surfaceHi : "transparent"
                border.width: 1
                border.color: nextMouse.containsMouse ? Theme.borderHi : "transparent"
                scale: nextMouse.containsMouse ? 1.15 : 1.0
                Behavior on scale { NumberAnimation { duration: win.anim(400); easing.type: Easing.OutBack; easing.overshoot: 1.2 } }
                Behavior on color { ColorAnimation { duration: win.anim(400) } }
                Text {
                    anchors.centerIn: parent
                    text: "󰁔"
                    color: Theme.fg
                    font.family: Theme.iconFont
                    font.pixelSize: 16
                }
                MouseArea {
                    id: nextMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: win.step(1)
                }
            }

            // Aléatoire
            Rectangle {
                width: 36; height: 36; radius: 10
                anchors.verticalCenter: parent.verticalCenter
                color: randMouse.containsMouse ? Theme.surfaceHi : "transparent"
                border.width: 1
                border.color: randMouse.containsMouse ? Theme.borderHi : "transparent"
                scale: randMouse.containsMouse ? 1.15 : 1.0
                Behavior on scale { NumberAnimation { duration: win.anim(400); easing.type: Easing.OutBack; easing.overshoot: 1.2 } }
                Behavior on color { ColorAnimation { duration: win.anim(400) } }
                Text {
                    anchors.centerIn: parent
                    text: "󰒝"
                    color: Theme.fg
                    font.family: Theme.iconFont
                    font.pixelSize: 15
                }
                MouseArea {
                    id: randMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: win.randomPick()
                }
            }

            Rectangle {
                width: 1
                height: 28
                anchors.verticalCenter: parent.verticalCenter
                color: Theme.border
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(260, implicitWidth)
                elide: Text.ElideMiddle
                text: win.current.split("/").pop()
                color: Theme.fg
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 1
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: win.files.length === 0 ? "…" : (win.index + 1) + " / " + win.files.length
                color: Theme.fgDim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 2
            }

            // Fermer
            Rectangle {
                width: 36; height: 36; radius: 10
                anchors.verticalCenter: parent.verticalCenter
                color: closeMouse.containsMouse ? Theme.surfaceHi : "transparent"
                border.width: 1
                border.color: closeMouse.containsMouse ? Theme.borderHi : "transparent"
                scale: closeMouse.containsMouse ? 1.15 : 1.0
                Behavior on scale { NumberAnimation { duration: win.anim(400); easing.type: Easing.OutBack; easing.overshoot: 1.2 } }
                Behavior on color { ColorAnimation { duration: win.anim(400) } }
                Text {
                    anchors.centerIn: parent
                    text: "󰅖"
                    color: Theme.fgDim
                    font.family: Theme.iconFont
                    font.pixelSize: 15
                }
                MouseArea {
                    id: closeMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: win.close()
                }
            }
        }
    }
}
