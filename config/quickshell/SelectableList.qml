import QtQuick
import QtQuick.Controls

// List of files with several of them selectable, by mouse and keyboard:
//   click: this one alone; Ctrl + click or a click on its icon: add or remove; Shift + click: up to here;
//   drag: every row crossed, or with `carries` the selected files themselves, taken by a selected row or by an icon; arrows, Page and Home/End move, with Shift they extend, with Ctrl they only move.
// With `toggles` (file picker) a plain click adds or removes too. Items need a `uri`.
Item {
    id: root

    property var items: []
    property var selected: []          // uris; may hold some that are not in `items`
    property int cursor: -1
    property bool toggles: false
    property var selectable: () => true // called with an item; a plain click opens the others
    property bool touch: false         // a drag scrolls instead of selecting (always so for a finger)
    property bool mirrored: false
    property real rowHeight: 34
    property real spacing: 2
    property real iconWidth: 36        // clickable part that adds or removes; 0 = none
    property color selectedColor: "#335588ff"
    property color hoverColor: "#22ffffff"
    property color lineColor: "#5588ff"
    property bool showCursor: true
    property Component row              // gets `modelData` and `chosen` from its Loader

    property bool carries: false       // rows can be dragged to other windows, as files
    property var dropOn: null          // called with an item: whether files dropped on it go into it; null: no dropping
    signal dropped(var uris, var item, real x, real y)   // item: null for the list itself
    signal touched()                   // any click in the list
    signal opened(var item)
    signal menuAsked(var item, real x, real y)

    property int anchor: -1            // where a Shift selection starts
    property var base: []              // what was selected before it
    readonly property var chosen: new Set(selected)

    onItemsChanged: { anchor = -1; if (cursor >= items.length) cursor = items.length - 1; }

    function range(a: int, b: int): var {
        return items.slice(Math.max(0, Math.min(a, b)), Math.max(a, b) + 1).filter(selectable).map(e => e.uri);
    }
    function union(a: var, b: var): var { return Array.from(new Set([...a, ...b])); }
    function setAnchor(i: int): void { anchor = i; base = selected; }
    function only(i: int): void { selected = [items[i].uri]; cursor = i; setAnchor(i); }
    function toggle(i: int): void {
        if (!selectable(items[i])) return;
        const uri = items[i].uri;
        selected = chosen.has(uri) ? selected.filter(u => u !== uri) : [...selected, uri];
        cursor = i;
        setAnchor(i);
    }
    function extend(i: int, keep: bool): void {
        if (anchor < 0) setAnchor(cursor >= 0 ? cursor : i);
        selected = keep ? union(base, range(anchor, i)) : range(anchor, i);
        cursor = i;
    }
    function selectAll(): void { selected = union(toggles ? selected : [], items.filter(selectable).map(e => e.uri)); }
    function pick(i: int, mods: int): void {
        const ctrl = (mods & Qt.ControlModifier) !== 0;
        if (!selectable(items[i])) { cursor = i; opened(items[i]); }
        else if (mods & Qt.ShiftModifier) extend(i, ctrl || toggles);
        else if (ctrl || toggles) toggle(i);
        else only(i);
    }
    function moveTo(target: int, mods: int): void {
        if (items.length === 0) return;
        const i = Math.max(0, Math.min(items.length - 1, target));
        if (mods & Qt.ShiftModifier) extend(i, toggles || (mods & Qt.ControlModifier) !== 0);
        else if (toggles || (mods & Qt.ControlModifier)) { cursor = i; anchor = -1; }
        else only(i);
        list.positionViewAtIndex(i, ListView.Contain);
    }
    // Moves for the arrows and their like; false when the key is another one
    function key(k: int, mods: int): bool {
        const page = Math.max(1, Math.floor(list.height / (rowHeight + spacing)) - 1);
        if (k === Qt.Key_Down) moveTo(cursor + 1, mods);
        else if (k === Qt.Key_Up) moveTo(cursor - 1, mods);
        else if (k === Qt.Key_PageDown) moveTo(cursor + page, mods);
        else if (k === Qt.Key_PageUp) moveTo(cursor - page, mods);
        else if (k === Qt.Key_Home) moveTo(0, mods);
        else if (k === Qt.Key_End) moveTo(items.length - 1, mods);
        else return false;
        return true;
    }

    ListView {
        id: list
        anchors.fill: parent
        clip: true
        model: root.items
        spacing: root.spacing
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { z: 1; policy: list.contentHeight > list.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }

        delegate: Item {
            id: cell
            required property var modelData
            required property int index
            readonly property bool chosen: root.chosen.has(modelData.uri)
            width: list.width
            height: root.rowHeight
            Rectangle {
                anchors.fill: parent
                radius: 6
                color: cell.chosen ? root.selectedColor : area.hovered === cell.index ? root.hoverColor : "transparent"
                border.width: root.showCursor && cell.index === root.cursor ? 1 : 0
                border.color: root.lineColor
            }
            Loader {
                anchors.fill: parent
                readonly property var modelData: cell.modelData
                readonly property bool chosen: cell.chosen
                sourceComponent: root.row
            }
        }

        DropArea {
            id: landing
            parent: list
            anchors.fill: parent
            enabled: root.dropOn !== null
            keys: ["text/uri-list"]
            readonly property int row: {
                if (!containsDrag || root.dropOn === null) return -1;
                const i = area.at(drag.y);
                return i >= 0 && root.dropOn(root.items[i]) ? i : -1;
            }
            onDropped: drop => {
                const i = row, uris = drop.urls.map(u => u.toString());
                if (uris.length === 0) return;
                drop.accept(Qt.CopyAction);     // nothing for the sender to remove: moving is done here
                root.dropped(uris, i >= 0 ? root.items[i] : null, drop.x, drop.y);
            }
            Rectangle {
                anchors.fill: parent
                visible: landing.containsDrag
                color: "transparent"
                radius: 6
                border.width: landing.row < 0 ? 2 : 0
                border.color: root.lineColor
                Rectangle {
                    visible: landing.row >= 0
                    y: landing.row * (root.rowHeight + root.spacing) + list.originY - list.contentY
                    width: parent.width
                    height: root.rowHeight
                    radius: 6
                    color: root.selectedColor
                    border.width: 2
                    border.color: root.lineColor
                }
            }
        }

        // What follows the pointer while files are carried
        Rectangle {
            id: carrier
            property bool waiting: false
            property string label: ""
            function take(e: var): void {
                const all = root.items.filter(i => root.chosen.has(i.uri)).map(i => i.uri);   // in the order shown
                label = all.length > 1 ? all.length + " " + I18n.t("ITEMS_LOWER") : e.displayName || e.name || "";
                Drag.mimeData = { "text/uri-list": all.join("\r\n") + "\r\n" };
                waiting = true;
                const go = image => {
                    if (!waiting) return;
                    waiting = false;
                    if (!area.pressed) return;
                    if (image) Drag.imageSource = image.url;
                    Drag.active = true;
                };
                if (!carrier.grabToImage(go)) go(null);
            }
            parent: list
            x: -10000
            width: Math.min(260, carried.implicitWidth + 24)
            height: 32
            radius: 8
            color: "#22232e"
            border.width: 1
            border.color: root.lineColor
            Drag.dragType: Drag.Automatic
            Drag.supportedActions: Qt.CopyAction
            Drag.onDragFinished: Drag.active = false
            Text {
                id: carried
                anchors.centerIn: parent
                width: Math.min(implicitWidth, 236)
                text: carrier.label
                elide: Text.ElideMiddle
                color: "#eceffa"
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 1
            }
        }

        // One area for all rows, so that a drag can cross them. A child of the list: touch still scrolls it.
        MouseArea {
            id: area
            parent: list
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: !scrolls
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: hovered >= 0 && !band ? Qt.PointingHandCursor : Qt.ArrowCursor

            readonly property int hovered: containsMouse && !band ? at(mouseY) : -1
            property bool finger: false
            readonly property bool scrolls: root.touch || finger
            property bool band: false
            property int held: -1          // row pressed in a way that takes the files
            property string last: ""       // row of the last click: a double click must stay on it
            property point start           // of the drag, in the list's content
            property var before: []

            function at(y: real): int {
                const i = Math.floor((y + list.contentY - list.originY) / (root.rowHeight + root.spacing));
                return i >= 0 && i < root.items.length ? i : -1;
            }
            function sweep(): void {
                const step = root.rowHeight + root.spacing;
                const y = Math.max(0, Math.min(height, mouseY)) + list.contentY;
                const top = Math.min(start.y, y) - list.originY, bottom = Math.max(start.y, y) - list.originY;
                const first = Math.max(0, Math.floor(top / step)), last = Math.min(root.items.length - 1, Math.floor(bottom / step));
                root.selected = first <= last ? root.union(before, root.range(first, last)) : before;
                if (first <= last) root.cursor = y < start.y ? first : last;
            }

            onPressed: mouse => {
                root.touched();
                finger = mouse.source !== Qt.MouseEventNotSynthesized;
                band = false;
                const i = at(mouse.y), x = root.mirrored ? width - mouse.x : mouse.x;
                held = root.carries && !scrolls && i >= 0 && mouse.button === Qt.LeftButton && !mouse.modifiers
                    && (x < root.iconWidth || root.chosen.has(root.items[i].uri)) ? i : -1;
                start = Qt.point(mouse.x, mouse.y + list.contentY);
            }
            onPositionChanged: mouse => {
                if (!pressed || scrolls || !(mouse.buttons & Qt.LeftButton)) return;
                if (!band) {
                    if (Math.hypot(mouse.x - start.x, mouse.y + list.contentY - start.y) < 8) return;
                    if (held >= 0) {
                        const e = root.items[held];
                        held = -1;
                        if (!e) return;
                        if (!root.chosen.has(e.uri)) root.only(root.items.indexOf(e));
                        carrier.take(e);
                        return;
                    }
                    if (carrier.Drag.active || carrier.waiting) return;
                    before = root.toggles || (mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)) ? root.selected : [];
                    band = true;
                }
                sweep();
            }
            onReleased: if (band) { root.setAnchor(root.cursor); endBand.start(); }
            onCanceled: { band = false; held = -1; }
            Timer { id: endBand; interval: 0; onTriggered: area.band = false }   // after the click that follows a release

            onClicked: mouse => {
                if (band) return;
                const i = at(mouse.y);
                last = i < 0 ? "" : root.items[i].uri;
                if (mouse.button === Qt.RightButton) {
                    if (i < 0) return;
                    if (!root.chosen.has(root.items[i].uri)) root.only(i);
                    root.menuAsked(root.items[i], mouse.x, mouse.y);
                } else if (i < 0) {
                    if (!root.toggles && !mouse.modifiers) root.selected = [];
                } else {
                    const x = root.mirrored ? width - mouse.x : mouse.x;
                    const onIcon = x < root.iconWidth && !(mouse.modifiers & Qt.ShiftModifier);
                    root.pick(i, onIcon ? mouse.modifiers | Qt.ControlModifier : mouse.modifiers);
                }
            }
            onDoubleClicked: mouse => {
                const i = at(mouse.y);
                if (i >= 0 && root.items[i].uri === last && mouse.button === Qt.LeftButton && !(mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))) root.opened(root.items[i]);
            }

            // Held past an edge, the drag scrolls
            Timer {
                interval: 30
                repeat: true
                running: area.band && (area.mouseY < 0 || area.mouseY > area.height)
                onTriggered: {
                    const by = area.mouseY < 0 ? Math.max(-24, area.mouseY / 3) : Math.min(24, (area.mouseY - area.height) / 3);
                    list.contentY = Math.max(list.originY, Math.min(list.originY + Math.max(0, list.contentHeight - list.height), list.contentY + by));
                    area.sweep();
                }
            }
            Rectangle {
                visible: area.band
                x: Math.min(area.start.x, area.mouseX)
                y: Math.min(area.start.y - list.contentY, area.mouseY)
                width: Math.abs(area.mouseX - area.start.x)
                height: Math.abs(area.mouseY - area.start.y + list.contentY)
                radius: 4
                color: root.hoverColor
                border.width: 1
                border.color: root.lineColor
            }
        }
    }
}
