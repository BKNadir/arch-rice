import QtQuick

// Champ texte en verre. `accepted(text)` sur Entrée. Ouvre le clavier tactile en mode tablette.
Rectangle {
    id: root
    property alias text: input.text
    property string placeholder: ""
    property bool password: false
    property alias input: input
    signal accepted(string text)

    implicitWidth: 260
    implicitHeight: Theme.touch ? 44 : 36
    radius: height / 2
    color: Theme.surface
    border.width: 1
    border.color: input.activeFocus ? Theme.accent : Theme.border
    Behavior on border.color { ColorAnimation { duration: Theme.fast } }

    TextInput {
        id: input
        anchors.fill: parent
        anchors.leftMargin: 16
        anchors.rightMargin: 16
        verticalAlignment: TextInput.AlignVCenter
        color: Theme.fg
        selectionColor: Theme.accentSoft
        font.family: Theme.font
        font.pixelSize: Theme.fontSize
        echoMode: root.password ? TextInput.Password : TextInput.Normal
        clip: true
        onAccepted: root.accepted(text)
        onActiveFocusChanged: if (activeFocus && Tablet.active && Settings.data.oskAuto) ShellState.oskOpen = true
    }
    Text {
        anchors.fill: input
        verticalAlignment: Text.AlignVCenter
        visible: input.text === "" && input.preeditText === ""
        text: root.placeholder
        color: Theme.fgDim
        font: input.font
        elide: Text.ElideRight
    }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        cursorShape: Qt.IBeamCursor
    }
}
