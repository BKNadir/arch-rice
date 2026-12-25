import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Services.Notifications

// Serveur de notifications : cartes en verre en haut à droite.
// Arrivée en glissant avec rebond, départ en fondu, les autres cartes se recalent avec un ressort.
// Clic : fermer. Les notifications critiques restent jusqu'au clic. « Ne pas déranger » masque les autres.
Scope {
    id: root

    NotificationServer {
        id: server
        keepOnReload: false
        actionsSupported: true
        inlineReplySupported: true
        bodyMarkupSupported: true
        bodyHyperlinksSupported: false
        imageSupported: true
        persistenceSupported: true

        onNotification: n => {
            n.tracked = true;
            if (Settings.data.notifySound && !ShellState.dnd)
                NotifySound.play();
        }
    }

    property var replying: null      // the notification being answered

    PanelWindow {
        id: win
        Binding { when: Displays.mainScreen !== null; target: win; property: "screen"; value: Displays.mainScreen }
        WlrLayershell.keyboardFocus: root.replying !== null ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        anchors { top: true; right: true }
        exclusionMode: ExclusionMode.Ignore   // ne pas réserver d'espace : les fenêtres restent collées à la barre
        margins { top: Theme.gap; right: Theme.gap }
        implicitWidth: 400
        implicitHeight: 760
        color: "transparent"
        // Clickable: as far down as the cards go
        mask: Region { width: win.width; height: Math.ceil(cards.height) }
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "qs-notifications"

        // Not a ListView: with its own animation of the cards that leave, it kept one on screen now and then,
        // that no longer answered. Here a closed notification takes its card with it.
        Column {
            id: cards
            width: parent.width
            spacing: Theme.gap
            move: Transition {
                SpringAnimation { property: "y"; spring: 3.5 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) }
            }

            Repeater {
                model: server.trackedNotifications

                delegate: MouseArea {
                    id: notif
                    transform: Translate { id: slide }
                    ParallelAnimation {
                        id: arrival
                        running: true
                        NumberAnimation { target: notif; property: "opacity"; from: 0; to: 1; duration: Theme.med; easing.type: Easing.OutCubic }
                        NumberAnimation { target: slide; property: "x"; from: 420; to: 0; duration: Theme.slow * 1.4; easing.type: Easing.OutBack; easing.overshoot: 1.4 }
                    }
                    // It leaves first and is closed after: a timer does it, animations stop while the screen is off
                    property var after: null
                    function leave(then: var): void {
                        if (after) return;
                        after = then;
                        arrival.stop();
                        departure.start();
                        closing.start();
                    }
                    ParallelAnimation {
                        id: departure
                        NumberAnimation { target: notif; property: "opacity"; to: 0; duration: Theme.med; easing.type: Easing.InCubic }
                        NumberAnimation { target: slide; property: "x"; to: 120; duration: Theme.med; easing.type: Easing.InCubic }
                    }
                    Timer { id: closing; interval: Theme.med; onTriggered: notif.after() }

                    required property var modelData
                    readonly property bool critical: modelData.urgency === NotificationUrgency.Critical
                    readonly property bool hidden: ShellState.dnd && !critical
                    readonly property string iconSource: modelData.image !== "" ? modelData.image
                        : modelData.appIcon !== "" ? Quickshell.iconPath(modelData.appIcon, true) : ""

                    width: cards.width
                    height: hidden ? 0 : card.height
                    visible: !hidden
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    // A click does what the application gives as its "default" action, when it gives one.
                    readonly property var main: modelData.actions.find(a => a.identifier === "default") ?? null
                    readonly property var others: modelData.actions.filter(a => a.identifier !== "default" && a.identifier !== "inline-reply")
                    readonly property bool answering: root.replying === modelData
                    Component.onDestruction: if (answering) root.replying = null
                    onClicked: {
                        const n = modelData, action = main;
                        leave(() => {
                            if (action) action.invoke();
                            // Some ask to stay after their action: a click puts them away all the same
                            if (n?.tracked) n.dismiss();
                        });
                    }

                    Timer {
                        id: life
                        interval: notif.modelData.expireTimeout > 0
                            ? Math.min(Math.max(notif.modelData.expireTimeout * (notif.modelData.expireTimeout < 100 ? 1000 : 1), 2000), 15000)
                            : 6000
                        running: !notif.critical && !notif.containsMouse && !notif.hidden && !notif.answering && !notif.after
                        onTriggered: { const n = notif.modelData; notif.leave(() => n.expire()); }
                    }

                    Glass {
                        id: card
                        width: parent.width
                        height: content.implicitHeight + 28
                        radius: Theme.radiusLg - 4
                        strong: true
                        highlighted: notif.containsMouse
                        border.color: notif.critical ? Theme.bad : (notif.containsMouse ? Theme.borderHi : Theme.border)
                        scale: notif.pressed ? 0.97 : 1
                        Behavior on scale { SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }

                        // Barre de vie : se vide jusqu'à l'expiration
                        Rectangle {
                            anchors.left: parent.left
                            anchors.bottom: parent.bottom
                            anchors.leftMargin: 14
                            anchors.bottomMargin: 6
                            height: 2
                            radius: 1
                            color: Theme.accent
                            opacity: 0.6
                            visible: !notif.critical
                            width: (parent.width - 28) * progress.value
                            NumberAnimation {
                                id: progress
                                property real value: 1
                                target: progress
                                property: "value"
                                from: 1
                                to: 0
                                duration: life.interval
                                running: life.running
                                paused: running && notif.containsMouse
                            }
                        }

                        Row {
                            id: content
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 14
                            spacing: 12

                            Rectangle {
                                width: 40
                                height: 40
                                radius: 12
                                color: Theme.surface
                                IconImage {
                                    id: icon
                                    anchors.centerIn: parent
                                    visible: notif.iconSource !== ""
                                    implicitSize: 28
                                    source: notif.iconSource
                                }
                                Text {
                                    anchors.centerIn: parent
                                    visible: !icon.visible
                                    text: notif.critical ? "󰀦" : "󰂚"
                                    color: notif.critical ? Theme.bad : Theme.accent
                                    font.family: Theme.iconFont
                                    font.pixelSize: 20
                                }
                            }

                            Column {
                                width: parent.width - 52
                                spacing: 3

                                Row {
                                    width: parent.width
                                    Text {
                                        width: parent.width - when.implicitWidth
                                        elide: Text.ElideRight
                                        text: notif.modelData.appName || I18n.t("NOTIF")
                                        color: Theme.fgDim
                                        font.family: Theme.font
                                        font.pixelSize: Theme.fontSize - 3
                                        font.capitalization: Font.AllUppercase
                                        font.letterSpacing: 0.5
                                    }
                                    Text {
                                        id: when
                                        text: I18n.t("NOW")
                                        color: Theme.fgDim
                                        font.family: Theme.font
                                        font.pixelSize: Theme.fontSize - 3
                                    }
                                }

                                Text {
                                    width: parent.width
                                    elide: Text.ElideRight
                                    text: notif.modelData.summary
                                    color: Theme.fg
                                    font.family: Theme.font
                                    font.pixelSize: Theme.fontSize + 1
                                    font.weight: Font.DemiBold
                                }

                                Text {
                                    width: parent.width
                                    visible: text !== ""
                                    text: notif.modelData.body
                                    textFormat: Text.StyledText
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 5
                                    elide: Text.ElideRight
                                    color: Theme.fg
                                    opacity: 0.8
                                    font.family: Theme.font
                                    font.pixelSize: Theme.fontSize
                                }

                                Row {
                                    visible: notif.others.length > 0 || notif.modelData.hasInlineReply
                                    spacing: 6
                                    topPadding: 6

                                    CcButton {
                                        visible: notif.modelData.hasInlineReply
                                        height: 28
                                        text: I18n.t("REPLY")
                                        primary: notif.answering
                                        onClicked: root.replying = notif.answering ? null : notif.modelData
                                    }
                                    Repeater {
                                        model: notif.others

                                        delegate: MouseArea {
                                            id: act
                                            required property var modelData
                                            width: actLabel.implicitWidth + 24
                                            height: 28
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: modelData.invoke()

                                            Rectangle {
                                                anchors.fill: parent
                                                radius: 14
                                                color: act.containsMouse ? Theme.accent : Theme.surfaceHi
                                                Behavior on color { ColorAnimation { duration: Theme.med } }
                                            }
                                            Text {
                                                id: actLabel
                                                anchors.centerIn: parent
                                                text: act.modelData.text
                                                color: act.containsMouse ? Theme.accentInk : Theme.fg
                                                font.family: Theme.font
                                                font.pixelSize: Theme.fontSize - 1
                                            }
                                        }
                                    }
                                }
                                CcField {
                                    visible: notif.answering
                                    width: parent.width
                                    placeholder: I18n.t("REPLY")
                                    onVisibleChanged: if (visible) input.forceActiveFocus()
                                    Keys.onEscapePressed: root.replying = null
                                    onAccepted: answer => {
                                        if (answer.trim() === "") return;
                                        root.replying = null;
                                        notif.modelData.sendInlineReply(answer);
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
