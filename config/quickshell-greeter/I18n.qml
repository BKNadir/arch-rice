pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Interface translations. Keys are short, explicit English in UPPER_SNAKE_CASE:
//   I18n.t("SIGN_IN")                 -> "Se connecter" in French
//   I18n.t("X_SESSIONS", [n])         -> replaces %1, %2…
// Dictionaries: local i18n/<lang>.json first (greeter-specific strings), then the
// DE's dictionaries: read live in preview from ~/.config/quickshell/i18n/, and under greetd
// from /var/lib/simple-arch-greeter/i18n/ (copied by simple-arch-greeter-sync).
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
    property var baseEn: ({})
    property var extraEn: ({})

    function parse(text: string): var {
        try { return JSON.parse(text); } catch (e) { return {}; }
    }

    // Where the DE keeps its dictionary of a language.
    function basePath(lang: string): string {
        const name = "i18n/" + lang + ".json";
        if (Quickshell.env("QS_GREETER_LIVE") === "1") {
            const dir = Quickshell.env("QS_GREETER_STATE_DIR") || "/var/lib/simple-arch-greeter";
            return dir + "/" + name;
        }
        return (Quickshell.env("HOME") || "") + "/.config/quickshell/" + name;
    }

    // English, for what the language lacks
    FileView {
        path: Quickshell.shellPath("i18n/en.json")
        blockLoading: true
        printErrors: false
        onLoaded: root.extraEn = parse(text())
    }
    FileView {
        path: root.basePath("en")
        blockLoading: true
        printErrors: false
        onLoaded: root.baseEn = parse(text())
    }

    FileView {
        id: extraFile
        path: Quickshell.shellPath("i18n/" + root.lang + ".json")
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.extra = parse(text())
        onLoadFailed: root.extra = {}
    }

    FileView {
        id: baseFile
        path: root.basePath(root.lang)
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.base = parse(text())
        onLoadFailed: root.base = {}
    }

    function t(s: string, args: var): string {
        let r = root.extra[s] ?? root.base[s] ?? root.extraEn[s] ?? root.baseEn[s] ?? s;
        if (args) for (let i = 0; i < args.length; i++) r = r.split("%" + (i + 1)).join(String(args[i]));
        return r;
    }
}
