import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.Pipewire

// Panneau « Lecteur » : pochette, titre, progression, commandes, choix du lecteur.
Column {
    id: root

    readonly property var player: Media.player
    // Something to show: a player of this computer, one of the phone, or a mere sound.
    readonly property bool shown: player !== null || Media.phone !== null || Media.fallbackNode !== null
    spacing: 12

    function fmt(sec: real): string {
        if (!sec || sec < 0 || !isFinite(sec)) return "0:00";
        const m = Math.floor(sec / 60), s = Math.floor(sec % 60);
        return m + ":" + (s < 10 ? "0" : "") + s;
    }

    // La position MPRIS n'est pas poussée en continu : on la rafraîchit chaque seconde
    Timer {
        interval: 1000
        repeat: true
        running: root.player?.isPlaying ?? false
        triggeredOnStart: true
        onTriggered: root.player?.positionChanged()
    }

    PanelHeader { icon: "󰎈"; title: I18n.t("PLAYER") }

    // ---- Pochette + infos ----
    Item {
        width: root.width
        height: 116

        ClippingRectangle {
            id: art
            width: 116
            height: 116
            radius: Theme.radius
            color: Theme.surface

            Image {
                id: cover
                anchors.fill: parent
                source: Media.artUrl
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                visible: status === Image.Ready
                opacity: visible ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.slow } }
            }
            Text {
                anchors.centerIn: parent
                visible: cover.status !== Image.Ready
                text: "󰝚"
                color: Theme.accent
                font.family: Theme.iconFont
                font.pixelSize: 44
            }

            // Pulsation douce de la pochette pendant la lecture
            scale: Media.playing ? 1 : 0.94
            Behavior on scale { SpringAnimation { spring: 3 * Theme.sk; damping: Math.min(1, 0.25 * Theme.dk) } }
        }

        Column {
            anchors.left: art.right
            anchors.leftMargin: 16
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4

            Text {
                width: parent.width
                visible: text !== ""
                text: Media.source
                color: Theme.accent
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 3
                font.capitalization: Font.AllUppercase
                font.letterSpacing: 0.6
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                text: root.shown ? Media.title : I18n.t("NOTHING_PLAYING")
                color: root.shown ? Theme.fg : Theme.fgDim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize + 3
                font.weight: Font.DemiBold
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                visible: text !== "" && (root.shown)
                text: Media.artist
                color: Theme.fgDim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                visible: text !== ""
                text: root.player?.trackAlbum ?? ""
                color: Theme.fgDim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 2
                elide: Text.ElideRight
            }
            Item { width: 1; height: 2; visible: root.shown }
            Spectrum {
                width: parent.width
                visible: root.shown
            }
        }
    }

    // ---- Progression ----
    Column {
        width: root.width
        spacing: 2
        visible: (root.player?.lengthSupported ?? false) && (root.player?.length ?? 0) > 0

        Slider {
            width: parent.width
            value: root.player ? root.player.position / Math.max(1, root.player.length) : 0
            onMoved: v => { if (root.player?.canSeek) root.player.position = v * root.player.length; }
        }
        Item {
            width: parent.width
            height: 14
            Text {
                text: root.fmt(root.player?.position ?? 0)
                color: Theme.fgDim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 3
            }
            Text {
                anchors.right: parent.right
                text: root.fmt(root.player?.length ?? 0)
                color: Theme.fgDim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 3
            }
        }
    }

    // ---- The phone's progress. Shown only: the phone lets nobody choose the position from outside ----
    Column {
        id: phoneProgress
        readonly property var song: Phone.connected ? Phone.topics.media ?? null : null
        readonly property real length: song?.durationMs ?? 0
        property real now: Date.now()
        readonly property real position: Math.max(0, Math.min(length, (song?.positionMs ?? 0) + (song?.playing ? Math.max(0, now - song.at) : 0)))
        width: root.width
        spacing: 6
        // Bluetooth tells of one player only: not always the one shown.
        visible: Media.phone !== null && length > 0 && song.positionMs <= length
            && (song.title ?? "").trim() === (Media.phone.title ?? "").trim()

        Timer { interval: 500; repeat: true; triggeredOnStart: true; running: phoneProgress.visible; onTriggered: phoneProgress.now = Date.now() }
        Rectangle {
            width: parent.width
            height: 6
            radius: 3
            color: Theme.surfaceHi
            Rectangle {
                width: Math.max(parent.height, parent.width * phoneProgress.position / Math.max(1, phoneProgress.length))
                height: parent.height
                radius: 3
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: Theme.accent }
                    GradientStop { position: 1; color: Theme.accent2 }
                }
            }
        }
        Item {
            width: parent.width
            height: 14
            Text {
                text: root.fmt(phoneProgress.position / 1000)
                color: Theme.fgDim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 3
            }
            Text {
                anchors.right: parent.right
                text: root.fmt(phoneProgress.length / 1000)
                color: Theme.fgDim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 3
            }
        }
    }

    // ---- Commandes ----
    Row {
        visible: root.player !== null || Media.phone !== null
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 18

        component Ctrl: MouseArea {
            id: c
            property string icon: ""
            property bool big: false
            property bool can: true
            width: big ? 56 : 42
            height: width
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            opacity: can ? 1 : 0.35
            anchors.verticalCenter: parent.verticalCenter

            Rectangle {
                anchors.fill: parent
                radius: width / 2
                color: c.big ? "transparent" : (c.containsMouse ? Theme.surfaceHi : "transparent")
                gradient: c.big ? grad : null
                scale: c.pressed ? 0.88 : c.containsMouse ? 1.08 : 1
                Behavior on scale { SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.25 * Theme.dk) } }
                Gradient {
                    id: grad
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: Theme.accent }
                    GradientStop { position: 1; color: Theme.accent2 }
                }
            }
            Text {
                anchors.centerIn: parent
                text: c.icon
                color: c.big ? Theme.accentInk : Theme.fg
                font.family: Theme.iconFont
                font.pixelSize: c.big ? 26 : 20
            }
        }

        Ctrl {
            icon: (root.player?.shuffle ?? false) ? "󰒝" : "󰒞"
            can: root.player?.shuffleSupported ?? false
            onClicked: if (can) root.player.shuffle = !root.player.shuffle
        }
        Ctrl { icon: "󰒮"; can: Media.phone !== null || (root.player?.canGoPrevious ?? false); onClicked: Media.previous() }
        Ctrl { icon: Media.playing ? "󰏤" : "󰐊"; big: true; can: Media.phone !== null || (root.player?.canTogglePlaying ?? false); onClicked: Media.togglePlaying() }
        Ctrl { icon: "󰒭"; can: Media.phone !== null || (root.player?.canGoNext ?? false); onClicked: Media.next() }
        Ctrl {
            icon: "󰆍"
            can: root.player?.canRaise ?? false
            onClicked: { if (can) { root.player.raise(); ShellState.panel = ""; } }
        }
    }

    // ---- Application sans MPRIS : volume de son flux ----
    Column {
        visible: root.player === null && Media.phone === null && Media.fallbackNode !== null
        width: root.width
        spacing: 6

        Text {
            text: I18n.t("MEDIA_NO_CONTROLS")
            color: Theme.fgDim
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 2
            width: parent.width
            wrapMode: Text.Wrap
        }
        PwObjectTracker { objects: [Media.fallbackNode] }
        Slider {
            width: parent.width
            value: Media.fallbackNode?.audio?.volume ?? 0
            onMoved: v => { if (Media.fallbackNode?.audio) Media.fallbackNode.audio.volume = v; }
        }
    }

    // ---- Where the phone's music is heard ----
    PhoneSound {
        visible: Media.phone !== null && Phone.phone !== null
        anchors.horizontalCenter: parent.horizontalCenter
    }

    // ---- Choix du lecteur (si plusieurs) ----
    Flow {
        visible: Media.players.length + Phone.players.length > 1
        width: root.width
        spacing: 6

        Repeater {
            model: Media.players.concat(Phone.players.filter(p => p.key))
            delegate: MouseArea {
                id: chip
                required property var modelData
                readonly property bool remote: modelData.playing !== undefined      // one of the phone
                readonly property bool current: remote ? modelData.key === Media.phone?.key : modelData === Media.player
                width: chipText.implicitWidth + 24
                height: 28
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: remote ? Media.pickPhone(modelData.key) : Media.pick(modelData)

                Rectangle {
                    anchors.fill: parent
                    radius: 14
                    color: chip.current ? Theme.accentSoft : (chip.containsMouse ? Theme.surfaceHi : Theme.surface)
                    border.width: 1
                    border.color: chip.current ? Theme.accentLine : Theme.border
                    Behavior on color { ColorAnimation { duration: Theme.med } }
                }
                Text {
                    id: chipText
                    anchors.centerIn: parent
                    text: chip.remote ? (chip.modelData.playing ? "󰐊 " : "") + "󰄜 " + (chip.modelData.app ?? "")
                                      : (chip.modelData.isPlaying ? "󰐊 " : "") + (chip.modelData.identity || I18n.t("PLAYER"))
                    color: chip.current ? Theme.accent : Theme.fg
                    font.family: Theme.iconFont
                    font.pixelSize: Theme.fontSize - 2
                }
            }
        }
    }
}
