import QtQuick
import Quickshell
import Quickshell.Io

// Centre de contrôle : tous les réglages du PC et du DE dans une fenêtre en verre
// gérée par le gestionnaire de fenêtres (Hyprland : déplaçable, redimensionnable, épinglable).
//   Super + I   |   qs ipc call control open <page>   |   icône dans la barre   |   menus
FloatingWindow {
    id: win

    readonly property bool open: ShellState.controlOpen
    title: I18n.t("SETTINGS")
    implicitWidth: 1240
    implicitHeight: 800
    color: "transparent"

    // Pages : groupe, identifiant, icône, libellé, mots-clés pour la recherche, fichier
    readonly property var allPages: [
        { group: "CONNECTIONS", id: "reseau", icon: "󰖩", label: "NET_INTERNET", file: "CcNetwork", kw: "KW_NET" },
        { group: "CONNECTIONS", id: "bluetooth", icon: "󰂯", label: "BLUETOOTH", file: "CcBluetooth", kw: "KW_BLUETOOTH" },
        { group: "CONNECTIONS", id: "telephone", icon: "󰏲", label: "MY_PHONE", file: "CcPhone", kw: "KW_PHONE" },
        { group: "CONNECTIONS", id: "imprimantes", icon: "󰐪", label: "PRINTERS", file: "CcPrinters", kw: "KW_PRINTERS" },
        { group: "CUSTOMIZATION", id: "apparence", icon: "󰏘", label: "APPEARANCE", file: "CcAppearance", kw: "KW_APPEARANCE" },
        { group: "CUSTOMIZATION", id: "fond", icon: "󰸉", label: "WALLPAPER", file: "CcWallpaper", kw: "KW_WALLPAPER" },
        { group: "CUSTOMIZATION", id: "animations", icon: "󰖌", label: "ANIMATIONS", file: "CcAnimations", kw: "KW_ANIMATIONS" },
        { group: "CUSTOMIZATION", id: "fenetres", icon: "󰖯", label: "WIN", file: "CcWindows", kw: "KW_WIN" },
        { group: "CUSTOMIZATION", id: "barre", icon: "󰍜", label: "BAR", file: "CcBar", kw: "KW_BAR" },
        { group: "CUSTOMIZATION", id: "notifications", icon: "󰂚", label: "NOTIFS", file: "CcNotifications", kw: "KW_NOTIFICATIONS" },
        { group: "HARDWARE", id: "son", icon: "󰕾", label: "SOUND", file: "CcSound", kw: "KW_SOUND" },
        { group: "HARDWARE", id: "ecran", icon: "󰍹", label: "SCREEN", file: "CcDisplay", kw: "KW_SCREEN", more: "KW_OLED" },
        { group: "HARDWARE", id: "energie", icon: "󰁹", label: "POWER_BATTERY", file: "CcPower", kw: "KW_POWER" },
        { group: "HARDWARE", id: "clavier", icon: "󰌌", label: "KBD", file: "CcKeyboard", kw: "KW_KBD" },
        { group: "HARDWARE", id: "souris", icon: "󰍽", label: "MOUSE_TOUCHPAD", file: "CcMouse", kw: "KW_MOUSE" },
        { group: "HARDWARE", id: "tablette", icon: "󰓶", label: "TABLET_TOUCH", file: "CcTablet", kw: "KW_TABLET", needsTablet: true },
        { group: "SYSTEM", id: "applications", icon: "󰀻", label: "APPS", file: "CcApps", kw: "KW_APPS" },
        { group: "SYSTEM", id: "region", icon: "󰗊", label: "REGION_LANG", file: "CcRegion", kw: "KW_REGION" },
        { group: "SYSTEM", id: "date", icon: "󰥔", label: "DATE_TIME", file: "CcDateTime", kw: "KW_DATE" },
        { group: "SYSTEM", id: "comptes", icon: "󰀄", label: "USERS", file: "CcUsers", kw: "KW_USERS" },
        { group: "SYSTEM", id: "identite", icon: "󰈷", label: "FACE_FINGERPRINT", file: "CcIdentity", kw: "KW_FACE_FINGER", needsIdentity: true },
        { group: "SYSTEM", id: "securite", icon: "󰒃", label: "SECURITY_PRIVACY", file: "CcPrivacy", kw: "KW_SECURITY" },
        { group: "SYSTEM", id: "distance", icon: "󰢹", label: "REMOTE_ACCESS", file: "CcRemote", kw: "KW_REMOTE" },
        { group: "SYSTEM", id: "stockage", icon: "󰋊", label: "STORAGE", file: "CcStorage", kw: "KW_STORAGE" },
        { group: "SYSTEM", id: "majs", icon: "󰚰", label: "UPDATES", file: "CcUpdates", kw: "KW_UPDATES" },
        { group: "SYSTEM", id: "accessibilite", icon: "󰖽", label: "ACCESSIBILITY", file: "CcAccessibility", kw: "KW_ACCESSIBILITY" },
        { group: "SYSTEM", id: "raccourcis", icon: "󰌓", label: "SHORTCUTS", file: "CcShortcuts", kw: "KW_SHORTCUTS" },
        { group: "SYSTEM", id: "custom", icon: "󰢱", label: "CUSTOM_LUA", file: "CcCustom", kw: "KW_CUSTOM" },
        { group: "SYSTEM", id: "systeme", icon: "󰋼", label: "SYSTEM_ABOUT", file: "CcAbout", kw: "KW_SYSTEM" }
    ]
    readonly property var pages: allPages.filter(p => (!p.needsTablet || Tablet.supported) && (!p.needsIdentity || Biometrics.supported))
    readonly property var page: pages.find(p => p.id === ShellState.controlPage) ?? pages[0]

    property string query: ""
    readonly property var results: {
        const q = query.trim().toLowerCase();
        if (q === "") return pages;
        return pages.filter(p => (I18n.t(p.label) + " " + p.label + " " + p.kw + " " + I18n.t(p.kw) + (p.more ? " " + I18n.t(p.more) : "")).toLowerCase().includes(q));
    }

    visible: open || card.opacity > 0.01

    onClosed: if (ShellState.controlOpen) {
        ShellState.pick = null;
        ShellState.confirm = null;
        ShellState.controlOpen = false;
    }
    onOpenChanged: if (open) { query = ""; searchField.text = ""; focusTimer.restart(); }
    Timer {
        id: focusTimer
        interval: 60
        onTriggered: {
            if (Terminal.open && Terminal.running) termPanel.focusInput();
            else searchField.input.forceActiveFocus();
        }
    }

    // qs ipc call control open <page> | toggle | close
    IpcHandler {
        target: "control"
        function open(page: string): void { ShellState.openControl(page); }
        function toggle(): void { if (ShellState.controlOpen) win.close(); else ShellState.openControl(""); }
        function close(): void { win.close(); }
    }

    function close(): void {
        ShellState.pick = null;
        ShellState.confirm = null;
        ShellState.controlOpen = false;
    }

    Glass {
        id: card
        strong: true
        framed: true
        anchors.fill: parent
        LayoutMirroring.enabled: I18n.rtl
        LayoutMirroring.childrenInherit: true

        opacity: win.open ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.med; easing.type: Easing.OutCubic } }

        Keys.onEscapePressed: win.close()

        // ---- Barre latérale -------------------------------------------------
        Item {
            id: side
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: Theme.touch ? 310 : 280

            Rectangle {
                anchors.fill: parent
                anchors.margins: 8
                radius: Theme.radius
                color: Qt.rgba(1, 1, 1, 0.03)
            }

            Row {
                id: brand
                anchors.left: parent.left
                anchors.leftMargin: 22
                y: 22
                spacing: 10
                Rectangle {
                    width: 34; height: 34; radius: 17
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: Theme.accent }
                        GradientStop { position: 1; color: Theme.accent2 }
                    }
                    Text { anchors.centerIn: parent; text: "󰒓"; color: Theme.accentInk; font.family: Theme.iconFont; font.pixelSize: 17 }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: I18n.t("SETTINGS")
                    color: Theme.fg
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize + 3
                    font.weight: Font.DemiBold
                }
            }

            CcField {
                id: searchField
                anchors.top: brand.bottom
                anchors.topMargin: 16
                x: 18
                width: parent.width - 36
                placeholder: "󰍉  " + I18n.t("SEARCH_SETTING")
                input.onTextChanged: win.query = input.text
                onAccepted: if (win.results.length > 0) ShellState.controlPage = win.results[0].id
                input.Keys.onEscapePressed: { if (input.text !== "") input.text = ""; else win.close(); }
            }

            ListView {
                id: nav
                anchors.top: searchField.bottom
                anchors.topMargin: 12
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 14
                x: 14
                width: parent.width - 28
                clip: true
                spacing: 2
                boundsBehavior: Flickable.StopAtBounds
                model: win.results
                section.property: "group"
                section.delegate: Text {
                    required property string section
                    width: nav.width
                    visible: win.query === ""
                    height: visible ? implicitHeight : 0
                    topPadding: 12
                    bottomPadding: 4
                    leftPadding: 10
                    text: I18n.t(section).toUpperCase()
                    color: Theme.fgDim
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize - 3
                    font.weight: Font.DemiBold
                    font.letterSpacing: 1
                }
                delegate: MouseArea {
                    id: item
                    required property var modelData
                    readonly property bool current: modelData.id === win.page.id
                    width: nav.width
                    height: Theme.touch ? 48 : 40
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: ShellState.controlPage = modelData.id

                    Rectangle {
                        anchors.fill: parent
                        radius: height / 2
                        color: item.current ? Theme.accentSoft : Theme.surfaceHi
                        border.width: item.current ? 1 : 0
                        border.color: Theme.accentLine
                        opacity: item.current || item.containsMouse ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Theme.fast } }
                    }
                    Text {
                        id: navIcon
                        anchors.left: parent.left
                        anchors.leftMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        text: item.modelData.icon
                        color: item.current ? Theme.accent : Theme.fg
                        font.family: Theme.iconFont
                        font.pixelSize: 16
                    }
                    Text {
                        anchors.left: navIcon.right
                        anchors.leftMargin: 12
                        anchors.right: parent.right
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        text: I18n.t(item.modelData.label)
                        horizontalAlignment: Text.AlignLeft   // explicit: Latin names would not follow a mirrored layout
                        elide: Text.ElideRight
                        color: Theme.fg
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize - 1
                        font.weight: item.current ? Font.DemiBold : Font.Normal
                    }
                }
                Text {
                    visible: win.results.length === 0
                    width: nav.width
                    topPadding: 20
                    horizontalAlignment: Text.AlignHCenter
                    text: I18n.t("NO_SETTING_FOUND")
                    color: Theme.fgDim
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize - 1
                }
            }
        }

        // ---- Contenu ----------------------------------------------------------
        Item {
            id: content
            anchors.left: side.right
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom

            Row {
                id: titleRow
                // Anchored, not placed by x: the mirrored languages need it on the other side
                anchors.left: parent.left
                anchors.leftMargin: 28
                y: 24
                spacing: 12
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: win.page.icon
                    color: Theme.accent
                    font.family: Theme.iconFont
                    font.pixelSize: 24
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: I18n.t(win.page.label)
                    color: Theme.fg
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize + 9
                    font.weight: Font.DemiBold
                }
            }

            // Fermer
            MouseArea {
                id: closeBtn
                anchors.right: parent.right
                anchors.rightMargin: 18
                y: 20
                width: 38
                height: 38
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: win.close()
                Rectangle {
                    anchors.fill: parent
                    radius: 19
                    color: closeBtn.containsMouse ? Theme.surfaceHi : "transparent"
                }
                Text { anchors.centerIn: parent; text: "󰅖"; color: Theme.fg; font.family: Theme.iconFont; font.pixelSize: 18 }
            }

            Flickable {
                id: flick
                anchors.top: titleRow.bottom
                anchors.topMargin: 18
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 28
                anchors.rightMargin: 28
                contentHeight: pageWrap.height + 28
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Item {
                    id: pageWrap
                    width: flick.width
                    height: loader.height
                    property real flipAngle: 0
                    property real slide: 0
                    transform: [Translate { y: pageWrap.slide }, Rotation {
                        origin.x: pageWrap.width / 2
                        // Pivot inside the visible area: long pages would otherwise be skewed by the perspective
                        origin.y: Math.min(pageWrap.height, flick.height) / 2
                        axis { x: 0; y: 1; z: 0 }
                        angle: pageWrap.flipAngle
                    }]

                    Loader {
                        id: loader
                        width: parent.width
                        asynchronous: false
                        source: win.open || card.opacity > 0.01 ? Qt.resolvedUrl(win.page.file + ".qml") : ""
                        onLoaded: {
                            flick.contentY = 0;
                            pageWrap.opacity = 0;
                            pageWrap.slide = 10;
                            pageWrap.flipAngle = -90;
                            appear.restart();
                            flipAnim.restart();
                        }
                    }
                }
                // Animates the wrapper, never loader.item: it is destroyed on every page change,
                // and a spring still holding the old item crashes the shell
                ParallelAnimation {
                    id: appear
                    NumberAnimation { target: pageWrap; property: "opacity"; to: 1; duration: Theme.med; easing.type: Easing.OutCubic }
                    SpringAnimation { target: pageWrap; property: "slide"; to: 0; spring: 4 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk); epsilon: 0.3 }
                }
                NumberAnimation {
                    id: flipAnim
                    target: pageWrap
                    property: "flipAngle"
                    from: -90
                    to: 0
                    duration: Math.round(Theme.slow * 0.9)
                    easing.type: Easing.OutCubic
                }
            }
        }

        // Mini terminal intégré : mises à jour, installations, commandes interactives
        TerminalPanel {
            id: termPanel
            z: 15
            anchors.left: side.right
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            anchors.bottomMargin: 16
            height: Math.min(Math.round(300 * Theme.ts), Math.max(180, parent.height * 0.55))
        }

        CcPicker { anchors.fill: parent; z: 20 }
        ConfirmDialog { host: "control"; anchors.fill: parent; z: 21 }
    }
}
