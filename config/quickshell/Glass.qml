import QtQuick

// Surface en verre : fond translucide, liseré lumineux et reflet en haut.
Rectangle {
    id: root

    property bool strong: false
    property bool highlighted: false

    radius: Theme.radiusLg
    color: strong ? Theme.glassStrong : Theme.glass
    border.width: 1
    border.color: highlighted ? Theme.borderHi : Theme.border
    Behavior on border.color { ColorAnimation { duration: Theme.med } }

    // Reflet : dégradé blanc très léger sur le haut de la surface
    Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        radius: root.radius - 1
        gradient: Gradient {
            GradientStop { position: 0.0; color: Theme.sheen }
            GradientStop { position: 0.35; color: "transparent" }
        }
    }
}
