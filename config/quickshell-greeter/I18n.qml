pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Interface translations. The French source string is the key:
//   I18n.t("Se connecter")            -> "Sign in" in English
//   I18n.t("%1 résultats", [n])       -> replaces %1, %2…
// Dictionaries: local i18n/<lang>.json first (greeter-specific strings), then the
// DE's dictionaries: read live in preview from ~/.config/quickshell/i18n/, and under greetd
// from /var/lib/arch-rice-greeter/i18n/ (copied by arch-rice-greeter-sync).
Singleton {
    id: root

    // Offered languages: code, native name, writing direction
    readonly property var languages: [
        { code: "fr", name: "Français" },          { code: "en", name: "English" },
        { code: "nl", name: "Nederlands" },        { code: "de", name: "Deutsch" },
        { code: "es", name: "Español" },           { code: "it", name: "Italiano" },
        { code: "pt", name: "Português" },         { code: "pl", name: "Polski" },
        { code: "cs", name: "Čeština" },           { code: "sv", name: "Svenska" },
        { code: "da", name: "Dansk" },             { code: "nb", name: "Norsk bokmål" },
        { code: "fi", name: "Suomi" },             { code: "ro", name: "Română" },
        { code: "hu", name: "Magyar" },            { code: "el", name: "Ελληνικά" },
        { code: "tr", name: "Türkçe" },             { code: "ru", name: "Русский" },
        { code: "uk", name: "Українська" },        { code: "ar", name: "العربية", rtl: true },
        { code: "he", name: "עברית", rtl: true },  { code: "hi", name: "हिन्दी" },
        { code: "id", name: "Bahasa Indonesia" },  { code: "vi", name: "Tiếng Việt" },
        { code: "zh", name: "简体中文" },           { code: "ja", name: "日本語" },
        { code: "ko", name: "한국어" }
    ]

    readonly property string systemLang: {
        const l = (Quickshell.env("LC_MESSAGES") || Quickshell.env("LANG") || "fr").split(/[_.@]/)[0];
        return languages.some(x => x.code === l) ? l : (l === "no" || l === "nn" ? "nb" : "en");
    }
    // Language chosen in the greeter itself, overriding the DE setting until next launch
    property string overrideLang: ""
    readonly property string lang: {
        if (overrideLang !== "" && languages.some(x => x.code === overrideLang)) return overrideLang;
        const s = Settings.data.language;
        return s && s !== "auto" && languages.some(x => x.code === s) ? s : systemLang;
    }
    readonly property bool rtl: languages.find(x => x.code === lang)?.rtl ?? false
    readonly property string locale: ({ zh: "zh_CN", nb: "nb_NO", pt: "pt_PT", en: "en_GB" })[lang] ?? lang

    property var base: ({})     // DE dictionaries
    property var extra: ({})    // greeter-specific strings

    function parse(text: string): var {
        try { return JSON.parse(text); } catch (e) { return {}; }
    }

    FileView {
        id: extraFile
        path: root.lang === "fr" ? "" : Quickshell.shellPath("i18n/" + root.lang + ".json")
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.extra = parse(text())
        onLoadFailed: root.extra = {}
        onPathChanged: if (path === "") root.extra = {}
    }

    FileView {
        id: baseFile
        path: {
            if (root.lang === "fr") return "";
            const name = "i18n/" + root.lang + ".json";
            if (Quickshell.env("QS_GREETER_LIVE") === "1") {
                const dir = Quickshell.env("QS_GREETER_STATE_DIR") || "/var/lib/arch-rice-greeter";
                return dir + "/" + name;
            }
            return (Quickshell.env("HOME") || "") + "/.config/quickshell/" + name;
        }
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.base = parse(text())
        onLoadFailed: root.base = {}
        onPathChanged: if (path === "") root.base = {}
    }

    function t(s: string, args: var): string {
        let r = s;
        if (root.lang !== "fr") r = root.extra[s] ?? root.base[s] ?? s;
        if (args) for (let i = 0; i < args.length; i++) r = r.split("%" + (i + 1)).join(String(args[i]));
        return r;
    }
}
