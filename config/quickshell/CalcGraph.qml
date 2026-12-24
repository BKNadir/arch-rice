import QtQuick
import "CalcEngine.js" as Engine

// The curves of the calculator: a list of y = f(x) on the left, the plane on the right.
// Drag to move, wheel or pinch to zoom, hover to read a curve; its zeros, tops, bottoms and crossings are marked.
Item {
    id: root

    property var env: ({ vars: {}, funcs: {}, deg: false })
    property var curves: []             // [{ t, on }]
    signal changed(var list)
    signal leave()

    readonly property var inks: [Theme.accent, "#f9a86b", "#c4a7f7", "#ff8fa3", "#f9d88b", "#7fd6c2", "#8fb8ff", "#e6a0d8"]
    function ink(i: int): color { return inks[i % inks.length]; }
    readonly property var made: curves.map((c, i) => {
        if (c.t.trim() === "") return { f: null };
        try {
            const r = Engine.compile(c.t, env);
            if (r.params && r.params.length !== 1) return { f: null, bad: true };
            const v = r.value;
            return { f: typeof v === "function" ? v : () => v, i: i, on: c.on };
        } catch (e) { return { f: null, bad: true }; }
    })
    readonly property var shown: made.filter(m => m.f && m.on)
    onMadeChanged: { points = []; plane.requestPaint(); settle.restart(); }

    function set(i: int, change: var): void { root.changed(curves.map((c, k) => k === i ? Object.assign({}, c, change) : c)); }

    // ---- The view: its middle, and how much a pixel is worth
    property real midX: 0
    property real midY: 0
    property real unitX: 20 / 700
    property real unitY: 20 / 700
    function toX(px: real): real { return midX + (px - plane.width / 2) * unitX; }
    function toY(py: real): real { return midY - (py - plane.height / 2) * unitY; }
    function atX(x: real): real { return plane.width / 2 + (x - midX) / unitX; }
    function atY(y: real): real { return plane.height / 2 - (y - midY) / unitY; }
    function redraw(): void { points = []; plane.requestPaint(); settle.restart(); }
    function zoom(k: real, px: real, py: real): void {
        const nx = unitX * k, ny = unitY * k;
        if (nx < 1e-10 || nx > 1e10) return;
        const x = toX(px), y = toY(py);
        unitX = nx; unitY = ny;
        midX = x - (px - plane.width / 2) * nx;
        midY = y + (py - plane.height / 2) * ny;
        redraw();
    }
    function home(): void {
        unitX = unitY = 20 / Math.max(200, plane.width);
        if (env.deg) { unitX *= 40; unitY /= 4; }       // 800 degrees wide, as the waves are 1 high
        midX = midY = 0;
        redraw();
    }
    onEnvChanged: if (wasDeg !== env.deg) { wasDeg = env.deg; home(); }
    property bool wasDeg: false

    // ---- Remarkable points, once the view is still
    property var points: []             // [{ x, y, i, kind }]
    Timer {
        id: settle
        interval: 180
        onTriggered: {
            if (!root.visible) return;
            const out = [], a = root.toX(0), b = root.toX(plane.width), n = Math.max(100, Math.round(plane.width));
            const add = (x, y, i, kind) => {
                const py = root.atY(y);
                if (py >= 0 && py <= plane.height && !out.some(p => Math.abs(p.x - x) < 3 * root.unitX && Math.abs(p.y - y) < 3 * root.unitY)) out.push({ x: x, y: y, i: i, kind: kind });
            };
            const each = (l, f) => { if (l.length <= 40) l.forEach(f); };       // too many: they would hide the curve
            root.shown.forEach((m, k) => {
                each(Engine.roots(m.f, a, b, n), x => add(x, 0, m.i, "CALC_ZERO"));
                each(Engine.extrema(m.f, a, b, n), e => add(e.x, e.y, m.i, e.top ? "CALC_MAXIMUM" : "CALC_MINIMUM"));
                for (const o of root.shown.slice(k + 1))
                    each(Engine.roots(x => m.f(x) - o.f(x), a, b, n), x => add(x, m.f(x), m.i, "CALC_CROSSING"));
            });
            root.points = out;
            plane.requestPaint();
        }
    }
    onVisibleChanged: if (visible) redraw()
    function short(v: real, unit: real): string {      // no more digits than the screen can tell
        const d = Math.max(0, Math.min(12, 2 - Math.floor(Math.log10(unit * 10))));
        return Engine.format(Number(v.toFixed(d)), 10);
    }

    // ---- The list
    Column {
        id: side
        width: 280
        spacing: 8
        Repeater {
            model: root.curves.length
            delegate: Rectangle {
                id: row
                required property int index
                readonly property var c: root.curves[index] ?? { t: "", on: true }
                width: side.width
                height: 44
                radius: Theme.radius
                color: Theme.surface
                border.width: 1
                border.color: root.made[index]?.bad && !field.activeFocus ? Theme.bad : field.activeFocus ? Theme.accentLine : Theme.border
                MouseArea {
                    width: 40
                    height: parent.height
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.set(row.index, { on: !row.c.on })
                    Rectangle { anchors.centerIn: parent; width: 16; height: 16; radius: 8; color: row.c.on ? root.ink(row.index) : "transparent"; border.width: 2; border.color: root.ink(row.index) }
                }
                TextInput {
                    id: field
                    x: 40
                    width: parent.width - 76
                    height: parent.height
                    verticalAlignment: TextInput.AlignVCenter
                    clip: true
                    text: row.c.t
                    color: Theme.fg
                    selectionColor: Theme.accentSoft
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize + 2
                    onTextEdited: { const at = cursorPosition; root.set(row.index, { t: text }); cursorPosition = at; }
                    Keys.onEscapePressed: root.leave()
                    Text { anchors.verticalCenter: parent.verticalCenter; visible: field.text === ""; text: "x^2 - 3"; color: Theme.fgDim; font: field.font }
                }
                MouseArea {
                    anchors.right: parent.right
                    width: 36
                    height: parent.height
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.changed(root.curves.filter((c, k) => k !== row.index))
                    Text { anchors.centerIn: parent; text: "󰅖"; color: parent.containsMouse ? Theme.bad : Theme.fgDim; font.family: Theme.iconFont; font.pixelSize: 14 }
                }
            }
        }
        MouseArea {
            id: more
            visible: root.curves.length < 8
            width: side.width
            height: 40
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.changed(root.curves.concat([{ t: "", on: true }]))
            Rectangle { anchors.fill: parent; radius: Theme.radius; color: more.containsMouse ? Theme.surfaceHi : Theme.surface }
            Text { anchors.centerIn: parent; text: "󰐕"; color: Theme.accent; font.family: Theme.iconFont; font.pixelSize: 17 }
        }
    }
    // The points, in writing
    ListView {
        anchors { left: side.left; right: side.right; top: side.bottom; topMargin: 14; bottom: parent.bottom }
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: root.points.slice().sort((a, b) => a.i - b.i || a.x - b.x)
        delegate: MouseArea {
            id: point
            required property var modelData
            width: side.width
            height: 26
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: { root.midX = modelData.x; root.midY = modelData.y; root.redraw(); }
            Rectangle { anchors.fill: parent; radius: 8; color: point.containsMouse ? Theme.surfaceHi : "transparent" }
            Rectangle { x: 10; anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: 4; color: root.ink(point.modelData.i) }
            Text { x: 28; width: 110; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter; text: I18n.t(point.modelData.kind); color: Theme.fgDim; font.family: Theme.font; font.pixelSize: Theme.fontSize - 1 }
            Text { anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; text: root.short(point.modelData.x, root.unitX) + " ;  " + root.short(point.modelData.y, root.unitY); color: Theme.fg; font.family: Theme.font; font.pixelSize: Theme.fontSize - 1 }
        }
    }

    // ---- The plane
    Rectangle {
        anchors { left: side.right; leftMargin: 14; right: parent.right; top: parent.top; bottom: parent.bottom }
        radius: Theme.radius
        color: Theme.surface
        border.width: 1
        border.color: Theme.border

        Canvas {
            id: plane
            anchors.fill: parent
            anchors.margins: 1
            renderStrategy: Canvas.Cooperative
            onWidthChanged: root.redraw()
            onHeightChanged: root.redraw()

            // 1, 2 or 5 times a power of ten, about 90 pixels apart
            function step(unit: real): real {
                const raw = unit * 90, p = Math.pow(10, Math.floor(Math.log10(raw))), m = raw / p;
                return (m < 1.5 ? 1 : m < 3.5 ? 2 : m < 7.5 ? 5 : 10) * p;
            }
            onPaint: {
                const c = getContext("2d"), w = width, h = height;
                c.reset();
                if (w < 10 || h < 10) return;
                c.font = "11px \"" + Theme.font + "\"";
                const sx = step(root.unitX), sy = step(root.unitY);
                const zeroX = root.atX(0), zeroY = root.atY(0);
                const line = (x0, y0, x1, y1, col) => { c.strokeStyle = col; c.beginPath(); c.moveTo(x0, y0); c.lineTo(x1, y1); c.stroke(); };
                c.lineWidth = 1;
                for (let i = Math.ceil(root.toX(0) / sx); i * sx <= root.toX(w); i++) {
                    const p = Math.round(root.atX(i * sx)) + 0.5;
                    line(p, 0, p, h, i === 0 ? Theme.fgDim : Theme.border);
                    if (i !== 0) { c.fillStyle = Theme.fgDim; c.textAlign = "center"; c.fillText(Engine.format(i * sx, 8), p, Math.max(14, Math.min(h - 6, zeroY + 15))); }
                }
                for (let i = Math.ceil(root.toY(h) / sy); i * sy <= root.toY(0); i++) {
                    const p = Math.round(root.atY(i * sy)) + 0.5;
                    line(0, p, w, p, i === 0 ? Theme.fgDim : Theme.border);
                    if (i !== 0) {
                        const right = zeroX < 40;
                        c.fillStyle = Theme.fgDim; c.textAlign = right ? "left" : "right";
                        c.fillText(Engine.format(i * sy, 8), right ? Math.max(6, zeroX + 6) : Math.min(w - 6, zeroX - 6), p + 4);
                    }
                }
                c.lineWidth = 2;
                c.lineJoin = "round";
                for (const m of root.shown) {
                    c.strokeStyle = root.ink(m.i);
                    c.beginPath();
                    let down = false, px = 0, py = 0, x0 = 0, y0 = 0;
                    for (let p = 0; p <= w; p += 1) {
                        const x = root.toX(p), y = m.f(x);
                        if (!isFinite(y)) { down = false; continue; }
                        const q = Math.max(-2 * h, Math.min(3 * h, root.atY(y)));
                        if (down && Math.abs(q - py) > 12 && Engine.cut(m.f, x0, y0, x, y)) down = false;
                        if (down) c.lineTo(p, q); else c.moveTo(p, q);
                        down = true; px = p; py = q; x0 = x; y0 = y;
                    }
                    c.stroke();
                }
                for (const p of root.points) {
                    c.beginPath();
                    c.arc(root.atX(p.x), root.atY(p.y), 4, 0, 2 * Math.PI);
                    c.fillStyle = "#14141c";
                    c.fill();
                    c.strokeStyle = root.ink(p.i);
                    c.stroke();
                }
            }
        }

        // Reading a curve: the nearest one under the pointer, and its marked points first
        readonly property var read: {
            if (!mouse.containsMouse || mouse.pressed || root.shown.length === 0) return null;
            const mx = mouse.mouseX, my = mouse.mouseY;
            let best = null, far = 14;
            for (const p of root.points) {
                const d = Math.hypot(root.atX(p.x) - mx, root.atY(p.y) - my);
                if (d < far) { far = d; best = { x: p.x, y: p.y, i: p.i, kind: p.kind }; }
            }
            if (best) return best;
            far = 40;
            for (const m of root.shown) {
                const x = root.toX(mx), y = m.f(x), d = Math.abs(root.atY(y) - my);
                if (d < far) { far = d; best = { x: x, y: y, i: m.i, kind: "" }; }
            }
            return best;
        }
        id: sheet
        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.CrossCursor
            property real lx: 0
            property real ly: 0
            onPressed: m => { lx = m.x; ly = m.y; forceActiveFocus(); }
            onPositionChanged: m => {
                if (!pressed) return;
                root.midX -= (m.x - lx) * root.unitX;
                root.midY += (m.y - ly) * root.unitY;
                lx = m.x; ly = m.y;
                root.redraw();
            }
            onDoubleClicked: root.home()
            onWheel: w => { if (w.angleDelta.y !== 0) root.zoom(Math.pow(0.8, w.angleDelta.y / 120), w.x, w.y); }
        }
        PinchHandler {
            target: null
            property real last: 1
            onActiveChanged: last = 1
            onActiveScaleChanged: { if (active && activeScale > 0) { root.zoom(last / activeScale, centroid.position.x, centroid.position.y); last = activeScale; } }
        }
        Rectangle {
            visible: sheet.read !== null
            x: root.atX(sheet.read?.x ?? 0) - 5
            y: root.atY(sheet.read?.y ?? 0) - 5
            width: 10; height: 10; radius: 5
            color: root.ink(sheet.read?.i ?? 0)
        }
        Rectangle {
            visible: sheet.read !== null
            x: Math.max(6, Math.min(parent.width - width - 6, root.atX(sheet.read?.x ?? 0) + 12))
            y: Math.max(6, Math.min(parent.height - height - 6, root.atY(sheet.read?.y ?? 0) - height - 10))
            width: told.implicitWidth + 20
            height: told.implicitHeight + 10
            radius: 9
            color: "#e61a1a24"
            border.width: 1
            border.color: Theme.border
            Text {
                id: told
                anchors.centerIn: parent
                text: sheet.read ? (sheet.read.kind ? I18n.t(sheet.read.kind) + "\n" : "") + "x = " + root.short(sheet.read.x, root.unitX) + "\ny = " + root.short(sheet.read.y, root.unitY) : ""
                color: Theme.fg
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 1
            }
        }
        Column {
            anchors { right: parent.right; bottom: parent.bottom; margins: 10 }
            spacing: 6
            Repeater {
                model: [{ i: "󰐕", k: 0.7 }, { i: "󰍴", k: 1 / 0.7 }, { i: "󰋜", k: 0 }]
                delegate: MouseArea {
                    id: tool
                    required property var modelData
                    width: 34; height: 34
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: modelData.k > 0 ? root.zoom(modelData.k, plane.width / 2, plane.height / 2) : root.home()
                    Rectangle { anchors.fill: parent; radius: 17; color: tool.containsMouse ? Theme.accentSoft : Theme.surfaceHi }
                    Text { anchors.centerIn: parent; text: tool.modelData.i; color: Theme.fg; font.family: Theme.iconFont; font.pixelSize: 16 }
                }
            }
        }
    }
}
