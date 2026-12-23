import QtQuick
import Quickshell
import Quickshell.Wayland

// Settings > Screen > Identify: the number of each screen, on that screen.
Variants {
    model: Displays.identifying ? Quickshell.screens : []
    PanelWindow {
        id: win
        required property var modelData
        screen: modelData
        anchors { bottom: true; left: true }
        margins { bottom: 40; left: 40 }
        implicitWidth: 170
        implicitHeight: 170
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        mask: Region {}
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "qs-identify"
        Glass {
            anchors.fill: parent
            strong: true
            Text {
                anchors.centerIn: parent
                text: Displays.live.find(m => m.name === win.modelData.name)?.number ?? "?"
                color: Theme.fg
                font.family: Theme.font
                font.pixelSize: 96
                font.weight: Font.DemiBold
            }
        }
    }
}
