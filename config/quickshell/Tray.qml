import QtQuick
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.SystemTray

// Zone de notification (tray) de la barre.
//  - icônes visibles, puis une petite flèche qui déploie les icônes cachées ;
//  - glisser une icône pour la déplacer, la glisser sur la flèche pour la cacher
//    (ou depuis le tiroir vers la barre pour l'afficher) ; clic du milieu = cacher / afficher ;
//  - clic = ouvrir l'application, clic droit = son menu.
// Ordre et icônes cachées mémorisés par application (Settings : trayOrder, trayHidden).
Row {
    id: root
    property var barWindow: null
    spacing: 2

    readonly property real cell: Math.round(28 * Theme.ts)
    property bool expanded: false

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
    // Place `item` à la position `index` de son groupe (visible ou caché)
    function moveTo(item, group: var, index: int): void {
        const keys = group.map(key).filter(k => k !== key(item));
        keys.splice(Math.max(0, Math.min(keys.length, index)), 0, key(item));
        // L'ordre global garde les deux groupes : visibles puis cachés
        const other = (group === shownItems ? hiddenItems : shownItems).map(key);
        const full = group === shownItems ? keys.concat(other) : other.concat(keys);
        Settings.data.trayOrder = JSON.stringify(full);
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
        property real pressX: 0

        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        implicitWidth: root.cell
        implicitHeight: root.cell
        z: dragging ? 10 : 0
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        cursorShape: dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
        preventStealing: true

        onPressed: mouse => { pressX = mouse.x; dx = 0; dragging = false; }
        onPositionChanged: mouse => {
            if (!(pressedButtons & Qt.LeftButton)) return;
            const d = mouse.x - pressX;
            if (Math.abs(d) > 6) dragging = true;
            if (dragging) dx = d;
        }
        onReleased: mouse => {
            if (!dragging) return;
            const center = ti.mapToItem(root, ti.width / 2 + dx, ti.height / 2);
            const overToggle = center.x >= toggle.x - 4 && center.x <= toggle.x + toggle.width + 4;
            if (!inDrawer && overToggle) {
                root.setHidden(modelData, true);
            } else if (inDrawer && center.x < toggle.x) {
                root.setHidden(modelData, false);
            } else {
                root.moveTo(modelData, group, Math.round((ti.x + dx) / (root.cell + 2)));
            }
            dragging = false;
            dx = 0;
        }
        onClicked: mouse => {
            if (dragging) return;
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
            color: Theme.surfaceHi
            opacity: toggle.containsMouse || root.expanded ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.fast } }
        }
        Text {
            anchors.centerIn: parent
            text: "󰅂"
            rotation: root.expanded ? 180 : 0
            color: root.hiddenItems.length > 0 ? Theme.fg : Theme.fgDim
            font.family: Theme.iconFont
            font.pixelSize: Math.round(15 * Theme.ts)
            Behavior on rotation { SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }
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
        clip: true
        Behavior on width { SpringAnimation { spring: 4 * Theme.sk; damping: Math.min(1, 0.32 * Theme.dk); epsilon: 0.5 } }

        Row {
            id: drawerRow
            spacing: 2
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
            text: I18n.t("Aucune icône cachée")
            color: Theme.fgDim
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 2
        }
    }
}
