import QtQuick

// Mini terminal intégré au centre de contrôle (fenêtre Réglages).
// Affiche la sortie en direct de Terminal.run() et permet de répondre aux invites
// (confirmation, mot de passe sudo, passwd…). Le processus continue si la fenêtre est fermée.
Item {
    id: root

    function focusInput(): void {
        input.input.forceActiveFocus();
    }

    visible: Terminal.open || opacity > 0.01
    enabled: Terminal.open
    opacity: Terminal.open ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Terminal.open ? Theme.med : Theme.fast; easing.type: Easing.OutCubic } }
    transform: Translate {
        y: Terminal.open ? 0 : root.height + 20
        Behavior on y { SpringAnimation { spring: 4 * Theme.sk; damping: Math.min(1, 0.34 * Theme.dk); epsilon: 0.5 } }
    }

    Rectangle {
        anchors.fill: parent
        radius: Theme.radius
        color: Theme.oled ? "#000000" : Qt.rgba(0.045, 0.045, 0.075, 0.97)
        border.width: 1
        border.color: Theme.borderHi
    }

    // ---- En-tête : titre, état, actions ------------------------------------
    Item {
        id: header
        anchors.top: parent.top
        anchors.topMargin: 8
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 14
        anchors.rightMargin: 10
        height: 36

        Text {
            id: headerIcon
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: "󰆍"
            color: Theme.accent
            font.family: Theme.iconFont
            font.pixelSize: 18
        }
        Column {
            anchors.left: headerIcon.right
            anchors.leftMargin: 10
            anchors.right: actions.left
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 1
            Text {
                width: parent.width
                elide: Text.ElideRight
                text: Terminal.title !== "" ? Terminal.title : I18n.t("Terminal intégré")
                color: Theme.fg
                font.family: Theme.font
                font.pixelSize: Theme.fontSize
                font.weight: Font.DemiBold
            }
            Text {
                width: parent.width
                elide: Text.ElideRight
                text: "$ " + Terminal.command
                color: Theme.fgDim
                font.family: Theme.iconFont
                font.pixelSize: Theme.fontSize - 3
            }
        }

        Row {
            id: actions
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: Terminal.running || Terminal.finished
                    text: Terminal.running ? "󰑓" : (Terminal.exitCode === 0 ? "󰄬" : "󰅖")
                    color: Terminal.running ? Theme.accent : (Terminal.exitCode === 0 ? Theme.good : Theme.bad)
                    font.family: Theme.iconFont
                    font.pixelSize: 15
                    RotationAnimation on rotation {
                        running: Terminal.running
                        loops: Animation.Infinite
                        from: 0
                        to: 360
                        duration: 900
                    }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: Terminal.running || Terminal.finished
                    text: Terminal.running ? I18n.t("En cours…")
                        : Terminal.exitCode === 0 ? I18n.t("Terminé")
                        : I18n.t("Code de sortie : %1", [Terminal.exitCode])
                    color: Terminal.running ? Theme.fgDim : (Terminal.exitCode === 0 ? Theme.good : Theme.bad)
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize - 2
                }
            }
            CcButton {
                visible: Terminal.running
                danger: true
                icon: "󰓛"
                text: I18n.t("Arrêter")
                onClicked: Terminal.stop()
            }
            CcButton {
                enabled: !Terminal.running && Terminal.text !== ""
                text: I18n.t("Effacer")
                onClicked: Terminal.clear()
            }
            CcButton {
                enabled: !Terminal.running
                text: I18n.t("Fermer")
                onClicked: Terminal.close()
            }
        }
    }

    // ---- Sortie -------------------------------------------------------------
    Flickable {
        id: flick
        anchors.top: header.bottom
        anchors.topMargin: 6
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: inputRow.top
        anchors.leftMargin: 14
        anchors.rightMargin: 14
        anchors.bottomMargin: 8
        contentWidth: width
        contentHeight: outputText.paintedHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Text {
            id: outputText
            width: flick.width
            text: Terminal.text
            visible: Terminal.text !== ""
            textFormat: Text.PlainText
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            color: Theme.fg
            font.family: Theme.iconFont
            font.pixelSize: Math.max(10, Theme.fontSize - 2)
            lineHeight: 1.15
        }
        Text {
            anchors.top: parent.top
            visible: Terminal.text === ""
            text: Terminal.running ? I18n.t("En cours…") : ""
            color: Theme.fgDim
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 1
        }
    }

    Timer {
        id: follow
        interval: 30
        onTriggered: flick.contentY = Math.max(0, flick.contentHeight - flick.height)
    }
    Connections {
        target: Terminal
        function onTextChanged() { follow.restart(); }
    }

    // ---- Saisie (invite interactive) ----------------------------------------
    Item {
        id: inputRow
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: 14
        anchors.rightMargin: 14
        anchors.bottomMargin: 10
        height: Terminal.running ? 36 : 0
        clip: true

        CcField {
            id: input
            anchors.fill: parent
            placeholder: I18n.t("Saisir une réponse puis Entrée…")
            onAccepted: text => {
                Terminal.send(text);
                input.text = "";
                input.input.forceActiveFocus();
            }
        }
    }

    Timer {
        id: focusTimer
        interval: 80
        onTriggered: if (Terminal.open && Terminal.running) input.input.forceActiveFocus()
    }
    Connections {
        target: Terminal
        function onOpenChanged() { if (Terminal.open && Terminal.running) focusTimer.restart(); }
    }
    Connections {
        target: Terminal
        function onRunningChanged() { if (Terminal.open && Terminal.running) focusTimer.restart(); }
    }
}
