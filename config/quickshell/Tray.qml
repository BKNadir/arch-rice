import QtQuick
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.SystemTray

// Zone de notification (tray) de la barre.
//  - icônes visibles, puis une petite flèche qui déploie les icônes cachées ;
//  - glisser une icône pour la déplacer, la glisser sur la flèche / dans le tiroir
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
    // Zone survolée pendant le glisser (coordonnées locales de root)
    function updateDrag(fromDrawer: bool, x: real): void {
        if (fromDrawer) {
            root.dragTarget = "";
        } else {
            const inHidden = x >= toggle.x - 4;
            if (inHidden && !root.expanded) root.expanded = true;
            root.dragTarget = inHidden ? "hidden" : "";
        }
    }
    // Index d'insertion dans une rangée d'icônes à partir de la position x (root)
    function dropIndex(x: real, origin: real): int {
        return Math.round((x - origin - root.cell / 2) / (root.cell + root.spacing));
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
                if (x >= toggle.x - 4) {
                    // Dépôt dans le tiroir (ou sur la flèche) : cacher l'icône
                    const origin = drawerRow.mapToItem(root, 0, 0).x;
                    root.hideAt(modelData, root.dropIndex(x, origin));
                } else {
                    root.moveTo(modelData, group, root.dropIndex(x, 0));
                }
            } else {
                if (x < drawer.x - 4) {
                    // Sortie du tiroir vers la barre : afficher l'icône
                    root.showAt(modelData, root.dropIndex(x, 0));
                } else {
                    const origin = drawerRow.mapToItem(root, 0, 0).x;
                    root.moveTo(modelData, group, root.dropIndex(x, origin));
                }
            }
            root.dragTarget = "";
            root.dragActive = false;
            if (root.restoreCollapsed) { root.expanded = false; root.restoreCollapsed = false; }
            dx = 0;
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

    // Icônes affichées
    Repeater {
        model: root.shownItems
        delegate: TrayIcon { group: root.shownItems }
    }

    // Flèche : déploie / replie le tiroir des icônes cachées
    MouseArea {
        id: toggle
        anchors.verticalCenter: parent.verticalCenter
        implicitWidth: Math.round(22 * Theme.ts)
        implicitHeight: root.cell
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.expanded = !root.expanded

        Rectangle {
            anchors.centerIn: parent
            width: parent.width
            height: parent.height - 4
            radius: height / 2
            color: root.dragTarget === "hidden" ? Theme.accentSoft
                 : root.expanded || toggle.containsMouse ? Theme.surfaceHi : "transparent"
            border.width: root.dragTarget === "hidden" ? 1 : 0
            border.color: Theme.accentLine
            Behavior on color { ColorAnimation { duration: Theme.fast } }
        }
        Text {
            anchors.centerIn: parent
            text: "󰅂"
            rotation: root.expanded ? 180 : 0
            color: root.dragTarget === "hidden" ? Theme.accent
                 : root.hiddenItems.length > 0 ? Theme.fg : Theme.fgDim
            font.family: Theme.iconFont
            font.pixelSize: Math.round(15 * Theme.ts)
            Behavior on rotation { SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }
            Behavior on color { ColorAnimation { duration: Theme.fast } }
        }
        // Pastille : nombre d'icônes cachées
        Rectangle {
            visible: root.hiddenItems.length > 0 && !root.expanded
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.topMargin: 2
            width: 13
            height: 13
            radius: 7
            color: Theme.accent
            Text {
                anchors.centerIn: parent
                text: root.hiddenItems.length
                color: Theme.accentInk
                font.family: Theme.font
                font.pixelSize: 9
                font.weight: Font.Bold
            }
        }
    }

    // Tiroir : icônes cachées, déployé avec un ressort
    Item {
        id: drawer
        anchors.verticalCenter: parent.verticalCenter
        height: root.cell
        width: root.expanded ? (drawerRow.implicitWidth || emptyText.implicitWidth + 12) : 0
        clip: !root.dragActive
        Behavior on width { SpringAnimation { spring: 4 * Theme.sk; damping: Math.min(1, 0.32 * Theme.dk); epsilon: 0.5 } }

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
}
