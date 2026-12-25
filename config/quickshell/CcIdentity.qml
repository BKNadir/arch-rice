import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Services.Pam

// Control center: the face and the fingers that open this PC. Each part only shows when the PC has what it takes.
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)
    readonly property var s: Settings.data
    readonly property var b: Biometrics
    readonly property bool faceInstalled: b.face.library && b.face.models

    // Whoever sits at an open session must not be able to add their own face
    property bool asking: false
    property bool refused: false
    function checkPassword(): void {
        if (password.text === "" || pam.active) return;
        refused = false;
        pam.start();
    }
    PamContext {
        id: pam
        configDirectory: Quickshell.shellPath("pam")
        config: "password.conf"
        onResponseRequiredChanged: if (responseRequired) respond(password.text)
        onCompleted: result => {
            password.text = "";
            root.refused = result !== PamResult.Success;
            if (root.refused) return;
            root.asking = false;
            root.b.learnFace();
        }
    }

    Component.onCompleted: { b.outcome = ""; b.refresh(); }
    Component.onDestruction: b.stop()
    Connections {
        target: Terminal
        function onFinishedChanged(): void { if (Terminal.finished) root.b.refresh(); }
    }

    readonly property var steps: ({ front: "FACE_STEP_FRONT", left: "FACE_STEP_LEFT", right: "FACE_STEP_RIGHT", up: "FACE_STEP_UP", down: "FACE_STEP_DOWN" })
    readonly property var hints: ({ nobody: "FACE_HINT_NOBODY", several: "FACE_HINT_SEVERAL", far: "FACE_HINT_FAR", light: "FACE_HINT_LIGHT", other: "FACE_HINT_OTHER" })

    component Outcome: Text {
        visible: root.b.outcome !== "" && root.b.learning === ""
        width: root.w
        leftPadding: 4
        wrapMode: Text.WordWrap
        text: root.b.outcome === "done" ? "󰄬  " + I18n.t("DONE") : I18n.t(root.b.outcome === "busy" ? "ERR_CAMERA_BUSY" : "ERR_ENROLL")
        color: root.b.outcome === "done" ? Theme.good : Theme.bad
        font.family: Theme.font
        font.pixelSize: Theme.fontSize
    }

    // =================================================================
    //  The face
    // =================================================================
    CcCard {
        visible: root.b.hasCamera
        width: root.w
        title: I18n.t("FACE")
        hint: I18n.t("FACE_SAFETY_HINT")

        CcRow {
            visible: !root.faceInstalled
            icon: "󰇚"
            label: I18n.t("FACE_UNLOCK")
            hint: I18n.t("FACE_INSTALL_HINT")
            separator: false
            CcButton {
                primary: true
                text: I18n.t("INSTALL")
                enabled: !Terminal.running
                onClicked: Terminal.run(I18n.t("FACE_UNLOCK"), "sudo pacman -S --needed python-opencv && \"$HOME/.local/bin/qs-face\" models")
            }
        }
        CcRow {
            visible: root.faceInstalled
            icon: "󰄀"
            label: I18n.t("FACE_UNLOCK")
            hint: I18n.t("FACE_UNLOCK_HINT")
            Toggle {
                enabled: root.b.face.faces.length > 0
                opacity: enabled ? 1 : 0.4
                checked: enabled && root.s.faceUnlock
                onToggled: root.s.faceUnlock = !root.s.faceUnlock
            }
        }
        Repeater {
            model: root.faceInstalled ? root.b.face.faces : []
            delegate: CcRow {
                id: known
                required property var modelData
                icon: "󰱻"
                label: I18n.t("FACE_X", [modelData.id])
                value: new Date(modelData.time * 1000).toLocaleDateString(Qt.locale(I18n.locale), Locale.ShortFormat)
                CcButton {
                    icon: "󰆴"
                    text: I18n.t("DELETE")
                    onClicked: ShellState.askConfirm(I18n.t("DELETE") + " · " + known.label, "", I18n.t("DELETE"), () => root.b.removeFace(known.modelData.id))
                }
            }
        }
        CcRow {
            visible: root.faceInstalled && root.b.learning !== "face" && !root.asking
            icon: "󰐕"
            label: I18n.t("FACE_ADD")
            hint: root.b.face.faces.length > 0 ? I18n.t("FACE_ADD_HINT") : ""
            clickable: true
            separator: false
            onClicked: { root.b.outcome = ""; root.refused = false; root.asking = true; password.input.forceActiveFocus(); }
        }
        CcRow {
            visible: root.asking
            icon: "󰌾"
            label: I18n.t("FACE_PWD_ASK")
            hint: root.refused ? I18n.t("ERR_PWD_WRONG") : ""
            separator: false
            Row {
                spacing: 8
                CcField {
                    id: password
                    width: 200
                    password: true
                    revealable: true
                    placeholder: I18n.t("PWD")
                    onAccepted: root.checkPassword()
                }
                CcButton { anchors.verticalCenter: parent.verticalCenter; primary: true; busy: pam.active; text: I18n.t("START"); onClicked: root.checkPassword() }
                CcButton { anchors.verticalCenter: parent.verticalCenter; text: I18n.t("CANCEL"); onClicked: { password.text = ""; root.asking = false; } }
            }
        }

        // What the camera sees, in a ring that fills up
        Item {
            visible: root.b.learning === "face"
            width: parent.width
            height: visible ? learnColumn.implicitHeight + 32 : 0
            Column {
                id: learnColumn
                anchors.centerIn: parent
                width: parent.width
                spacing: 12
                Item {
                    id: ring
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 270; height: 270
                    property real progress: root.b.last.progress ?? 0
                    Behavior on progress { NumberAnimation { duration: Theme.med; easing.type: Easing.OutCubic } }

                    Rectangle { id: hole; anchors.centerIn: parent; width: 244; height: 244; radius: 122; color: Theme.surfaceHi }
                    Text {
                        anchors.centerIn: parent
                        visible: root.b.picture === ""
                        text: "󰄀"
                        color: Theme.fgDim
                        font.family: Theme.iconFont
                        font.pixelSize: 54
                    }
                    Image {
                        id: seen
                        anchors.fill: hole
                        source: root.b.picture
                        fillMode: Image.PreserveAspectCrop
                        cache: false
                        asynchronous: false
                        retainWhileLoading: true
                        visible: false
                        layer.enabled: true
                    }
                    Rectangle { id: round; anchors.fill: hole; radius: width / 2; visible: false; layer.enabled: true }
                    MultiEffect {
                        anchors.fill: hole
                        visible: root.b.picture !== ""
                        source: seen
                        maskEnabled: true
                        maskSource: round
                        maskThresholdMin: 0.5
                        maskSpreadAtMin: 1
                    }
                    Shape {
                        anchors.fill: parent
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            strokeColor: Theme.surfaceHi; strokeWidth: 6; fillColor: "transparent"
                            PathAngleArc { centerX: 135; centerY: 135; radiusX: 130; radiusY: 130; startAngle: -90; sweepAngle: 360 }
                        }
                        ShapePath {
                            strokeColor: Theme.accent; strokeWidth: 6; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                            PathAngleArc { centerX: 135; centerY: 135; radiusX: 130; radiusY: 130; startAngle: -90; sweepAngle: 360 * ring.progress }
                        }
                    }
                }
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: I18n.t(root.steps[root.b.last.name ?? "front"])
                    color: Theme.fg
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize + 3
                    font.weight: Font.DemiBold
                }
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    // Keeps its place: nothing moves when a hint comes and goes
                    text: root.b.last.hint ? I18n.t(root.hints[root.b.last.hint]) : " "
                    color: Theme.warn
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize
                }
                CcButton { anchors.horizontalCenter: parent.horizontalCenter; text: I18n.t("CANCEL"); onClicked: root.b.stop() }
            }
        }
    }

    // =================================================================
    //  The fingers
    // =================================================================
    CcCard {
        visible: root.b.hasReader
        width: root.w
        title: I18n.t("FINGERPRINT")
        hint: root.b.finger.works ? I18n.t("FINGER_CHOOSE_HINT") : ""

        CcRow {
            visible: !root.b.finger.works
            icon: "󰈷"
            label: I18n.t("FINGER_UNLOCK")
            hint: root.b.finger.installed ? I18n.t("ERR_FINGER_READER") : ""
            separator: false
            CcButton {
                visible: !root.b.finger.installed
                primary: true
                text: I18n.t("INSTALL")
                enabled: !Terminal.running
                onClicked: Terminal.run(I18n.t("FINGERPRINT"), "sudo pacman -S --needed fprintd")
            }
        }
        CcRow {
            visible: root.b.finger.works
            icon: "󰈷"
            label: I18n.t("FINGER_UNLOCK")
            Toggle {
                enabled: root.b.finger.fingers.length > 0
                opacity: enabled ? 1 : 0.4
                checked: enabled && root.s.fingerUnlock
                onToggled: root.s.fingerUnlock = !root.s.fingerUnlock
            }
        }
        CcRow {
            // Still there without a reader or a finger when it is on: it has to be possible to switch it off
            visible: root.b.finger.works || root.b.finger.sudo
            icon: "󰆍"
            label: I18n.t("FINGER_SUDO")
            hint: I18n.t("FINGER_SUDO_HINT")
            Toggle {
                enabled: !root.b.changing && (root.b.finger.sudo || root.b.finger.fingers.length > 0)
                opacity: enabled ? 1 : 0.4
                checked: root.b.finger.sudo
                onToggled: root.b.setSudo(!root.b.finger.sudo)
            }
        }
        Repeater {
            model: root.b.finger.works && root.b.learning !== "finger" ? ["left", "right"] : []
            delegate: Column {
                id: hand
                required property string modelData
                width: parent.width
                topPadding: 10
                bottomPadding: 6
                spacing: 8
                Text {
                    text: I18n.t(hand.modelData === "left" ? "HAND_LEFT" : "HAND_RIGHT")
                    color: Theme.fgDim
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize - 1
                }
                Flow {
                    width: parent.width
                    spacing: 8
                    Repeater {
                        model: root.fingers
                        delegate: CcButton {
                            required property var modelData
                            readonly property string finger: hand.modelData + "-" + modelData.id
                            readonly property bool known: root.b.finger.fingers.includes(finger)
                            icon: known ? "󰄬" : "󰐕"
                            text: I18n.t(modelData.name)
                            primary: known
                            enabled: root.b.learning === "" && !root.b.changing
                            onClicked: {
                                if (known) ShellState.askConfirm(I18n.t("DELETE") + " · " + text, "", I18n.t("DELETE"), () => root.b.removeFinger(finger));
                                else root.b.learnFinger(finger);
                            }
                        }
                    }
                }
            }
        }
        Column {
            visible: root.b.learning === "finger"
            width: parent.width
            topPadding: 14
            bottomPadding: 12
            spacing: 12
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "󰈷"
                color: root.b.last.hint ? Theme.warn : Theme.accent
                font.family: Theme.iconFont
                font.pixelSize: 72
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: I18n.t(root.b.last.hint ? "FINGER_AGAIN" : "FINGER_PLACE")
                color: Theme.fg
                font.family: Theme.font
                font.pixelSize: Theme.fontSize + 1
            }
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 260; height: 6; radius: 3
                color: Theme.surfaceHi
                Rectangle {
                    height: 6; radius: 3
                    width: parent.width * (root.b.last.progress ?? 0)
                    color: Theme.accent
                    Behavior on width { NumberAnimation { duration: Theme.med } }
                }
            }
            CcButton { anchors.horizontalCenter: parent.horizontalCenter; text: I18n.t("CANCEL"); onClicked: root.b.stop() }
        }
    }
    readonly property var fingers: [
        { id: "thumb", name: "FINGER_THUMB" },
        { id: "index-finger", name: "FINGER_INDEX" },
        { id: "middle-finger", name: "FINGER_MIDDLE" },
        { id: "ring-finger", name: "FINGER_RING" },
        { id: "little-finger", name: "FINGER_LITTLE" }
    ]

    Outcome {}
}
