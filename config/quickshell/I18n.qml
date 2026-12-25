pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Interface translations. Keys are short, explicit English in UPPER_SNAKE_CASE:
//   I18n.t("SETTINGS")          -> "Réglages" in French
//   I18n.t("X_RESULTS", [n])    -> replaces %1, %2…
// Dictionaries: i18n/<lang>.json, { "KEY": "text" }. A key missing from a language falls back to English.
// Prefixes: ERR_ errors, BIND_ and CAT_ Hyprland shortcuts, KW_ search words, KEY_ keyboard keys; X is a value.
// Language: Settings.data.language, or "auto" = the system's (LANG).
Singleton {
    id: root

    // Langues proposées : code, nom dans la langue, sens d'écriture
    readonly property var languages: [
        { code: "fr", name: "Français" },          { code: "en", name: "English" },
        { code: "nl", name: "Nederlands" },        { code: "de", name: "Deutsch" },
        { code: "es", name: "Español" },           { code: "it", name: "Italiano" },
        { code: "pt", name: "Português" },         { code: "pl", name: "Polski" },
        { code: "cs", name: "Čeština" },           { code: "sv", name: "Svenska" },
        { code: "da", name: "Dansk" },             { code: "nb", name: "Norsk bokmål" },
        { code: "fi", name: "Suomi" },             { code: "ro", name: "Română" },
        { code: "hu", name: "Magyar" },            { code: "el", name: "Ελληνικά" },
        { code: "tr", name: "Türkçe" },            { code: "ru", name: "Русский" },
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
    readonly property string lang: {
        const s = Settings.data.language;
        return s && s !== "auto" && languages.some(x => x.code === s) ? s : systemLang;
    }
    readonly property bool rtl: languages.find(x => x.code === lang)?.rtl ?? false
    readonly property string locale: ({ zh: "zh_CN", nb: "nb_NO", pt: "pt_PT", en: "en_GB" })[lang] ?? lang

    property var dict: ({})         // the chosen language
    property var fallback: ({})     // English, for what it lacks

    function read(text: string): var {
        try { return JSON.parse(text); } catch (e) { return {}; }
    }

    FileView {
        path: Quickshell.shellPath("i18n/en.json")
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.fallback = root.read(text())
    }
    FileView {
        path: Quickshell.shellPath("i18n/" + root.lang + ".json")
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.dict = root.read(text())
        onLoadFailed: root.dict = {}
    }

    function t(key: string, args: var): string {
        let r = root.dict[key] ?? root.fallback[key] ?? key;
        if (args) for (let i = 0; i < args.length; i++) r = r.split("%" + (i + 1)).join(String(args[i]));
        return r;
    }

    // For searches: no accents, no capitals, "Super + X" as "super x"
    function plain(text: string): string {
        return text.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().replace(/[+\s]+/g, " ").trim();
    }

    // Hyprland bind description "CATEGORY|TEXT[|KEYS]", each part a key or plain text.
    function parts(desc: string): var {
        const p = desc.split("|");
        return p.length > 1 ? { cat: t(p[0]), text: t(p[1]) } : { cat: t("MISC"), text: t(p[0]) };
    }
}
