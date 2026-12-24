import QtQuick
import Quickshell

// Devices of a VPN: folded on one row; each one with its state, its address to copy and, if it can, files to send.
Column {
    id: root
    property var devices: []           // [{ name, ip, on, files }]
    property bool open: false
    signal send(var device)
    visible: devices.length > 0

    CcRow {
        icon: "󰾰"
        label: I18n.t("DEVICES")
        value: root.devices.filter(d => d.on).length + " / " + root.devices.length
        clickable: true
        onClicked: root.open = !root.open
    }
    Repeater {
        model: root.open ? root.devices : []
        CcRow {
            id: row
            required property var modelData
            label: modelData.name
            hint: (modelData.on ? "" : I18n.t("OFFLINE") + " · ") + modelData.ip
            opacity: modelData.on ? 1 : 0.6
            Row {
                spacing: 8
                CcButton { visible: row.modelData.files ?? false; icon: "󰕒"; onClicked: root.send(row.modelData) }
                CcButton { icon: "󰆏"; onClicked: Quickshell.execDetached(["wl-copy", row.modelData.ip]) }
            }
        }
    }
}
