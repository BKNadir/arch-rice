import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

// The launcher (mode "apps"): a home with the applications, and a search that also finds windows, settings and files.
// The clipboard history (mode "clip", with cliphist) uses the same card.
PanelWindow {
    id: win

    readonly property bool open: ShellState.launcherOpen
    readonly property bool clipMode: ShellState.launcherMode === "clip"
    property var clipLines: []
    property bool closing: false

    visible: open || closing
    onOpenChanged: {
        if (open) {
            closing = false;
            closingTimer.stop();
            ShellState.leftIslandHidden = true;
            search.text = "";
            armed = "";
            remover.entry = null;
            home.usual = finder.top(home.columns);     // not while it is open: tiles would move under the pointer
            home.reset();
            clip.reset();
            search.forceActiveFocus();
            if (clipMode) clipProc.running = true;
        } else {
            closing = true;
            closingTimer.restart();
        }
    }
    Component.onCompleted: if (open) ShellState.leftIslandHidden = true
    Timer {
        id: closingTimer
        interval: 450
        onTriggered: {
            win.closing = false;
            ShellState.leftIslandHidden = false;
        }
    }
    screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
    anchors { top: true; left: true; right: true }
    implicitHeight: win.screen ? win.screen.height : 1080
    color: "transparent"
    mask: win.open ? cardMask : emptyMask
    Region { id: emptyMask }
    Region { id: cardMask; Region { item: card } }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "qs-launcher"

    function close(): void { ShellState.launcherOpen = false; }

    readonly property bool searching: !clipMode && finder.q !== ""
    readonly property var clips: {
        const q = search.text.trim().toLowerCase();
        return clipMode ? clipLines.filter(l => q === "" || l.toLowerCase().includes(q)).slice(0, 100) : [];
    }
    property string armed: ""      // what would close the session waits for a second Enter

    Finder {
        id: finder
        active: win.open && !win.clipMode
        query: search.text
    }

    function paste(index: int): void {
        if (clips[index] === undefined) return;
        Quickshell.execDetached(["sh", "-c", "printf '%s' \"$1\" | cliphist decode | wl-copy", "sh", clips[index]]);
        close();
    }
    function launch(entry: var): void {
        if (!entry) return;
        close();
        finder.start(entry);
    }
    function activate(index: int): void {
        const row = finder.rows[index];
        if (!row) return;
        if (row.twice && armed !== row.key) { armed = row.key; return; }
        close();
        row.run();
    }
    // The application chosen now, for the Delete key
    function chosen(): var { return searching ? finder.rows[results.index]?.entry : home.entryAt(home.index); }

    Process {
        id: clipProc
        command: ["cliphist", "list"]
        stdout: StdioCollector {
            onStreamFinished: win.clipLines = text.split("\n").filter(l => l.length > 0)
        }
    }

    HyprlandFocusGrab {
        // Le clavier tactile fait partie de la zone : le toucher ne ferme pas ce menu
        windows: ShellState.oskOpen && ShellState.oskWindow ? [win, ShellState.oskWindow] : [win]
        active: win.open
        onCleared: win.close()
    }

    // La carte naît à la forme exacte de l'îlot gauche puis glisse au centre en s'agrandissant.
    Glass {
        id: card
        strong: true
        readonly property bool open: win.open
        readonly property real finalW: win.clipMode ? (Theme.touch ? 720 : 640) : Math.min(win.width - 40, Theme.touch ? 800 : 740)
        // As tall as what it shows, up to this
        readonly property real fullH: ShellState.oskOpen ? 440 : win.clipMode ? 500 : Math.min(win.height - 160, 620)
        readonly property real finalH: win.clipMode ? fullH
            : Math.max(remover.entry ? 400 : 0, Math.min(fullH, 60 + 32 + (win.searching ? results.wanted : home.wanted + 28)))
        readonly property real finalX: (win.width - finalW) / 2
        // Clavier tactile ouvert : le lanceur se place en haut, sous la barre, au-dessus du clavier
        readonly property real finalY: ShellState.oskOpen ? Theme.barHeight + 2 * Theme.gap : (win.height - fullH) / 2
        readonly property real islandW: ShellState.barLeftWidth > 1 ? ShellState.barLeftWidth : 130
        readonly property real islandH: Theme.barHeight
        property real cardProgress: open ? 1 : 0
        visible: open || win.closing

        x: open ? finalX : Theme.gap
        y: open ? finalY : Theme.gap
        width: open ? finalW : islandW
        height: open ? finalH : islandH
        radius: open ? Theme.radiusLg : islandH / 2
        clip: true

        Behavior on x { SpringAnimation { spring: 3.5 * Theme.sk; damping: Math.min(1, 0.34 * Theme.dk); epsilon: 0.5 } }
        Behavior on y { SpringAnimation { spring: 3.5 * Theme.sk; damping: Math.min(1, 0.34 * Theme.dk); epsilon: 0.5 } }
        Behavior on width { SpringAnimation { spring: 4 * Theme.sk; damping: Math.min(1, 0.34 * Theme.dk); epsilon: 0.5 } }
        Behavior on height { SpringAnimation { spring: 4 * Theme.sk; damping: Math.min(1, 0.34 * Theme.dk); epsilon: 0.5 } }
        Behavior on radius { NumberAnimation { duration: Theme.med; easing.type: Easing.OutCubic } }
        Behavior on cardProgress {
            NumberAnimation {
                duration: card.open ? Math.round(Theme.slow * 0.85) : Theme.med
                easing.type: card.open ? Easing.OutCubic : Easing.InCubic
            }
        }

        // Ancien contenu de l'îlot : glisse vers le haut à l'intérieur de la carte.
        Image {
            z: 1
            visible: ShellState.leftIslandShot !== null && width > 0
            width: ShellState.leftIslandShotW
            height: ShellState.leftIslandShotH
            source: ShellState.leftIslandShot ? ShellState.leftIslandShot.url : ""
            x: (card.width - width) / 2
            y: card.islandH / 2 - height / 2
                - card.cardProgress * (card.islandH / 2 + height)
            smooth: true
        }

        Item {
            width: card.finalW - 32
            height: (win.open ? card.height : card.finalH) - 32
            x: (card.width - width) / 2
            // Le contenu monte du bas à l'ouverture, et redescend pour revenir à l'îlot.
            y: (card.height - height) / 2 + (1 - card.cardProgress) * height
            opacity: 1
            clip: true

        Column {
            anchors.fill: parent
            spacing: 12
            opacity: 1 - remover.opacity

            // Champ de recherche
            Rectangle {
                width: parent.width
                height: 48
                radius: Theme.radius
                color: Theme.surface
                border.width: 1
                border.color: search.activeFocus ? Theme.accentLine : Theme.border
                Behavior on border.color { ColorAnimation { duration: Theme.med } }

                Text {
                    id: searchIcon
                    anchors.left: parent.left
                    anchors.leftMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    text: win.clipMode ? "󰅌" : "󰍉"
                    color: Theme.accent
                    font.family: Theme.iconFont
                    font.pixelSize: 18
                }

                TextInput {
                    id: search
                    anchors.left: searchIcon.right
                    anchors.right: count.left
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    color: Theme.fg
                    selectionColor: Theme.accent
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize + 3
                    clip: true
                    onTextChanged: { win.armed = ""; results.reset(); clip.reset(); }

                    Text {
                        anchors.fill: parent
                        visible: search.text === ""
                        text: win.clipMode ? I18n.t("SEARCH_CLIPBOARD") : I18n.t("LAUNCH_SEARCH")
                        color: Theme.fgDim
                        font: search.font
                    }

                    Keys.onPressed: event => {
                        const k = event.key, enter = k === Qt.Key_Return || k === Qt.Key_Enter;
                        const down = k === Qt.Key_Down || k === Qt.Key_Tab, up = k === Qt.Key_Up || k === Qt.Key_Backtab;
                        event.accepted = true;
                        if (remover.entry) { remover.key(k); return; }
                        if (k === Qt.Key_Escape) {
                            // First back to the home, then out
                            if (win.searching) search.text = ""; else win.close();
                        } else if (win.clipMode && (down || up)) clip.step(down ? 1 : -1);
                        else if (win.clipMode && enter) win.paste(clip.index);
                        else if (win.clipMode) event.accepted = false;
                        else if (k === Qt.Key_Delete && cursorPosition === text.length && win.chosen()) remover.open(win.chosen());
                        else if (win.searching && (down || up)) { win.armed = ""; results.step(down ? 1 : -1); }
                        else if (win.searching && enter) win.activate(results.index);
                        else if (!win.searching && enter) win.launch(home.entryAt(home.index));
                        else if (!win.searching && (down || up || k === Qt.Key_Left || k === Qt.Key_Right))
                            home.move(k === Qt.Key_Tab ? Qt.Key_Right : k === Qt.Key_Backtab ? Qt.Key_Left : k);
                        else event.accepted = false;
                    }
                }

                Text {
                    id: count
                    anchors.right: parent.right
                    anchors.rightMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    text: win.clipMode ? win.clips.length : win.searching ? finder.rows.length : finder.apps.length
                    color: Theme.fgDim
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize - 2
                }
            }

            Item {
                width: parent.width
                height: parent.height - 60

                LauncherClip {
                    id: clip
                    anchors.fill: parent
                    visible: win.clipMode
                    lines: win.clips
                    onPaste: index => win.paste(index)
                }
                LauncherHome {
                    id: home
                    anchors.fill: parent
                    anchors.bottomMargin: 24
                    apps: finder.apps
                    running: finder.running
                    enabled: visible && !remover.entry
                    opacity: !win.clipMode && !win.searching ? 1 : 0
                    visible: opacity > 0.01 && !win.clipMode
                    scale: 0.97 + 0.03 * opacity
                    Behavior on opacity { NumberAnimation { duration: Theme.fast } }
                    onLaunch: entry => win.launch(entry)
                    onAsk: entry => remover.open(entry)
                }
                Text {
                    visible: home.visible
                    opacity: home.opacity * 0.8
                    anchors.bottom: parent.bottom
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: I18n.t("UNINSTALL_HINT")
                    color: Theme.fgDim
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize - 3
                }
                LauncherResults {
                    id: results
                    anchors.fill: parent
                    visible: win.searching
                    rows: finder.rows
                    armed: win.armed
                    onActivate: index => win.activate(index)
                    onAsk: entry => remover.open(entry)
                }
            }
        }
        LauncherRemove {
            id: remover
            anchors.fill: parent
            onClosed: done => { entry = null; if (done) win.close(); }
        }
        }
    }
}
