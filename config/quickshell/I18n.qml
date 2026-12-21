pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Traductions de l'interface. Le texte source (français) sert de clé :
//   I18n.t("Réglages")                 → « Settings » en anglais
//   I18n.t("%1 appareils", [n])        → remplace %1, %2…
// Dictionnaires : i18n/<langue>.json  { "texte français": "traduction" }.
// Langue : Settings.data.language, ou « auto » = langue du système (LANG).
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

    property var dict: ({})

    FileView {
        path: root.lang === "fr" ? "" : Quickshell.shellPath("i18n/" + root.lang + ".json")
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { try { root.dict = JSON.parse(text()); } catch (e) { root.dict = {}; } }
        onLoadFailed: root.dict = {}
        onPathChanged: if (path === "") root.dict = {}
    }

    function t(s: string, args: var): string {
        let r = (root.lang !== "fr" && root.dict[s]) ? root.dict[s] : s;
        if (args) for (let i = 0; i < args.length; i++) r = r.split("%" + (i + 1)).join(String(args[i]));
        return r;
    }

    // Hyprland bind description "Category|Text[|key hints]": lookup the full string first
    // (dictionaries store it whole), then fall back to translating the parts separately.
    function parts(desc: string): var {
        const tr = t(desc);
        const p = desc.split("|");
        const cat = p.length > 1 ? p[0] : "Divers";
        const text = p.length > 1 ? p[1] : p[0];
        if (tr !== desc && tr.includes("|")) {
            const q = tr.split("|");
            return { cat: q[0], text: q.length > 1 ? q[1] : text };
        }
        return { cat: t(cat), text: t(text) };
    }
}
