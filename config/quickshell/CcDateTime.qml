import QtQuick
import Quickshell

// Control center: date, time, time zone, network time sync, clock format.
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)
    readonly property var s: Settings.data

    property var info: ({})          // timedatectl show
    property var zones: []
    property date now: new Date()
    Timer { interval: 1000; running: true; repeat: true; onTriggered: root.now = new Date() }

    function refresh(): void { show.run(["timedatectl", "show"]); }
    Cmd {
        id: show
        onDone: out => {
            const d = {};
            for (const l of out.split("\n")) { const i = l.indexOf("="); if (i > 0) d[l.slice(0, i)] = l.slice(i + 1); }
            root.info = d;
        }
    }
    Cmd { id: tz; onDone: out => root.zones = out.split("\n").filter(z => z) }
    Cmd { id: act; onDone: root.refresh() }
    Component.onCompleted: { refresh(); tz.run(["timedatectl", "list-timezones"]); }

    readonly property bool ntp: info.NTP === "yes"
    readonly property var loc: Qt.locale(I18n.locale)

    // Big clock
    Column {
        spacing: 2
        Text {
            text: root.now.toLocaleTimeString(root.loc, root.s.clock24h ? "HH:mm:ss" : "h:mm:ss AP")
            color: Theme.fg
            font.family: Theme.font
            font.pixelSize: 44
            font.weight: Font.Light
        }
        Text {
            text: root.now.toLocaleDateString(root.loc, Locale.LongFormat) + "  ·  " + (root.info.Timezone ?? "")
            color: Theme.fgDim
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("TIME")
        CcRow {
            icon: "󰖟"
            label: I18n.t("TIME_SET_AUTO")
            hint: root.ntp ? (root.info.NTPSynchronized === "yes" ? I18n.t("NTP_ON_HINT") : I18n.t("SYNCING"))
                           : I18n.t("NTP_OFF_HINT")
            Toggle { checked: root.ntp; onToggled: act.run(["timedatectl", "set-ntp", root.ntp ? "false" : "true"]) }
        }
        CcRow {
            icon: "󰥔"
            visible: !root.ntp
            label: I18n.t("TIME_SET_MANUAL")
            hint: I18n.t("DATE_FORMAT_HINT")
            CcField {
                width: 220
                placeholder: Qt.formatDateTime(root.now, "yyyy-MM-dd HH:mm")
                onAccepted: t => act.run(["timedatectl", "set-time", t.trim().length === 16 ? t.trim() + ":00" : t.trim()])
            }
        }
        CcRow {
            icon: "󰥔"
            label: I18n.t("TIMEZONE")
            value: root.info.Timezone ?? ""
            clickable: true
            onClicked: ShellState.askPick(I18n.t("TIMEZONE"),
                root.zones.map(z => ({ value: z, label: z.replace(/_/g, " ").replace(/\//g, " / ") })), root.info.Timezone,
                z => act.run(["timedatectl", "set-timezone", z]))
        }
        CcRow {
            icon: "󰔟"
            label: I18n.t("RTC_LOCAL_TIME")
            hint: I18n.t("RTC_LOCAL_TIME_HINT")
            separator: false
            Toggle {
                checked: root.info.LocalRTC === "yes"
                onToggled: act.run(["timedatectl", "set-local-rtc", root.info.LocalRTC === "yes" ? "0" : "1"])
            }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("DISPLAY")
        CcRow {
            icon: "󰔛"
            label: I18n.t("FORMAT_24H")
            Toggle { checked: root.s.clock24h; onToggled: root.s.clock24h = !root.s.clock24h }
        }
        CcRow {
            icon: "󱎫"
            label: I18n.t("BAR_SHOW_SECONDS")
            separator: false
            Toggle { checked: root.s.clockSeconds; onToggled: root.s.clockSeconds = !root.s.clockSeconds }
        }
    }
}
