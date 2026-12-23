import QtQuick
import Quickshell

// Control center: links this computer to the phone (Microsoft sign-in, then a code to scan), and unlinks it.
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)
    readonly property var setup: Phone.setup
    readonly property string state_: setup.state ?? ""
    readonly property bool busy: ["starting", "code", "scan", "pin", "again", "accept"].includes(state_)

    component Note: Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        color: Theme.fgDim
        font.family: Theme.font
        font.pixelSize: Theme.fontSize - 1
    }
    component Code: Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        color: Theme.fg
        font.family: Theme.font
        font.pixelSize: Theme.fontSize * 2.4
        font.weight: Font.DemiBold
        font.letterSpacing: 6
    }

    CcCard {
        width: root.w
        visible: !Phone.online
        CcRow { icon: "󰀦"; label: I18n.t("ERR_PHONE_SERVICE_DOWN"); separator: false }
    }

    // Not linked, or linked: what this computer is to the phone.
    CcCard {
        width: root.w
        visible: Phone.online && !root.busy
        hint: root.state_ === "linked" ? I18n.t("PHONE_UNLINK_HINT")
                                       : I18n.t("PHONE_LINK_NEEDS_HINT")
        CcRow {
            visible: root.state_ === "linked"
            icon: "󰄜"
            label: root.setup.phone ?? Phone.phone?.name ?? I18n.t("PHONE_LINKED")
            hint: Phone.linked ? I18n.t("PHONE_LINKED_ONLINE") : I18n.t("PHONE_LINKED_WAITING")
            CcButton {
                text: I18n.t("UNLINK")
                danger: true
                onClicked: ShellState.confirm = {
                    title: I18n.t("PHONE_UNLINK_ASK"),
                    text: I18n.t("PHONE_UNLINK_ASK_HINT"),
                    button: I18n.t("UNLINK"),
                    action: () => Phone.run("setup.unlink")
                }
            }
        }
        CcRow {
            icon: "󰐲"
            label: root.state_ === "linked" ? I18n.t("PHONE_RELINK") : I18n.t("PHONE_LINK")
            hint: I18n.t("PHONE_RELINK_HINT")
            separator: false
            CcButton {
                text: root.state_ === "linked" ? I18n.t("REDO") : I18n.t("LINK")
                primary: root.state_ !== "linked"
                onClicked: Phone.run("setup.start")
            }
        }
    }

    Text {
        readonly property string reason: root.setup.error ? Phone.explain(root.setup.error) : Phone.error
        visible: !root.busy && reason !== ""
        width: root.w
        leftPadding: 4
        wrapMode: Text.WordWrap
        text: reason
        color: Theme.bad
        font.family: Theme.font
        font.pixelSize: Theme.fontSize - 1
    }

    CcCard {
        width: root.w
        visible: Phone.online && root.busy
        title: root.state_ === "code" ? I18n.t("LINK_STEP_1_ACCOUNT")
             : root.state_ === "scan" ? I18n.t("LINK_STEP_2_QR")
             : root.state_ === "starting" ? I18n.t("PREPARING")
             : I18n.t("LINK_STEP_3_CONFIRM")

        Column {
            width: parent.width
            topPadding: 14
            bottomPadding: 14
            spacing: 14

            Note {
                visible: root.state_ === "starting"
                text: I18n.t("ONE_MOMENT")
            }

            Note {
                visible: root.state_ === "code"
                text: I18n.t("LINK_MS_CODE_HINT")
            }
            Code { visible: root.state_ === "code"; text: root.setup.code ?? "" }
            Row {
                visible: root.state_ === "code"
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 10
                CcButton {
                    icon: "󰏌"
                    text: I18n.t("LINK_COPY_CODE_OPEN_PAGE")
                    primary: true
                    onClicked: {
                        Quickshell.execDetached(["wl-copy", root.setup.code]);
                        Quickshell.execDetached(["xdg-open", root.setup.address]);
                    }
                }
            }

            Note {
                visible: root.state_ === "scan"
                text: I18n.t("LINK_QR_HINT")
            }
            // Always dark on white, with its margin: a camera may not read the theme's colours.
            Rectangle {
                visible: root.state_ === "scan"
                anchors.horizontalCenter: parent.horizontalCenter
                readonly property int cell: Math.max(3, Math.floor(260 / Math.max(1, picture.rows.length)))
                width: (picture.rows.length + 8) * cell
                height: width
                radius: 12
                color: "white"
                Canvas {
                    id: picture
                    readonly property var rows: root.setup.rows ?? []
                    anchors.fill: parent
                    onRowsChanged: requestPaint()
                    onVisibleChanged: requestPaint()
                    onPaint: {
                        const c = getContext("2d"), cell = parent.cell;
                        c.clearRect(0, 0, width, height);
                        c.fillStyle = "black";
                        rows.forEach((row, y) => {
                            for (let x = 0; x < row.length; x++)
                                if (row[x] === "1") c.fillRect((x + 4) * cell, (y + 4) * cell, cell, cell);
                        });
                    }
                }
            }

            Note {
                visible: root.state_ === "pin"
                text: I18n.t("LINK_PHONE_CODE_HINT")
            }
            Code { visible: root.state_ === "pin"; text: root.setup.pin ?? "" }

            Note {
                visible: root.state_ === "again"
                text: I18n.t("ERR_LINK_CODE_WRONG")
            }
            CcButton {
                visible: root.state_ === "again"
                anchors.horizontalCenter: parent.horizontalCenter
                text: I18n.t("LINK_NEW_CODE")
                primary: true
                onClicked: Phone.run("setup.again")
            }

            Note {
                visible: root.state_ === "accept"
                text: I18n.t("LINK_PERMISSIONS_HINT")
            }

            CcButton {
                anchors.horizontalCenter: parent.horizontalCenter
                text: I18n.t("CANCEL")
                onClicked: Phone.run("setup.stop")
            }
        }
    }

    CcCard {
        width: root.w
        visible: Phone.online && !root.busy
        CcRow {
            icon: "󰏤"
            label: I18n.t("PHONE_CALL_PAUSE")
            Toggle { checked: Settings.data.phoneCallPause; onToggled: Settings.data.phoneCallPause = !Settings.data.phoneCallPause }
        }
        CcRow {
            icon: "󰂃"
            label: I18n.t("PHONE_BATTERY_ALERT")
            Toggle { checked: Settings.data.phoneBatteryAlert; onToggled: Settings.data.phoneBatteryAlert = !Settings.data.phoneBatteryAlert }
        }
        CcRow {
            icon: "󰌾"
            label: I18n.t("PHONE_AWAY_LOCK")
            hint: I18n.t("PHONE_AWAY_LOCK_HINT")
            separator: false
            Toggle { checked: Settings.data.phoneAwayLock; onToggled: Settings.data.phoneAwayLock = !Settings.data.phoneAwayLock }
        }
    }

    // The hotspot is turned on over Bluetooth, which has its own pairing.
    CcCard {
        width: root.w
        visible: Phone.online
        CcRow {
            icon: "󰂯"
            label: I18n.t("PHONE_BT")
            hint: Phone.phone === null ? I18n.t("PHONE_BT_HINT")
                                       : I18n.t("X_IS_PAIRED", [Phone.phone.name])
            clickable: true
            separator: false
            onClicked: ShellState.controlPage = "bluetooth"
        }
    }
}
