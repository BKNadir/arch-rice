import QtQuick
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Services.SystemTray
import Quickshell.Networking
import Quickshell.Bluetooth

// Contenu de l'îlot droit (tray + réseau + bluetooth + son + batterie + alimentation).
// Réutilisé dans la barre et dans la carte de menu pour que l'ancien contenu de l'îlot
// reste vivant et fluide pendant la transition (pas de capture d'image).
Row {
    id: root
    property var barWindow: null
    spacing: 2

    // In the order and with the icons the user chose, see BarIcons
    Repeater {
        id: icons
        model: BarIcons.shown
        Loader {
            required property string modelData
            required property int index
            // `shown`, not `visible`: a hidden parent makes everything in it invisible
            readonly property bool shown: item?.shown ?? false
            anchors.verticalCenter: parent?.verticalCenter
            visible: shown
            sourceComponent: ({ tray, keyboard, updates, tablet, wifi, bluetooth, phone, sound, notes, awake, battery, power })[modelData]
            onLoaded: if (modelData === "tray") { item.first = index === 0; item.last = index === icons.count - 1; }
        }
    }

    // Tray : réorganisable, icônes cachables dans un tiroir. A line on each side keeps it apart
    Component {
        id: tray
        Row {
            property bool first: false
            property bool last: false
            readonly property bool shown: SystemTray.items.values.length > 0
            spacing: root.spacing
            Rectangle { visible: !parent.first; anchors.verticalCenter: parent.verticalCenter; width: 1; height: 14; color: Theme.border }
            Tray {
                anchors.verticalCenter: parent.verticalCenter
                barWindow: root.barWindow
            }
            Rectangle { visible: !parent.last; anchors.verticalCenter: parent.verticalCenter; width: 1; height: 14; color: Theme.border }
        }
    }

    // The layout of the keyboard, when there are several: a click goes to the next one
    Component {
        id: keyboard
        MouseArea {
            id: layoutChip
            readonly property bool shown: Layouts.several
            implicitWidth: chip.width + 10
            implicitHeight: Theme.barHeight - 10
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onClicked: mouse => mouse.button === Qt.RightButton ? ShellState.openControl("clavier") : Layouts.next()
            onWheel: wheel => { if (Math.abs(wheel.angleDelta.y) >= 120) Layouts.next(); }
            Rectangle {
                id: chip
                anchors.centerIn: parent
                width: Math.max(28, chipText.implicitWidth + 12)
                height: 20
                radius: 6
                color: layoutChip.containsMouse ? Theme.accentSoft : Theme.surfaceHi
                border.width: 1
                border.color: layoutChip.containsMouse ? Theme.accentLine : Theme.borderHi
                Behavior on color { ColorAnimation { duration: Theme.med } }
                Text {
                    id: chipText
                    anchors.centerIn: parent
                    text: Layouts.shortOf(Layouts.index)
                    color: Theme.fg
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize - 3
                    font.weight: Font.Bold
                }
            }
        }
    }

    Component {
        id: updates
        Row {
            readonly property bool shown: Updates.total > 0 || Updates.running || Updates.restart.what !== ""
            spacing: root.spacing
            // Updates: only there when there are some, or while they are installed
            BarItem {
                id: available
                visible: Updates.total > 0 || Updates.running
                icon: Updates.running ? "󰑓" : "󰚰"
                iconColor: Theme.accent
                label: Updates.running ? (Updates.last.total > 0 ? Math.min(Updates.last.done, Updates.last.total) + "/" + Updates.last.total : "") : Updates.total
                onClicked: mouse => mouse.button === Qt.RightButton ? ShellState.openControl("majs") : Updates.ask()
                SequentialAnimation on opacity {
                    running: Updates.running && available.visible
                    loops: Animation.Infinite
                    NumberAnimation { to: 0.45; duration: 800; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 1; duration: 800; easing.type: Easing.InOutSine }
                    onRunningChanged: if (!running) available.opacity = 1
                }
            }
            // Updates that wait for a restart
            BarItem {
                visible: Updates.restart.what !== "" && !Updates.running
                icon: "󰜉"
                iconColor: Theme.warn
                onClicked: mouse => mouse.button === Qt.RightButton ? ShellState.openControl("majs") : Updates.askRestart()
            }
        }
    }

    Component {
        id: tablet
        Row {
            readonly property bool shown: Tablet.active
            spacing: root.spacing
            // Mode tablette : clavier tactile
            BarItem {
                visible: Tablet.active
                icon: "󰌌"
                active: ShellState.oskOpen
                onClicked: ShellState.oskOpen = !ShellState.oskOpen
            }
            // Mode tablette : verrou de la rotation automatique
            BarItem {
                visible: Tablet.active && Tablet.hasAccel && Settings.data.autoRotate !== "jamais"
                icon: Tablet.rotationLocked ? "󰑸" : "󰑵"
                active: Tablet.rotationLocked
                onClicked: Tablet.rotationLocked = !Tablet.rotationLocked
            }
        }
    }

    // Réseau
    Component {
        id: wifi
        BarItem {
            readonly property bool shown: true
            readonly property var devices: Networking.devices.values
            readonly property var wired: devices.find(d => d.type === DeviceType.Wired && d.connected) ?? null
            readonly property var wifiDev: devices.find(d => d.type === DeviceType.Wifi) ?? null
            readonly property var wifi: wifiDev ? (wifiDev.networks.values.find(n => n.connected) ?? null) : null
            readonly property real strength: wifi ? (wifi.signalStrength > 1 ? wifi.signalStrength / 100 : wifi.signalStrength) : 0

            icon: wired ? "󰈀"
                : !Networking.wifiEnabled ? "󰤮"
                : !wifi ? "󰤯"
                : strength > 0.75 ? "󰤨"
                : strength > 0.5 ? "󰤥"
                : strength > 0.25 ? "󰤢" : "󰤟"
            iconColor: (wired || wifi) ? Theme.fg : Theme.fgDim
            active: ShellState.panel === "wifi"
            onClicked: mouse => mouse.button === Qt.RightButton ? ShellState.openControl("reseau") : ShellState.togglePanel("wifi")
        }
    }

    // Bluetooth
    Component {
        id: bluetooth
        BarItem {
            readonly property var adapter: Bluetooth.defaultAdapter
            readonly property int connectedCount: Bluetooth.devices.values.filter(d => d.connected).length

            readonly property bool shown: adapter !== null
            icon: !adapter?.enabled ? "󰂲" : connectedCount > 0 ? "󰂱" : "󰂯"
            iconColor: adapter?.enabled ? Theme.fg : Theme.fgDim
            active: ShellState.panel === "bluetooth"
            onClicked: mouse => mouse.button === Qt.RightButton ? ShellState.openControl("bluetooth") : ShellState.togglePanel("bluetooth")
        }
    }

    // My Phone: middle click toggles the phone's hotspot
    Component {
        id: phone
        BarItem {
            readonly property bool shown: Phone.known
            icon: Phone.hotspot === "on" ? "󰀃" : "󰏲"
            iconColor: Phone.connected ? Theme.fg : Theme.fgDim
            active: ShellState.panel === "phone"
            onClicked: mouse => mouse.button === Qt.MiddleButton && Phone.phone !== null ? Phone.toggleHotspot() : ShellState.togglePanel("phone")
        }
    }

    // Son
    Component {
        id: sound
        BarItem {
            readonly property bool shown: true
            id: vol
            readonly property var sink: Pipewire.defaultAudioSink
            readonly property real level: sink?.audio?.volume ?? 0
            readonly property bool muted: sink?.audio?.muted ?? true

            PwObjectTracker { objects: [vol.sink] }

            icon: muted ? "󰝟" : level > 0.66 ? "󰕾" : level > 0.33 ? "󰖀" : "󰕿"
            iconColor: muted ? Theme.fgDim : Theme.fg
            active: ShellState.panel === "audio"
            onClicked: mouse => {
                if (mouse.button === Qt.MiddleButton && sink?.audio)
                    sink.audio.muted = !sink.audio.muted;
                else if (mouse.button === Qt.RightButton)
                    ShellState.openControl("son");
                else
                    ShellState.togglePanel("audio");
            }
            onWheel: wheel => {
                if (!sink?.audio || wheel.angleDelta.y === 0) return;      // zero: the fingers left the touchpad
                sink.audio.volume = Math.max(0, Math.min(1, sink.audio.volume + wheel.angleDelta.y / 120 * 0.05));
            }
        }
    }

    // Notifications kept behind the bell: only there when there are some, or when they are silenced
    Component {
        id: notes
        BarItem {
            readonly property bool shown: Notes.all.length > 0 || ShellState.dnd || active
            icon: ShellState.dnd ? "󰂛" : Notes.missed > 0 ? "󱅫" : "󰂚"
            iconColor: Notes.missed > 0 && !ShellState.dnd ? Theme.accent : Theme.fg
            label: Notes.missed > 0 ? Notes.missed : ""
            active: ShellState.panel === "notes"
            onClicked: mouse => mouse.button === Qt.RightButton ? ShellState.openControl("notifications")
                : mouse.button === Qt.MiddleButton ? ShellState.dnd = !ShellState.dnd : ShellState.togglePanel("notes")
        }
    }

    // Sleep: Zzz when the PC may go to sleep, a cup of coffee when it is kept awake
    Component {
        id: awake
        BarItem {
            readonly property bool shown: true
            icon: ShellState.stayAwake ? "󰅶" : "󰒲"
            iconColor: ShellState.stayAwake ? Theme.accent : Theme.fg
            onClicked: mouse => mouse.button === Qt.RightButton ? ShellState.openControl("energie") : ShellState.stayAwake = !ShellState.stayAwake
        }
    }

    // Batterie
    Component {
        id: battery
        BarItem {
            readonly property var dev: UPower.displayDevice
            readonly property real pct: dev ? (dev.percentage > 1 ? dev.percentage : dev.percentage * 100) : 0
            readonly property bool charging: dev?.state === UPowerDeviceState.Charging
                                          || dev?.state === UPowerDeviceState.FullyCharged

            readonly property bool shown: dev?.isLaptopBattery ?? false
            icon: charging ? "󰂄"
                : pct > 90 ? "󰁹" : pct > 70 ? "󰂁" : pct > 50 ? "󰁿"
                : pct > 30 ? "󰁽" : pct > 15 ? "󰁻" : "󰂃"
            iconColor: charging ? Theme.good : pct <= 15 ? Theme.bad : pct <= 30 ? Theme.warn : Theme.fg
            label: Settings.data.batteryPercent ? Math.round(pct) + "%" : ""
            active: ShellState.panel === "system"
            onClicked: mouse => mouse.button === Qt.RightButton ? ShellState.openControl("energie") : ShellState.togglePanel("system")
        }
    }

    // Alimentation
    Component {
        id: power
        BarItem {
            readonly property bool shown: true
            icon: "⏻"
            iconColor: Theme.bad
            active: ShellState.powerOpen
            onClicked: ShellState.togglePower()
        }
    }
}
