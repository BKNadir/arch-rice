//@ pragma UseQApplication
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io

// Lightweight welcome screen launched by Hyprland as soon as the session starts
// (QS_GREETER_WELCOME=1), while the main DE Quickshell config is still loading.
// It covers the black startup screen and hides the cursor, shows the same greeting
// as the greeter, then fades out when the DE signals it is ready (IPC target
// "welcome-screen", function finish()) or after a safety timeout.
ShellRoot {
    id: root

    readonly property var accents: ({
        "bleu": "#8ab4ff", "violet": "#c4a7ff", "rose": "#ff9ec7",
        "vert": "#8fe3b0", "orange": "#ffb86b", "cyan": "#7fdcf0"
    })
    readonly property string accent: root.accents[Quickshell.env("QS_GREETER_ACCENT")] ?? "#8ab4ff"
    readonly property string user: Quickshell.env("QS_GREETER_USER") || ""
    readonly property string sessionName: Quickshell.env("QS_GREETER_SESSION_NAME") || ""
    readonly property string hello: Quickshell.env("QS_GREETER_WELCOME_TEXT") || "Bienvenue"

    property real appear: 0
    property bool closing: false

    function restoreCursor(): void {
        Quickshell.execDetached(["hyprctl", "eval", "hl.config({cursor={invisible=false}})"]);
    }

    function finish(): void {
        if (root.closing) return;
        root.closing = true;
        hideAnim.restart();
    }

    Component.onCompleted: {
        // Hide the pointer right away: Hyprland's default white cursor would
        // otherwise stay visible on the black startup screen.
        Quickshell.execDetached(["hyprctl", "eval", "hl.config({cursor={invisible=true}})"]);
        showAnim.restart();
        safetyTimer.restart();
    }

    SequentialAnimation {
        id: showAnim
        running: false
        NumberAnimation {
            target: root
            property: "appear"
            from: 0
            to: 1
            duration: 220
            easing.type: Easing.OutCubic
        }
    }

    SequentialAnimation {
        id: hideAnim
        running: false
        NumberAnimation {
            target: root
            property: "appear"
            to: 0
            duration: 420
            easing.type: Easing.InCubic
        }
        onFinished: {
            root.restoreCursor();
            Qt.exit(0);
        }
    }

    // If the main DE never calls finish() (crash, missing config...), fade out
    // anyway and give the pointer back so the session stays usable.
    Timer {
        id: safetyTimer
        interval: 15000
        running: false
        onTriggered: root.finish()
    }

    IpcHandler {
        target: "welcome-screen"
        function finish(): void { root.finish(); }
    }

    Variants {
        model: Quickshell.screens

        Scope {
            id: perScreen
            required property var modelData

            PanelWindow {
                screen: perScreen.modelData
                anchors { top: true; bottom: true; left: true; right: true }
                color: "transparent"
                exclusionMode: ExclusionMode.Ignore
                mask: Region {}
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                WlrLayershell.namespace: "qs-welcome-boot"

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
                        color: "#eceffa"
                        font.family: "Fira Sans"
                        font.pixelSize: 64
                        font.bold: true
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: root.user !== ""
                        text: root.user
                        color: root.accent
                        font.family: "Fira Sans"
                        font.pixelSize: 24
                        font.weight: Font.DemiBold
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: root.sessionName !== ""
                        text: root.sessionName
                        color: Qt.rgba(0.85, 0.88, 0.98, 0.55)
                        font.family: "Fira Sans"
                        font.pixelSize: 15
                    }
                }
            }
        }
    }
}
