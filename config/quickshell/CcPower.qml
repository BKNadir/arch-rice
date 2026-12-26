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
    property bool chargeSupported: false
    readonly property var chargeChoices: [60, 70, 80, 90, 100]

    Component.onCompleted: chargeCheck.run(["sh", "-c",
        'for f in /sys/class/power_supply/BAT*/charge_control_end_threshold; do [ -e "$f" ] && { echo ok; break; }; done'])
    Cmd { id: limitCmd }
    Timer {
        id: applyChargeTimer
        interval: 350
        onTriggered: limitCmd.run([Quickshell.env("HOME") + "/.local/bin/qs-battery-limit", String(root.s.batteryChargeLimit)])
    }
    Cmd {
        id: chargeCheck
        onDone: out => {
            root.chargeSupported = out.trim() !== "";
            if (root.chargeSupported) limitCmd.run([Quickshell.env("HOME") + "/.local/bin/qs-battery-limit", String(root.s.batteryChargeLimit)]);
        }
    }

    function duration(sec: real): string {
        if (!sec || sec <= 0) return "—";
        const h = Math.floor(sec / 3600), m = Math.round((sec % 3600) / 60);
        return h > 0 ? I18n.t("X_H_Y_MIN", [h, m]) : I18n.t("X_MIN", [m]);
    }
    readonly property string stateText: {
        if (!bat) return "";
        switch (bat.state) {
        case UPowerDeviceState.Charging: return I18n.t("CHARGING");
        case UPowerDeviceState.Discharging: return I18n.t("ON_BATTERY");
        case UPowerDeviceState.FullyCharged: return I18n.t("BATTERY_FULL");
        case UPowerDeviceState.PendingCharge: return I18n.t("PLUGGED_IN_ON_HOLD");
        default: return I18n.t("PLUGGED_IN");
        }
    }

    CcCard {
        width: root.w
        visible: root.bat !== null
        title: I18n.t("BATTERY")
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
            label: root.bat?.state === UPowerDeviceState.Charging ? I18n.t("BATTERY_TIME_TO_FULL") : I18n.t("BATTERY_TIME_LEFT")
            value: root.duration(root.bat?.state === UPowerDeviceState.Charging ? root.bat?.timeToFull : root.bat?.timeToEmpty)
        }
        CcRow { icon: "󰂑"; label: I18n.t("BATTERY_HEALTH"); value: root.bat?.healthPercentage ? Math.round(root.bat.healthPercentage) + "%" : "—" }
        CcRow { icon: "󱐋"; label: I18n.t("POWER_DRAW"); value: root.bat?.changeRate ? Math.abs(root.bat.changeRate).toFixed(1) + " W" : "—" }
        CcRow {
            icon: "󰂄"
            label: I18n.t("CAPACITY")
            value: root.bat ? root.bat.energy.toFixed(1) + " / " + root.bat.energyCapacity.toFixed(1) + " Wh" : ""
            separator: root.chargeSupported
        }
        CcRow {
            visible: root.chargeSupported
            icon: "󰂄"
            label: I18n.t("CHARGE_LIMIT")
            hint: I18n.t("CHARGE_LIMIT_SCALE_HINT")
            value: root.s.batteryChargeLimit + "%"
            separator: root.chargeSupported
        }
        Item {
            id: chargeSlider
            visible: root.chargeSupported
            width: parent.width
            height: visible ? 62 : 0
            readonly property real pad: 18
            readonly property real trackW: width - 2 * pad
            readonly property int current: root.s.batteryChargeLimit
            readonly property var marks: [60, 70, 80, 90, 100]
            // 6 points : 0 (non affiché, inatteignable), 60, 70, 80, 90, 100
            readonly property var stops: [0, 60, 70, 80, 90, 100]
            readonly property real trackY: 16
            readonly property real pos: {
                const i = stops.indexOf(current);
                return (i < 0 ? 0 : i) / (stops.length - 1);
            }
            function stopPos(v: int): real {
                const i = stops.indexOf(v);
                return (i < 0 ? 0 : i) / (stops.length - 1);
            }
            function setFromX(x: real): void {
                const t = (x - pad) / trackW;
                const idx = Math.max(1, Math.min(stops.length - 1, Math.round(t * (stops.length - 1))));
                const pct = stops[idx];
                if (pct === root.s.batteryChargeLimit) return;
                root.s.batteryChargeLimit = pct;
                applyChargeTimer.restart();
            }
            function stepBy(delta: int): void {
                const pct = Math.max(60, Math.min(100, root.s.batteryChargeLimit + delta));
                if (pct === root.s.batteryChargeLimit) return;
                root.s.batteryChargeLimit = pct;
                applyChargeTimer.restart();
            }

            // Marqueurs des paliers : derrière la piste (visibles uniquement au-dessus et en dessous)
            Repeater {
                model: chargeSlider.marks
                Item {
                    required property int modelData
                    readonly property color tickColor: modelData === chargeSlider.current ? Theme.accent : Theme.borderHi
                    x: chargeSlider.pad + chargeSlider.trackW * chargeSlider.stopPos(modelData) - width / 2
                    y: chargeSlider.trackY - 9
                    width: 12
                    height: 18
                    z: -1
                    Rectangle {
                        x: 5
                        y: 0
                        width: 2
                        height: 5
                        radius: 1
                        color: parent.tickColor
                    }
                    Rectangle {
                        x: 5
                        y: 13
                        width: 2
                        height: 5
                        radius: 1
                        color: parent.tickColor
                    }
                }
            }

            // Piste points : la partie 0–60 % reste toujours remplie (minimum 60 %)
            Rectangle {
                x: chargeSlider.pad
                y: chargeSlider.trackY - 4
                width: chargeSlider.trackW
                height: 8
                radius: 4
                color: Theme.surfaceHi
            }
            Rectangle {
                x: chargeSlider.pad
                y: chargeSlider.trackY - 4
                width: chargeSlider.trackW * chargeSlider.pos
                height: 8
                radius: 4
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: Theme.accent }
                    GradientStop { position: 1; color: Theme.accent2 }
                }
                Behavior on width { NumberAnimation { duration: Theme.fast; easing.type: Easing.OutCubic } }
            }

            // Petit indicateur (poignée)
            Rectangle {
                width: 16
                height: 16
                radius: 8
                x: chargeSlider.pad + chargeSlider.trackW * chargeSlider.pos - width / 2
                y: chargeSlider.trackY - 8
                color: Theme.fg
                border.width: 1
                border.color: Theme.border
                scale: area.pressed ? 1.25 : area.containsMouse ? 1.1 : 1
                Behavior on x { SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.35 * Theme.dk); epsilon: 0.001 } }
                Behavior on scale { SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.28 * Theme.dk) } }
            }

            // Graduations alignées sous les marqueurs
            Repeater {
                model: chargeSlider.marks
                Text {
                    required property int modelData
                    x: chargeSlider.pad + chargeSlider.trackW * chargeSlider.stopPos(modelData) - width / 2
                    y: chargeSlider.trackY + 14
                    width: 34
                    horizontalAlignment: Text.AlignHCenter
                    text: modelData + "%"
                    color: modelData === chargeSlider.current ? Theme.accent : Theme.fgDim
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize - 3
                    font.weight: modelData === chargeSlider.current ? Font.DemiBold : Font.Normal
                }
            }

            MouseArea {
                id: area
                anchors.fill: parent
                anchors.topMargin: 4
                anchors.bottomMargin: 14
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onPressed: m => chargeSlider.setFromX(m.x)
                onPositionChanged: m => { if (pressed) chargeSlider.setFromX(m.x); }
                property real turned: 0
                onWheel: w => {
                    if (w.angleDelta.y === 0) { turned = 0; return; }      // the fingers left the touchpad
                    turned += w.angleDelta.y / 120;
                    const whole = Math.trunc(turned);
                    if (whole !== 0) { turned -= whole; chargeSlider.stepBy(10 * whole); }
                }
            }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("POWER_PROFILE")
        hint: PowerProfiles.degradationReason !== PerformanceDegradationReason.None ? I18n.t("PERF_LIMITED_HINT") : ""
        Segmented {
            width: parent.width
            readonly property var profiles: PowerProfiles.hasPerformanceProfile
                ? [PowerProfile.PowerSaver, PowerProfile.Balanced, PowerProfile.Performance]
                : [PowerProfile.PowerSaver, PowerProfile.Balanced]
            options: [{ icon: "󰌪", label: I18n.t("POWER_SAVER") }, { icon: "󰾅", label: I18n.t("BALANCED") }, { icon: "󱐋", label: I18n.t("PERFORMANCE") }].slice(0, profiles.length)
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
        value: minutes === 0 ? I18n.t("NEVER") : I18n.t("X_MIN", [minutes])
        clickable: true
        onClicked: ShellState.askPick(label, choices.map(m => ({ value: m, label: m === 0 ? I18n.t("NEVER") : I18n.t("X_MIN", [m]) })),
                                      minutes, m => dr.picked(m))
    }

    CcCard {
        width: root.w
        title: I18n.t("INACTIVITY")
        hint: I18n.t("INHIBIT_HINT")
        DelayRow { icon: "󰌾"; label: I18n.t("LOCK_AFTER"); minutes: root.s.idleLock; onPicked: m => root.s.idleLock = m }
        DelayRow { icon: "󰶐"; label: I18n.t("SCREEN_OFF_AFTER"); minutes: root.s.idleScreenOff; onPicked: m => root.s.idleScreenOff = m }
        DelayRow { icon: "󰒲"; label: I18n.t("SUSPEND_AFTER"); minutes: root.s.idleSuspend; onPicked: m => root.s.idleSuspend = m }
        CcRow {
            visible: root.bat !== null          // a laptop
            icon: "󰌢"
            label: I18n.t("LID_DELAY")
            hint: I18n.t("LID_DELAY_HINT")
            value: text(root.s.lidDelay)
            clickable: true
            function text(sec: int): string { return sec === 0 ? I18n.t("DISABLED") : I18n.t("X_SEC", [sec]); }
            onClicked: ShellState.askPick(label, [0, 3, 5, 10, 15, 20, 30, 60].map(n => ({ value: n, label: text(n) })),
                                          root.s.lidDelay, n => root.s.lidDelay = n)
        }
        CcRow {
            icon: "󰍁"
            label: I18n.t("LOCK_BEFORE_SUSPEND")
            separator: false
            Toggle { checked: root.s.lockOnSuspend; onToggled: root.s.lockOnSuspend = !root.s.lockOnSuspend }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("ACTIONS")
        Row {
            spacing: 8
            topPadding: 8
            bottomPadding: 8
            CcButton { icon: "󰌾"; text: I18n.t("LOCK"); onClicked: { ShellState.controlOpen = false; ShellState.lock(); } }
            CcButton { icon: "󰒲"; text: I18n.t("SUSPEND"); onClicked: { ShellState.controlOpen = false; ShellState.lock(); Quickshell.execDetached(["sh", "-c", "sleep 1; systemctl suspend"]); } }
            CcButton {
                icon: "󰜉"; text: I18n.t("RESTART")
                onClicked: ShellState.askConfirm(I18n.t("RESTART_ASK"), I18n.t("LOGOUT_HINT"), I18n.t("RESTART"),
                                                 () => Quickshell.execDetached(["systemctl", "reboot"]))
            }
            CcButton {
                icon: "󰐥"; text: I18n.t("POWER_OFF"); danger: true
                onClicked: ShellState.askConfirm(I18n.t("POWER_OFF_ASK"), I18n.t("LOGOUT_HINT"), I18n.t("POWER_OFF"),
                                                 () => Quickshell.execDetached(["systemctl", "poweroff"]))
            }
        }
    }
}
