import QtQuick
import Quickshell
import Quickshell.Widgets

// Applications page: in which desktops each application shows up. A row only shows the
// desktops it was given: its + button lists the others, a click on a tag removes it.
// The tabs show the applications of one desktop, where others can be added in one go.
Column {
    id: root
    spacing: 10
    property string query: ""
    property string adding: ""         // the application whose + menu is open
    property string desktop: ""        // the desktop looked at, "" = every application
    readonly property var found: {
        const q = query.trim().toLowerCase();
        const list = desktop === "" ? AppTags.apps : AppTags.apps.filter(a => (AppTags.tags[a.id] ?? []).includes(desktop));
        return q === "" ? list : list.filter(a => a.name.toLowerCase().includes(q));
    }
    Component.onCompleted: AppTags.refresh()

    // Here and not in the menu, whose entries are gone as soon as it closes
    function add(app: string, desktop: string): void {
        adding = "";
        AppTags.toggle(app, desktop);
    }

    // Every application that is not in the desktop looked at, with where it shows up now
    function askApp(): void {
        const to = desktop;
        ShellState.askPick(to, AppTags.apps.filter(a => !(AppTags.tags[a.id] ?? []).includes(to)).map(a => ({
            value: a.id, label: a.name, hint: (AppTags.tags[a.id] ?? []).join(", ") || I18n.t("EVERYWHERE")
        })), "", id => AppTags.toggle(id, to));
    }

    Flow {
        width: parent.width
        spacing: 8
        Repeater {
            model: [""].concat(AppTags.desktops)
            CcButton {
                required property string modelData
                text: modelData || I18n.t("ALL_APPS")
                primary: root.desktop === modelData
                onClicked: { root.adding = ""; root.desktop = modelData; }
            }
        }
    }
    CcField {
        width: parent.width
        placeholder: I18n.t("SEARCH_APP")
        onTextChanged: root.query = text
    }
    CcCard {
        width: parent.width
        hint: root.desktop === "" ? I18n.t("APPS_PER_DESKTOP_HINT") : I18n.t("DESKTOP_APPS_HINT", [root.desktop])
        CcRow {
            visible: root.desktop !== ""
            icon: "󰐕"
            label: I18n.t("ADD_APP")
            clickable: true
            onClicked: root.askApp()
        }
        Text {
            visible: AppTags.failed
            width: parent.width
            topPadding: 8
            bottomPadding: 8
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignLeft
            text: I18n.t("APP_TAGS_FAILED")
            color: Theme.bad
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 1
        }
        Text {
            visible: root.found.length === 0 && (root.query !== "" || root.desktop !== "")
            width: parent.width
            topPadding: 14
            bottomPadding: 14
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: root.query !== "" ? I18n.t("NO_APP_FOUND") : I18n.t("DESKTOP_APPS_EMPTY", [root.desktop])
            color: Theme.fgDim
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 1
        }
        Repeater {
            model: root.found
            Item {
                id: row
                required property var modelData
                required property int index
                readonly property var tags: AppTags.tags[modelData.id] ?? []
                readonly property var others: AppTags.desktops.filter(d => !tags.includes(d))
                readonly property bool adding: root.adding === modelData.id && others.length > 0
                z: adding ? 10 : 0
                width: parent.width
                height: Math.max(Theme.touch ? 58 : 50, chips.height + 16, more.height + 16)

                IconImage {
                    id: appIcon
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    implicitSize: 26
                    source: Quickshell.iconPath(row.modelData.icon, "application-x-executable")
                }
                Column {
                    anchors.left: appIcon.right
                    anchors.leftMargin: 12
                    anchors.right: chips.left
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    Text {
                        width: parent.width
                        text: row.modelData.name
                        horizontalAlignment: Text.AlignLeft
                        elide: Text.ElideRight
                        color: Theme.fg
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize
                    }
                    Text {
                        visible: row.tags.length === 0
                        width: parent.width
                        text: I18n.t("EVERYWHERE")
                        horizontalAlignment: Text.AlignLeft
                        elide: Text.ElideRight
                        color: Theme.fgDim
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize - 2
                    }
                }
                MouseArea {
                    id: more
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    visible: row.others.length > 0
                    width: visible ? height : 0
                    height: Theme.touch ? 42 : 34
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.adding = row.modelData.id
                    Rectangle {
                        anchors.fill: parent
                        radius: height / 2
                        color: more.containsMouse ? Theme.surfaceHi : Theme.surface
                        border.width: 1
                        border.color: row.adding ? Theme.accent : Theme.border
                    }
                    Text {
                        anchors.centerIn: parent
                        text: "󰐕"
                        color: row.adding ? Theme.accent : Theme.fg
                        font.family: Theme.iconFont
                        font.pixelSize: Theme.fontSize + 1
                    }
                }
                Flow {
                    id: chips
                    anchors.right: more.left
                    anchors.rightMargin: more.visible ? 6 : 0
                    anchors.verticalCenter: parent.verticalCenter
                    // As wide as its chips, on several lines past 60 % of the row
                    width: Math.min(measure.width, row.width * 0.6)
                    spacing: 6
                    Repeater {
                        model: row.tags
                        CcButton {
                            required property string modelData
                            text: modelData + "  ✕"
                            primary: true
                            onClicked: AppTags.toggle(row.modelData.id, modelData)
                        }
                    }
                }
                Row {
                    id: measure
                    visible: false
                    spacing: 6
                    Repeater {
                        model: row.tags
                        CcButton { required property string modelData; text: modelData + "  ✕" }
                    }
                }
                // A click anywhere else closes the menu
                MouseArea {
                    visible: row.adding
                    z: 1
                    x: -5000; y: -10000
                    width: 10000; height: 20000
                    onClicked: root.adding = ""
                }
                Rectangle {
                    id: menu
                    visible: row.adding
                    z: 2
                    // The last rows open it upwards, there is no room under them
                    readonly property bool up: root.found.length - row.index <= row.others.length
                    anchors.right: more.right
                    y: up ? more.y - height - 6 : more.y + more.height + 6
                    width: Math.max(150, choices.childrenRect.width + 12)
                    height: choices.height + 12
                    radius: Theme.radius
                    color: Theme.oled ? "#0b0b10" : "#1b1c28"    // opaque, like the confirmation window
                    border.width: 1
                    border.color: Theme.border
                    Column {
                        id: choices
                        x: 6; y: 6
                        Repeater {
                            model: row.adding ? row.others : []
                            MouseArea {
                                id: choice
                                required property string modelData
                                width: Math.max(138, choiceName.implicitWidth + 24)
                                height: Theme.touch ? 46 : 36
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.add(row.modelData.id, modelData)
                                Rectangle {
                                    anchors.fill: parent
                                    radius: Theme.radius - 6
                                    color: Theme.surfaceHi
                                    visible: choice.containsMouse
                                }
                                Text {
                                    id: choiceName
                                    anchors.left: parent.left
                                    anchors.leftMargin: 12
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: choice.modelData
                                    color: Theme.fg
                                    font.family: Theme.font
                                    font.pixelSize: Theme.fontSize
                                }
                            }
                        }
                    }
                }
                Rectangle {
                    visible: row.index < root.found.length - 1
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: 1
                    color: Theme.border
                }
            }
        }
    }
}
