import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Polkit

// Agent d'authentification polkit (remplace polkit-gnome / hyprpolkitagent).
Scope {
    id: root

    PolkitAgent { id: agent }

    readonly property var flow: agent.flow

    Connections {
        target: root.flow
        ignoreUnknownSignals: true
        function onAuthenticationFailed() { input.text = ""; }
    }

    PanelWindow {
        visible: agent.isActive
        screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0]
        anchors { top: true; bottom: true; left: true; right: true }
        color: Qt.rgba(0, 0, 0, 0.5)
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
        WlrLayershell.namespace: "qs-polkit"

        onVisibleChanged: if (visible) { input.text = ""; input.forceActiveFocus(); }

        Popout {
            open: agent.isActive
            anchors.centerIn: parent
            width: 440
            height: box.implicitHeight + 40
            originY: height / 2

            Column {
                id: box
                anchors.centerIn: parent
                width: parent.width - 40
                spacing: 12

                Row {
                    spacing: 10
                    Text { text: "󰒃"; color: Theme.accent; font.family: Theme.iconFont; font.pixelSize: Theme.fontSize + 4; font.bold: true }
                    Text { text: I18n.t("Authentification requise"); color: Theme.accent; font.family: Theme.font; font.pixelSize: Theme.fontSize + 4; font.bold: true }
                }

                Text {
                    width: parent.width
                    text: root.flow?.message ?? ""
                    wrapMode: Text.Wrap
                    color: Theme.fg
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize
                }

                Text {
                    width: parent.width
                    visible: text !== ""
                    text: root.flow?.supplementaryMessage ?? ""
                    wrapMode: Text.Wrap
                    color: root.flow?.supplementaryIsError ? Theme.bad : Theme.fgDim
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize - 1
                }

                Rectangle {
                    width: parent.width
                    height: 40
                    radius: Theme.radius
                    color: Theme.surface
                    border.width: 1
                    border.color: input.activeFocus ? Theme.accent : Theme.border

                    TextInput {
                        id: input
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        verticalAlignment: TextInput.AlignVCenter
                        echoMode: root.flow?.responseVisible ? TextInput.Normal : TextInput.Password
                        enabled: root.flow?.isResponseRequired ?? false
                        color: Theme.fg
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize + 1
                        onAccepted: if (root.flow && text !== "") root.flow.submit(text)
                        Keys.onEscapePressed: root.flow?.cancelAuthenticationRequest()

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: input.text === ""
                            text: root.flow?.inputPrompt || I18n.t("Mot de passe")
                            color: Theme.fgDim
                            font: input.font
                        }
                    }
                }

                Row {
                    anchors.right: parent.right
                    spacing: 8

                    Repeater {
                        model: [
                            { label: I18n.t("Annuler"), primary: false },
                            { label: I18n.t("Valider"), primary: true }
                        ]

                        delegate: MouseArea {
                            id: b
                            required property var modelData
                            width: 100
                            height: 34
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (!root.flow) return;
                                if (modelData.primary) {
                                    if (input.text !== "") root.flow.submit(input.text);
                                } else {
                                    root.flow.cancelAuthenticationRequest();
                                }
                            }

                            Rectangle {
                                anchors.fill: parent
                                radius: Theme.radius
                                color: b.modelData.primary ? Theme.accent : (b.containsMouse ? Theme.surfaceHi : Theme.surface)
                                opacity: b.containsMouse ? 0.9 : 1
                            }
                            Text {
                                anchors.centerIn: parent
                                text: b.modelData.label
                                color: b.modelData.primary ? Theme.bg : Theme.fg
                                font.family: Theme.font
                                font.pixelSize: Theme.fontSize
                            }
                        }
                    }
                }
            }
        }
    }
}
