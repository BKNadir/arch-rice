import QtQuick
import Quickshell
import "KeyboardGuess.js" as Guess

// Recognises a keyboard: "press the key marked Z", a few times (Réglages → Clavier). The place of the key is read, not
// what it types: the keyboard may still have the wrong layout.
FocusScope {
    id: root
    width: parent ? parent.width : 700
    height: visible ? col.implicitHeight + 24 : 0
    visible: active

    property bool active: false
    property bool other: false              // another alphabet than the latin one
    property var all: []
    property var pool: []
    property var asked: []
    property string sign: ""
    property var found: []
    property string error: ""

    function begin(otherAlphabet: bool): void {
        active = true;
        other = otherAlphabet;
        error = "";
        found = [];
        asked = [];
        sign = "";
        if (all.length === 0) reader.run([Quickshell.env("HOME") + "/.local/bin/qs-keymap", "all"]);
        else { pool = Guess.start(all, other); ask(); }
        catcher.forceActiveFocus();
    }
    function ask(): void {
        sign = Guess.question(pool, asked);
        if (sign === "") found = Guess.result(pool, Qt.locale().name.split("_")[1]?.toLowerCase() ?? "").slice(0, 6);
    }
    function pressed(code: int): void {
        if (sign === "") return;
        const next = Guess.answer(pool, sign, code);
        if (next.length === 0) { error = I18n.t("KBD_NO_MATCH"); return; }
        error = "";
        asked = asked.concat([sign]);
        pool = next;
        ask();
    }
    function end(): void { active = false; }
    Cmd {
        id: reader
        onDone: out => {
            try { root.all = JSON.parse(out); } catch (e) { root.end(); return; }
            if (root.active) root.begin(root.other);
        }
    }

    Item {
        id: catcher
        focus: true
        Keys.onPressed: event => {
            event.accepted = true;
            if (event.isAutoRepeat) return;
            if (event.key === Qt.Key_Escape) root.end();
            else if ([Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_AltGr, Qt.Key_Meta, Qt.Key_CapsLock].indexOf(event.key) < 0)
                root.pressed(event.nativeScanCode);
        }
    }

    Rectangle {
        anchors.fill: parent
        anchors.margins: 6
        radius: Theme.radius
        color: Theme.accentSoft
        border.width: 1
        border.color: Theme.accentLine
        MouseArea { anchors.fill: parent; onClicked: catcher.forceActiveFocus() }
    }

    Column {
        id: col
        anchors.horizontalCenter: parent.horizontalCenter
        y: 12
        width: parent.width - 60
        spacing: 12
        topPadding: 8
        bottomPadding: 8

        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: root.found.length > 0 ? I18n.t("KBD_IS_IT") : I18n.t("KBD_PRESS_KEY")
            color: Theme.fg
            font.family: Theme.font
            font.pixelSize: Theme.fontSize + 1
            font.weight: Font.DemiBold
        }
        Rectangle {
            visible: root.found.length === 0
            anchors.horizontalCenter: parent.horizontalCenter
            width: 76; height: 76; radius: 14
            color: Theme.surfaceHi
            border.width: 2
            border.color: Theme.accent
            Text {
                anchors.centerIn: parent
                text: root.sign === "" ? "…" : root.sign === "ß" ? root.sign : root.sign.toUpperCase()
                color: Theme.fg
                font.family: Theme.font
                font.pixelSize: 34
                font.weight: Font.Bold
            }
            // Pops at each new key
            scale: 1
            SequentialAnimation {
                id: pop
                NumberAnimation { target: pop.parent; property: "scale"; to: 0.8; duration: 70 }
                NumberAnimation { target: pop.parent; property: "scale"; to: 1; duration: 260; easing.type: Easing.OutBack }
                property Item parent: null
            }
            Component.onCompleted: pop.parent = this
            Connections { target: root; function onSignChanged(): void { if (root.sign !== "") pop.restart(); } }
        }
        Text {
            visible: root.error !== ""
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: root.error
            color: Theme.warn
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 1
        }
        Flow {
            id: choices
            visible: root.found.length > 0
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(parent.width, 520)
            spacing: 8
            Repeater {
                model: root.found
                CcButton {
                    required property var modelData
                    readonly property bool there: Layouts.has(modelData.layout, modelData.variant)
                    icon: there ? "󰄬" : "󰐕"
                    text: modelData.label
                    onClicked: { Layouts.add(modelData.layout, modelData.variant); root.end(); }
                }
            }
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 8
            CcButton { visible: root.sign !== ""; text: I18n.t("KBD_NO_SUCH_KEY"); onClicked: { root.pressed(0); catcher.forceActiveFocus(); } }
            CcButton { visible: root.sign !== "" && !root.other && root.asked.length === 0; text: I18n.t("KBD_OTHER_ALPHABET"); onClicked: root.begin(true) }
            CcButton { visible: root.asked.length > 0; text: I18n.t("KBD_START_AGAIN"); onClicked: root.begin(false) }
            CcButton { text: I18n.t("CANCEL"); onClicked: root.end() }
        }
    }
}
