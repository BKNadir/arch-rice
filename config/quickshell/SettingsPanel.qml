import QtQuick
import Quickshell

// Panneau « Réglages » : paramètres principaux de l'interface (enregistrés dans settings.json).
Column {
    id: root

    readonly property var s: Settings.data
    spacing: 10

    // --- Composants locaux -------------------------------------------------
    component Section: Text {
        width: root.width
        topPadding: 8
        color: Theme.fgDim
        font.family: Theme.font
        font.pixelSize: Theme.fontSize - 2
        font.weight: Font.Bold
        font.capitalization: Font.AllUppercase
        font.letterSpacing: 0.6
    }

    component SwitchRow: Item {
        id: sw
        property string icon: ""
        property string label: ""
        property string hint: ""
        property bool checked: false
        signal toggled()
        width: root.width
        height: hint !== "" ? 46 : 36
        opacity: enabled ? 1 : 0.4
        Behavior on opacity { NumberAnimation { duration: Theme.med } }

        Text {
            id: swIcon
            anchors.left: parent.left
            anchors.leftMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            width: 22
            text: sw.icon
            color: Theme.fg
            font.family: Theme.iconFont
            font.pixelSize: 15
        }
        Column {
            anchors.left: swIcon.right
            anchors.leftMargin: 10
            anchors.right: tg.left
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            Text {
                width: parent.width
                elide: Text.ElideRight
                text: sw.label
                color: Theme.fg
                font.family: Theme.font
                font.pixelSize: Theme.fontSize
            }
            Text {
                width: parent.width
                visible: sw.hint !== ""
                elide: Text.ElideRight
                text: sw.hint
                color: Theme.fgDim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 3
            }
        }
        Toggle {
            id: tg
            anchors.right: parent.right
            anchors.rightMargin: 2
            anchors.verticalCenter: parent.verticalCenter
            checked: sw.checked
            onToggled: if (sw.enabled) sw.toggled()
        }
    }

    component SliderRow: Item {
        id: sr
        property string icon: ""
        property string label: ""
        property real value: 0        // 0..1
        property string valueText: ""
        signal moved(real v)
        width: root.width
        height: 52

        Text {
            id: srIcon
            anchors.left: parent.left
            anchors.leftMargin: 4
            anchors.top: parent.top
            anchors.topMargin: 4
            width: 22
            text: sr.icon
            color: Theme.fg
            font.family: Theme.iconFont
            font.pixelSize: 15
        }
        Text {
            anchors.left: srIcon.right
            anchors.leftMargin: 10
            anchors.verticalCenter: srIcon.verticalCenter
            text: sr.label
            color: Theme.fg
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 4
            anchors.verticalCenter: srIcon.verticalCenter
            text: sr.valueText
            color: Theme.fgDim
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 1
        }
        Slider {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 36
            anchors.rightMargin: 4
            anchors.bottom: parent.bottom
            value: sr.value
            onMoved: v => sr.moved(v)
        }
    }

    // --- En-tête -----------------------------------------------------------
    PanelHeader { icon: "󰒓"; title: "Réglages" }

    // --- Apparence ---------------------------------------------------------
    Section { text: "Apparence" }

    // Couleur d'accent : pastilles ; la sélection est entourée d'un anneau qui glisse
    Item {
        width: root.width
        height: 44

        readonly property real cell: width / Settings.accentNames.length
        readonly property int idx: Math.max(0, Settings.accentNames.indexOf(root.s.accent))

        Rectangle {
            id: ring
            width: 36
            height: 36
            radius: 18
            y: 4
            x: parent.cell * parent.idx + (parent.cell - width) / 2
            color: "transparent"
            border.width: 2
            border.color: Theme.fg
            Behavior on x { SpringAnimation { spring: 4 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }
        }

        Row {
            anchors.fill: parent
            Repeater {
                model: Settings.accentNames
                delegate: MouseArea {
                    id: dot
                    required property string modelData
                    width: parent.parent.cell
                    height: 44
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.s.accent = modelData

                    Rectangle {
                        anchors.centerIn: parent
                        width: 26
                        height: 26
                        radius: 13
                        scale: dot.containsMouse ? 1.15 : 1
                        Behavior on scale { SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.25 * Theme.dk) } }
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Settings.accents[dot.modelData][0] }
                            GradientStop { position: 1; color: Settings.accents[dot.modelData][1] }
                        }
                    }
                }
            }
        }
    }

    SliderRow {
        icon: "󰂵"
        label: "Opacité du verre"
        enabled: !root.s.oled
        opacity: enabled ? 1 : 0.4
        value: (root.s.transparency - 0.3) / 0.65
        valueText: Math.round(root.s.transparency * 100) + "%"
        onMoved: v => root.s.transparency = Math.round((0.3 + v * 0.65) * 100) / 100
    }

    SliderRow {
        icon: "󰢡"
        label: "Arrondis"
        value: (root.s.radius - 8) / 24
        valueText: root.s.radius + " px"
        onMoved: v => root.s.radius = Math.round(8 + v * 24)
    }

    SliderRow {
        icon: "󰛖"
        label: "Taille du texte"
        value: (root.s.textScale - 0.85) / 0.4
        valueText: Math.round(root.s.textScale * 100) + "%"
        onMoved: v => root.s.textScale = Math.round((0.85 + v * 0.4) * 20) / 20
    }

    // --- Effets ------------------------------------------------------------
    Section { text: "Animations et effets" }

    Segmented {
        width: root.width
        readonly property var modes: ["liquide", "rapide", "aucune"]
        options: [
            { icon: "󰖌", label: "Liquides" },
            { icon: "󱐋", label: "Rapides" },
            { icon: "󰜺", label: "Aucune" }
        ]
        currentIndex: Math.max(0, modes.indexOf(root.s.animations))
        onSelected: i => root.s.animations = modes[i]
    }

    SwitchRow {
        icon: "󰃟"
        label: "Effet verre (réfraction)"
        hint: "Flou avec réfraction derrière les surfaces"
        enabled: !root.s.oled
        checked: root.s.glassBlur
        onToggled: root.s.glassBlur = !root.s.glassBlur
    }

    SwitchRow {
        icon: "󰖲"
        label: "Fenêtres élastiques"
        hint: "Les fenêtres ondulent quand on les déplace"
        checked: root.s.wobble
        onToggled: root.s.wobble = !root.s.wobble
    }

    SliderRow {
        icon: "󰕰"
        label: "Espacement des fenêtres"
        value: root.s.gaps / 24
        valueText: root.s.gaps + " px"
        onMoved: v => root.s.gaps = Math.round(v * 24)
    }

    // --- Barre -------------------------------------------------------------
    Section { text: "Barre" }

    SwitchRow {
        icon: "󰎈"
        label: "Morceau en cours"
        checked: root.s.showMedia
        onToggled: root.s.showMedia = !root.s.showMedia
    }
    SwitchRow {
        icon: "󰥔"
        label: "Secondes dans l'horloge"
        checked: root.s.clockSeconds
        onToggled: root.s.clockSeconds = !root.s.clockSeconds
    }
    SwitchRow {
        icon: "󰁹"
        label: "Pourcentage de batterie"
        checked: root.s.batteryPercent
        onToggled: root.s.batteryPercent = !root.s.batteryPercent
    }

    // --- OLED --------------------------------------------------------------
    Section { text: "Écran OLED" }

    SwitchRow {
        icon: "󰹑"
        label: "Mode OLED"
        hint: "Noir pur, sans transparence (économise l'énergie)"
        checked: root.s.oled
        onToggled: root.s.oled = !root.s.oled
    }
    SwitchRow {
        icon: "󰆾"
        label: "Décalage anti-marquage"
        hint: "Déplace la barre de quelques pixels régulièrement"
        enabled: root.s.oled
        checked: root.s.pixelShift
        onToggled: root.s.pixelShift = !root.s.pixelShift
    }
    SwitchRow {
        icon: "󰸉"
        label: "Fond d'écran noir"
        enabled: root.s.oled
        checked: root.s.blackWallpaper
        onToggled: root.s.blackWallpaper = !root.s.blackWallpaper
    }
    SwitchRow {
        icon: "󰌵"
        label: "Assombrir les fenêtres inactives"
        checked: root.s.dimInactive
        onToggled: root.s.dimInactive = !root.s.dimInactive
    }

    // --- Actions -----------------------------------------------------------
    Row {
        width: root.width
        spacing: 8
        topPadding: 6

        Repeater {
            model: [
                { icon: "󰸉", label: "Fond d'écran", run: () => WallpaperState.random() },
                { icon: "󰑓", label: "Réinitialiser", run: () => Settings.reset() }
            ]
            delegate: MouseArea {
                id: act
                required property var modelData
                width: (root.width - 8) / 2
                height: 40
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: modelData.run()

                Rectangle {
                    anchors.fill: parent
                    radius: Theme.radius
                    color: act.containsMouse ? Theme.surfaceHi : Theme.surface
                    border.width: 1
                    border.color: act.containsMouse ? Theme.borderHi : Theme.border
                    scale: act.pressed ? 0.95 : 1
                    Behavior on color { ColorAnimation { duration: Theme.med } }
                    Behavior on scale { SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.28 * Theme.dk) } }
                }
                Text {
                    anchors.centerIn: parent
                    text: act.modelData.icon + "  " + act.modelData.label
                    color: Theme.fg
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize - 1
                }
            }
        }
    }
}
