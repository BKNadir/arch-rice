import QtQuick
import Quickshell
import Quickshell.Services.UPower

// Centre de contrôle : énergie et batterie (état, santé, profil, inactivité, actions).
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)
    readonly property var s: Settings.data
    readonly property var bat: UPower.devices.values.find(d => d.isLaptopBattery) ?? null
    readonly property real pct: bat ? (bat.percentage > 1 ? bat.percentage : bat.percentage * 100) : 0

    function duration(sec: real): string {
        if (!sec || sec <= 0) return "—";
        const h = Math.floor(sec / 3600), m = Math.round((sec % 3600) / 60);
        return h > 0 ? I18n.t("%1 h %2 min", [h, m]) : I18n.t("%1 min", [m]);
    }
    readonly property string stateText: {
        if (!bat) return "";
        switch (bat.state) {
        case UPowerDeviceState.Charging: return I18n.t("En charge");
        case UPowerDeviceState.Discharging: return I18n.t("Sur batterie");
        case UPowerDeviceState.FullyCharged: return I18n.t("Chargée");
        case UPowerDeviceState.PendingCharge: return I18n.t("Branché, charge en attente");
        default: return I18n.t("Branché");
        }
    }

    CcCard {
        width: root.w
        visible: root.bat !== null
        title: I18n.t("Batterie")
        // Jauge
        Item {
            width: parent.width
            height: 74
            Text {
                y: 12
                text: Math.round(root.pct) + "%"
                color: Theme.fg
                font.family: Theme.font
                font.pixelSize: 30
                font.weight: Font.DemiBold
            }
            Text {
                y: 50
                text: root.stateText
                color: Theme.fgDim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 1
            }
            Rectangle {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width * 0.6
                height: 14
                radius: 7
                color: Theme.surfaceHi
                Rectangle {
                    width: parent.width * root.pct / 100
                    height: parent.height
                    radius: 7
                    color: root.pct <= 15 ? Theme.bad : root.pct <= 30 ? Theme.warn : Theme.good
                    Behavior on width { NumberAnimation { duration: Theme.slow; easing.type: Easing.OutCubic } }
                }
            }
        }
        CcRow {
            icon: "󰔟"
            label: root.bat?.state === UPowerDeviceState.Charging ? I18n.t("Temps avant charge complète") : I18n.t("Autonomie restante")
            value: root.duration(root.bat?.state === UPowerDeviceState.Charging ? root.bat?.timeToFull : root.bat?.timeToEmpty)
        }
        CcRow { icon: "󰂑"; label: I18n.t("Santé de la batterie"); value: root.bat?.healthPercentage ? Math.round(root.bat.healthPercentage) + "%" : "—" }
        CcRow { icon: "󱐋"; label: I18n.t("Consommation"); value: root.bat?.changeRate ? Math.abs(root.bat.changeRate).toFixed(1) + " W" : "—" }
        CcRow {
            icon: "󰂄"
            label: I18n.t("Capacité")
            value: root.bat ? root.bat.energy.toFixed(1) + " / " + root.bat.energyCapacity.toFixed(1) + " Wh" : ""
            separator: false
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("Profil d'énergie")
        hint: PowerProfiles.degradationReason !== PerformanceDegradationReason.None ? I18n.t("Performances réduites par le système (température).") : ""
        Segmented {
            width: parent.width
            readonly property var profiles: PowerProfiles.hasPerformanceProfile
                ? [PowerProfile.PowerSaver, PowerProfile.Balanced, PowerProfile.Performance]
                : [PowerProfile.PowerSaver, PowerProfile.Balanced]
            options: [{ icon: "󰌪", label: I18n.t("Économie") }, { icon: "󰾅", label: I18n.t("Équilibré") }, { icon: "󱐋", label: I18n.t("Performance") }].slice(0, profiles.length)
            currentIndex: Math.max(0, profiles.indexOf(PowerProfiles.profile))
            onSelected: i => PowerProfiles.profile = profiles[i]
        }
        Item { width: 1; height: 6 }
    }

    component DelayRow: CcRow {
        id: dr
        property int minutes: 0
        signal picked(int m)
        readonly property var choices: [0, 1, 2, 3, 5, 10, 15, 20, 30, 45, 60, 120]
        value: minutes === 0 ? I18n.t("Jamais") : I18n.t("%1 min", [minutes])
        clickable: true
        onClicked: ShellState.askPick(label, choices.map(m => ({ value: m, label: m === 0 ? I18n.t("Jamais") : I18n.t("%1 min", [m]) })),
                                      minutes, m => dr.picked(m))
    }

    CcCard {
        width: root.w
        title: I18n.t("Inactivité")
        hint: I18n.t("Les vidéos en plein écran et les appels empêchent ces actions.")
        DelayRow { icon: "󰌾"; label: I18n.t("Verrouiller après"); minutes: root.s.idleLock; onPicked: m => root.s.idleLock = m }
        DelayRow { icon: "󰶐"; label: I18n.t("Éteindre l'écran après"); minutes: root.s.idleScreenOff; onPicked: m => root.s.idleScreenOff = m }
        DelayRow { icon: "󰒲"; label: I18n.t("Mettre en veille après"); minutes: root.s.idleSuspend; onPicked: m => root.s.idleSuspend = m }
        CcRow {
            icon: "󰍁"
            label: I18n.t("Verrouiller avant la veille")
            separator: false
            Toggle { checked: root.s.lockOnSuspend; onToggled: root.s.lockOnSuspend = !root.s.lockOnSuspend }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("Actions")
        Row {
            spacing: 8
            topPadding: 8
            bottomPadding: 8
            CcButton { icon: "󰌾"; text: I18n.t("Verrouiller"); onClicked: { ShellState.controlOpen = false; ShellState.lock(); } }
            CcButton { icon: "󰒲"; text: I18n.t("Veille"); onClicked: { ShellState.controlOpen = false; ShellState.lock(); Quickshell.execDetached(["sh", "-c", "sleep 1; systemctl suspend"]); } }
            CcButton {
                icon: "󰜉"; text: I18n.t("Redémarrer")
                onClicked: ShellState.askConfirm(I18n.t("Redémarrer ?"), I18n.t("Les applications ouvertes seront fermées."), I18n.t("Redémarrer"),
                                                 () => Quickshell.execDetached(["systemctl", "reboot"]))
            }
            CcButton {
                icon: "󰐥"; text: I18n.t("Éteindre"); danger: true
                onClicked: ShellState.askConfirm(I18n.t("Éteindre ?"), I18n.t("Les applications ouvertes seront fermées."), I18n.t("Éteindre"),
                                                 () => Quickshell.execDetached(["systemctl", "poweroff"]))
            }
        }
    }
}
