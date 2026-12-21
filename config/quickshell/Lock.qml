import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Pam

// Écran de verrouillage (protocole ext-session-lock) avec authentification PAM.
Scope {
    id: root

    property string password: ""
    property string status: ""
    readonly property bool busy: pam.active

    function tryUnlock(): void {
        if (password === "" || pam.active) return;
        status = "";
        pam.start();
    }

    PamContext {
        id: pam
        configDirectory: Quickshell.shellPath("pam")
        config: "password.conf"

        onResponseRequiredChanged: {
            if (responseRequired) respond(root.password);
        }

        onCompleted: result => {
            if (result === PamResult.Success) {
                ShellState.locked = false;
                root.status = "";
            } else {
                root.status = I18n.t("Mot de passe incorrect");
            }
            root.password = "";
        }

        onError: () => {
            root.status = I18n.t("Erreur d'authentification");
            root.password = "";
        }
    }

    WlSessionLock {
        locked: ShellState.locked

        WlSessionLockSurface {
            id: surface
            color: Theme.bg

            Image {
                id: bgImage
                anchors.fill: parent
                source: WallpaperState.path !== "" ? "file://" + WallpaperState.path : ""
                fillMode: Image.PreserveAspectCrop
                visible: false
                asynchronous: true
            }

            MultiEffect {
                anchors.fill: parent
                source: bgImage
                blurEnabled: true
                blur: 1.0
                blurMax: 64
                brightness: -0.25
            }

            SystemClock {
                id: clock
                precision: SystemClock.Seconds
            }

            Column {
                anchors.centerIn: parent
                spacing: 14

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Qt.formatDateTime(clock.date, Settings.data.clock24h ? "HH:mm" : I18n.t("h:mm AP"))
                    color: Theme.fg
                    font.family: Theme.font
                    font.pixelSize: 96
                    font.bold: true
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: clock.date.toLocaleString(Qt.locale(I18n.locale), "dddd d MMMM")
                    color: Theme.fg
                    font.family: Theme.font
                    font.pixelSize: 20
                }

                Item { width: 1; height: 30 }

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 320
                    height: 48
                    radius: 24
                    color: Qt.rgba(0.08, 0.08, 0.12, 0.8)
                    border.width: 2
                    border.color: root.status !== "" ? Theme.bad : (field.activeFocus ? Theme.accent : Theme.border)

                    TextInput {
                        id: field
                        anchors.fill: parent
                        anchors.leftMargin: 20
                        anchors.rightMargin: 20
                        verticalAlignment: TextInput.AlignVCenter
                        horizontalAlignment: TextInput.AlignHCenter
                        echoMode: TextInput.Password
                        passwordCharacter: "●"
                        color: Theme.fg
                        font.family: Theme.font
                        font.pixelSize: 18
                        focus: true
                        enabled: !root.busy
                        text: root.password
                        onTextChanged: root.password = text
                        onAccepted: root.tryUnlock()
                        Component.onCompleted: forceActiveFocus()

                        Text {
                            anchors.centerIn: parent
                            visible: field.text === ""
                            text: root.busy ? I18n.t("Vérification…") : I18n.t("Mot de passe")
                            color: Theme.fgDim
                            font: field.font
                        }
                    }
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.status
                    color: Theme.bad
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize
                }

                // Mode tablette : clavier tactile qui écrit directement dans le champ
                Glass {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: Tablet.active && Settings.data.oskAuto
                    strong: true
                    width: Math.min(surface.width - 40, 900)
                    height: lockKb.implicitHeight + 24

                    Keyboard {
                        id: lockKb
                        anchors.fill: parent
                        anchors.margins: 12
                        showFunctionRow: false
                        showHide: false
                        onTextKey: text => {
                            if (!root.busy) field.insert(field.cursorPosition, text);
                        }
                        onSpecialKey: keysym => {
                            if (keysym === "BackSpace" && field.cursorPosition > 0)
                                field.remove(field.cursorPosition - 1, field.cursorPosition);
                            else if (keysym === "Return")
                                root.tryUnlock();
                        }
                    }
                }
            }
        }
    }
}
