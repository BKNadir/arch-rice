import QtQuick
import Quickshell
import Quickshell.Widgets

// Uninstalling an application, in place of what the launcher shows: what goes with it is said first, and nothing is done without a yes.
Item {
    id: root
    property var entry: null
    property var what: null            // see qs-launcher about; null while it is looked up
    property bool yes: false           // the button Enter presses
    readonly property bool possible: what !== null && (["flatpak", "snap", "entry"].includes(what.kind) || (what.kind === "package" && what.needed.length === 0))
    readonly property string tool: Quickshell.env("HOME") + "/.local/bin/qs-launcher"
    signal closed(bool done)

    visible: opacity > 0.01
    opacity: entry ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Theme.fast } }

    function open(e: var): void { what = null; yes = false; entry = e; look.run([tool, "about", idOf(e)]); }
    function idOf(e: var): string { return e.id.endsWith(".desktop") ? e.id : e.id + ".desktop"; }
    function key(k: int): void {
        if (k === Qt.Key_Escape) closed(false);
        else if ([Qt.Key_Left, Qt.Key_Right, Qt.Key_Tab, Qt.Key_Backtab].includes(k)) yes = possible && !yes;
        else if (k === Qt.Key_Return || k === Qt.Key_Enter) { if (yes) go(); else closed(false); }
    }
    function go(): void {
        if (!possible) return;
        // On its own: pacman must not be cut short when the interface reloads
        Quickshell.execDetached(["sh", "-c",
            'if "$1" remove "$2" >/dev/null 2>&1; then notify-send -a "$3" -i "$4" "$5"; else notify-send -a "$3" -i dialog-warning "$6"; fi', "sh",
            tool, idOf(entry), I18n.t("LAUNCHER"), entry.icon || "edit-delete", I18n.t("UNINSTALL_DONE_X", [entry.name]), I18n.t("UNINSTALL_FAILED_X", [entry.name])]);
        closed(true);
    }
    function size(bytes: real): string {
        return bytes >= 1e9 ? (bytes / 1e9).toFixed(1) + " GB" : Math.max(1, Math.round(bytes / 1e6)) + " MB";
    }
    readonly property string says: {
        if (!what) return "…";
        const few = names => names.slice(0, 6).join(", ") + (names.length > 6 ? "…" : "");
        switch (what.kind) {
            case "package":
                if (what.needed.length > 0) return I18n.t("UNINSTALL_NEEDED_X", [few(what.needed)]);
                return I18n.t("UNINSTALL_FREES_X", [size(what.size)]) + (what.also.length > 0 ? "\n" + I18n.t("UNINSTALL_ALSO_X", [few(what.also)]) : "");
            case "flatpak": return "Flatpak · " + what.name;
            case "snap": return "Snap · " + what.name;
            case "entry": return I18n.t("UNINSTALL_ENTRY");
        }
        return I18n.t(what.kind === "desktop" ? "UNINSTALL_DESKTOP" : "UNINSTALL_UNKNOWN");
    }
    Cmd { id: look; onDone: out => { try { root.what = JSON.parse(out); } catch (e) { root.what = { kind: "none" }; } } }

    // The app stays drawn while it fades away
    property var shown: null
    onEntryChanged: if (entry) shown = entry
    MouseArea { anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.AllButtons }
    Column {
        anchors.centerIn: parent
        width: Math.min(parent.width - 60, 460)
        spacing: 14
        IconImage {
            anchors.horizontalCenter: parent.horizontalCenter
            implicitSize: 64
            source: root.shown ? Quickshell.iconPath(root.shown.icon, "application-x-executable") : ""
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: root.shown ? I18n.t("UNINSTALL_ASK_X", [root.shown.name]) : ""
            color: Theme.fg
            font.family: Theme.font
            font.pixelSize: Theme.fontSize + 4
            font.weight: Font.DemiBold
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: root.says
            color: Theme.fgDim
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 1
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 10
            CcButton { text: I18n.t("CANCEL"); primary: !root.yes; onClicked: root.closed(false) }
            CcButton { visible: root.possible; text: I18n.t("UNINSTALL"); danger: root.yes || containsMouse; onClicked: root.go() }
        }
    }
}
