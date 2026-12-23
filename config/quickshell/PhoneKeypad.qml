import QtQuick
import QtQuick.Controls

// The keys of a phone. Typing goes to `typed`; a long press on 0 gives +, as on a phone.
Column {
    id: root
    property bool ready: false       // there is a number to call
    signal typed(string sign)
    signal erased()
    signal called()
    spacing: 6

    component Key: AbstractButton {
        id: key
        property string glyph: ""
        property color ink: Theme.fg
        property color fill: Theme.surface
        width: (root.width - 2 * grid.spacing) / 3
        height: Theme.touch ? 50 : 42
        opacity: enabled ? 1 : 0.4
        focusPolicy: Qt.NoFocus      // the number's field keeps the keyboard
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        background: Rectangle {
            radius: height / 2
            color: key.fill
            Rectangle {
                anchors.fill: parent
                radius: parent.radius
                color: Theme.fg
                opacity: key.pressed ? 0.18 : key.hovered ? 0.08 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.fast } }
            }
        }
        contentItem: Text {
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: key.glyph || key.text
            color: key.ink
            font.family: key.glyph ? Theme.iconFont : Theme.font
            font.pixelSize: Theme.fontSize + 5
        }
    }

    Grid {
        id: grid
        width: parent.width
        columns: 3
        spacing: 6
        LayoutMirroring.enabled: false      // digits keep their places in every language
        Repeater {
            model: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "*", "0", "#"]
            delegate: Key {
                required property string modelData
                text: modelData
                onClicked: root.typed(modelData)
                onPressAndHold: if (modelData === "0") root.typed("+")
            }
        }
        Item { width: (root.width - 2 * grid.spacing) / 3; height: 1 }
        Key {
            glyph: "󰏲"
            ink: Theme.accentInk
            fill: Theme.accent
            enabled: root.ready
            Accessible.name: I18n.t("CALL")
            onClicked: root.called()
        }
        Key {
            glyph: "󰁮"
            fill: "transparent"
            autoRepeat: true
            onClicked: root.erased()
        }
    }
}
