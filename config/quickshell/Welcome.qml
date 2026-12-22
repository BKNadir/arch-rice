import QtQuick
import Quickshell
import Quickshell.Wayland

// Welcome overlay shown when the session was started from the arch-rice greeter
// (QS_GREETER_WELCOME=1). The lightweight quickshell-welcome config already shows
// the same greeting from the very start of the session (covering Hyprland startup
// and the loading of this DE); once this overlay is up, it closes that minimal
// welcome screen and holds the greeting a moment longer, then fades out.
Scope {
    id: root

    // QS_GREETER_FIRST is only set on the first Quickshell launch of a session
    // started from the greeter (not on a later qs-restart).
    readonly property bool fromGreeter: Quickshell.env("QS_GREETER_FIRST") === "1"
    readonly property string user: Quickshell.env("QS_GREETER_USER") || Quickshell.env("USER") || ""
    readonly property string sessionName: Quickshell.env("QS_GREETER_SESSION_NAME") || ""
    readonly property string hello: Quickshell.env("QS_GREETER_WELCOME_TEXT") || I18n.t("Bienvenue")

    property real appear: 1
    property bool finished: !root.fromGreeter

    function restoreCursor(): void {
        Quickshell.execDetached(["hyprctl", "eval", "hl.config({cursor={invisible=false}})"]);
    }

    Component.onCompleted: if (root.fromGreeter) readyTimer.start()

    // Wait for the first frame of the main DE, then close the minimal welcome
    // screen (it is behind this opaque overlay, so the hand-off is seamless).
    Timer {
        id: readyTimer
        interval: 180
        onTriggered: {
            Quickshell.execDetached([
                "qs", "ipc", "-p", Quickshell.env("HOME") + "/.config/quickshell-welcome",
                "call", "welcome-screen", "finish"
            ]);
            holdTimer.restart();
        }
    }

    Timer {
        id: holdTimer
        interval: Math.max(400, Math.round(1800 * Math.max(0.4, Theme.tk)))
        onTriggered: fadeAnim.restart()
    }

    NumberAnimation {
        id: fadeAnim
        target: root
        property: "appear"
        to: 0
        duration: Math.max(1, Math.round(420 * Theme.tk))
        easing.type: Easing.InCubic
        onFinished: {
            root.finished = true;
            root.restoreCursor();
        }
    }

    Variants {
        model: Quickshell.screens

        Scope {
            id: perScreen
            required property var modelData

            PanelWindow {
                screen: perScreen.modelData
                visible: root.fromGreeter && !root.finished
                anchors { top: true; bottom: true; left: true; right: true }
                color: "transparent"
                exclusionMode: ExclusionMode.Ignore
                mask: Region {}
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                WlrLayershell.namespace: "qs-welcome"

                Rectangle {
                    anchors.fill: parent
                    color: "#07080f"
                    opacity: root.appear
                }

                Column {
                    anchors.centerIn: parent
                    spacing: 12
                    opacity: root.appear
                    transform: Translate { y: (1 - root.appear) * 18 }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: root.hello
                        color: Theme.fg
                        font.family: Theme.font
                        font.pixelSize: Math.round(64 * Theme.ts)
                        font.bold: true
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: root.user !== ""
                        text: root.user
                        color: Theme.accent
                        font.family: Theme.font
                        font.pixelSize: Math.round(24 * Theme.ts)
                        font.weight: Font.DemiBold
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: root.sessionName !== ""
                        text: root.sessionName
                        color: Theme.fgDim
                        font.family: Theme.font
                        font.pixelSize: Math.round(15 * Theme.ts)
                    }
                }
            }
        }
    }
}
