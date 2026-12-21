import QtQuick
import Quickshell

// Control center: DE language, system language, regional formats, installed locales.
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property real w: Math.min(width, 760)
    readonly property var s: Settings.data

    property var locales: []          // generated locales (localectl list-locales)
    property var supported: []        // every locale glibc can generate
    property var current: ({})        // LANG, LC_TIME… from localectl

    function refresh(): void {
        list.run(["localectl", "list-locales"]);
        status.run(["localectl", "status"]);
    }
    Cmd { id: list; onDone: out => root.locales = out.split("\n").filter(l => l && l !== "C.UTF-8") }
    Cmd {
        id: status
        onDone: out => {
            const c = {};
            const re = /(LANG|LC_[A-Z]+)=(\S+)/g;
            let m;
            while ((m = re.exec(out)) !== null) c[m[1]] = m[2];
            root.current = c;
        }
    }
    Cmd {
        id: sup
        onDone: out => root.supported = out.split("\n").filter(l => / UTF-8$/.test(l)).map(l => l.split(" ")[0])
    }
    Cmd { id: act; onDone: root.refresh() }
    Component.onCompleted: { refresh(); sup.run(["cat", "/usr/share/i18n/SUPPORTED"]); }

    // Human readable name of a locale ("fr_BE.UTF-8" -> "français (Belgique)")
    function localeName(code: string): string {
        const l = Qt.locale(code.replace(/\..*/, ""));
        return l.nativeLanguageName ? l.nativeLanguageName + (l.nativeTerritoryName ? " (" + l.nativeTerritoryName + ")" : "") : code;
    }
    function pickLocale(title: string, current: string, apply: var): void {
        ShellState.askPick(title, root.locales.map(c => ({ value: c, label: root.localeName(c), hint: c })), current, apply);
    }
    readonly property string formats: current.LC_TIME || current.LANG || "C.UTF-8"
    readonly property var fmtLocale: Qt.locale(formats.replace(/\..*/, ""))

    CcCard {
        width: root.w
        title: I18n.t("Langue du DE")
        hint: I18n.t("Barre, menus, centre de contrôle… Le changement est immédiat.")
        CcRow {
            icon: "󰗊"
            label: I18n.t("Langue de l'interface")
            value: root.s.language === "auto"
                ? I18n.t("Automatique (%1)", [I18n.languages.find(l => l.code === I18n.systemLang)?.name ?? I18n.systemLang])
                : (I18n.languages.find(l => l.code === root.s.language)?.name ?? root.s.language)
            clickable: true
            separator: false
            onClicked: ShellState.askPick(I18n.t("Langue de l'interface"),
                [{ value: "auto", label: I18n.t("Automatique (langue du système)") }]
                    .concat(I18n.languages.map(l => ({ value: l.code, label: l.name, hint: l.code }))),
                root.s.language, v => root.s.language = v)
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("Système")
        hint: I18n.t("Langue des applications et des messages du système. Prend effet à la prochaine connexion.")
        CcRow {
            icon: "󰊿"
            label: I18n.t("Langue du système")
            value: root.localeName(root.current.LANG ?? "")
            clickable: true
            onClicked: root.pickLocale(I18n.t("Langue du système"), root.current.LANG ?? "",
                v => act.run(["localectl", "set-locale", "LANG=" + v].concat(
                    Object.keys(root.current).filter(k => k !== "LANG").map(k => k + "=" + root.current[k]))))
        }
        CcRow {
            icon: "󰃭"
            label: I18n.t("Formats")
            hint: I18n.t("Date, heure, nombres, monnaie, unités et papier.")
            value: root.localeName(root.formats)
            clickable: true
            onClicked: root.pickLocale(I18n.t("Formats"), root.formats,
                v => act.run(["localectl", "set-locale", "LANG=" + (root.current.LANG ?? v)].concat(
                    ["LC_TIME", "LC_NUMERIC", "LC_MONETARY", "LC_MEASUREMENT", "LC_PAPER"].map(k => k + "=" + v))))
        }
        CcRow {
            icon: "󰄨"
            label: I18n.t("Aperçu")
            separator: false
            value: new Date().toLocaleString(root.fmtLocale, Locale.ShortFormat) + "  ·  "
                   + Number(1234567.89).toLocaleString(root.fmtLocale, "f", 2) + "  ·  "
                   + Number(42).toLocaleCurrencyString(root.fmtLocale)
        }
    }

    CcCard {
        width: root.w
        title: I18n.t("Langues installées")
        hint: I18n.t("Ajouter une langue la génère pour tout le système (mot de passe demandé dans le terminal).")
        Repeater {
            model: root.locales
            CcRow {
                required property string modelData
                icon: "󰗊"
                label: root.localeName(modelData)
                value: modelData
            }
        }
        CcRow {
            icon: "󰐕"
            label: I18n.t("Ajouter une langue…")
            clickable: true
            separator: false
            onClicked: ShellState.askPick(I18n.t("Ajouter une langue"),
                root.supported.filter(c => !root.locales.includes(c)).map(c => ({ value: c, label: root.localeName(c), hint: c })), "",
                v => Quickshell.execDetached(["kitty", "-e", "sh", "-c",
                    "sudo sed -i \"s/^#\\s*\\($1 UTF-8\\)/\\1/\" /etc/locale.gen && grep -q \"^$1 UTF-8\" /etc/locale.gen || echo \"$1 UTF-8\" | sudo tee -a /etc/locale.gen >/dev/null; "
                    + "sudo locale-gen; echo; read -p 'Entrée pour fermer' x", "sh", v]))
        }
    }
}
