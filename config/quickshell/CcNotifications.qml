import QtQuick
import Quickshell

// Control center: notifications (place on the screen, do not disturb, sound, test).
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)

    function test(): void {
        Quickshell.execDetached(["notify-send", "-e", "-a", I18n.t("CONTROL_CENTER"), "-i", "preferences-desktop-notification", I18n.t("NOTIF_TEST_TITLE"), I18n.t("NOTIF_TEST_BODY")]);
    }

    CcCard {
        width: root.w
        CcRow {
            icon: "󰹑"
            label: I18n.t("NOTIF_PLACE")
            hint: I18n.t("NOTIF_PLACE_HINT")
        }
        Item {
            width: parent.width
            height: picker.height + 16
            PlacePicker {
                id: picker
                anchors.horizontalCenter: parent.horizontalCenter
                width: implicitWidth
                height: implicitHeight
                place: Notes.place
                onPicked: place => { Settings.data.notifyPlace = place; root.test(); }
            }
        }
        CcRow {
            icon: "󰂛"
            label: I18n.t("DND")
            hint: I18n.t("DND_HINT")
            Toggle { checked: ShellState.dnd; onToggled: ShellState.dnd = !ShellState.dnd }
        }
        CcRow {
            icon: "󰂞"
            label: I18n.t("NOTIF_SOUND")
            Toggle { checked: Settings.data.notifySound; onToggled: Settings.data.notifySound = !Settings.data.notifySound }
        }
        CcRow {
            icon: "󰓃"
            label: I18n.t("NOTIF_SOUND_TITLE")
            value: NotifySound.labelOf(Settings.data.notifySoundFile)
            clickable: true
            onClicked: ShellState.openControl("son")
        }
        CcRow {
            icon: "󰎟"
            label: I18n.t("NOTIF_SEND_TEST")
            separator: false
            CcButton {
                text: I18n.t("TEST")
                onClicked: root.test()
            }
        }
    }
}
