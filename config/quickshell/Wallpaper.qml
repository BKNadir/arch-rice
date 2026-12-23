import QtQuick
import Quickshell
import Quickshell.Wayland

// Fond d'écran avec fondu enchaîné lors d'un changement. Noir pur si « Fond d'écran noir » (OLED).
PanelWindow {
    id: win

    WlrLayershell.layer: WlrLayer.Background
    WlrLayershell.namespace: "qs-wallpaper"
    exclusionMode: ExclusionMode.Ignore
    anchors { top: true; bottom: true; left: true; right: true }
    color: "#000000"

    readonly property bool black: Settings.oledOn(win.screen?.name ?? "") && Settings.oledOption(win.screen?.name ?? "", "blackWallpaper")
    readonly property string source: WallpaperState.path !== "" ? "file://" + WallpaperState.path : ""

    // Deux images qui alternent : la nouvelle apparaît en fondu par-dessus l'ancienne.
    property bool frontIsA: true

    onSourceChanged: {
        const next = frontIsA ? imgB : imgA;
        next.source = source;
    }

    Item {
        anchors.fill: parent
        opacity: win.black ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: 600 * Theme.tk; easing.type: Easing.InOutCubic } }

        Image {
            id: imgA
            anchors.fill: parent
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            sourceSize.width: win.width
            sourceSize.height: win.height
            opacity: win.frontIsA ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 800 * Theme.tk; easing.type: Easing.InOutCubic } }
            onStatusChanged: if (status === Image.Ready && !win.frontIsA) win.frontIsA = true
        }

        Image {
            id: imgB
            anchors.fill: parent
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            sourceSize.width: win.width
            sourceSize.height: win.height
            opacity: win.frontIsA ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: 800 * Theme.tk; easing.type: Easing.InOutCubic } }
            onStatusChanged: if (status === Image.Ready && win.frontIsA && source != "") win.frontIsA = false
        }
    }

    Component.onCompleted: imgA.source = source
}
