import QtQuick
import Quickshell
import Quickshell.Io
import "CalcEngine.js" as Engine

// Calculator: expressions as they are written, functions and variables of one's own, and curves.
//   qs ipc call calculator toggle | open | close
FloatingWindow {
    id: win

    property bool open: false
    title: I18n.t("CALCULATOR")
    implicitWidth: 1000
    implicitHeight: 720
    minimumSize: Qt.size(640, 520)
    color: "transparent"
    visible: open || card.opacity > 0.01
    onClosed: open = false
    onOpenChanged: if (open) focusTimer.restart()
    Timer { id: focusTimer; interval: 60; onTriggered: win.focusInput() }
    function focusInput(): void { if (win.page === "calc") entry.forceActiveFocus(); else card.forceActiveFocus(); }

    IpcHandler {
        target: "calculator"
        function toggle(): void { win.open = !win.open; }
        function open(): void { if (win.open) { win.open = false; again.restart(); } else win.open = true; }      // from another desktop too
        function close(): void { win.open = false; }
    }
    Timer { id: again; interval: Theme.med + 100; onTriggered: win.open = true }

    // ---- What is kept from one time to the next
    property string page: "calc"
    onPageChanged: focusInput()
    property bool deg: false
    property var history: []            // [{ e, r }], the last one at the end
    property var vars: ({ ans: 0 })
    property var defs: ({})             // functions of one's own, as written: { f: "f(x) = ..." }
    property var curves: [{ t: "sin(x)", on: true }]
    property var funcs: ({})
    readonly property var env: ({ vars: vars, funcs: funcs, deg: deg })

    function define(all: var): void {
        const made = {};
        // One may use another written after it: as many rounds as needed
        let left = Object.keys(all), before = -1;
        while (left.length > 0 && left.length !== before) {
            before = left.length;
            left = left.filter(k => {
                try { made[k] = Engine.compile(all[k], { vars: vars, funcs: made, deg: deg }); return false; } catch (e) { return true; }
            });
        }
        funcs = made;
        defs = all;
    }
    onDegChanged: define(defs)

    readonly property string file: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/simple-arch/calculator.json"
    FileView {
        id: store
        path: win.file
        printErrors: false
        onLoaded: {
            try {
                const c = JSON.parse(text());
                win.deg = c.deg ?? false;
                win.history = c.history ?? [];
                win.vars = Object.assign({ ans: 0 }, c.vars);
                win.define(c.defs ?? {});
                win.curves = c.curves ?? win.curves;
            } catch (e) {}
            win.ready = true;
        }
        onLoadFailed: win.ready = true
    }
    property bool ready: false
    function keep(): void { if (ready) saving.restart(); }
    Timer {
        id: saving
        interval: 600
        onTriggered: store.setText(JSON.stringify({ deg: win.deg, history: win.history.slice(-200), vars: win.vars, defs: win.defs, curves: win.curves }, null, 2) + "\n")
    }

    // ---- Calculating
    readonly property var preview: {
        if (entry.text.trim() === "") return { text: "" };
        try {
            const r = Engine.compile(entry.text, env);
            if (r.params) return { text: r.name + "(" + r.params.join(", ") + ")", ok: true };
            const v = r.name ? r.value : r.value(vars.x ?? NaN);
            return isNaN(v) ? { text: "", bad: /(^|[^a-z])x([^a-z]|$)/i.test(entry.text) ? "" : I18n.t("CALC_UNDEFINED") } : { text: Engine.format(v), value: v, ok: true };
        } catch (e) { return { text: "", bad: e.end ? "" : I18n.t("CALC_INVALID") }; }
    }
    property string complaint: ""
    function enter(): void {
        const t = entry.text.trim();
        if (t === "") return;
        let result = "";
        try {
            const r = Engine.compile(t, env);
            if (r.params) {
                define(Object.assign({}, defs, { [r.name]: t }));
                result = r.name + "(" + r.params.join(", ") + ")";
            } else {
                const v = r.name ? r.value : r.value(NaN);
                if (isNaN(v)) { complaint = I18n.t("CALC_UNDEFINED"); return; }
                vars = Object.assign({}, vars, r.name ? { ans: v, [r.name]: v } : { ans: v });
                result = Engine.format(v);
            }
        } catch (e) { complaint = I18n.t("CALC_INVALID"); return; }
        history = history.concat([{ e: t, r: result }]).slice(-200);
        entry.text = "";
        back = -1;
        keep();
    }
    property int back: -1               // how far back in the history the arrows went
    function recall(step: int): void {
        const n = Math.max(-1, Math.min(history.length - 1, back + step));
        if (n === back) return;
        back = n;
        entry.text = n < 0 ? "" : history[history.length - 1 - n].e;
    }
    // An operator typed first goes on from the last result
    function type(t: string): void {
        if (entry.text === "" && /^[+*\/^%!²×÷]/.test(t)) t = "ans" + t;
        entry.remove(entry.selectionStart, entry.selectionEnd);
        entry.insert(entry.cursorPosition, t);
        entry.forceActiveFocus();
    }
    function press(k: var): void {
        if (k.act === "enter") enter();
        else if (k.act === "clear") { entry.text = ""; back = -1; entry.forceActiveFocus(); }
        else if (k.act === "erase") {
            if (entry.selectedText !== "") entry.remove(entry.selectionStart, entry.selectionEnd);
            else if (entry.cursorPosition > 0) entry.remove(entry.cursorPosition - 1, entry.cursorPosition);
            entry.forceActiveFocus();
        } else type(k.put ?? k.t);
    }
    readonly property var keys: [
        { t: "sin", put: "sin(" }, { t: "cos", put: "cos(" }, { t: "tan", put: "tan(" }, { t: "π" }, { t: "e" },
        { t: "7", n: 1 }, { t: "8", n: 1 }, { t: "9", n: 1 }, { t: "÷", put: "/", o: 1 }, { t: "󰁮", act: "erase", o: 1, icon: true },
        { t: "sin⁻¹", put: "asin(" }, { t: "cos⁻¹", put: "acos(" }, { t: "tan⁻¹", put: "atan(" }, { t: "ln", put: "ln(" }, { t: "log", put: "log(" },
        { t: "4", n: 1 }, { t: "5", n: 1 }, { t: "6", n: 1 }, { t: "×", put: "*", o: 1 }, { t: "C", act: "clear", o: 1 },
        { t: "x²", put: "^2" }, { t: "xʸ", put: "^" }, { t: "√", put: "sqrt(" }, { t: "n!", put: "!" }, { t: "|x|", put: "abs(" },
        { t: "1", n: 1 }, { t: "2", n: 1 }, { t: "3", n: 1 }, { t: "−", put: "-", o: 1 }, { t: "%", o: 1 },
        { t: "(" }, { t: ")" }, { t: "," , put: ", " }, { t: "x" }, { t: "ans" },
        { t: "0", n: 1 }, { t: ".", n: 1 }, { t: "EXP", put: "e", n: 1 }, { t: "+", o: 1 }, { t: "=", act: "enter", main: true }
    ]

    // ---- Window
    component Tab: MouseArea {
        id: tab
        property string icon: ""
        property string label: ""
        property bool current: false
        width: tabRow.width + 28
        height: 34
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        Rectangle { anchors.fill: parent; radius: 17; color: tab.current ? Theme.accentSoft : tab.containsMouse ? Theme.surfaceHi : "transparent" }
        Row {
            id: tabRow
            anchors.centerIn: parent
            spacing: 8
            Text { visible: tab.icon !== ""; anchors.verticalCenter: parent.verticalCenter; text: tab.icon; color: tab.current ? Theme.accent : Theme.fgDim; font.family: Theme.iconFont; font.pixelSize: 16 }
            Text { anchors.verticalCenter: parent.verticalCenter; text: tab.label; color: tab.current ? Theme.accent : Theme.fg; font.family: Theme.font; font.pixelSize: Theme.fontSize; font.weight: Font.DemiBold }
        }
    }

    Glass {
        id: card
        anchors.fill: parent
        radius: Theme.radiusLg
        strong: true
        focus: true
        opacity: win.open ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.med } }
        Keys.onEscapePressed: win.open = false

        Row {
            id: head
            x: 16
            y: 12
            spacing: 6
            Tab { icon: "󰃬"; label: I18n.t("CALCULATOR"); current: win.page === "calc"; onClicked: win.page = "calc" }
            Tab { icon: "󰄪"; label: I18n.t("CALC_GRAPH"); current: win.page === "graph"; onClicked: win.page = "graph" }
        }
        Row {
            anchors.right: parent.right
            anchors.rightMargin: 14
            y: 12
            spacing: 6
            Tab {
                visible: win.page === "calc" && win.history.length > 0
                icon: "󰩺"
                onClicked: { win.history = []; win.vars = { ans: 0 }; win.define({}); win.keep(); win.focusInput(); }
            }
            Tab { label: "DEG"; current: win.deg; onClicked: { win.deg = true; win.keep(); } }
            Tab { label: "RAD"; current: !win.deg; onClicked: { win.deg = false; win.keep(); } }
            Tab { icon: "󰅖"; onClicked: win.open = false }
        }

        // ---- Calculator
        Item {
            anchors.fill: parent
            anchors.topMargin: 58
            anchors.margins: 16
            visible: win.page === "calc"

            ListView {
                id: past
                anchors { left: parent.left; right: parent.right; top: parent.top; bottom: display.top; bottomMargin: 10 }
                clip: true
                model: win.history
                spacing: 2
                boundsBehavior: Flickable.StopAtBounds
                onCountChanged: Qt.callLater(() => past.positionViewAtEnd())
                onHeightChanged: past.positionViewAtEnd()
                delegate: Item {
                    id: line
                    required property var modelData
                    width: past.width
                    height: 30
                    component Piece: MouseArea {
                        id: piece
                        property alias text: words.text
                        property color ink: Theme.fgDim
                        width: Math.min(words.implicitWidth, line.width * 0.48) + 16
                        height: 28
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        Rectangle { anchors.fill: parent; radius: 8; color: piece.containsMouse ? Theme.surfaceHi : "transparent" }
                        Text { id: words; x: 8; width: parent.width - 16; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; color: piece.ink; font.family: Theme.font; font.pixelSize: Theme.fontSize + 1 }
                    }
                    Piece { text: line.modelData.e; onClicked: { entry.text = line.modelData.e; entry.forceActiveFocus(); } }
                    Piece { anchors.right: parent.right; text: line.modelData.r; ink: Theme.fg; onClicked: win.type(line.modelData.r) }
                }
            }
            Text {
                anchors.centerIn: past
                width: Math.min(past.width - 40, 620)
                visible: win.history.length === 0
                text: I18n.t("CALC_HINT") + "\n\nf(x) = x^2 + 1     a = 5     200 + 10%     0xFF\nderiv(x^2, 3)     integral(sin(x), 0, pi)     solve(x^2 - 2, 0, 5)     sum(1/x, 1, 10)"
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                lineHeight: 1.4
                color: Theme.fgDim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize
            }
            Rectangle {
                id: display
                anchors { left: parent.left; right: parent.right; bottom: pad.top; bottomMargin: 12 }
                height: 92
                radius: Theme.radius
                color: Theme.surface
                border.width: 1
                border.color: entry.activeFocus ? Theme.accentLine : Theme.border
                TextInput {
                    id: entry
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14; topMargin: 10 }
                    height: 36
                    clip: true
                    color: Theme.fg
                    selectionColor: Theme.accentSoft
                    selectedTextColor: Theme.fg
                    font.family: Theme.font
                    font.pixelSize: 26
                    inputMethodHints: Qt.ImhNoPredictiveText
                    onTextChanged: win.complaint = ""
                    onTextEdited: if (/^[+*\/^%!]$/.test(text)) text = "ans" + text
                    Keys.onReturnPressed: win.enter()
                    Keys.onEnterPressed: win.enter()
                    Keys.onUpPressed: win.recall(1)
                    Keys.onDownPressed: win.recall(-1)
                    Keys.onEscapePressed: if (text !== "") text = ""; else win.open = false
                    Keys.onPressed: e => { if (e.text === "=" && text !== "" && !/^\s*[a-z]\w*\s*(\([\w\s,;]*\))?\s*$/i.test(text)) { win.enter(); e.accepted = true; } }
                }
                Text {
                    anchors { left: parent.left; leftMargin: 14; bottom: parent.bottom; bottomMargin: 12 }
                    text: win.preview.value !== undefined ? Engine.bases(win.preview.value) : win.complaint || win.preview.bad || ""
                    color: win.preview.value !== undefined ? Theme.fgDim : Theme.warn
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize
                }
                MouseArea {
                    id: answer
                    anchors { right: parent.right; rightMargin: 8; bottom: parent.bottom; bottomMargin: 6 }
                    visible: win.preview.text !== ""
                    width: answerText.implicitWidth + 16
                    height: 32
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { Quickshell.clipboardText = win.preview.text; copied.restart(); }
                    Timer { id: copied; interval: 1200 }
                    Rectangle { anchors.fill: parent; radius: 8; color: answer.containsMouse ? Theme.surfaceHi : "transparent" }
                    Text { id: answerText; anchors.centerIn: parent; text: (copied.running ? "󰄬 " : "= ") + win.preview.text; color: Theme.accent; font.family: copied.running ? Theme.iconFont : Theme.font; font.pixelSize: 20 }
                }
            }

            Grid {
                id: pad
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                columns: 10
                spacing: 6
                readonly property real cell: (width - 9 * spacing) / 10
                Repeater {
                    model: win.keys
                    delegate: MouseArea {
                        id: key
                        required property var modelData
                        width: pad.cell
                        height: Math.max(44, Math.min(62, win.height * 0.075))
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: win.press(modelData)
                        onPressAndHold: if (modelData.act === "erase") { entry.text = ""; }
                        scale: pressed ? 0.94 : 1
                        Behavior on scale { NumberAnimation { duration: Theme.fast } }
                        Rectangle {
                            anchors.fill: parent
                            radius: Math.min(height / 2, Theme.radius)
                            color: key.modelData.main ? Theme.accent : key.containsMouse ? Theme.surfaceHi : key.modelData.n ? Qt.rgba(1, 1, 1, 0.09) : key.modelData.o ? Theme.accentSoft : Theme.surface
                            opacity: key.modelData.main && key.containsMouse ? 0.85 : 1
                        }
                        Text {
                            anchors.centerIn: parent
                            text: key.modelData.t
                            color: key.modelData.main ? Theme.accentInk : key.modelData.o ? Theme.accent : Theme.fg
                            font.family: key.modelData.icon ? Theme.iconFont : Theme.font
                            font.pixelSize: key.modelData.n || key.modelData.o || key.modelData.main ? 19 : 15
                        }
                    }
                }
            }
        }

        // ---- Curves
        CalcGraph {
            anchors.fill: parent
            anchors.topMargin: 58
            anchors.margins: 16
            visible: win.page === "graph"
            env: win.env
            curves: win.curves
            onChanged: list => { win.curves = list; win.keep(); }
            onLeave: win.open = false
        }
    }
}
