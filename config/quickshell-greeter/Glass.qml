import QtQuick

// Glass surface: translucent fill, bright border and a soft highlight on top.
Rectangle {
    id: root

    property bool strong: false
    property bool highlighted: false

    radius: Theme.radiusLg
    color: strong ? Theme.glassStrong : Theme.glass
    border.width: 1
    border.color: highlighted ? Theme.borderHi : Theme.border
    Behavior on border.color { ColorAnimation { duration: Theme.med } }

    // Sheen: very light white gradient on the upper part of the surface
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
