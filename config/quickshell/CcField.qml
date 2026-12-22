import QtQuick

// Champ texte en verre. `accepted(text)` sur Entrée. Ouvre le clavier tactile en mode tablette.
// `revealable: true` ajoute un œil : survoler affiche le mot de passe, cliquer le laisse visible.
Rectangle {
    id: root
    property alias text: input.text
    property string placeholder: ""
    property bool password: false
    property bool revealable: false
    property bool pinnedReveal: false   // clicked eye: keep the password visible
    property alias input: input
    readonly property bool revealed: root.password && root.revealable
        && (root.pinnedReveal || eyeArea.containsMouse)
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
        anchors.rightMargin: root.revealable ? 40 : 16
        verticalAlignment: TextInput.AlignVCenter
        color: Theme.fg
        selectionColor: Theme.accentSoft
        font.family: Theme.font
        font.pixelSize: Theme.fontSize
        echoMode: root.password && !root.revealed ? TextInput.Password : TextInput.Normal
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
    MouseArea {
        id: eyeArea
        visible: root.password && root.revealable
        anchors.right: parent.right
        anchors.rightMargin: 4
        anchors.verticalCenter: parent.verticalCenter
        width: 32
        height: parent.height
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            root.pinnedReveal = !root.pinnedReveal;
            input.forceActiveFocus();
        }

        Rectangle {
            anchors.centerIn: parent
            width: 26
            height: 26
            radius: 13
            color: eyeArea.containsMouse ? Theme.surfaceHi : "transparent"
            Behavior on color { ColorAnimation { duration: Theme.fast } }
        }
        Text {
            anchors.centerIn: parent
            text: (root.pinnedReveal || eyeArea.containsMouse) ? "󰈉" : "󰈈"
            color: (root.pinnedReveal || eyeArea.containsMouse) ? Theme.fg : Theme.fgDim
            font.family: Theme.iconFont
            font.pixelSize: 16
        }
    }
}
