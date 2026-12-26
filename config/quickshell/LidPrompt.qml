import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland

// The lid was just closed with another screen on: a click anywhere, or any key, keeps the PC on, else it sleeps (Lid.qml).
// It has the keyboard only while it asks: the key that answers is not typed in a window. The shortcuts go on.
Variants {
    model: Lid.asking || hold.running ? Quickshell.screens.filter(s => !/^(eDP|DSI|LVDS)/.test(s.name)) : []

    // The time for it to go away
    readonly property Timer hold: Timer { id: hold; interval: 350 }
    readonly property Connections watch: Connections {
        target: Lid
        function onAskingChanged(): void { if (!Lid.asking) hold.restart(); }
    }

    PanelWindow {
        id: win
        required property var modelData
        screen: modelData
        color: "transparent"
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: on ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        WlrLayershell.namespace: "qs-lid"

        property bool shown: false
        Component.onCompleted: shown = true
        readonly property bool on: shown && Lid.asking
        readonly property bool moving: Theme.tk > 0
        property real left: 1               // of the time to answer
        // Green, then orange half way, then red: plain colours, the pale ones of the theme do not warn
        readonly property color hot: left > 0.5 ? blend("#ff9f1c", "#3ddc84", left * 2 - 1) : blend("#ff3b30", "#ff9f1c", left * 2)
        function blend(from: color, to: color, t: real): color {
            return Qt.rgba(from.r + (to.r - from.r) * t, from.g + (to.g - from.g) * t, from.b + (to.b - from.b) * t, 1);
        }
        property real pulse: 0

        FrameAnimation {
            running: win.on
            onTriggered: win.left = Math.max(0, (Lid.until - Date.now()) / Lid.delay)
        }
        SequentialAnimation on pulse {
            running: win.on && win.moving
            loops: Animation.Infinite
            NumberAnimation { to: 1; duration: 420; easing.type: Easing.InOutSine }
            NumberAnimation { to: 0; duration: 420; easing.type: Easing.InOutSine }
        }

        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Lid.keep() }

        Item {
            anchors.fill: parent
            focus: true
            // A key held down since before the lid was closed is no answer
            Keys.onPressed: event => { event.accepted = true; if (!event.isAutoRepeat) Lid.keep(); }
            opacity: win.on ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.med } }

            Rectangle { anchors.fill: parent; color: "#000000"; opacity: 0.55 }

            // The edges of the screen glow
            Repeater {
                model: 4
                Rectangle {
                    required property int index
                    readonly property bool side: index > 1
                    width: side ? 150 : win.width
                    height: side ? win.height : 150
                    x: index === 3 ? win.width - width : 0
                    y: index === 1 ? win.height - height : 0
                    opacity: win.moving ? 0.25 + 0.6 * win.pulse : 0.6
                    gradient: Gradient {
                        orientation: side ? Gradient.Horizontal : Gradient.Vertical
                        GradientStop { position: index % 2 === 0 ? 0 : 1; color: win.hot }
                        GradientStop { position: index % 2 === 0 ? 1 : 0; color: Qt.rgba(win.hot.r, win.hot.g, win.hot.b, 0) }
                    }
                }
            }

            Rectangle {
                id: card
                anchors.centerIn: parent
                width: Math.min(win.width - 40, 620)
                height: body.implicitHeight + 72
                radius: Theme.radiusLg + 8
                color: Theme.oled ? "#000000" : "#14151f"
                border.width: 3
                border.color: win.hot
                scale: win.on ? 1 + 0.025 * win.pulse : 0.7
                Behavior on scale { enabled: !win.on || win.pulse === 0; NumberAnimation { duration: Theme.med; easing.type: Easing.OutBack } }

                Column {
                    id: body
                    anchors.centerIn: parent
                    width: parent.width - 64
                    spacing: 18

                    Item {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 150
                        height: 150
                        Shape {
                            anchors.fill: parent
                            preferredRendererType: Shape.CurveRenderer
                            ShapePath {
                                strokeColor: Theme.surfaceHi
                                strokeWidth: 10
                                fillColor: "transparent"
                                PathAngleArc { centerX: 75; centerY: 75; radiusX: 68; radiusY: 68; startAngle: 0; sweepAngle: 360 }
                            }
                            ShapePath {
                                strokeColor: win.hot
                                strokeWidth: 10
                                capStyle: ShapePath.RoundCap
                                fillColor: "transparent"
                                PathAngleArc { centerX: 75; centerY: 75; radiusX: 68; radiusY: 68; startAngle: -90; sweepAngle: -360 * win.left }
                            }
                        }
                        Text {
                            anchors.centerIn: parent
                            text: Math.max(1, Math.ceil(win.left * Lid.delay / 1000))
                            color: Theme.fg
                            font.family: Theme.font
                            font.pixelSize: 68
                            font.weight: Font.Bold
                        }
                    }
                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        text: "󰌢  " + I18n.t("LID_CLOSED")
                        color: Theme.fg
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize + 19
                        font.weight: Font.Bold
                    }
                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        text: I18n.t("LID_KEEP")
                        color: win.hot
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize + 9
                        font.weight: Font.DemiBold
                    }
                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        text: I18n.t(Lid.sleeps ? "LID_ELSE_SLEEP" : "LID_ELSE_LOCK")
                        color: Theme.fgDim
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize + 3
                    }
                }
            }
        }
    }
}
