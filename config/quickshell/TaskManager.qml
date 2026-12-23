import QtQuick
import QtQuick.Controls.Basic
import Quickshell
import Quickshell.Io

// Task manager: state of the machine on the left, the user's programs on the right, with a way to quit them.
// The session's own processes and the system's are not listed. Figures come from ~/.local/bin/qs-tasks.
//   Ctrl + Shift + Escape   |   qs ipc call tasks toggle | open | close
FloatingWindow {
    id: win

    property bool open: false
    title: I18n.t("TASK_MANAGER")
    implicitWidth: 1180
    implicitHeight: 820
    minimumSize: Qt.size(820, 480)
    color: "transparent"
    visible: open || card.opacity > 0.01
    onClosed: open = false
    onOpenChanged: if (open) { past = ({}); focusTimer.restart(); }
    Timer { id: focusTimer; interval: 60; onTriggered: card.forceActiveFocus() }

    IpcHandler {
        target: "tasks"
        function toggle(): void { if (win.open) where.running = true; else win.open = true; }
        function open(): void { win.open = true; }
        function close(): void { win.open = false; }
    }

    // Open already: closed when it can be seen, brought here when it was left on another desktop.
    Process {
        id: where
        command: ["sh", "-c", 'w=$(hyprctl clients -j | jq -r --arg t "$1" --argjson m "$(hyprctl monitors -j)" '
            + '\'[.[] | select(.class == "org.quickshell" and .title == $t)][0] | if . == null then "gone" '
            + 'elif .workspace.id as $w | any($m[]; .activeWorkspace.id == $w) then "seen" else .address end\'); '
            + 'case $w in 0x*) here=$(hyprctl activeworkspace -j | jq -r .id); '
            + 'hyprctl eval "hl.dispatch(hl.dsp.window.move({ window = \\"address:$w\\", workspace = \\"$here\\", follow = false })) '
            + 'hl.dispatch(hl.dsp.focus({ window = \\"address:$w\\" }))" >/dev/null;; esac; echo "$w"', "sh", win.title]
        stdout: StdioCollector {
            onStreamFinished: {
                const found = text.trim();
                if (found === "seen") win.open = false;
                else if (found === "gone") { win.open = false; again.restart(); }
                else focusTimer.restart();
            }
        }
    }
    Timer { id: again; interval: Theme.med + 100; onTriggered: win.open = true }

    readonly property string helper: Quickshell.env("HOME") + "/.local/bin/qs-tasks"
    property var now: ({})
    property var past: ({})            // last minute and a half, by card
    readonly property int kept: 60

    Process {
        running: win.open
        command: [win.helper, "watch", "1.5"]
        stdout: SplitParser {
            onRead: text => {
                try { win.now = JSON.parse(text); } catch (e) { return; }
                const all = {};
                for (const c of win.cards) all[c.id] = [...(win.past[c.id] ?? []), c.values].slice(-win.kept);
                win.past = all;
            }
        }
    }

    // ---- The machine ----------------------------------------------------------
    function speed(b: real): string { return b >= 1 ? FileInfo.humanSize(b) + "/s" : "0"; }
    function clock(mhz: real): string { return mhz >= 1000 ? (mhz / 1000).toFixed(1) + " GHz" : mhz > 0 ? Math.round(mhz) + " MHz" : ""; }
    function join(...parts): string { return parts.filter(p => p).join("  ·  "); }
    readonly property var cards: {
        const n = now, out = [];
        if (!n.cpu) return out;
        const warm = t => t > 0 ? Math.round(t) + " °C" : "";
        const add = (id, icon, label, d, more) => out.push(Object.assign({ id: id, icon: icon, label: label, model: d.model, specs: d.specs.map(size) }, more));
        const nth = (list, i) => list.length > 1 ? " " + (i + 1) : "";
        add("cpu", "󰻠", I18n.t("CPU"), n.cpu, { value: Math.round(n.cpu.busy) + " %", line: join(clock(n.cpu.mhz), warm(n.cpu.temp)), values: [n.cpu.busy], max: 100 });
        const full = 100 * n.mem.used / n.mem.total;
        add("mem", "󰍛", I18n.t("MEMORY"), n.mem, { value: Math.round(full) + " %", brief: n.mem.specs.map(size).join(" · "), values: [full], max: 100,
            line: join(FileInfo.humanSize(n.mem.used) + " / " + FileInfo.humanSize(n.mem.total), n.mem.swapUsed > 0 ? "swap " + FileInfo.humanSize(n.mem.swapUsed) : "") });
        n.disks.forEach((d, i) => add("disk " + d.id, d.specs.includes("USB") ? "󱇰" : "󰋊", I18n.t("DISK") + nth(n.disks, i), d, { value: Math.round(d.busy) + " %", values: [d.busy], max: 100,
            line: I18n.t("DISK_READ") + " " + speed(d.read) + "  ·  " + I18n.t("DISK_WRITE") + " " + speed(d.write),
            more: d.total > 0 ? I18n.t("DISK_USED") + " : " + FileInfo.humanSize(d.used) + " / " + FileInfo.humanSize(d.total) : "" }));
        n.gpus.forEach((g, i) => add("gpu" + i, "󰢮", I18n.t("GPU") + nth(n.gpus, i), g, { value: Math.round(g.busy) + " %", values: [g.busy], max: 100,
            line: g.asleep ? "󰤄" : join(clock(g.mhz), warm(g.temp), g.total > 0 ? FileInfo.humanSize(g.used) + " / " + FileInfo.humanSize(g.total) : "") }));
        n.nets.forEach((w, i) => {
            add("net " + w.id, w.kind === "wifi" ? "󰖩" : "󰈀", I18n.t(w.kind === "wifi" ? "WIFI" : "ETHERNET") + nth(n.nets.filter(o => o.kind === w.kind), n.nets.filter(o => o.kind === w.kind).indexOf(w)), w,
                { value: w.on ? w.name : I18n.t("OFFLINE"), dim: true, line: w.on ? "↓ " + speed(w.down) + "  ·  ↑ " + speed(w.up) : "", values: [w.down, w.up], max: 0 });
            out[out.length - 1].specs.push(...w.link, ...(w.kind !== "wifi" && w.on && w.speed > 0 ? [w.speed >= 1000 ? w.speed / 1000 + " Gbit/s" : w.speed + " Mbit/s"] : []));
        });
        return out;
    }
    // Disks are sold by the thousand, memory is counted by 1024.
    function size(d: var): string {
        if (d.bytes === undefined) return d;
        let n = d.bytes, i = 0;
        const by = d.disk ? 1000 : 1024;
        while (n >= by * (d.disk ? 0.9995 : 1) && i < 4) { n /= by; i++; }
        return (d.label ? d.label + " " : "") + (n >= 10 || Math.abs(n - Math.round(n)) < 0.05 ? Math.round(n) : n.toFixed(1)) + " " + I18n.t(["UNIT_B", "UNIT_KB", "UNIT_MB", "UNIT_GB", "UNIT_TB"][i]);
    }
    property string detail: ""         // card looked at, instead of the programs
    readonly property var shownCard: cardOf[detail] ?? null
    readonly property var cardOf: cards.reduce((all, c) => { all[c.id] = c; return all; }, {})

    // ---- The programs ---------------------------------------------------------
    property string query: ""
    property string sortKey: "cpu"
    property bool sortUp: false
    property var unfolded: ({})
    property string picked: ""         // id of a row
    function named(app: var): string {
        const entry = app.class ? DesktopEntries.heuristicLookup(app.class) : DesktopEntries.heuristicLookup(app.name);
        return entry?.name || app.name.charAt(0).toUpperCase() + app.name.slice(1);
    }
    function iconOf(app: var): string {
        const entry = DesktopEntries.heuristicLookup(app.class || app.name);
        return Quickshell.iconPath(entry?.icon || app.name, "application-x-executable");
    }
    readonly property var rows: {
        const q = query.trim().toLowerCase(), sign = sortUp ? 1 : -1, out = {}, ids = [];
        const order = (a, b) => (sortKey === "name" ? sign * a.name.localeCompare(b.name) : sign * (a[sortKey] - b[sortKey])) || b.mem - a.mem;
        const apps = (now.apps ?? []).map(a => Object.assign({}, a, { name: named(a), icon: iconOf(a) }))
            .filter(a => !q || (a.name + " " + a.title + " " + a.procs.map(p => p.name).join(" ")).toLowerCase().includes(q));
        for (const shown of [true, false]) {
            const some = apps.filter(a => (a.windows > 0) === shown).sort(order);
            if (some.length === 0) continue;
            const head = shown ? "h:apps" : "h:back";
            out[head] = { kind: "head", name: I18n.t(shown ? "APPS" : "BACKGROUND_APPS") + " (" + some.length + ")" };
            ids.push(head);
            for (const a of some) {
                const id = "a:" + a.id;
                out[id] = Object.assign(a, { kind: "app", pids: a.procs.map(p => p.id) });
                ids.push(id);
                if (unfolded[id]) for (const p of a.procs.slice().sort(order)) {
                    out["p:" + p.id] = Object.assign({}, p, { kind: "proc", pids: [p.id] });
                    ids.push("p:" + p.id);
                }
            }
        }
        return { ids: ids, of: out };
    }
    onRowsChanged: if (picked && !rows.of[picked]) picked = ""
    readonly property var pickedRow: rows.of[picked] ?? null
    function stop(force: bool): void {
        if (pickedRow) Quickshell.execDetached([helper, force ? "force" : "quit"].concat(pickedRow.pids));
    }
    function fold(id: string): void {
        const all = Object.assign({}, unfolded);
        all[id] = !all[id];
        unfolded = all;
    }
    function step(by: int): void {
        const ids = rows.ids.filter(i => !i.startsWith("h:"));
        if (ids.length === 0) return;
        picked = ids[Math.max(0, Math.min(ids.length - 1, picked ? ids.indexOf(picked) + by : 0))];
        list.positionViewAtIndex(rows.ids.indexOf(picked), ListView.Contain);
    }

    component Label: Text {
        color: Theme.fg
        font.family: Theme.font
        font.pixelSize: Theme.fontSize
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
    }

    component Graph: Canvas {
        property var points: []
        property real most: 0          // 0: speeds, that have no maximum
        onPointsChanged: requestPaint()
        onWidthChanged: requestPaint()
        onPaint: {
            const g = getContext("2d");
            g.reset();
            if (points.length < 2) return;
            // The highest seen, and at least 100 KB/s
            const max = most || Math.max(102400, ...points.map(p => Math.max(...p)));
            const x = i => width - (points.length - 1 - i) * width / (win.kept - 1), y = v => height - 2 - Math.min(1, v / max) * (height - 5);
            [Theme.accent, Theme.accent2].slice(0, points[points.length - 1].length).forEach((color, s) => {
                g.beginPath();
                points.forEach((p, i) => i ? g.lineTo(x(i), y(p[s])) : g.moveTo(x(i), y(p[s])));
                g.strokeStyle = color;
                g.lineWidth = 1.6;
                g.stroke();
                g.lineTo(width, height);
                g.lineTo(x(0), height);
                g.closePath();
                g.fillStyle = Qt.rgba(color.r, color.g, color.b, 0.14);
                g.fill();
            });
        }
    }

    Glass {
        id: card
        strong: true
        framed: true
        anchors.fill: parent
        focus: true
        LayoutMirroring.enabled: I18n.rtl
        LayoutMirroring.childrenInherit: true
        opacity: win.open ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.med; easing.type: Easing.OutCubic } }
        Keys.onPressed: event => {
            event.accepted = true;
            if (event.key === Qt.Key_Escape) { if (win.shownCard) win.detail = ""; else win.open = false; }
            else if (event.key === Qt.Key_Down) win.step(1);
            else if (event.key === Qt.Key_Up) win.step(-1);
            else if (event.key === Qt.Key_Delete) win.stop((event.modifiers & Qt.ShiftModifier) !== 0);
            else if ((event.key === Qt.Key_Right || event.key === Qt.Key_Left) && win.pickedRow?.kind === "app") {
                if (!!win.unfolded[win.picked] !== (event.key === Qt.Key_Right)) win.fold(win.picked);
            } else if (event.key === Qt.Key_F && (event.modifiers & Qt.ControlModifier)) search.input.forceActiveFocus();
            else event.accepted = false;
        }

        // ---- Header
        Item {
            id: header
            anchors { top: parent.top; left: parent.left; right: parent.right; leftMargin: 18; rightMargin: 14; topMargin: 6 }
            height: 50
            Rectangle {
                id: badge
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: 30; height: 30; radius: 15
                color: Theme.accentSoft
                Text { anchors.centerIn: parent; text: "󰓅"; color: Theme.accent; font.family: Theme.iconFont; font.pixelSize: 16 }
            }
            Label {
                anchors { left: badge.right; leftMargin: 10; right: search.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                text: win.title
                font.pixelSize: Theme.fontSize + 3
                font.weight: Font.DemiBold
            }
            CcField {
                id: search
                anchors { right: closeBtn.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                width: 240
                placeholder: I18n.t("SEARCH_PLACEHOLDER")
                input.onTextChanged: win.query = input.text
                Keys.onEscapePressed: { text = ""; card.forceActiveFocus(); }
                onAccepted: card.forceActiveFocus()
            }
            MouseArea {
                id: closeBtn
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                width: 34; height: 34
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: win.open = false
                Rectangle { anchors.fill: parent; radius: 17; color: closeBtn.containsMouse ? Theme.surfaceHi : "transparent" }
                Text { anchors.centerIn: parent; text: "󰅖"; color: Theme.fg; font.family: Theme.iconFont; font.pixelSize: 17 }
            }
        }

        // ---- State of the machine
        Flickable {
            id: state
            anchors { top: header.bottom; topMargin: 6; left: parent.left; leftMargin: 16; bottom: parent.bottom; bottomMargin: 16 }
            width: 300
            contentHeight: cardsCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: cardsCol
                width: parent.width
                spacing: 8
                // As tall as the window allows, for the graphs
                readonly property real each: Math.max(104, Math.min(150, (state.height + 8) / Math.max(1, win.cards.length) - 8))
                Repeater {
                    model: ScriptModel { values: win.cards.map(c => c.id) }
                    delegate: Rectangle {
                        id: tile
                        required property string modelData
                        readonly property var c: win.cardOf[modelData] ?? ({ values: [] })
                        width: cardsCol.width
                        height: cardsCol.each
                        radius: Theme.radius
                        color: Theme.surface
                        border.width: 1
                        border.color: win.detail === modelData ? Theme.accentLine : over.containsMouse ? Theme.borderHi : Theme.border
                        clip: true

                        Graph {
                            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 1 }
                            height: parent.height - 74
                            points: win.past[tile.modelData] ?? []
                            most: tile.c.max ?? 0
                        }
                        Text {
                            id: tileIcon
                            anchors { left: parent.left; leftMargin: 12; top: parent.top; topMargin: 9 }
                            text: tile.c.icon ?? ""
                            color: Theme.accent
                            font.family: Theme.iconFont
                            font.pixelSize: 17
                        }
                        Label {
                            anchors { left: tileIcon.right; leftMargin: 8; right: tileValue.left; rightMargin: 8; verticalCenter: tileIcon.verticalCenter }
                            text: tile.c.label ?? ""
                            font.weight: Font.DemiBold
                        }
                        Label {
                            id: tileValue
                            anchors { right: parent.right; rightMargin: 12; verticalCenter: tileIcon.verticalCenter }
                            width: Math.min(implicitWidth, 130)
                            text: tile.c.value ?? ""
                            color: tile.c.dim ? Theme.fgDim : Theme.fg
                            font.weight: tile.c.dim ? Font.Normal : Font.DemiBold
                        }
                        Label {
                            id: tileModel
                            anchors { left: parent.left; right: parent.right; margins: 12; top: tileIcon.bottom; topMargin: 3 }
                            text: tile.c.brief || tile.c.model || (tile.c.specs ?? []).join(" · ")
                            color: Theme.fgDim
                            font.pixelSize: Theme.fontSize - 2
                        }
                        Label {
                            anchors { left: parent.left; right: parent.right; margins: 12; top: tileModel.bottom; topMargin: 1 }
                            text: tile.c.line ?? ""
                            font.family: text === "󰤄" ? Theme.iconFont : Theme.font
                            font.pixelSize: Theme.fontSize - 2
                        }
                        MouseArea {
                            id: over
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: { win.detail = win.detail === tile.modelData ? "" : tile.modelData; card.forceActiveFocus(); }
                        }
                    }
                }
            }
        }

        // ---- Programs
        Item {
            id: about
            visible: win.shownCard !== null
            anchors.fill: table
            readonly property var c: win.shownCard ?? ({ specs: [] })
            Text {
                id: aboutIcon
                text: about.c.icon ?? ""
                color: Theme.accent
                font.family: Theme.iconFont
                font.pixelSize: 30
            }
            Label {
                id: aboutName
                anchors { left: aboutIcon.right; leftMargin: 12; right: aboutValue.left; rightMargin: 12; verticalCenter: aboutIcon.verticalCenter }
                text: about.c.model || about.c.label || ""
                font.pixelSize: Theme.fontSize + 6
                font.weight: Font.DemiBold
            }
            Label {
                id: aboutValue
                anchors { right: aboutClose.left; rightMargin: 12; verticalCenter: aboutIcon.verticalCenter }
                text: about.c.value ?? ""
                color: about.c.dim ? Theme.fgDim : Theme.fg
                font.pixelSize: Theme.fontSize + 6
            }
            MouseArea {
                id: aboutClose
                anchors { right: parent.right; verticalCenter: aboutIcon.verticalCenter }
                width: 30; height: 30
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: win.detail = ""
                Rectangle { anchors.fill: parent; radius: 15; color: aboutClose.containsMouse ? Theme.surfaceHi : "transparent" }
                Text { anchors.centerIn: parent; text: "󰅖"; color: Theme.fgDim; font.family: Theme.iconFont; font.pixelSize: 15 }
            }
            Flow {
                id: chips
                anchors { left: parent.left; right: parent.right; top: aboutIcon.bottom; topMargin: 14 }
                spacing: 8
                Repeater {
                    model: ScriptModel { values: about.c.specs }
                    Rectangle {
                        required property string modelData
                        width: chip.implicitWidth + 24
                        height: 32
                        radius: 16
                        color: Theme.surfaceHi
                        Label { id: chip; anchors.centerIn: parent; text: parent.modelData; font.weight: Font.DemiBold }
                    }
                }
            }
            Rectangle {
                anchors { left: parent.left; right: parent.right; top: chips.bottom; topMargin: 16; bottom: aboutLine.top; bottomMargin: 12 }
                radius: Theme.radius
                color: Theme.surface
                border.width: 1
                border.color: Theme.border
                Graph { anchors { fill: parent; margins: 1 } points: win.past[win.detail] ?? []; most: about.c.max ?? 0 }
            }
            Label {
                id: aboutLine
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                text: win.join(about.c.line, about.c.more)
            }
        }
        Item {
            id: table
            visible: win.shownCard === null
            anchors { top: state.top; left: state.right; leftMargin: 14; right: parent.right; rightMargin: 16; bottom: parent.bottom; bottomMargin: 16 }
            readonly property var columns: [
                { key: "cpu", label: I18n.t("CPU"), w: 92 }, { key: "mem", label: I18n.t("MEMORY"), w: 92 },
                { key: "io", label: I18n.t("DISK"), w: 92 }, { key: "gpu", label: "GPU", w: 64 }
            ]
            readonly property real numbers: 340
            function cell(row: var, key: string): string {
                const v = row[key] ?? 0;
                return key === "mem" ? FileInfo.humanSize(v) : key === "io" ? (v < 1 ? "—" : win.speed(v)) : v < 0.05 ? "—" : v.toFixed(1) + " %";
            }

            component Head: MouseArea {
                id: hd
                property string key: ""
                property string label: ""
                property bool toEnd: true
                height: 28
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (win.sortKey === key) win.sortUp = !win.sortUp;
                    else { win.sortKey = key; win.sortUp = key === "name"; }
                }
                Label {
                    anchors { fill: parent; leftMargin: 4; rightMargin: 4 }
                    horizontalAlignment: hd.toEnd ? Text.AlignRight : Text.AlignLeft
                    text: hd.label + (win.sortKey === hd.key ? (win.sortUp ? " ↑" : " ↓") : "")
                    color: win.sortKey === hd.key ? Theme.accent : hd.containsMouse ? Theme.fg : Theme.fgDim
                    font.pixelSize: Theme.fontSize - 2
                    font.weight: Font.DemiBold
                }
            }
            Head {
                anchors { left: parent.left; leftMargin: 40; right: heads.left }
                key: "name"; label: I18n.t("NAME"); toEnd: false
            }
            Row {
                id: heads
                anchors { right: parent.right; rightMargin: 10 }
                Repeater {
                    model: table.columns
                    Head { required property var modelData; key: modelData.key; label: modelData.label; width: modelData.w }
                }
            }

            ListView {
                id: list
                anchors { top: heads.bottom; topMargin: 2; left: parent.left; right: parent.right; bottom: actions.top; bottomMargin: 10 }
                clip: true
                spacing: 1
                boundsBehavior: Flickable.StopAtBounds
                model: ScriptModel { values: win.rows.ids }
                ScrollBar.vertical: ScrollBar { policy: list.contentHeight > list.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
                delegate: MouseArea {
                    id: line
                    required property string modelData
                    readonly property var row: win.rows.of[modelData] ?? ({})
                    readonly property bool head: row.kind === "head"
                    readonly property bool folds: row.kind === "app" && (row.procs?.length ?? 0) > 1
                    width: list.width
                    height: head ? 32 : row.kind === "proc" ? 28 : 38
                    hoverEnabled: !head
                    onPressed: mouse => {
                        card.forceActiveFocus();
                        if (head) return;
                        win.picked = modelData;
                        const x = I18n.rtl ? width - mouse.x : mouse.x;
                        if (folds && x < 26) win.fold(modelData);
                    }
                    onDoubleClicked: if (folds) win.fold(modelData)
                    Rectangle {
                        anchors.fill: parent
                        visible: !line.head
                        radius: 8
                        color: win.picked === line.modelData ? Theme.accentSoft : line.containsMouse ? Theme.surfaceHi : "transparent"
                        border.width: win.picked === line.modelData ? 1 : 0
                        border.color: Theme.accentLine
                    }
                    Text {
                        anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                        visible: line.folds
                        text: win.unfolded[line.modelData] ? "󰅀" : I18n.rtl ? "󰅁" : "󰅂"
                        color: Theme.fgDim
                        font.family: Theme.iconFont
                        font.pixelSize: 14
                    }
                    Image {
                        id: pic
                        anchors { left: parent.left; leftMargin: 28; verticalCenter: parent.verticalCenter }
                        visible: line.row.kind === "app"
                        width: 22; height: 22
                        sourceSize: Qt.size(44, 44)
                        source: line.row.icon ?? ""
                    }
                    Label {
                        anchors { left: parent.left; leftMargin: line.head ? 6 : 60; right: figures.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                        text: (line.row.name ?? "") + (line.folds ? "  (" + (line.row.procs?.length ?? 0) + ")" : "")
                              + (line.row.title && line.row.title !== line.row.name ? "  —  " + line.row.title : "")
                              + (line.row.kind === "proc" ? "  ·  " + line.row.id.split(":")[0] : "")
                        color: line.head || line.row.kind === "proc" ? Theme.fgDim : Theme.fg
                        font.pixelSize: line.head || line.row.kind === "proc" ? Theme.fontSize - 1 : Theme.fontSize
                        font.weight: line.head ? Font.DemiBold : Font.Normal
                    }
                    Row {
                        id: figures
                        anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        visible: !line.head
                        Repeater {
                            model: table.columns
                            Label {
                                required property var modelData
                                width: modelData.w
                                rightPadding: 4
                                horizontalAlignment: Text.AlignRight
                                text: line.head ? "" : table.cell(line.row, modelData.key)
                                color: text === "—" ? Theme.fgDim : Theme.fg
                                font.pixelSize: Theme.fontSize - 1
                            }
                        }
                    }
                }
            }

            Item {
                id: actions
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: quit.implicitHeight
                Label {
                    anchors { left: parent.left; leftMargin: 6; right: force.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                    text: win.pickedRow?.name ?? ""
                    color: Theme.fgDim
                }
                CcButton {
                    id: force
                    anchors { right: quit.left; rightMargin: 8 }
                    text: I18n.t("TASK_FORCE")
                    danger: enabled
                    enabled: win.pickedRow !== null
                    onClicked: win.stop(true)
                }
                CcButton {
                    id: quit
                    anchors.right: parent.right
                    text: I18n.t("TASK_QUIT")
                    primary: enabled
                    enabled: win.pickedRow !== null
                    onClicked: win.stop(false)
                }
            }
        }
    }
}
