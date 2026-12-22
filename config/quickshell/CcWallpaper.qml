import QtQuick
import Quickshell

// Control center: wallpaper gallery (~/Pictures/wallpaper), random pick, add images from Pictures.
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 900)
    property var files: []

    function scan(): void {
        list.run(["sh", "-c", "find \"$HOME/Pictures/wallpaper\" -maxdepth 2 -type f \\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \\) | sort"]);
    }
    Cmd { id: list; onDone: out => root.files = out.split("\n").filter(f => f.length > 0) }
    Cmd { id: copy; onDone: root.scan() }
    Component.onCompleted: scan()

    Row {
        spacing: 8
        CcButton { icon: "󰒝"; text: I18n.t("Aléatoire"); primary: true; onClicked: WallpaperState.random() }
        CcButton { icon: "󰋩"; text: I18n.t("Ajouter depuis Images…"); onClicked: pics.run(["sh", "-c", "find \"$(xdg-user-dir PICTURES)\" -maxdepth 3 -type f \\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \\) | head -300"]) }
        CcButton { icon: "󰉋"; text: I18n.t("Ouvrir le dossier"); onClicked: Quickshell.execDetached(["xdg-open", WallpaperState.dir]) }
    }
    Cmd {
        id: pics
        onDone: out => ShellState.askPick(I18n.t("Ajouter un fond d'écran"),
            out.split("\n").filter(f => f).map(f => ({ value: f, label: f.split("/").pop(), hint: f })), "",
            f => { copy.run(["sh", "-c", "mkdir -p \"$HOME/Pictures/wallpaper\" && cp -n \"$1\" \"$HOME/Pictures/wallpaper/\"", "sh", f]); WallpaperState.set(f.replace(/.*\//, WallpaperState.dir + "/")); })
    }

    Text {
        text: I18n.t("%1 images", [root.files.length])
        color: Theme.fgDim
        font.family: Theme.font
        font.pixelSize: Theme.fontSize - 2
    }

    Grid {
        id: grid
        width: root.w
        columns: Math.max(2, Math.floor(width / 210))
        spacing: 12
        readonly property real cellW: (width - (columns - 1) * spacing) / columns

        Repeater {
            model: root.files
            delegate: MouseArea {
                id: tile
                required property string modelData
                readonly property bool current: modelData === WallpaperState.path
                width: grid.cellW
                height: width * 9 / 16
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: WallpaperState.set(modelData)
                scale: pressed ? 0.96 : containsMouse ? 1.03 : 1
                Behavior on scale { SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }

                Rectangle {
                    anchors.fill: parent
                    radius: Theme.radius - 4
                    color: Theme.surface
                    clip: true
                    Image {
                        anchors.fill: parent
                        source: "file://" + tile.modelData
                        sourceSize.width: 360
                        asynchronous: true
                        cache: true
                        fillMode: Image.PreserveAspectCrop
                    }
                }
                Rectangle {
                    anchors.fill: parent
                    radius: Theme.radius - 4
                    color: "transparent"
                    border.width: tile.current ? 3 : 1
                    border.color: tile.current ? Theme.accent : Theme.border
                }
                Rectangle {
                    visible: tile.current
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 8
                    width: 26; height: 26; radius: 13
                    color: Theme.accent
                    Text { anchors.centerIn: parent; text: "󰄬"; color: Theme.accentInk; font.family: Theme.iconFont; font.pixelSize: 15 }
                }
            }
        }
    }
}
