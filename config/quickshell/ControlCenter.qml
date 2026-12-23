import QtQuick
import Quickshell
import Quickshell.Io

// Centre de contrôle : tous les réglages du PC et du DE dans une fenêtre en verre
// gérée par le gestionnaire de fenêtres (Hyprland : déplaçable, redimensionnable, épinglable).
//   Super + I   |   qs ipc call control open <page>   |   icône dans la barre   |   menus
FloatingWindow {
    id: win

    readonly property bool open: ShellState.controlOpen
    title: I18n.t("Réglages")
    implicitWidth: 1240
    implicitHeight: 800
    color: "transparent"

    // Pages : groupe, identifiant, icône, libellé, mots-clés pour la recherche, fichier
    readonly property var allPages: [
        { group: "Connexions", id: "reseau", icon: "󰖩", label: "Réseau et Internet", file: "CcNetwork", kw: "wifi wi-fi vpn tailscale zerotier openvpn wireguard ikev2 ipsec l2tp sstp pptp anyconnect headscale ip dns passerelle ethernet mode avion mac proxy internet connexion" },
        { group: "Connexions", id: "bluetooth", icon: "󰂯", label: "Bluetooth", file: "CcBluetooth", kw: "appareils souris clavier casque écouteurs appairer agent visibilité" },
        { group: "Connexions", id: "telephone", icon: "󰏲", label: "My Phone", file: "CcPhone", kw: "téléphone lier délier appairer microsoft compte code qr sms photos partage de connexion android" },
        { group: "Connexions", id: "imprimantes", icon: "󰐪", label: "Imprimantes", file: "CcPrinters", kw: "imprimante cups scanner impression" },
        { group: "Personnalisation", id: "apparence", icon: "󰏘", label: "Apparence", file: "CcAppearance", kw: "thème couleur accent verre transparence arrondis texte taille police icônes curseur gtk qt sombre" },
        { group: "Personnalisation", id: "fond", icon: "󰸉", label: "Fond d'écran", file: "CcWallpaper", kw: "fond d'écran image wallpaper galerie aléatoire" },
        { group: "Personnalisation", id: "animations", icon: "󰖌", label: "Animations", file: "CcAnimations", kw: "animations liquide rapide effets flou élastique wobble" },
        { group: "Personnalisation", id: "fenetres", icon: "󰖯", label: "Fenêtres", file: "CcWindows", kw: "fenêtres espacement marges bordures assombrir inactives" },
        { group: "Personnalisation", id: "barre", icon: "󰍜", label: "Barre", file: "CcBar", kw: "barre horloge secondes batterie pourcentage lecteur média zone de notification tray icônes glisser cacher" },
        { group: "Personnalisation", id: "oled", icon: "󰹑", label: "Écran OLED", file: "CcOled", kw: "oled noir marquage pixel décalage" },
        { group: "Personnalisation", id: "notifications", icon: "󰂚", label: "Notifications", file: "CcNotifications", kw: "notifications ne pas déranger historique silence" },
        { group: "Matériel", id: "son", icon: "󰕾", label: "Son", file: "CcSound", kw: "son volume sortie entrée micro microphone haut-parleurs casque application hdmi" },
        { group: "Matériel", id: "ecran", icon: "󰍹", label: "Écran", file: "CcDisplay", kw: "écran luminosité résolution échelle mise à l'échelle fréquence rotation éclairage nocturne lumière bleue moniteur" },
        { group: "Matériel", id: "energie", icon: "󰁹", label: "Énergie et batterie", file: "CcPower", kw: "batterie énergie profil performance économie veille mise en veille éteindre redémarrer santé autonomie inactivité" },
        { group: "Matériel", id: "clavier", icon: "󰌌", label: "Clavier", file: "CcKeyboard", kw: "clavier disposition azerty qwerty répétition délai verr num pavé numérique console" },
        { group: "Matériel", id: "souris", icon: "󰍽", label: "Souris et pavé tactile", file: "CcMouse", kw: "souris pavé tactile touchpad vitesse accélération défilement naturel tapoter clic" },
        { group: "Matériel", id: "tablette", icon: "󰓶", label: "Tablette et tactile", file: "CcTablet", kw: "tablette tactile rotation accéléromètre étalonnage clavier tactile stylet", needsTablet: true },
        { group: "Système", id: "applications", icon: "󰀻", label: "Applications", file: "CcApps", kw: "applications par défaut navigateur mail courriel lecteur vidéo musique images démarrage autostart" },
        { group: "Système", id: "region", icon: "󰗊", label: "Région et langue", file: "CcRegion", kw: "langue langage région formats date nombres monnaie locale traduction" },
        { group: "Système", id: "date", icon: "󰥔", label: "Date et heure", file: "CcDateTime", kw: "date heure fuseau horaire ntp synchronisation 24 heures horloge" },
        { group: "Système", id: "comptes", icon: "󰀄", label: "Utilisateurs", file: "CcUsers", kw: "utilisateur compte mot de passe groupes shell nom avatar sécurité trousseau keyring clé identifiant renommer" },
        { group: "Système", id: "securite", icon: "󰒃", label: "Sécurité et confidentialité", file: "CcPrivacy", kw: "sécurité confidentialité verrouillage pare-feu presse-papiers historique fichiers récents caméra micro" },
        { group: "Système", id: "stockage", icon: "󰋊", label: "Stockage", file: "CcStorage", kw: "stockage disque partitions espace cache corbeille nettoyage pacman" },
        { group: "Système", id: "majs", icon: "󰚰", label: "Mises à jour", file: "CcUpdates", kw: "mises à jour paquets pacman aur yay flatpak micrologiciel firmware" },
        { group: "Système", id: "accessibilite", icon: "󰖽", label: "Accessibilité", file: "CcAccessibility", kw: "accessibilité taille texte curseur animations réduire contraste clavier tactile" },
        { group: "Système", id: "raccourcis", icon: "󰌓", label: "Raccourcis", file: "CcShortcuts", kw: "raccourcis touches clavier super assigner personnaliser aide" },
        { group: "Système", id: "custom", icon: "󰢱", label: "Custom (Lua)", file: "CcCustom", kw: "custom lua scripts personnalisés features dossier pc spécifique" },
        { group: "Système", id: "systeme", icon: "󰋼", label: "Système et à propos", file: "CcAbout", kw: "système à propos nom d'hôte hostname processeur mémoire carte graphique noyau version modèle" }
    ]
    readonly property var pages: allPages.filter(p => !p.needsTablet || Tablet.supported)
    readonly property var page: pages.find(p => p.id === ShellState.controlPage) ?? pages[0]

    property string query: ""
    readonly property var results: {
        const q = query.trim().toLowerCase();
        if (q === "") return pages;
        return pages.filter(p => (I18n.t(p.label) + " " + p.label + " " + p.kw + " " + I18n.t(p.kw)).toLowerCase().includes(q));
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
                x: 22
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
                    text: I18n.t("Réglages")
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
                placeholder: "󰍉  " + I18n.t("Rechercher un réglage")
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
                    text: I18n.t("Aucun réglage trouvé")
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
                x: 28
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
