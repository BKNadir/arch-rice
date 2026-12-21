import QtQuick
import Quickshell

// Control center: system and "about" (device name, hardware, software versions).
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)

    property var i: ({})

    Cmd {
        id: info
        Component.onCompleted: run(["sh", "-c",
            "echo \"host=$(hostnamectl hostname)\"; "
            + "hostnamectl --json=short 2>/dev/null | sed 's/^/hjson=/'; "
            + "echo \"cpu=$(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2- | sed 's/^ *//')\"; "
            + "echo \"cores=$(nproc)\"; "
            + "echo \"mem=$(awk '/MemTotal/{print $2*1024}' /proc/meminfo)\"; "
            + "echo \"gpu=$(lspci 2>/dev/null | grep -iE 'vga|3d' | cut -d: -f3- | sed 's/^ *//' | paste -sd ';')\"; "
            + "echo \"disk=$(lsblk -dnb -o SIZE,MODEL -e7 | head -1)\"; "
            + "echo \"os=$(. /etc/os-release; echo $PRETTY_NAME)\"; "
            + "echo \"kernel=$(uname -r)\"; "
            + "echo \"hypr=$(hyprctl version -j | jq -r .version)\"; "
            + "echo \"qs=$(qs --version | head -1 | cut -d' ' -f2)\"; "
            + "echo \"pkgs=$(pacman -Qq | wc -l)\"; "
            + "echo \"up=$(cut -d. -f1 /proc/uptime)\"; "
            + "echo \"res=$(hyprctl monitors -j | jq -r '.[] | \"\\(.width)x\\(.height)\"' | paste -sd ', ')\""])
        onDone: out => {
            const d = {};
            for (const l of out.split("\n")) { const k = l.indexOf("="); if (k > 0) d[l.slice(0, k)] = l.slice(k + 1); }
            try { const h = JSON.parse(d.hjson); d.vendor = h.HardwareVendor; d.model = h.HardwareModel; d.chassis = h.Chassis; } catch (e) {}
            root.i = d;
        }
    }
    Cmd { id: act; onDone: info.run(info.command) }

    function human(b: real): string { return (b / 1073741824).toFixed(b > 107374182400 ? 0 : 1) + " " + I18n.t("Go"); }
    function uptime(sec: int): string {
        const d = Math.floor(sec / 86400), h = Math.floor(sec % 86400 / 3600), m = Math.floor(sec % 3600 / 60);
        return (d > 0 ? I18n.t("%1 j", [d]) + " " : "") + I18n.t("%1 h %2 min", [h, m]);
    }
    readonly property string summary: [
        I18n.t("Appareil") + " : " + (i.vendor ?? "") + " " + (i.model ?? ""),
        I18n.t("Processeur") + " : " + (i.cpu ?? "") + " (" + (i.cores ?? "") + ")",
        I18n.t("Mémoire") + " : " + human(+i.mem || 0),
        I18n.t("Carte graphique") + " : " + (i.gpu ?? ""),
        I18n.t("Système") + " : " + (i.os ?? "") + ", Linux " + (i.kernel ?? ""),
        "Hyprland " + (i.hypr ?? "") + ", Quickshell " + (i.qs ?? "")
    ].join("\n")

    // Header
    Row {
        spacing: 18
        Rectangle {
            width: 72; height: 72; radius: 20
            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop { position: 0; color: Theme.accent }
                GradientStop { position: 1; color: Theme.accent2 }
            }
            Text { anchors.centerIn: parent; text: "󰣇"; color: Theme.accentInk; font.family: Theme.iconFont; font.pixelSize: 38 }
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4
            Text { text: root.i.host ?? ""; color: Theme.fg; font.family: Theme.font; font.pixelSize: Theme.fontSize + 10; font.weight: Font.DemiBold }
            Text { text: ((root.i.vendor ?? "") + " " + (root.i.model ?? "")).trim(); color: Theme.fgDim; font.family: Theme.font; font.pixelSize: Theme.fontSize }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("Nom de l'appareil")
        hint: I18n.t("Visible sur le réseau et par les appareils Bluetooth. Lettres, chiffres et tirets.")
        CcRow {
            icon: "󰒍"
            label: I18n.t("Nom")
            separator: false
            CcField {
                width: 260
                text: root.i.host ?? ""
                onAccepted: t => {
                    const n = t.trim().replace(/[^A-Za-z0-9-]/g, "-").replace(/^-+|-+$/g, "");
                    if (n) act.run(["hostnamectl", "set-hostname", n]);
                }
            }
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("Matériel")
        CcRow { icon: "󰍛"; label: I18n.t("Processeur"); value: (root.i.cpu ?? "") + " · " + I18n.t("%1 cœurs", [root.i.cores ?? ""]) }
        CcRow { icon: "󰘚"; label: I18n.t("Mémoire"); value: root.human(+root.i.mem || 0) }
        CcRow { icon: "󰢮"; label: I18n.t("Carte graphique"); value: (root.i.gpu ?? "").replace(/Corporation /, "") }
        CcRow { icon: "󰋊"; label: I18n.t("Stockage"); value: root.i.disk ? root.human(+root.i.disk.trim().split(/\s+/)[0]) + " · " + root.i.disk.trim().split(/\s+/).slice(1).join(" ") : "" }
        CcRow { icon: "󰍹"; label: I18n.t("Écran"); value: root.i.res ?? "" }
        CcRow { icon: "󰌢"; label: I18n.t("Type"); value: I18n.t(({ convertible: "Portable convertible", laptop: "Portable", desktop: "Ordinateur de bureau", tablet: "Tablette" })[root.i.chassis] ?? (root.i.chassis ?? "")); separator: false }
    }

    CcCard {
        width: root.w
        title: I18n.t("Logiciels")
        CcRow { icon: "󰣇"; label: I18n.t("Système"); value: root.i.os ?? "" }
        CcRow { icon: "󰌽"; label: I18n.t("Noyau"); value: root.i.kernel ?? "" }
        CcRow { icon: "󰖯"; label: "Hyprland"; value: root.i.hypr ?? "" }
        CcRow { icon: "󰕮"; label: "Quickshell"; value: root.i.qs ?? "" }
        CcRow { icon: "󰏗"; label: I18n.t("Paquets installés"); value: root.i.pkgs ?? "" }
        CcRow { icon: "󰔟"; label: I18n.t("Allumé depuis"); value: root.uptime(+root.i.up || 0); separator: false }
    }

    Row {
        spacing: 8
        CcButton { icon: "󰆏"; text: I18n.t("Copier les informations"); onClicked: Quickshell.execDetached(["wl-copy", root.summary]) }
        CcButton { icon: "󰊤"; text: "arch-rice"; onClicked: Quickshell.execDetached(["xdg-open", "https://github.com/BKNadir/arch-rice"]) }
    }
}
