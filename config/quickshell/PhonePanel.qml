import QtQuick
import Quickshell.Bluetooth

// "My Phone" panel: one tab for the phone's state, hotspot and media player, then one for each kind of content.
Column {
    id: root
    spacing: 8

    readonly property string tab: Phone.tab
    readonly property bool home: tab === "home"
    readonly property var status: Phone.topics.status ?? null
    readonly property int unread: (Phone.topics.conversations ?? []).reduce((sum, c) => sum + c.unread, 0)

    PanelHeader { icon: "󰏲"; title: "My Phone" }

    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 6
        Repeater {
            model: [
                { tab: "home", icon: "󰋜" }, { tab: "messages", icon: "󰍡" }, { tab: "notifications", icon: "󰂚" },
                { tab: "people", icon: "󰏲" }, { tab: "photos", icon: "󰋩" }, { tab: "apps", icon: "󰀻" }
            ]
            delegate: BarItem {
                required property var modelData
                icon: modelData.icon
                label: modelData.tab === "messages" && root.unread > 0 ? root.unread
                     : modelData.tab === "notifications" && (Phone.topics.notifications ?? []).length > 0 ? Phone.topics.notifications.length : ""
                active: root.tab === modelData.tab
                onClicked: Phone.tab = modelData.tab
            }
        }
    }

    PhoneCall { width: parent.width; visible: Phone.calls.length > 0 }

    Repeater {
        model: root.home ? Phone.players : []
        PhonePlayer {
            required property var modelData
            width: root.width
            player: modelData
        }
    }
    PhoneSound {
        visible: root.home && Phone.phone !== null && Phone.players.length > 0
        anchors.horizontalCenter: parent.horizontalCenter
    }

    // The other tabs. A kept height: the card must not jump with every message.
    Loader {
        id: page
        width: parent.width
        height: 500
        active: !root.home
        visible: active
        sourceComponent: ({ messages: messages, notifications: notifications, people: people, photos: photos, apps: apps })[root.tab] ?? null
    }
    Component { id: messages; PhoneMessages {} }
    Component { id: notifications; PhoneNotifications {} }
    Component { id: photos; PhonePhotos {} }
    Component { id: apps; PhoneApps {} }
    Component {
        id: people
        PhonePeople {
            onWrite: (name, number) => {
                Phone.tab = "messages";
                page.item.write(name, number);
            }
        }
    }

    Text {
        visible: root.home && !Phone.known
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        topPadding: 10
        bottomPadding: 10
        text: Phone.online ? I18n.t("PHONE_NONE_PAIRED") : I18n.t("ERR_PHONE_SERVICE_DOWN")
        color: Theme.fgDim
        font.family: Theme.font
        font.pixelSize: Theme.fontSize
    }

    PanelRow {
        visible: root.home && Phone.unlinked
        icon: "󰐲"
        title: I18n.t("PHONE_LINK")
        subtitle: I18n.t("PHONE_LINK_HINT")
        onClicked: ShellState.openControl("telephone")
    }

    PanelRow {
        visible: root.home && Phone.known && Phone.phone === null
        icon: "󰂲"
        title: Phone.setup.phone ?? I18n.t("PHONE_LINKED")
        subtitle: I18n.t("PHONE_UNPAIRED")
        onClicked: {
            const adapter = Bluetooth.defaultAdapter;
            if (adapter?.enabled) adapter.discovering = true;
            ShellState.panel = "bluetooth";     // last: it ends this panel
        }
    }

    PanelRow {
        visible: root.home && Phone.phone !== null
        icon: "󰄜"
        title: Phone.phone?.name ?? ""
        subtitle: Phone.connected ? I18n.t("CONNECTED") + (Phone.battery !== null ? " · " + Phone.battery + "%" : "")
                                  : I18n.t("OFFLINE_CLICK_TO_CONNECT")
        trailing: Phone.connected ? "󰄬" : ""
        active: Phone.connected
        onClicked: if (!Phone.connected) Phone.run("phone.connect")
    }

    PanelRow {
        visible: root.home && Phone.phone !== null
        icon: "󰀃"
        title: I18n.t("HOTSPOT")
        subtitle: Phone.hotspot === "on" ? I18n.t("CONNECTED_CLICK_TO_DISCONNECT")
                                         : I18n.t("HOTSPOT_CLICK_TO_ENABLE")
        active: Phone.hotspot === "on"
        busy: Phone.hotspotBusy
        onClicked: Phone.toggleHotspot()
    }

    PanelRow {
        visible: root.home && Phone.linked
        icon: "󰄶"
        title: I18n.t("PHONE_SCREEN")
        subtitle: Phone.screen.state === "accept" ? I18n.t("PHONE_SCREEN_ACCEPT_HINT")
                : Phone.screen.state === "open" ? I18n.t("OPEN_CLICK_TO_CLOSE")
                : Phone.screen.state === "failed" ? Phone.explain(Phone.screen.error ?? "")
                : I18n.t("PHONE_SCREEN_HINT")
        active: Phone.screen.state === "open" || Phone.screen.state === "accept"
        busy: Phone.screen.state === "connecting"
        onClicked: Phone.screen.state === "open" || Phone.screenBusy ? Phone.run("screen.close") : Phone.openScreen("")
    }

    PanelRow {
        visible: root.home && Phone.linked
        icon: "󰈔"
        title: Phone.sending ? (Phone.transfer.sending ? I18n.t("FILES_SENDING") : I18n.t("FILES_RECEIVING"))
                             : I18n.t("FILES_SEND")
        subtitle: {
            const t = Phone.transfer;
            if (t?.state === "running" && Phone.screen.state === "accept") return I18n.t("PHONE_SCREEN_ACCEPT_HINT");
            if (t?.state === "running") return Math.round(100 * (t.done ?? 0) / Math.max(1, t.total ?? 1)) + "% · " + I18n.t("CLICK_TO_CANCEL_LOWER");
            if (t?.state === "failed") return Phone.explain(t.error ?? "");
            if (t?.state === "done") return t.sending ? I18n.t("FILES_SENT") : I18n.t("FILES_RECEIVED_IN_MYPHONE");
            return I18n.t("FILES_CHOOSE_ON_PC");
        }
        active: Phone.sending
        onClicked: Phone.sending ? Phone.run("files.cancel") : Phone.pickFiles()
    }

    PanelRow {
        visible: root.home && Phone.linked
        icon: "󰂞"
        title: I18n.t("PHONE_RING")
        subtitle: Phone.ringing ? I18n.t("PHONE_RINGING_CLICK_TO_STOP") : I18n.t("PHONE_RING_HINT")
        active: Phone.ringing
        onClicked: Phone.toggleRinging()
    }

    PanelRow {
        // 1 is off, 2 and more are on (all, alarms only, priority only); below is unknown.
        visible: root.home && Phone.linked && (root.status?.doNotDisturb ?? 0) >= 1
        icon: "󰍶"
        title: I18n.t("PHONE_DND")
        subtitle: active ? I18n.t("ENABLED") : I18n.t("DISABLED")
        active: (root.status?.doNotDisturb ?? 0) > 1
        onClicked: Phone.run("status.doNotDisturb", active ? 1 : 2)
    }

    PanelRow {
        // 0 silent, 1 vibrates, 2 rings; some phones offer none of it.
        readonly property int mode: root.status?.ringer ?? -1
        visible: root.home && Phone.linked && mode >= 0
        icon: ["󰖁", "󰕃", "󰕾"][mode] ?? ""
        title: I18n.t("PHONE_RINGER")
        subtitle: [I18n.t("RINGER_SILENT"), I18n.t("RINGER_VIBRATE"), I18n.t("RINGER_RING")][mode] ?? ""
        active: mode === 2
        onClicked: Phone.run("status.ringer", mode === 2 ? 1 : mode === 1 ? 0 : 2)
    }

    PanelRow {
        visible: root.home && Phone.online
        icon: "󰅍"
        title: I18n.t("CLIPBOARD_SHARED")
        subtitle: Phone.settings.clipboard ? I18n.t("ENABLED") : I18n.t("DISABLED")
        active: Phone.settings.clipboard ?? false
        onClicked: Phone.run("settings.set", { name: "clipboard", on: !Phone.settings.clipboard })
    }

    PanelRow {
        visible: root.home && Phone.online
        icon: "󰍡"
        title: I18n.t("PHONE_NOTIFS_ON_PC")
        subtitle: Phone.settings.banners ? I18n.t("ENABLED") : I18n.t("DISABLED")
        active: Phone.settings.banners ?? false
        onClicked: Phone.run("settings.set", { name: "banners", on: !Phone.settings.banners })
    }

    Text {
        visible: root.home && Phone.online && !Phone.linked && !Phone.unlinked
        width: parent.width
        leftPadding: 12
        rightPadding: 12
        wrapMode: Text.Wrap
        text: I18n.t("PHONE_CONTENT_WAITING")
        color: Theme.fgDim
        font.family: Theme.font
        font.pixelSize: Theme.fontSize - 2
    }

    // What the phone says of itself.
    Text {
        visible: root.home && Phone.linked && root.status !== null
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        text: [
            root.status?.batteryPercent !== undefined ? (root.status.charging ? "󰂄 " : "󰁹 ") + root.status.batteryPercent + "%" : "",
            root.status?.operator ? "󰢾 " + root.status.operator + " " + root.status.signal + "/" + root.status.signalMax : "",
            root.status?.wifi ? "󰖩 " + I18n.t("WIFI") : "",
            root.status?.airplane ? "󰀝 " + I18n.t("AIRPLANE_MODE") : ""
        ].filter(part => part !== "").join("   ")
        color: Theme.fgDim
        font.family: Theme.iconFont
        font.pixelSize: Theme.fontSize - 2
    }

    Text {
        visible: Phone.error !== ""
        width: parent.width
        leftPadding: 12
        rightPadding: 12
        wrapMode: Text.Wrap
        text: Phone.error
        color: Theme.bad
        font.family: Theme.font
        font.pixelSize: Theme.fontSize - 1
    }
}
