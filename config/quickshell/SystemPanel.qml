import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower

// Menu Système : luminosité, batterie, ne pas déranger, raccourcis d'alimentation.
Column {
    id: root

    readonly property var bat: UPower.displayDevice
    readonly property real pct: bat ? (bat.percentage > 1 ? bat.percentage : bat.percentage * 100) : 0
    property real brightness: 0
    property int maxBrightness: 1

    spacing: 8

    function duration(seconds: real): string {
        if (!seconds || seconds <= 0) return "";
        const h = Math.floor(seconds / 3600);
        const m = Math.round((seconds % 3600) / 60);
        return h > 0 ? I18n.t("X_H_Y", [h, (m < 10 ? "0" : "") + m]) : I18n.t("X_MIN", [m]);
    }

    readonly property string batState: {
        if (!bat) return "";
        switch (bat.state) {
        case UPowerDeviceState.Charging: return I18n.t("CHARGING") + (duration(bat.timeToFull) ? " · " + I18n.t("BATTERY_FULL_IN_X", [duration(bat.timeToFull)]) : "");
        case UPowerDeviceState.FullyCharged: return I18n.t("BATTERY_FULL");
        case UPowerDeviceState.Discharging: return I18n.t("ON_BATTERY") + (duration(bat.timeToEmpty) ? " · " + I18n.t("X_REMAINING", [duration(bat.timeToEmpty)]) : "");
        default: return I18n.t("PLUGGED_IN_AC");
        }
    }

    Process {
        id: readBrightness
        running: true
        command: ["sh", "-c", "brightnessctl -m"]
        stdout: StdioCollector {
            onStreamFinished: {
                // format : device,class,current,percent%,max
                const f = text.trim().split(",");
                if (f.length >= 5) {
                    root.maxBrightness = parseInt(f[4]) || 1;
                    root.brightness = (parseInt(f[2]) || 0) / root.maxBrightness;
                }
            }
        }
    }

    function setBrightness(v: real): void {
        brightness = Math.max(0.01, v);
        Quickshell.execDetached(["brightnessctl", "-q", "s", Math.round(brightness * 100) + "%"]);
    }

    PanelHeader { icon: "󰒓"; title: I18n.t("SYSTEM"); controlPage: "systeme" }

    // Luminosité
    Row {
        width: root.width
        spacing: 10
        Text {
            width: 26
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignHCenter
            text: "󰃠"
            color: Theme.fg
            font.family: Theme.iconFont
            font.pixelSize: 18
        }
        Slider {
            width: root.width - 26 - 48 - 20
            anchors.verticalCenter: parent.verticalCenter
            value: root.brightness
            onMoved: v => root.setBrightness(v)
        }
        Text {
            width: 48
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignRight
            text: Math.round(root.brightness * 100) + "%"
            color: Theme.fg
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
        }
    }

    // Batterie
    PanelRow {
        visible: root.bat?.isLaptopBattery ?? false
        cursorShape: Qt.ArrowCursor
        icon: root.bat?.state === UPowerDeviceState.Charging ? "󰂄" : "󰁹"
        title: I18n.t("BATTERY_PREFIX") + Math.round(root.pct) + "%"
        subtitle: root.batState
    }

    // Ne pas déranger
    Item {
        width: root.width
        height: 40
        Text {
            anchors.left: parent.left
            anchors.leftMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            text: "󰂛"
            color: Theme.fg
            font.family: Theme.iconFont
            font.pixelSize: Theme.fontSize
        }
        Text {
            anchors.left: parent.left
            anchors.leftMargin: 36
            anchors.verticalCenter: parent.verticalCenter
            text: I18n.t("DND")
            color: Theme.fg
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
        }
        Toggle {
            anchors.right: parent.right
            anchors.rightMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            checked: ShellState.dnd
            onToggled: ShellState.dnd = !ShellState.dnd
        }
    }

    // Mode d'énergie (power-profiles-daemon)
    Segmented {
        width: root.width
        readonly property var profiles: [PowerProfile.PowerSaver, PowerProfile.Balanced, PowerProfile.Performance]
        options: [
            { icon: "󰌪", label: I18n.t("POWER_SAVER") },
            { icon: "󰾅", label: I18n.t("BALANCED") },
            { icon: "󰓅", label: I18n.t("PERFORMANCE") }
        ]
        currentIndex: Math.max(0, profiles.indexOf(PowerProfiles.profile))
        onSelected: i => PowerProfiles.profile = profiles[i]
    }

    // Raccourcis
    Row {
        width: root.width
        spacing: 8

        Repeater {
            model: [
                { icon: "󰌾", tip: I18n.t("LOCK"), run: () => ShellState.lock() },
                { icon: "󰒓", tip: I18n.t("SETTINGS"), run: () => ShellState.togglePanel("settings") },
                { icon: "󰌌", tip: I18n.t("SHORTCUTS"), run: () => ShellState.toggleHelp() },
                { icon: "󰓅", tip: I18n.t("TASK_MANAGER"), run: () => { ShellState.closeAll(); Quickshell.execDetached(["qs", "ipc", "call", "tasks", "open"]); } },
                { awake: true, tip: I18n.t("AWAKE"), run: () => ShellState.stayAwake = !ShellState.stayAwake }
            ]
            delegate: MouseArea {
                id: b
                required property var modelData
                // Zzz when the PC may go to sleep, a cup of coffee when it is kept awake
                readonly property bool awake: modelData.awake ?? false
                readonly property bool on: awake && ShellState.stayAwake
                width: (root.width - 32) / 5
                height: 44
                hoverEnabled: true
                acceptedButtons: awake ? Qt.LeftButton | Qt.RightButton : Qt.LeftButton
                cursorShape: Qt.PointingHandCursor
                onClicked: mouse => mouse.button === Qt.RightButton ? ShellState.openControl("energie") : modelData.run()
                Rectangle {
                    anchors.fill: parent
                    radius: Theme.radius
                    color: b.on ? Theme.accentSoft : b.containsMouse ? Theme.surfaceHi : Theme.surface
                    border.width: 1
                    border.color: b.on ? Theme.accentLine : b.containsMouse ? Theme.borderHi : Theme.border
                    scale: b.pressed ? 0.94 : 1
                    Behavior on color { ColorAnimation { duration: Theme.med } }
                    Behavior on scale { SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.28 * Theme.dk) } }
                }
                Column {
                    anchors.centerIn: parent
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: !b.awake ? b.modelData.icon : b.on ? "󰅶" : "󰒲"
                        color: b.on ? Theme.accent : Theme.fg
                        font.family: Theme.iconFont
                        font.pixelSize: 16
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: b.modelData.tip
                        width: Math.min(implicitWidth, b.width - 6)
                        elide: Text.ElideRight
                        color: Theme.fgDim
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize - 3
                    }
                }
            }
        }
    }
}
