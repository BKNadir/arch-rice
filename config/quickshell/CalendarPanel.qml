import QtQuick

// Panneau « Calendrier » : mois courant, navigation et jour d'aujourd'hui mis en évidence.
Column {
    id: root

    property int viewYear: new Date().getFullYear()
    property int viewMonth: new Date().getMonth()
    readonly property var loc: Qt.locale(I18n.locale)
    readonly property date today: new Date()

    spacing: 8

    function shiftMonth(delta: int): void {
        const d = new Date(viewYear, viewMonth + delta, 1);
        viewYear = d.getFullYear();
        viewMonth = d.getMonth();
    }

    function capitalize(s: string): string {
        return s.length > 0 ? s.charAt(0).toUpperCase() + s.slice(1) : s;
    }

    readonly property string monthLabel: capitalize(loc.monthName(viewMonth, Locale.WideFormat)) + " " + viewYear

    // Grille commençant le lundi, avec les jours des mois voisins en grisé.
    readonly property var cells: {
        const first = new Date(viewYear, viewMonth, 1);
        const offset = (first.getDay() + 6) % 7;
        const t = new Date();
        const list = [];
        for (let i = 0; i < 42; i++) {
            const d = new Date(viewYear, viewMonth, 1 - offset + i);
            list.push({
                day: d.getDate(),
                inMonth: d.getMonth() === viewMonth,
                isToday: d.getFullYear() === t.getFullYear()
                    && d.getMonth() === t.getMonth()
                    && d.getDate() === t.getDate()
            });
        }
        return list;
    }

    readonly property var weekDays: {
        // 1er janvier 2024 = lundi
        const list = [];
        for (let i = 0; i < 7; i++) {
            const d = new Date(2024, 0, 1 + i);
            list.push(loc.dayName(d.getDay(), Locale.ShortFormat).replace(/\./g, "").slice(0, 3));
        }
        return list;
    }

    PanelHeader { icon: "󰃭"; title: I18n.t("Calendrier") }

    // ---- Navigation entre les mois ----
    Item {
        width: root.width
        height: 34

        MouseArea {
            id: prevBtn
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: 30
            height: 30
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.shiftMonth(-1)
            Rectangle {
                anchors.fill: parent
                radius: 15
                color: prevBtn.containsMouse ? Theme.surfaceHi : "transparent"
            }
            Text {
                anchors.centerIn: parent
                text: "󰅁"
                color: prevBtn.containsMouse ? Theme.accent : Theme.fg
                font.family: Theme.iconFont
                font.pixelSize: 18
            }
        }

        Text {
            anchors.centerIn: parent
            text: root.monthLabel
            color: Theme.fg
            font.family: Theme.font
            font.pixelSize: Theme.fontSize + 2
            font.weight: Font.DemiBold
        }

        MouseArea {
            id: nextBtn
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 30
            height: 30
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.shiftMonth(1)
            Rectangle {
                anchors.fill: parent
                radius: 15
                color: nextBtn.containsMouse ? Theme.surfaceHi : "transparent"
            }
            Text {
                anchors.centerIn: parent
                text: "󰅂"
                color: nextBtn.containsMouse ? Theme.accent : Theme.fg
                font.family: Theme.iconFont
                font.pixelSize: 18
            }
        }
    }

    // ---- Jours de la semaine ----
    Row {
        width: root.width
        Repeater {
            model: root.weekDays
            delegate: Text {
                required property string modelData
                width: root.width / 7
                horizontalAlignment: Text.AlignHCenter
                text: modelData
                color: Theme.fgDim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize - 3
                font.weight: Font.DemiBold
            }
        }
    }

    // ---- Grille des jours ----
    Grid {
        width: root.width
        columns: 7

        Repeater {
            model: root.cells
            delegate: Item {
                id: cell
                required property var modelData
                readonly property real cellW: root.width / 7
                width: cellW
                height: 34

                Rectangle {
                    anchors.centerIn: parent
                    width: cell.modelData.isToday ? 30 : cell.cellW - 6
                    height: cell.modelData.isToday ? 30 : 30
                    radius: height / 2
                    color: cell.modelData.isToday ? Theme.accent : "transparent"
                }
                Text {
                    anchors.centerIn: parent
                    text: cell.modelData.day
                    color: cell.modelData.isToday ? Theme.accentInk
                        : cell.modelData.inMonth ? Theme.fg : Theme.fgDim
                    opacity: cell.modelData.inMonth || cell.modelData.isToday ? 1 : 0.4
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize
                    font.weight: cell.modelData.isToday ? Font.Bold : Font.Normal
                }
            }
        }
    }
}
