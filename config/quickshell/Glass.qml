import QtQuick
import Quickshell

// Surface en verre : fond translucide, liseré lumineux et reflet en haut.
Rectangle {
    id: root

    property bool strong: false
    property bool highlighted: false
    // Fills a window of the compositor, which already draws its outline and rounds its corners.
    property bool framed: false

    readonly property string screenName: QsWindow.window?.screen?.name ?? ""
    readonly property bool black: screenName === "" ? Theme.oled : Settings.oledOn(screenName)

    radius: framed ? 0 : Theme.radiusLg
    color: Theme.glassOn(black, strong)
    border.width: framed ? 0 : 1
    border.color: highlighted ? Theme.borderHi : Theme.border
    Behavior on border.color { ColorAnimation { duration: Theme.med } }

    // Reflet : dégradé blanc très léger sur le haut de la surface
    Rectangle {
        anchors.fill: parent
        anchors.margins: root.border.width
        radius: Math.max(0, root.radius - 1)
        gradient: Gradient {
            GradientStop { position: 0.0; color: root.black ? "transparent" : Qt.rgba(1, 1, 1, 0.07) }
            GradientStop { position: 0.35; color: "transparent" }
        }
    }
}
