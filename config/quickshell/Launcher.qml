import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets

// Lanceur d'applications (mode "apps") et historique du presse-papiers (mode "clip", via cliphist).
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
            list.currentIndex = 0;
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

    function score(entry, q) {
        const name = (entry.name ?? "").toLowerCase();
        if (name.startsWith(q)) return 3;
        if (name.includes(q)) return 2;
        const extra = ((entry.genericName ?? "") + " " + (entry.keywords ?? "") + " " + (entry.comment ?? "")).toLowerCase();
        return extra.includes(q) ? 1 : 0;
    }

    readonly property var results: {
        const q = search.text.trim().toLowerCase();
        if (clipMode)
            return clipLines.filter(l => q === "" || l.toLowerCase().includes(q)).slice(0, 100);
        return DesktopEntries.applications.values
            .filter(e => !e.noDisplay && !AppTags.hidden.includes(e.id))
            .map(e => ({ entry: e, s: q === "" ? 1 : score(e, q) }))
            .filter(x => x.s > 0)
            .sort((a, b) => b.s - a.s || a.entry.name.localeCompare(b.entry.name))
            .map(x => x.entry);
    }

    function activate(index: int): void {
        const item = results[index];
        if (item === undefined) return;
        if (clipMode)
            Quickshell.execDetached(["sh", "-c", "printf '%s' \"$1\" | cliphist decode | wl-copy", "sh", item]);
        else if (!restoreBackground(item))
            item.execute();
        close();
    }

    // Lecteur rangé en arrière-plan (Super + Q pendant une lecture) : on le ramène au lieu de
    // relancer l'application (une web-app Firefox refuserait de rouvrir le même profil)
    function restoreBackground(entry: var): bool {
        const cls = entry.startupClass ?? "";
        if (cls === "") return false;
        const t = Hyprland.toplevels.values.find(w => MinimizedState.classOf(w) === cls
                                                    && (w.workspace?.name ?? "").startsWith("special:musique"));
        if (!t) return false;
        const sel = "class:^" + cls + "$";
        const ws = Hyprland.focusedWorkspace?.id ?? 1;
        Hyprland.dispatch(`hl.dsp.window.move({ workspace = "${ws}", window = "${sel}" })`);
        Hyprland.dispatch(`hl.dsp.focus({ window = "${sel}" })`);
        return true;
    }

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
        readonly property bool open: win.open
        readonly property real finalW: Theme.touch ? 720 : 640
        readonly property real finalH: ShellState.oskOpen ? 440 : 500
        readonly property real finalX: (win.width - finalW) / 2
        // Clavier tactile ouvert : le lanceur se place en haut, sous la barre, au-dessus du clavier
        readonly property real finalY: ShellState.oskOpen ? Theme.barHeight + 2 * Theme.gap : (win.height - finalH) / 2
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
            height: card.finalH - 32
            x: (card.width - width) / 2
            // Le contenu monte du bas à l'ouverture, et redescend pour revenir à l'îlot.
            y: (card.height - height) / 2 + (1 - card.cardProgress) * height
            opacity: 1
            clip: true

        Column {
            anchors.fill: parent
            spacing: 12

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
                    text: win.clipMode ? "󰅌" : ""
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
                    onTextChanged: list.currentIndex = 0

                    Text {
                        anchors.fill: parent
                        visible: search.text === ""
                        text: win.clipMode ? I18n.t("SEARCH_CLIPBOARD") : I18n.t("SEARCH_APP")
                        color: Theme.fgDim
                        font: search.font
                    }

                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_Escape) {
                            win.close();
                        } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) {
                            list.incrementCurrentIndex();
                        } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) {
                            list.decrementCurrentIndex();
                        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                            win.activate(list.currentIndex);
                        } else {
                            return;
                        }
                        event.accepted = true;
                    }
                }

                Text {
                    id: count
                    anchors.right: parent.right
                    anchors.rightMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    text: win.results.length
                    color: Theme.fgDim
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize - 2
                }
            }

            ListView {
                id: list
                width: parent.width
                height: parent.height - 60
                clip: true
                model: win.results
                spacing: 2
                boundsBehavior: Flickable.StopAtBounds
                highlightFollowsCurrentItem: false

                // Surbrillance « liquide » : suit l'élément courant avec un ressort
                highlight: Rectangle {
                    width: list.width
                    height: list.currentItem?.height ?? 0
                    y: list.currentItem?.y ?? 0
                    radius: Theme.radius
                    color: Theme.accentSoft
                    border.width: 1
                    border.color: Theme.accentLine
                    Behavior on y { SpringAnimation { spring: 4.5 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk); epsilon: 0.3 } }
                }

                // Apparition des éléments en cascade
                populate: Transition {
                    id: pop
                    SequentialAnimation {
                        PropertyAction { property: "opacity"; value: 0 }
                        PauseAnimation { duration: Math.min(pop.ViewTransition.index, 10) * 18 }
                        NumberAnimation { property: "opacity"; to: 1; duration: Theme.med; easing.type: Easing.OutCubic }
                    }
                }

                delegate: MouseArea {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property bool isCurrent: ListView.isCurrentItem

                    width: ListView.view.width
                    height: win.clipMode ? 38 : 48
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: list.currentIndex = index
                    onClicked: win.activate(index)

                    IconImage {
                        id: appIcon
                        visible: !win.clipMode
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        implicitSize: 28
                        source: win.clipMode ? "" : Quickshell.iconPath(row.modelData.icon, "application-x-executable")
                        scale: row.isCurrent ? 1.12 : 1
                        Behavior on scale { SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.28 * Theme.dk) } }
                    }

                    Column {
                        anchors.left: win.clipMode ? parent.left : appIcon.right
                        anchors.right: parent.right
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 1

                        Text {
                            width: parent.width
                            elide: Text.ElideRight
                            text: win.clipMode ? row.modelData.replace(/^\d+\t/, "") : row.modelData.name
                            color: Theme.fg
                            font.family: Theme.font
                            font.pixelSize: Theme.fontSize + 1
                            font.weight: row.isCurrent ? Font.DemiBold : Font.Normal
                        }

                        Text {
                            width: parent.width
                            visible: !win.clipMode && text !== ""
                            elide: Text.ElideRight
                            text: win.clipMode ? "" : (row.modelData.comment || row.modelData.genericName || "")
                            color: Theme.fgDim
                            font.family: Theme.font
                            font.pixelSize: Theme.fontSize - 2
                        }
                    }
                }
            }
        }
        }
    }
}
