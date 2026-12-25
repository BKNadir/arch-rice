import QtQuick

// The place where the dragged tray icon would land (Tray.qml)
Rectangle {
    required property var tray
    property bool inDrawer: false
    visible: tray.dragActive && tray.dragToDrawer === inDrawer
    x: tray.dragTo * tray.step
    anchors.verticalCenter: parent.verticalCenter
    width: tray.cell
    height: tray.cell
    radius: height / 2
    color: Theme.accentSoft
    border.width: 1
    border.color: Theme.accentLine
    Behavior on x { enabled: tray.dragActive; NumberAnimation { duration: Theme.fast; easing.type: Easing.OutCubic } }
}
