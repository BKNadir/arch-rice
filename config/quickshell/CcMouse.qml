import QtQuick

// Control center: mouse and touchpad.
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)
    readonly property var s: Settings.data

    property var devices: ({ mice: [] })
    Cmd { id: dev; Component.onCompleted: run(["hyprctl", "devices", "-j"]); onDone: out => { try { root.devices = JSON.parse(out); } catch (e) {} } }
    readonly property bool hasTouchpad: devices.mice.some(m => m.name.includes("touchpad"))
    // External mice: everything except the touchpad, its sibling devices (same prefix) and touch / pen devices
    readonly property string touchpadPrefix: (devices.mice.find(m => m.name.includes("touchpad"))?.name ?? "").replace(/-touchpad$/, "")
    readonly property var otherMice: devices.mice.filter(m => !m.name.includes("touchpad") && !m.name.includes("stylus")
                                                          && (touchpadPrefix === "" || !m.name.startsWith(touchpadPrefix)))

    CcCard {
        width: root.w
        visible: root.hasTouchpad
        title: I18n.t("TOUCHPAD")
        CcRow {
            icon: "󰟸"
            label: I18n.t("TAP_TO_CLICK")
            Toggle { checked: root.s.touchpadTap; onToggled: root.s.touchpadTap = !root.s.touchpadTap }
        }
        CcRow {
            icon: "󰦺"
            label: I18n.t("NATURAL_SCROLL")
            hint: I18n.t("NATURAL_SCROLL_HINT")
            Toggle { checked: root.s.naturalScroll; onToggled: root.s.naturalScroll = !root.s.naturalScroll }
        }
        CcRow {
            icon: "󰌌"
            label: I18n.t("DISABLE_WHILE_TYPING")
            Toggle { checked: root.s.touchpadDwt; onToggled: root.s.touchpadDwt = !root.s.touchpadDwt }
        }
        CcRow {
            icon: "󰓅"
            label: I18n.t("POINTER_SPEED")
            separator: false
            Slider { width: 260; height: 28; value: (root.s.touchpadSpeed + 1) / 2; onMoved: v => root.s.touchpadSpeed = Math.round((v * 2 - 1) * 20) / 20 }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("MOUSE")
        hint: root.otherMice.length > 0 ? I18n.t("CONNECTED_X", [root.otherMice.map(m => m.name).join(", ")]) : I18n.t("NO_EXTERNAL_MOUSE")
        CcRow {
            icon: "󰓅"
            label: I18n.t("POINTER_SPEED")
            Slider { width: 260; height: 28; value: (root.s.mouseSpeed + 1) / 2; onMoved: v => root.s.mouseSpeed = Math.round((v * 2 - 1) * 20) / 20 }
        }
        CcRow {
            icon: "󰁜"
            label: I18n.t("POINTER_ACCEL")
            hint: I18n.t("POINTER_ACCEL_OFF_HINT")
            Toggle { checked: root.s.mouseAccel === "adaptive"; onToggled: root.s.mouseAccel = root.s.mouseAccel === "adaptive" ? "flat" : "adaptive" }
        }
        CcRow {
            icon: "󰦺"
            label: I18n.t("NATURAL_SCROLL")
            separator: false
            Toggle { checked: root.s.mouseNatural; onToggled: root.s.mouseNatural = !root.s.mouseNatural }
        }
    }
}
