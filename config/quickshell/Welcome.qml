import QtQuick
import Quickshell
import Quickshell.Wayland

// Welcome overlay shown when the session was started from the arch-rice greeter
// (QS_GREETER_WELCOME=1): the greeter's greeting is drawn again on top of the new
// desktop as soon as Hyprland + Quickshell are up, then fades out to the wallpaper.
// This replaces the console welcome message that used to flash on the VT.
Scope {
    id: root

    readonly property bool fromGreeter: Quickshell.env("QS_GREETER_WELCOME") === "1"
    readonly property string user: Quickshell.env("QS_GREETER_USER") || Quickshell.env("USER") || ""
    readonly property string sessionName: Quickshell.env("QS_GREETER_SESSION_NAME") || ""

    property real appear: 0
    property bool finished: !root.fromGreeter

    Component.onCompleted: if (root.fromGreeter) showAnim.start()

    // Same timing feel as the greeter's welcome transition: fade in, hold briefly,
    // then fade out to reveal the desktop.
    SequentialAnimation {
        id: showAnim
        running: false
        NumberAnimation {
            target: root
            property: "appear"
            from: 0
            to: 1
            duration: Math.max(1, Math.round(260 * Theme.tk))
            easing.type: Easing.OutCubic
        }
        PauseAnimation { duration: Math.round(1800 * Math.max(0.4, Theme.tk)) }
        NumberAnimation {
            target: root
            property: "appear"
            to: 0
            duration: Math.max(1, Math.round(420 * Theme.tk))
            easing.type: Easing.InCubic
        }
        onFinished: root.finished = true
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
                        text: I18n.t("Bienvenue")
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
