import QtQuick

// The weather in the menu of the central island: now on the left, the next days on the right.
Rectangle {
    id: root
    height: 84
    radius: Theme.radius
    color: Theme.surface
    border.width: 1
    border.color: Theme.border

    WeatherIcon {
        id: icon
        anchors { left: parent.left; leftMargin: 18; verticalCenter: parent.verticalCenter }
        width: 52
        height: 52
        pace: 40
        kind: Weather.kind(Weather.now?.code ?? 0)
        day: Weather.now?.day ?? true
    }
    Text {
        id: degrees
        anchors { left: icon.right; leftMargin: 14; verticalCenter: parent.verticalCenter }
        text: Weather.degrees(Weather.now?.temperature ?? 0)
        color: Theme.fg
        font.family: Theme.font
        font.pixelSize: Theme.fontSize + 16
        font.weight: Font.DemiBold
    }
    Column {
        anchors { left: degrees.right; leftMargin: 14; right: days.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
        spacing: 2
        Text {
            width: parent.width
            text: Weather.describe(Weather.now?.code ?? 0)
            color: Theme.fg
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
            font.weight: Font.DemiBold
            elide: Text.ElideRight
        }
        Text {
            width: parent.width
            text: Weather.place?.name ?? ""
            color: Theme.fgDim
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 2
            elide: Text.ElideRight
        }
        Text {
            width: parent.width
            text: I18n.t("WEATHER_FEELS_X", [Weather.degrees(Weather.now?.feels ?? 0)])
            color: Theme.fgDim
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 2
            elide: Text.ElideRight
        }
    }
    Row {
        id: days
        anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
        Repeater {
            model: Weather.days.slice(1, 6)
            delegate: Column {
                required property var modelData
                width: 60
                spacing: 3
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: new Date(parent.modelData.date + "T12:00").toLocaleString(Qt.locale(I18n.locale), "ddd").replace(".", "")
                    color: Theme.fgDim
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize - 3
                }
                WeatherIcon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 26
                    height: 26
                    still: true            // the big one moves, that is enough
                    kind: Weather.kind(parent.modelData.code)
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    textFormat: Text.StyledText
                    text: Weather.degrees(parent.modelData.high) + " <font color='" + Qt.rgba(0.6, 0.63, 0.72, 1) + "'>" + Weather.degrees(parent.modelData.low) + "</font>"
                    color: Theme.fg
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize - 3
                }
            }
        }
    }
}
