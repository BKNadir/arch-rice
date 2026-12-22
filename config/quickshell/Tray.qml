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
    // Pendant un glisser : cible « hidden » (tiroir) ou rien
    property string dragTarget: ""
    property bool dragActive: false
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
        const h = hidden.filter(x => x !== k);
        const pos = Math.max(0, Math.min(h.length, index));
        h.splice(pos, 0, k);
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
    function moveTo(item, group: var, index: int): void {
        const keys = group.map(key).filter(k => k !== key(item));
        keys.splice(Math.max(0, Math.min(keys.length, index)), 0, key(item));
        // L'ordre global garde les deux groupes : visibles puis cachés
        const other = (group === shownItems ? hiddenItems : shownItems).map(key);
        const full = group === shownItems ? keys.concat(other) : other.concat(keys);
        Settings.data.trayOrder = JSON.stringify(full);
    }
    // Début de la zone cachée (à gauche des icônes visibles), en coordonnées locales
    function hiddenThreshold(): real {
        return shownRow.x - root.spacing;
    }
    // Sortie du tiroir vers la barre (à droite du tiroir), en coordonnées locales
    function hiddenExitX(): real {
        return drawer.x + drawer.width + root.spacing;
    }
    // Zone survolée pendant le glisser (coordonnées locales de root)
    function updateDrag(fromDrawer: bool, x: real): void {
        if (fromDrawer) {
            root.dragTarget = "";
        } else {
            const inHidden = x <= root.hiddenThreshold();
            if (inHidden && !root.expanded) root.expanded = true;
            root.dragTarget = inHidden ? "hidden" : "";
        }
    }
    // Index d'insertion dans une rangée d'icônes à partir de la position x (root)
    function dropIndex(x: real, origin: real): int {
        return Math.round((x - origin - root.cell / 2) / (root.cell + root.spacing));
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
        property var group: []
        property bool inDrawer: false
        property real dx: 0
        property bool dragging: false
        property bool suppressClick: false
        property real pressX: 0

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
                root.dragActive = true;
                root.restoreCollapsed = !root.expanded;
            }
            dx = d;
            const p = ti.mapToItem(root, mouse.x, ti.height / 2);
            root.updateDrag(inDrawer, p.x);
        }
        onReleased: mouse => {
            if (!dragging) return;
            dragging = false;
            suppressClick = true;
            const p = ti.mapToItem(root, mouse.x, ti.height / 2);
            const x = p.x;
            if (!inDrawer) {
                if (x <= root.hiddenThreshold()) {
                    // Dépôt dans le tiroir : cacher l'icône
                    const origin = drawerRow.mapToItem(root, 0, 0).x;
                    root.hideAt(modelData, root.dropIndex(x, origin));
                } else {
                    root.moveTo(modelData, group, root.dropIndex(x, shownRow.x));
                }
            } else {
                if (x >= root.hiddenExitX()) {
                    // Sortie du tiroir vers la barre : afficher l'icône
                    root.showAt(modelData, root.dropIndex(x, shownRow.x));
                } else {
                    const origin = drawerRow.mapToItem(root, 0, 0).x;
                    root.moveTo(modelData, group, root.dropIndex(x, origin));
                }
            }
            root.dragTarget = "";
            root.dragActive = false;
            if (root.restoreCollapsed) root.expanded = false;
            root.restoreCollapsed = false;
            dx = 0;
            root.scheduleHoverClose();
        }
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
        width: root.expanded ? (drawerRow.implicitWidth || emptyText.implicitWidth + 12) : 0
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
            visible: root.dragTarget === "hidden"
        }

        Row {
            id: drawerRow
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            enabled: root.expanded
            opacity: root.expanded ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.med } }
            Repeater {
                model: root.hiddenItems
                delegate: TrayIcon { group: root.hiddenItems; inDrawer: true }
            }
        }
        Text {
            id: emptyText
            visible: root.hiddenItems.length === 0
            anchors.verticalCenter: parent.verticalCenter
            leftPadding: 6
            text: root.dragTarget === "hidden" ? I18n.t("Déposer ici pour cacher") : I18n.t("Aucune icône cachée")
            color: root.dragTarget === "hidden" ? Theme.accent : Theme.fgDim
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 2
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
            color: root.dragTarget === "hidden" ? Theme.accentSoft
                 : root.expanded || toggle.containsMouse ? Theme.surfaceHi : Theme.accent
            border.width: root.expanded || root.dragTarget === "hidden" || toggle.containsMouse ? 1 : 0
            border.color: root.dragTarget === "hidden" ? Theme.accentLine : Theme.accent
            scale: toggle.containsMouse ? 1.08 : 1
            Behavior on color { ColorAnimation { duration: Theme.fast } }
            Behavior on width { NumberAnimation { duration: Theme.fast } }
            Behavior on scale { SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }

            Text {
                id: countText
                anchors.centerIn: parent
                anchors.horizontalCenterOffset: -0.75 * Theme.ts
                text: root.hiddenItems.length
                color: root.expanded || root.dragTarget === "hidden" || toggle.containsMouse ? Theme.accent : Theme.accentInk
                font.family: Theme.font
                font.pixelSize: Math.round(11 * Theme.ts)
                font.weight: Font.Bold
                Behavior on color { ColorAnimation { duration: Theme.fast } }
            }
        }
    }

    // Icônes affichées
    Row {
        id: shownRow
        anchors.verticalCenter: parent.verticalCenter
        spacing: root.spacing
        Repeater {
            model: root.shownItems
            delegate: TrayIcon { group: root.shownItems }
        }
    }


}
