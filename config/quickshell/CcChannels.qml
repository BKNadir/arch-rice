import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

// Sound channels: each has its apps, and two volumes (what is heard here, what goes out in the mix).
Column {
    id: root
    property bool pageActive: true
    property var outputs: []            // the devices of the PC (nodes)
    property var inputs: []
    property var nameOf: n => n.description
    property string renaming: ""
    spacing: 16

    function addApp(ch: var): void {
        const all = Channels.choices(ch.id);
        ShellState.askPick(ch.name, all.map(a => ({ value: a.id, label: a.name,
            hint: [a.rank === 0 ? I18n.t("PLAYING_NOW") : ""].concat(Channels.placeOf(a.id, a.kind).map(c => Channels.list.find(x => x.id === c)?.name ?? "")).filter(t => t !== "").join(" · ") })),
            "", id => Channels.put(all.find(a => a.id === id), ch.id));
    }
    // The kinds that have no channel yet, or one of one's own
    function addChannel(): void {
        const left = Object.keys(Channels.kinds).filter(k => !Channels.list.some(c => c.kind === k));
        const own = () => Channels.add([{ name: I18n.t("CHANNEL_X", [Channels.list.length + 1]), icon: "󰕾" }]);
        if (left.length === 0) { own(); return; }
        ShellState.askPick(I18n.t("CHANNELS"), left.map(k => ({ value: k, label: I18n.t(Channels.kinds[k].name), hint: I18n.t("AUTO") })).concat([{ value: "", label: I18n.t("CHANNEL_CUSTOM") }]), "-",
            k => k === "" ? own() : Channels.addKinds([k]));
    }
    function switchAuto(ch: var): void {
        if (Channels.autoOf(ch) !== "") { Channels.edit(ch.id, { auto: "" }); return; }
        if (Channels.kinds[ch.kind]) { Channels.edit(ch.id, { auto: ch.kind }); return; }
        ShellState.askPick(ch.name, Object.keys(Channels.kinds).filter(k => k !== "system" || !Channels.autoChannels.system)
            .map(k => ({ value: k, label: I18n.t(Channels.kinds[k].name) })), "", k => Channels.edit(ch.id, { auto: k }));
    }
    function addDevice(ch: var, kind: string): void {
        const left = root[kind].filter(n => !(ch[kind] ?? []).includes(n.name));
        ShellState.askPick(ch.name, left.map(n => ({ value: n.name, label: root.nameOf(n) })), "",
            name => Channels.edit(ch.id, { [kind]: (ch[kind] ?? []).concat([name]) }));
    }
    // A device that is not plugged in keeps its place
    function devices(ch: var, kind: string): var {
        return (ch[kind] ?? []).map(name => {
            const n = root[kind].find(x => x.name === name);
            return { key: name, name: n ? root.nameOf(n) : name.split(".").pop().replace(/_+/g, " "), missing: !n };
        });
    }

    component Round: MouseArea {
        id: round
        property string icon: ""
        width: 26
        height: 26
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        opacity: enabled ? 1 : 0.35
        Rectangle { anchors.fill: parent; radius: 13; color: round.containsMouse ? Theme.accentSoft : Theme.surfaceHi }
        Text { anchors.centerIn: parent; text: round.icon; color: round.containsMouse ? Theme.accent : Theme.fg; font.family: Theme.iconFont; font.pixelSize: 15 }
    }

    // A list with a minus on each and a plus at the end
    component Picks: Item {
        id: picks
        property string icon: ""
        property string label: ""
        property string none: ""
        property var items: []
        property bool more: true
        signal add()
        signal take(string key)
        width: parent.width
        height: Math.max(36, flow.height + 8)
        Text { y: 9; text: picks.icon; color: Theme.accent; font.family: Theme.iconFont; font.pixelSize: 17 }
        Text { x: 40; y: 10; width: 146; text: picks.label; color: Theme.fgDim; elide: Text.ElideRight; font.family: Theme.font; font.pixelSize: Theme.fontSize - 1 }
        Flow {
            id: flow
            x: 190
            y: 5
            width: parent.width - 190
            spacing: 6
            Text {
                visible: picks.items.length === 0 && picks.none !== ""
                height: 26
                verticalAlignment: Text.AlignVCenter
                rightPadding: 4
                text: picks.none
                color: Theme.fgDim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 1
            }
            Repeater {
                model: picks.items
                delegate: Rectangle {
                    id: chip
                    required property var modelData
                    width: Math.min(chipText.implicitWidth, 240) + 42
                    height: 26
                    radius: 13
                    color: Theme.surfaceHi
                    opacity: modelData.missing ? 0.5 : 1
                    Text {
                        id: chipText
                        x: 12
                        width: Math.min(implicitWidth, 240)
                        anchors.verticalCenter: parent.verticalCenter
                        text: chip.modelData.name
                        elide: Text.ElideRight
                        color: Theme.fg
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize - 1
                    }
                    Round { anchors.right: parent.right; icon: "󰍴"; onClicked: picks.take(chip.modelData.key) }
                }
            }
            Round { icon: "󰐕"; enabled: picks.more; onClicked: picks.add() }
        }
    }

    component Volume: Row {
        id: line
        property var node: null
        property string icon: ""
        property string label: ""
        readonly property bool muted: node?.audio?.muted ?? false
        width: parent.width
        height: 34
        spacing: 10
        enabled: node !== null
        opacity: node ? 1 : 0.45

        MouseArea {
            width: 30
            height: parent.height
            cursorShape: Qt.PointingHandCursor
            onClicked: line.node.audio.muted = !line.muted
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: line.muted ? "󰝟" : line.icon
                color: line.muted ? Theme.fgDim : Theme.accent
                font.family: Theme.iconFont
                font.pixelSize: 17
            }
        }
        Text {
            width: 150
            anchors.verticalCenter: parent.verticalCenter
            text: line.label
            color: Theme.fgDim
            elide: Text.ElideRight
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 1
        }
        Slider {
            width: line.width - 30 - 150 - 48 - 30
            anchors.verticalCenter: parent.verticalCenter
            value: line.node?.audio?.volume ?? 0
            dimmed: line.muted
            onMoved: v => { if (line.node?.audio) line.node.audio.volume = v; }
        }
        Text {
            width: 48
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignRight
            text: Math.round((line.node?.audio?.volume ?? 0) * 100) + "%"
            color: Theme.fg
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
        }
    }

    CcCard {
        width: root.width
        title: I18n.t("CHANNELS")
        hint: I18n.t("CHANNELS_HINT") + (Channels.on ? "\n" + I18n.t("CHANNEL_AUTO_HINT_X", [I18n.t("SYSTEM")]) + "\n" + I18n.t("CHANNEL_INPUTS_HINT") : "")

        CcRow {
            visible: Channels.list.length === 0
            icon: "󰺢"
            label: I18n.t("CHANNELS_START")
            hint: Object.keys(Channels.kinds).map(k => I18n.t(Channels.kinds[k].name)).join(" · ")
            separator: false
            CcButton {
                primary: true
                text: I18n.t("CREATE")
                onClicked: Channels.addKinds(Object.keys(Channels.kinds))
            }
        }

        CcRow {
            visible: Channels.list.length > 0
            icon: "󰺢"
            label: I18n.t("CHANNELS_VIRTUAL")
            hint: Channels.on ? "" : I18n.t("CHANNELS_OFF_HINT")
            separator: Channels.on
            Toggle { checked: Channels.on; onToggled: Channels.turn(!Channels.on) }
        }

        Repeater {
            model: Channels.on ? Channels.list : []
            delegate: Column {
                id: channel
                required property var modelData
                readonly property var ch: modelData
                readonly property bool naming: root.renaming === ch.id
                width: parent.width
                topPadding: 6
                bottomPadding: 8

                Item {
                    width: parent.width
                    height: 44
                    Text { anchors.verticalCenter: parent.verticalCenter; text: channel.ch.icon ?? "󰕾"; color: Theme.accent; font.family: Theme.iconFont; font.pixelSize: 19 }
                    // A click on the name changes it
                    Text {
                        id: nameText
                        x: 40
                        visible: !channel.naming
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, parent.width - 100 - autoChip.width - (defaultTag.visible ? defaultTag.width + 10 : 0))
                        text: channel.ch.name
                        elide: Text.ElideRight
                        color: Theme.fg
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize + 1
                        font.weight: Font.DemiBold
                        MouseArea { anchors.fill: parent; cursorShape: Qt.IBeamCursor; onClicked: root.renaming = channel.ch.id }
                    }
                    // Where the apps go that have no other channel
                    Text {
                        id: defaultTag
                        visible: !channel.naming && Channels.autoChannels.system === channel.ch.id
                        anchors.left: nameText.right
                        anchors.leftMargin: 6
                        anchors.baseline: nameText.baseline
                        text: "(" + I18n.t("DEFAULT").toLowerCase() + ")"
                        color: Theme.fgDim
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize
                    }
                    CcField {
                        x: 28
                        visible: channel.naming
                        anchors.verticalCenter: parent.verticalCenter
                        onVisibleChanged: if (visible) { text = channel.ch.name; input.forceActiveFocus(); input.selectAll(); }
                        onAccepted: t => { root.renaming = ""; if (t.trim() !== "" && t.trim() !== channel.ch.name) Channels.edit(channel.ch.id, { name: t.trim() }); }
                    }
                    // Auto mode: the apps of this kind come by themselves
                    MouseArea {
                        id: autoChip
                        readonly property string kind: Channels.autoOf(channel.ch)
                        visible: !channel.naming
                        enabled: !Channels.isSystem(channel.ch)
                        anchors.right: parent.right
                        anchors.rightMargin: 36
                        anchors.verticalCenter: parent.verticalCenter
                        width: autoText.implicitWidth + 24
                        height: 26
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.switchAuto(channel.ch)
                        Rectangle { anchors.fill: parent; radius: 13; color: autoChip.kind !== "" ? Theme.accentSoft : Theme.surfaceHi; opacity: autoChip.containsMouse ? 0.8 : 1 }
                        Text {
                            id: autoText
                            anchors.centerIn: parent
                            readonly property string kindName: autoChip.kind !== "" ? I18n.t(Channels.kinds[autoChip.kind].name) : ""
                            text: kindName !== "" && kindName !== channel.ch.name ? I18n.t("AUTO_X", [kindName]) : I18n.t("AUTO")
                            color: autoChip.kind !== "" ? Theme.accent : Theme.fgDim
                            font.family: Theme.font
                            font.pixelSize: Theme.fontSize - 1
                        }
                    }
                    Round {
                        visible: !Channels.isSystem(channel.ch)
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        icon: "󰍴"
                        onClicked: ShellState.askConfirm(I18n.t("CHANNEL_DELETE_ASK_X", [channel.ch.name]), I18n.t("CHANNEL_DELETE_HINT"), I18n.t("DELETE"), () => Channels.remove(channel.ch.id))
                    }
                }
                // What is playing in the channel
                Rectangle {
                    width: parent.width
                    height: 4
                    radius: 2
                    color: Theme.surfaceHi
                    PwNodePeakMonitor { id: peak; node: Channels.node(channel.modelData.id); enabled: root.pageActive && node !== null }
                    Rectangle {
                        height: parent.height
                        width: parent.width * Math.min(1, peak.peak ?? 0)
                        radius: 2
                        color: Theme.accent
                        Behavior on width { NumberAnimation { duration: 80 } }
                    }
                }
                Picks {
                    icon: "󰀻"
                    label: I18n.t("APPS")
                    items: Channels.appsOf(channel.ch.id)
                    onAdd: root.addApp(channel.ch)
                    onTake: key => Channels.take(key, channel.ch.id)
                }
                Picks {
                    icon: "󰓃"
                    label: I18n.t("CHANNEL_OUTPUTS")
                    none: I18n.t("CHANNEL_USUAL_OUTPUT")
                    items: root.devices(channel.ch, "outputs")
                    more: root.outputs.some(n => !(channel.ch.outputs ?? []).includes(n.name))
                    onAdd: root.addDevice(channel.ch, "outputs")
                    onTake: key => Channels.edit(channel.ch.id, { outputs: channel.ch.outputs.filter(n => n !== key) })
                }
                Picks {
                    icon: "󰍬"
                    label: I18n.t("CHANNEL_INPUTS")
                    none: channel.ch.id === Channels.micChannel && !root.inputs.some(n => Channels.list.some(c => (c.inputs ?? []).includes(n.name))) ? I18n.t("CHANNEL_USUAL_INPUT") : ""
                    items: root.devices(channel.ch, "inputs")
                    more: root.inputs.some(n => !(channel.ch.inputs ?? []).includes(n.name))
                    onAdd: root.addDevice(channel.ch, "inputs")
                    onTake: key => Channels.edit(channel.ch.id, { inputs: channel.ch.inputs.filter(n => n !== key) })
                }
                Volume { node: Channels.node(channel.modelData.id + ".listen"); icon: "󰋋"; label: I18n.t("CHANNEL_HEARD") }
                Volume { node: Channels.node(channel.modelData.id + ".stream"); icon: "󰐻"; label: Channels.conf.mixName ?? "Mix" }
                Rectangle { width: parent.width; height: 1; color: Theme.border }
            }
        }

        Item {
            visible: Channels.on
            width: parent.width
            height: 46
            Round {
                anchors.centerIn: parent
                width: 60
                icon: "󰐕"
                onClicked: root.addChannel()
            }
        }
    }

    CcCard {
        width: root.width
        visible: Channels.on
        CcRow { icon: "󰐻"; label: Channels.conf.mixName ?? "Mix"; hint: I18n.t("MIX_HINT_X", [label]); separator: false }
    }
}
