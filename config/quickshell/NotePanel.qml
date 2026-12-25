import QtQuick
import Quickshell

// Behind the bell of the bar: the notifications of the session, by application.
Column {
    id: root
    spacing: 8
    readonly property var keys: Notes.keysOf(Notes.all)
    Component.onDestruction: Notes.readAll()

    PanelHeader {
        icon: "󰂚"
        title: I18n.t("NOTIFS")
        controlPage: "notifications"
    }
    PanelRow {
        icon: ShellState.dnd ? "󰂛" : "󰂚"
        title: I18n.t("DND")
        active: ShellState.dnd
        onClicked: ShellState.dnd = !ShellState.dnd
    }
    Column {
        visible: root.keys.length === 0
        width: parent.width
        spacing: 6
        topPadding: 24
        bottomPadding: 28
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: "󰂜"; color: Theme.fgDim; font.family: Theme.iconFont; font.pixelSize: 30 }
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: I18n.t("NOTIF_NONE"); color: Theme.fgDim; font.family: Theme.font; font.pixelSize: Theme.fontSize }
    }
    Repeater {
        model: ScriptModel { values: root.keys }
        NoteStack {
            required property string modelData
            flat: true
            side: 1
            width: root.width
            height: implicitHeight
            notes: Notes.all.filter(x => x.key === modelData)
        }
    }
    CcButton {
        visible: root.keys.length > 0
        anchors.horizontalCenter: parent.horizontalCenter
        icon: "󰎟"
        text: I18n.t("CLEAR_ALL")
        onClicked: Notes.close(Notes.all)
    }
}
