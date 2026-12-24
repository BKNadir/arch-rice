pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Read-only mirror of the DE appearance settings (same keys as config/quickshell/settings.json).
// In preview mode it reads the user's live settings; under greetd it reads the copy stored in
// /var/lib/simple-arch-greeter/theme.json (written by simple-arch-greeter-sync).
Singleton {
    id: root

    readonly property var accents: ({
        "bleu":   ["#8ab4ff", "#c4a7ff"],
        "violet": ["#c4a7ff", "#f5a8e0"],
        "rose":   ["#ff9ec7", "#ffb38a"],
        "vert":   ["#8fe3b0", "#7fd6e8"],
        "orange": ["#ffb86b", "#ff8f8f"],
        "cyan":   ["#7fdcf0", "#8ab4ff"]
    })
    readonly property var accentNames: ["bleu", "violet", "rose", "vert", "orange", "cyan"]
    readonly property alias data: adapter

    readonly property string themePath: {
        const env = Quickshell.env("QS_GREETER_THEME");
        if (env && env !== "") return env;
        const home = Quickshell.env("HOME") || "";
        const live = Quickshell.env("QS_GREETER_LIVE") === "1";
        const dir = Quickshell.env("QS_GREETER_STATE_DIR") || "/var/lib/simple-arch-greeter";
        return live ? dir + "/theme.json" : home + "/.config/quickshell/settings.json";
    }

    FileView {
        id: file
        path: root.themePath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()

        JsonAdapter {
            id: adapter

            property string accent: "bleu"
            property real transparency: 0.58
            property int radius: 22
            property real textScale: 1.0
            property string animations: "liquide"
            property bool oled: false
            property bool blackWallpaper: false
            property bool clock24h: true
            property string language: "auto"
            property bool tabletUi: true
            property bool oskAuto: true
        }
    }

    Component.onCompleted: file.reload()
}
