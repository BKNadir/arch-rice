import QtQuick
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.SystemTray

// Zone de notification (tray) de la barre.
//  - un rond à gauche indique le nombre d'icônes cachées (masqué s'il n'y en a pas) ;
//    le survol déploie le tiroir, un clic le fige ouvert / fermé ;
//  - glisser une icône pour la déplacer, la glisser au bout de la rangée dans le tiroir
//    pour la cacher (le tiroir s'ouvre pendant le glisser), ou depuis le tiroir
//    vers la barre pour l'afficher ; clic du milieu = cacher / afficher ;
//  - clic = ouvrir l'application, clic droit = son menu.
// Ordre et icônes cachées mémorisés par application (Settings : trayOrder, trayHidden).
// Le glisser-déposer se désactive dans les réglages (Settings : trayDrag).
Row {
    id: root
    property var barWindow: null
    spacing: 2

    readonly property real cell: Math.round(28 * Theme.ts)
    property bool expanded: false
    // While an icon is dragged: where it comes from and where it would land. The others make room for it there.
    readonly property real step: cell + spacing
    property bool dragActive: false
    property bool dragFromDrawer: false
    property int dragFrom: -1
    property bool dragToDrawer: false
    property int dragTo: -1
    readonly property bool hiding: dragActive && !dragFromDrawer && dragToDrawer
    // État du tiroir avant le glisser, pour le replier après le dépôt
    property bool restoreCollapsed: false
    // Ouvert par survol / figé par clic sur le rond
    property bool hoverOpen: false
    property bool pinned: false
    readonly property bool dragEnabled: Settings.data.trayDrag !== false

    readonly property var order: { try { return JSON.parse(Settings.data.trayOrder); } catch (e) { return []; } }
    readonly property var hidden: { try { return JSON.parse(Settings.data.trayHidden); } catch (e) { return []; } }

    function key(item): string { return item?.id || item?.title || ""; }
    function sorted(list: var): var {
        return list.slice().sort((a, b) => {
            const ia = order.indexOf(key(a)), ib = order.indexOf(key(b));
            return (ia < 0 ? 1e6 : ia) - (ib < 0 ? 1e6 : ib);
        });
    }
    readonly property var all: sorted(SystemTray.items.values)
    readonly property var shownItems: all.filter(i => !hidden.includes(key(i)))
    readonly property var hiddenItems: all.filter(i => hidden.includes(key(i)))
    onHiddenItemsChanged: if (hiddenItems.length === 0) { expanded = false; hoverOpen = false; pinned = false; }

    function setHidden(item, hide: bool): void {
        const k = key(item);
        const h = hidden.filter(x => x !== k);
        if (hide) h.push(k);
        Settings.data.trayHidden = JSON.stringify(h);
    }
    // Cacher `item` à la position `index` du tiroir
    function hideAt(item, index: int): void {
        const k = key(item);
        const h = hiddenItems.map(key).filter(x => x !== k);
        h.splice(Math.max(0, Math.min(h.length, index)), 0, k);
        // The hidden icons of apps that do not run now stay hidden
        h.push(...hidden.filter(x => !h.includes(x)));
        const shownKeys = all.filter(i => !h.includes(key(i))).map(key);
        Settings.data.trayHidden = JSON.stringify(h);
        Settings.data.trayOrder = JSON.stringify(shownKeys.concat(h));
    }
    // Afficher `item` à la position `index` de la barre
    function showAt(item, index: int): void {
        const k = key(item);
        const h = hidden.filter(x => x !== k);
        const others = all.filter(i => key(i) !== k && !h.includes(key(i))).map(key);
        const pos = Math.max(0, Math.min(others.length, index));
        others.splice(pos, 0, k);
        Settings.data.trayHidden = JSON.stringify(h);
        Settings.data.trayOrder = JSON.stringify(others.concat(h));
    }
    // Place `item` à la position `index` de son groupe (visible ou caché)
    function moveTo(item, inDrawer: bool, index: int): void {
        const keys = (inDrawer ? hiddenItems : shownItems).map(key).filter(k => k !== key(item));
        keys.splice(Math.max(0, Math.min(keys.length, index)), 0, key(item));
        // L'ordre global garde les deux groupes : visibles puis cachés
        const other = (inDrawer ? shownItems : hiddenItems).map(key);
        Settings.data.trayOrder = JSON.stringify(inDrawer ? other.concat(keys) : keys.concat(other));
    }

    // ---- Dragging
    function startDrag(inDrawer: bool, index: int): void {
        dragFromDrawer = dragToDrawer = inDrawer;
        dragFrom = dragTo = index;
        restoreCollapsed = !expanded;
        dragActive = true;
        expanded = true;        // the drawer says that icons can be dropped there
    }
    onDragActiveChanged: if (barWindow?.trayDragging !== undefined) barWindow.trayDragging = dragActive
    // Where the icon would land, with the pointer at `x` in root
    function updateDrag(x: real): void {
        dragToDrawer = dragFromDrawer ? x < drawer.x + drawer.width + spacing : x <= shownArea.x - spacing;
        const origin = dragToDrawer ? drawer.x : shownArea.x;
        const others = (dragToDrawer ? hiddenItems : shownItems).length - (dragToDrawer === dragFromDrawer ? 1 : 0);
        dragTo = Math.max(0, Math.min(others, Math.round((x - origin - cell / 2) / step)));
    }
    function endDrag(item, drop: bool): void {
        const fromDrawer = dragFromDrawer, toDrawer = dragToDrawer, index = dragTo;
        dragActive = false;
        if (restoreCollapsed) expanded = false;
        restoreCollapsed = false;
        // The icons are made anew when their order changes: nothing of the dragged one is used after this
        if (drop && toDrawer !== fromDrawer) { if (toDrawer) hideAt(item, index); else showAt(item, index); }
        else if (drop) moveTo(item, toDrawer, index);
        scheduleHoverClose();
    }
    // How far an icon moves aside: the place the dragged one left is closed, the one it would take is opened
    function shiftOf(inDrawer: bool, index: int): real {
        if (!dragActive) return 0;
        const after = inDrawer === dragFromDrawer && index > dragFrom;
        const opened = inDrawer === dragToDrawer && (after ? index - 1 : index) >= dragTo;
        return (opened ? step : 0) - (after ? step : 0);
    }
    function rowWidth(inDrawer: bool): real {
        let count = (inDrawer ? hiddenItems : shownItems).length;
        if (dragActive) count += (inDrawer === dragToDrawer ? 1 : 0) - (inDrawer === dragFromDrawer ? 1 : 0);
        return Math.max(0, count * step - spacing);
    }
    // Ferme le tiroir ouvert par survol dès que le rond et le tiroir ne sont plus survolés
    function scheduleHoverClose(): void {
        if (!root.pinned && root.hoverOpen) hoverCloseTimer.restart();
    }
    function collapseHover(): void {
        if (root.pinned || root.dragActive || !root.hoverOpen) return;
        if (toggle.containsMouse || drawerHover.hovered) return;
        root.hoverOpen = false;
        root.expanded = false;
    }

    visible: all.length > 0

    component TrayIcon: MouseArea {
        id: ti
        required property var modelData
        required property int index
        property bool inDrawer: false
        property real dx: 0
        property bool dragging: false
        property bool suppressClick: false
        property real pressX: 0
        property real pointerX: 0       // in the window: the row moves while the drawer opens

        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        implicitWidth: root.cell
        implicitHeight: root.cell
        z: dragging ? 10 : 0
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        cursorShape: dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
        preventStealing: true

        onPressed: mouse => { pressX = mouse.x; dx = 0; dragging = false; suppressClick = false; }
        onPositionChanged: mouse => {
            if (!(mouse.buttons & Qt.LeftButton)) return;
            const d = mouse.x - pressX;
            if (!dragging) {
                if (!root.dragEnabled || Math.abs(d) <= 6) return;
                dragging = true;
                root.startDrag(inDrawer, index);
            }
            pointerX = ti.mapToItem(null, mouse.x, 0).x;
            follow();
        }
        function follow(): void {
            const x = ti.mapFromItem(null, pointerX, 0).x;
            dx = x - pressX;
            root.updateDrag(ti.mapToItem(root, x, 0).x);
        }
        FrameAnimation { running: ti.dragging; onTriggered: ti.follow() }
        onReleased: {
            if (!dragging) return;
            dragging = false;
            suppressClick = true;
            dx = 0;
            root.endDrag(modelData, true);
        }
        onCanceled: if (dragging) { dragging = false; dx = 0; root.endDrag(modelData, false); }
        Component.onDestruction: if (dragging) root.endDrag(null, false)
        onClicked: mouse => {
            if (dragging || suppressClick) { suppressClick = false; return; }
            if (mouse.button === Qt.MiddleButton) {
                root.setHidden(modelData, !inDrawer);
            } else if ((mouse.button === Qt.RightButton || modelData.onlyMenu) && modelData.hasMenu) {
                const p = ti.mapToItem(null, 0, ti.height + 8);
                modelData.display(root.barWindow, p.x, p.y);
            } else {
                modelData.activate();
            }
        }

        IconImage {
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: ti.dx
            transform: Translate {
                x: ti.dragging ? 0 : root.shiftOf(ti.inDrawer, ti.index)
                Behavior on x { enabled: root.dragActive && !ti.dragging; NumberAnimation { duration: Theme.fast; easing.type: Easing.OutCubic } }
            }
            implicitSize: Math.round(16 * Theme.ts)
            source: ti.modelData.icon
            scale: ti.dragging ? 1.3 : ti.containsMouse ? 1.15 : 1
            opacity: ti.dragging ? 0.85 : 1
            Behavior on scale { SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.25 * Theme.dk) } }
            Behavior on anchors.horizontalCenterOffset {
                enabled: !ti.dragging
                SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) }
            }
        }
    }

    Timer {
        id: hoverCloseTimer
        interval: 140
        repeat: false
        onTriggered: root.collapseHover()
    }

    // Tiroir : icônes cachées, déployé avec un ressort
    Item {
        id: drawer
        anchors.verticalCenter: parent.verticalCenter
        height: root.cell
        visible: root.expanded || width > 0.5
        readonly property real fullWidth: hint.room + root.rowWidth(true)
        width: root.expanded ? fullWidth : 0
        clip: !root.dragActive
        Behavior on width { SpringAnimation { spring: 4 * Theme.sk; damping: Math.min(1, 0.32 * Theme.dk); epsilon: 0.5 } }

        HoverHandler {
            id: drawerHover
            onHoveredChanged: {
                if (drawerHover.hovered) hoverCloseTimer.stop();
                else root.scheduleHoverClose();
            }
        }

        Rectangle {
            anchors.fill: parent
            anchors.margins: -1
            radius: height / 2
            color: Theme.accentSoft
            border.width: 1
            border.color: Theme.accentLine
            visible: root.hiding
        }

        Text {
            id: hint
            // Always there while an icon of the bar is dragged, at the right of the hidden ones
            visible: root.hiddenItems.length === 0 || root.dragActive && !root.dragFromDrawer
            readonly property real room: visible ? implicitWidth + 12 : 0
            x: drawer.width - room
            opacity: root.expanded ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.med } }
            anchors.verticalCenter: parent.verticalCenter
            leftPadding: 6
            text: root.dragActive ? I18n.t("TRAY_DROP_TO_HIDE") : I18n.t("NO_HIDDEN_ICON")
            color: root.hiding ? Theme.accent : Theme.fgDim
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 2
        }
        Item {
            id: drawerRow
            height: parent.height
            enabled: root.expanded
            opacity: root.expanded ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.med } }
            TrayLanding { tray: root; inDrawer: true }
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: root.spacing
                Repeater {
                    model: root.hiddenItems
                    delegate: TrayIcon { inDrawer: true }
                }
            }
        }
    }

    // Rond (tout à gauche) : nombre d'icônes cachées ; survol = déployer, clic = figer.
    // Masqué tant qu'aucune icône n'est cachée.
    MouseArea {
        id: toggle
        anchors.verticalCenter: parent.verticalCenter
        visible: root.hiddenItems.length > 0
        implicitWidth: visible ? bubble.width + 2 : 0
        implicitHeight: root.cell
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: if (root.hiddenItems.length > 0) { root.hoverOpen = true; root.expanded = true; }
        onExited: root.scheduleHoverClose()
        onClicked: {
            if (root.pinned) {
                root.pinned = false;
                root.hoverOpen = false;
                root.expanded = false;
            } else {
                root.pinned = true;
                root.expanded = true;
            }
        }

        // Cercle pour un chiffre, pilule ovale dès qu'il y en a plusieurs
        Rectangle {
            id: bubble
            anchors.centerIn: parent
            readonly property real diameter: Math.round(21 * Theme.ts)
            height: diameter
            width: Math.max(diameter, countText.implicitWidth + Math.round(12 * Theme.ts))
            radius: height / 2
            // Hollow at rest, filled while the drawer is open.
            color: root.hiding ? Theme.accentSoft
                 : root.expanded ? Theme.accent : Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0)
            border.width: 1.5
            border.color: root.hiding ? Theme.accentLine : Theme.accent
            scale: toggle.containsMouse ? 1.08 : 1
            Behavior on color { ColorAnimation { duration: Theme.fast } }
            Behavior on width { NumberAnimation { duration: Theme.fast } }
            Behavior on scale { SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }

            Text {
                id: countText
                anchors.centerIn: parent
                anchors.horizontalCenterOffset: -0.75 * Theme.ts
                text: root.hiddenItems.length
                color: root.expanded && !root.hiding ? Theme.accentInk : Theme.accent
                font.family: Theme.font
                font.pixelSize: Math.round(11 * Theme.ts)
                font.weight: Font.Bold
                Behavior on color { ColorAnimation { duration: Theme.fast } }
            }
        }
    }

    // Icônes affichées
    Item {
        id: shownArea
        anchors.verticalCenter: parent.verticalCenter
        height: root.cell
        width: root.rowWidth(false)
        Behavior on width { enabled: root.dragActive; NumberAnimation { duration: Theme.fast; easing.type: Easing.OutCubic } }
        TrayLanding { tray: root }
        Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: root.spacing
            Repeater {
                model: root.shownItems
                delegate: TrayIcon {}
            }
        }
    }
}
