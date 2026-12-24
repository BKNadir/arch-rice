import QtQuick
import Quickshell

// Panneau « Réglages » : paramètres principaux de l'interface (enregistrés dans settings.json).
Column {
    id: root

    readonly property var s: Settings.data
    // Dans le centre de contrôle : une seule catégorie, sans en-tête ni onglets
    property string fixedTab: ""
    // The OLED options are about the screen the panel was opened on; the settings' screen page has them for each one.
    readonly property string screenName: QsWindow.window?.screen?.name ?? ""
    readonly property bool black: Settings.oledOn(screenName)
    spacing: 10

    // --- Composants locaux -------------------------------------------------
    component PageHint: Text {
        width: root.width
        bottomPadding: 2
        wrapMode: Text.WordWrap
        color: Theme.fgDim
        font.family: Theme.font
        font.pixelSize: Theme.fontSize - 2
    }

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
    PanelHeader { visible: root.fixedTab === ""; icon: "󰒓"; title: I18n.t("SETTINGS") }

    // --- Catégories ----------------------------------------------------------
    // La catégorie Tablette n'apparaît que si le PC a un accéléromètre ou un écran repliable / clavier détachable
    readonly property var allTabs: [
        { id: "apparence",  icon: "󰏘", label: I18n.t("THEME"),      page: pageTheme },
        { id: "animations", icon: "󰖌", label: I18n.t("ANIMATIONS"), page: pageAnim },
        { id: "fenetres",   icon: "󰖯", label: I18n.t("WIN"),   page: pageWindows },
        { id: "barre",      icon: "󰍜", label: I18n.t("BAR"),      page: pageBar },
        { id: "oled",       icon: "󰹑", label: "OLED",       page: pageOled },
        { id: "tablette",   icon: "󰓶", label: I18n.t("TABLET"),   page: pageTablet }
    ]
    readonly property var tabs: Tablet.supported ? allTabs : allTabs.filter(t => t.id !== "tablette")
    readonly property int tabIndex: Math.max(0, tabs.findIndex(t => t.id === (fixedTab !== "" ? fixedTab : ShellState.settingsTab)))
    property int previousIndex: tabIndex

    Segmented {
        visible: root.fixedTab === ""
        width: root.width
        options: root.tabs
        currentIndex: root.tabIndex
        onSelected: i => {
            root.previousIndex = root.tabIndex;
            ShellState.settingsTab = root.tabs[i].id;
        }
    }

    // Page de la catégorie : glisse depuis la droite ou la gauche selon le sens de navigation
    Item {
        width: root.width
        implicitHeight: page.item?.implicitHeight ?? 0
        height: implicitHeight
        clip: true

        Loader {
            id: page
            width: parent.width
            sourceComponent: root.tabs[root.tabIndex].page
            onLoaded: {
                // In the control center the page already has the common animation
                if (root.fixedTab !== "") return;
                const dir = root.tabIndex >= root.previousIndex ? 1 : -1;
                item.opacity = 0;
                item.x = dir * 36;
                slideIn.restart();
            }
        }

        ParallelAnimation {
            id: slideIn
            NumberAnimation { target: page.item; property: "opacity"; to: 1; duration: Theme.med; easing.type: Easing.OutCubic }
            SpringAnimation { target: page.item; property: "x"; to: 0; spring: 4 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk); epsilon: 0.3 }
        }
    }

    Component {
        id: pageTheme
        Column {
            width: root.width
            spacing: 10
            PageHint { text: I18n.t("APPEARANCE_HINT") }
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
                label: I18n.t("GLASS_OPACITY")
                enabled: !root.s.oled
                opacity: enabled ? 1 : 0.4
                value: (root.s.transparency - 0.3) / 0.65
                valueText: Math.round(root.s.transparency * 100) + "%"
                onMoved: v => root.s.transparency = Math.round((0.3 + v * 0.65) * 100) / 100
            }

            SliderRow {
                icon: "󰢡"
                label: I18n.t("ROUNDNESS")
                value: (root.s.radius - 8) / 24
                valueText: root.s.radius + " px"
                onMoved: v => root.s.radius = Math.round(8 + v * 24)
            }

            SliderRow {
                icon: "󰛖"
                label: I18n.t("TEXT_SIZE")
                value: (root.s.textScale - 0.85) / 0.4
                valueText: Math.round(root.s.textScale * 100) + "%"
                onMoved: v => root.s.textScale = Math.round((0.85 + v * 0.4) * 20) / 20
            }

            Section { text: I18n.t("APPS") }
            Segmented {
                width: root.width
                readonly property var modes: ["auto", "light", "dark", "oled"]
                options: [
                    { icon: "󰁨", label: I18n.t("AUTO") },
                    { icon: "󰖙", label: I18n.t("LIGHT") },
                    { icon: "󰖔", label: I18n.t("DARK") },
                    { icon: "󰕰", label: "OLED" }
                ]
                currentIndex: Math.max(0, modes.indexOf(root.s.appThemeMode))
                onSelected: i => root.s.appThemeMode = modes[i]
            }
        }
    }

    Component {
        id: pageAnim
        Column {
            width: root.width
            spacing: 10
            PageHint { text: I18n.t("ANIMATIONS_HINT") }
            Segmented {
                width: root.width
                readonly property var modes: ["liquide", "rapide", "aucune"]
                options: [
                    { icon: "󰖌", label: I18n.t("LIQUID") },
                    { icon: "󱐋", label: I18n.t("FAST") },
                    { icon: "󰜺", label: I18n.t("NONE") }
                ]
                currentIndex: Math.max(0, modes.indexOf(root.s.animations))
                onSelected: i => root.s.animations = modes[i]
            }

            SwitchRow {
                icon: "󰃟"
                label: I18n.t("GLASS_EFFECT")
                hint: I18n.t("GLASS_EFFECT_HINT")
                enabled: !root.s.oled
                checked: root.s.glassBlur
                onToggled: root.s.glassBlur = !root.s.glassBlur
            }
        }
    }

    Component {
        id: pageWindows
        Column {
            width: root.width
            spacing: 10
            PageHint { text: I18n.t("WIN_BEHAVIOR_HINT") }
            SwitchRow {
                icon: "󰖲"
                label: I18n.t("ELASTIC_WIN")
                hint: I18n.t("ELASTIC_WIN_HINT")
                checked: root.s.wobble
                onToggled: root.s.wobble = !root.s.wobble
            }
            SliderRow {
                icon: "󰕰"
                label: I18n.t("WIN_GAPS")
                value: root.s.gaps / 24
                valueText: root.s.gaps + " px"
                onMoved: v => root.s.gaps = Math.round(v * 24)
            }
            SwitchRow {
                icon: "󰌵"
                label: I18n.t("DIM_INACTIVE_WIN")
                checked: root.s.dimInactive
                onToggled: root.s.dimInactive = !root.s.dimInactive
            }
        }
    }

    Component {
        id: pageBar
        Column {
            width: root.width
            spacing: 10
            PageHint { text: I18n.t("BAR_HINT") }
            SwitchRow {
                icon: "󰎈"
                label: I18n.t("NOW_PLAYING")
                checked: root.s.showMedia
                onToggled: root.s.showMedia = !root.s.showMedia
            }
            SwitchRow {
                icon: "󰖕"
                label: I18n.t("WEATHER")
                checked: root.s.showWeather
                onToggled: root.s.showWeather = !root.s.showWeather
            }
            Column {
                visible: root.s.showWeather
                width: parent.width
                spacing: 10
                leftPadding: 36
                CcRow {
                    width: parent.width - 36
                    label: I18n.t("WEATHER_CITY")
                    hint: Weather.unknown ? I18n.t("WEATHER_CITY_UNKNOWN") : I18n.t("WEATHER_CITY_HINT")
                    separator: false
                    CcField {
                        width: Math.min(200, root.width * 0.42)
                        placeholder: Weather.place?.name ?? ""
                        Component.onCompleted: text = root.s.weatherCity
                        onAccepted: city => root.s.weatherCity = city.trim()
                        input.onActiveFocusChanged: if (!input.activeFocus) root.s.weatherCity = text.trim()
                    }
                }
                Segmented {
                    width: parent.width - 36
                    readonly property var units: ["auto", "c", "f"]
                    options: [{ icon: "󰔏", label: I18n.t("AUTO") }, { icon: "󰔄", label: "Celsius" }, { icon: "󰔅", label: "Fahrenheit" }]
                    currentIndex: Math.max(0, units.indexOf(root.s.weatherUnit))
                    onSelected: i => root.s.weatherUnit = units[i]
                }
                Segmented {
                    width: parent.width - 36
                    options: [{ icon: "󰏘", label: I18n.t("WEATHER_COLOR") }, { icon: "󰌁", label: I18n.t("WEATHER_MONO") }]
                    currentIndex: root.s.weatherColor ? 0 : 1
                    onSelected: i => root.s.weatherColor = i === 0
                }
                SwitchRow {
                    width: parent.width - 36
                    visible: root.s.weatherColor
                    icon: "󰐊"
                    label: I18n.t("WEATHER_ANIMATED")
                    checked: root.s.weatherAnimated
                    onToggled: root.s.weatherAnimated = !root.s.weatherAnimated
                }
            }
            SwitchRow {
                icon: "󰥔"
                label: I18n.t("CLOCK_SECONDS")
                checked: root.s.clockSeconds
                onToggled: root.s.clockSeconds = !root.s.clockSeconds
            }
            SwitchRow {
                icon: "󰁹"
                label: I18n.t("BATTERY_PERCENT")
                checked: root.s.batteryPercent
                onToggled: root.s.batteryPercent = !root.s.batteryPercent
            }
            TraySettings { width: root.width }
        }
    }

    Component {
        id: pageOled
        Column {
            width: root.width
            spacing: 10
            PageHint { text: I18n.t("OLED_HINT") }
            SwitchRow {
                icon: "󰹑"
                label: I18n.t("OLED_MODE")
                hint: I18n.t(Displays.live.length > 1 ? "OLED_ON_SCREEN_HINT" : "OLED_MODE_HINT")
                checked: root.black
                onToggled: Settings.switchOled(root.screenName)
            }
            SwitchRow {
                icon: "󰆾"
                label: I18n.t("ANTI_BURN_IN")
                hint: I18n.t("ANTI_BURN_IN_HINT")
                enabled: root.black
                checked: Settings.oledOption(root.screenName, "pixelShift")
                onToggled: Settings.setOledOption(root.screenName, "pixelShift", !checked)
            }
            SwitchRow {
                icon: "󰸉"
                label: I18n.t("WALLPAPER_BLACK")
                enabled: root.black
                checked: Settings.oledOption(root.screenName, "blackWallpaper")
                onToggled: Settings.setOledOption(root.screenName, "blackWallpaper", !checked)
            }
        }
    }

    Component {
        id: pageTablet
        Column {
            width: root.width
            spacing: 10

            PageHint {
                text: Tablet.switchStatus === "ok"
                      ? (Tablet.folded ? I18n.t("CALIB_FOLDED_TABLET_MODE") : I18n.t("CALIB_UNFOLDED_PC_MODE"))
                      : Tablet.switchStatus === "noaccess"
                      ? I18n.t("ERR_FOLD_RULE_PENDING")
                      : I18n.t("ERR_FOLD_DETECT_UNAVAILABLE")
            }

            Section { text: I18n.t("MODE") }
            Segmented {
                width: root.width
                readonly property var modes: ["auto", "tablette", "pc"]
                options: [
                    { icon: "󰁨", label: I18n.t("AUTO") },
                    { icon: "󰓶", label: I18n.t("TABLET") },
                    { icon: "󰌢", label: "PC" }
                ]
                currentIndex: Math.max(0, modes.indexOf(root.s.tabletMode))
                onSelected: i => root.s.tabletMode = modes[i]
            }

            Section { text: I18n.t("AUTO_ROTATION") }
            Segmented {
                width: root.width
                readonly property var modes: ["tablette", "toujours", "jamais"]
                options: [
                    { icon: "󰓶", label: I18n.t("IN_TABLET_MODE") },
                    { icon: "󰑵", label: I18n.t("ALWAYS") },
                    { icon: "󰑸", label: I18n.t("NEVER") }
                ]
                currentIndex: Math.max(0, modes.indexOf(root.s.autoRotate))
                onSelected: i => root.s.autoRotate = modes[i]
            }
            PageHint {
                visible: !Tablet.hasAccel
                text: I18n.t("ERR_NO_ACCELEROMETER_ROTATION")
            }
            SwitchRow {
                icon: "󰕰"
                label: I18n.t("KEEP_WIN_LAYOUT")
                hint: I18n.t("KEEP_WIN_LAYOUT_HINT")
                checked: root.s.tabletKeepLayout
                onToggled: root.s.tabletKeepLayout = !root.s.tabletKeepLayout
            }

            // Assistant d'étalonnage : apprend la position du capteur et le bon sens de rotation
            MouseArea {
                id: calibBtn
                visible: Tablet.hasAccel
                width: root.width
                height: 54
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: { ShellState.closeAll(); ShellState.calibrationOpen = true; }

                Rectangle {
                    anchors.fill: parent
                    radius: Theme.radius
                    color: calibBtn.containsMouse ? Theme.accentSoft : Theme.surface
                    border.width: 1
                    border.color: calibBtn.containsMouse ? Theme.accentLine : Theme.border
                    scale: calibBtn.pressed ? 0.97 : 1
                    Behavior on color { ColorAnimation { duration: Theme.med } }
                    Behavior on scale { SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.28 * Theme.dk) } }
                }
                Row {
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 12
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "󰑓"
                        color: Theme.accent
                        font.family: Theme.iconFont
                        font.pixelSize: 18
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        Text {
                            text: I18n.t("CALIB_ROTATION")
                            color: Theme.fg
                            font.family: Theme.font
                            font.pixelSize: Theme.fontSize
                            font.weight: Font.Medium
                        }
                        Text {
                            text: Tablet.calibrated ? I18n.t("CALIBRATED_SENSOR_PREFIX") + Tablet.accelName : I18n.t("NOT_CALIBRATED_SENSOR_PREFIX") + Tablet.accelName
                            color: Theme.fgDim
                            font.family: Theme.font
                            font.pixelSize: Theme.fontSize - 3
                        }
                    }
                }
            }

            Section { text: I18n.t("BEHAVIOR") }
            SwitchRow {
                icon: "󰆽"
                label: I18n.t("UI_BIGGER_TOUCH")
                hint: I18n.t("TABLET_BIGGER_UI_HINT")
                checked: root.s.tabletUi
                onToggled: root.s.tabletUi = !root.s.tabletUi
            }
            SwitchRow {
                icon: "󰌌"
                label: I18n.t("KBD_ONSCREEN_AUTO")
                hint: I18n.t("KBD_AUTO_OPEN_HINT")
                checked: root.s.oskAuto
                onToggled: root.s.oskAuto = !root.s.oskAuto
            }
            SwitchRow {
                icon: "󰟸"
                label: I18n.t("DISABLE_KBD_TOUCHPAD")
                hint: I18n.t("DISABLE_KBD_TOUCHPAD_HINT")
                checked: root.s.tabletDisableInputs
                onToggled: root.s.tabletDisableInputs = !root.s.tabletDisableInputs
            }
        }
    }

    // --- Actions -----------------------------------------------------------
    // Ouvre le centre de contrôle complet sur la catégorie affichée
    MouseArea {
        id: allSettings
        visible: root.fixedTab === ""
        width: root.width
        height: 42
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: ShellState.openControl(({ apparence: "apparence", animations: "animations", fenetres: "fenetres",
                                            barre: "barre", oled: "ecran", tablette: "tablette" })[root.tabs[root.tabIndex].id] ?? "apparence")
        Rectangle {
            anchors.fill: parent
            radius: Theme.radius
            color: Theme.accentSoft
            border.width: 1
            border.color: Theme.accentLine
            opacity: allSettings.containsMouse ? 1 : 0.85
            scale: allSettings.pressed ? 0.96 : 1
            Behavior on scale { SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.28 * Theme.dk) } }
        }
        Text {
            anchors.centerIn: parent
            text: "󰒓  " + I18n.t("ALL_PC_SETTINGS")
            color: Theme.fg
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 1
            font.weight: Font.DemiBold
        }
    }

    Row {
        visible: root.fixedTab === ""
        width: root.width
        spacing: 8
        topPadding: 6

        Repeater {
            model: [
                { icon: "󰸉", label: I18n.t("WALLPAPER"), run: () => WallpaperState.random() },
                { icon: "󰑓", label: I18n.t("RESET"), run: () => Settings.reset() }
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
