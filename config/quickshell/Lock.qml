import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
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

    // ---- The face and the finger, next to the password (Settings → Face & fingerprint)
    readonly property bool locked: ShellState.locked
    property double lockedAt: 0
    property double lookedAt: 0
    property int strangers: 0            // someone else's face was seen: after a few times, only the password is left
    readonly property bool looking: eyes.running
    property string faceStatus: ""

    // Still locked after a reload of the interface
    Component.onCompleted: if (locked) { lockedAt = lookedAt = Date.now(); fingerAgain.restart(); }
    Connections {
        target: Biometrics
        function onFingerReadyChanged() { if (Biometrics.fingerReady) fingerAgain.restart(); }
    }

    onLockedChanged: {
        eyes.running = false;
        if (finger.active) finger.abort();
        strangers = 0;
        faceStatus = "";
        fingerErrors = 0;
        lockedAt = lookedAt = Date.now();
        if (locked && Biometrics.fingerReady) finger.start();
        if (!locked) password = "";
    }

    // Someone is there: a key, the pointer, a finger on the screen, or the PC waking up. Not right after locking, the
    // owner is still in front of the camera.
    function someone(): void {
        const now = Date.now();
        if (!locked || !Biometrics.faceReady || eyes.running || strangers >= 5) return;
        if (now - lockedAt < 3000 || now - lookedAt < 1500) return;
        faceStatus = "";
        eyes.running = true;
    }
    Process {
        id: eyes
        command: [Biometrics.bin + "qs-face", "verify", "5"]
        onExited: code => {
            root.lookedAt = Date.now();
            if (!root.locked) return;
            if (code === 0) { ShellState.locked = false; return; }
            if (code !== 1) return;
            root.strangers++;
            root.faceStatus = I18n.t(root.strangers >= 5 ? "ERR_FACE_BLOCKED" : "ERR_FACE_UNKNOWN");
        }
    }
    // The clock jumps when the PC was asleep
    Timer {
        property double last: 0
        interval: 1000
        repeat: true
        running: root.locked && Biometrics.faceReady
        onRunningChanged: last = Date.now()
        onTriggered: {
            const now = Date.now();
            if (now - last > 5000) awake.restart();
            last = now;
        }
    }
    Timer { id: awake; interval: 800; onTriggered: root.someone() }

    property int fingerErrors: 0
    PamContext {
        id: finger
        configDirectory: Quickshell.shellPath("pam")
        config: "fingerprint.conf"
        onCompleted: result => {
            if (!root.locked) return;
            if (result === PamResult.Success) { ShellState.locked = false; return; }
            // Three wrong fingers count for one here; nobody touching the reader does not count
            if (result === PamResult.MaxTries || result === PamResult.Failed) root.fingerErrors++;
            if (root.fingerErrors < 2) fingerAgain.restart();
        }
        onError: if (root.locked) root.fingerErrors++
    }
    Timer { id: fingerAgain; interval: 1000; onTriggered: if (root.locked && Biometrics.fingerReady && !finger.active) finger.start() }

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
                root.status = I18n.t("ERR_PWD_WRONG");
            }
            root.password = "";
        }

        onError: () => {
            root.status = I18n.t("ERR_AUTH");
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

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                onPositionChanged: root.someone()
                onPressed: root.someone()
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
                    text: Qt.formatDateTime(clock.date, Settings.data.clock24h ? "HH:mm" : I18n.t("TIME_FORMAT_AP"))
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
                        Keys.onPressed: event => { root.someone(); event.accepted = false; }
                        Component.onCompleted: forceActiveFocus()

                        Text {
                            anchors.centerIn: parent
                            visible: field.text === ""
                            text: root.busy ? I18n.t("CHECKING") : I18n.t("PWD")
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

                // A password typed with another layout is a wrong one
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: Layouts.several
                    text: "󰌌  " + Layouts.nameOf(Layouts.current)
                    color: Theme.fgDim
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Layouts.next() }
                }

                // What can open the screen besides the password; it keeps its place while the face is looked for
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: Biometrics.faceReady || Biometrics.fingerReady
                    spacing: 10
                    Text {
                        visible: Biometrics.faceReady
                        anchors.verticalCenter: parent.verticalCenter
                        text: "󰄀"
                        color: root.looking ? Theme.accent : Theme.fgDim
                        font.family: Theme.iconFont
                        font.pixelSize: 20
                        SequentialAnimation on opacity {
                            running: root.looking
                            loops: Animation.Infinite
                            alwaysRunToEnd: true
                            NumberAnimation { to: 0.35; duration: 500 }
                            NumberAnimation { to: 1; duration: 500 }
                        }
                    }
                    Text {
                        visible: Biometrics.fingerReady && root.fingerErrors < 2
                        anchors.verticalCenter: parent.verticalCenter
                        text: "󰈷"
                        color: Theme.fgDim
                        font.family: Theme.iconFont
                        font.pixelSize: 20
                    }
                    Text {
                        visible: text !== ""
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.looking ? I18n.t("FACE_LOOKING") : root.faceStatus
                        color: root.looking ? Theme.fgDim : Theme.warn
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize
                    }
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
