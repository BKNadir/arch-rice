pragma Singleton
import QtQuick
import Quickshell

// Palette « verre liquide », typographie et constantes d'animation.
// Tout dérive des Réglages (Settings) : changer un réglage met à jour l'interface en direct.
// Le flou/réfraction derrière les surfaces est fait par Hyprland (layer rules dans hyprland.lua).
Singleton {
    readonly property var s: Settings.data
    readonly property bool oled: s.oled
    readonly property var pair: Settings.accents[s.accent] ?? Settings.accents["bleu"]

    // Surfaces : verre translucide, ou noir pur opaque en mode OLED
    readonly property color glass:       oled ? "#000000" : Qt.rgba(0.07, 0.07, 0.11, s.transparency)
    readonly property color glassStrong: oled ? "#000000" : Qt.rgba(0.06, 0.06, 0.10, Math.min(0.95, s.transparency + 0.22))
    readonly property color bg:          glassStrong
    // For a surface that knows its screen: black there or glass
    function glassOn(black: bool, strong: bool): color {
        return black ? "#000000" : strong ? Qt.rgba(0.06, 0.06, 0.10, Math.min(0.95, s.transparency + 0.22)) : Qt.rgba(0.07, 0.07, 0.11, s.transparency);
    }
    readonly property color surface:     Qt.rgba(1, 1, 1, oled ? 0.07 : 0.055)
    readonly property color surfaceHi:   Qt.rgba(1, 1, 1, oled ? 0.13 : 0.12)
    readonly property color border:      Qt.rgba(1, 1, 1, oled ? 0.12 : 0.09)
    readonly property color borderHi:    Qt.rgba(1, 1, 1, 0.22)
    readonly property color sheen:       oled ? "transparent" : Qt.rgba(1, 1, 1, 0.07)

    // Texte et accents
    readonly property color fg:       oled ? "#d8dcea" : "#eceffa"
    readonly property color fgDim:    Qt.rgba(0.85, 0.88, 0.98, 0.55)
    readonly property color accent:   pair[0]
    readonly property color accent2:  pair[1]
    readonly property color accentSoft: Qt.rgba(accent.r, accent.g, accent.b, 0.18)
    readonly property color accentLine: Qt.rgba(accent.r, accent.g, accent.b, 0.40)
    readonly property color accentInk: "#10121c"
    readonly property color good:     "#a6e3a1"
    readonly property color warn:     "#f9d88b"
    readonly property color bad:      "#ff8fa3"

    readonly property string font:     "Fira Sans"
    readonly property string iconFont: "FiraCode Nerd Font"
    // Mode tablette : interface agrandie pour le doigt (ts = facteur d'échelle tactile)
    readonly property bool touch: Tablet.active && s.tabletUi
    readonly property real ts: touch ? 1.3 : 1

    readonly property int fontSize: Math.round(13 * s.textScale * (touch ? 1.12 : 1))

    readonly property int radius: Math.round(s.radius * 0.64)
    readonly property int radiusLg: s.radius
    readonly property int barHeight: Math.round(38 * Math.max(1, s.textScale) * ts)
    // One gap everywhere: screen edge, bar, menus and tiles follow the windows' spacing setting.
    readonly property int gap: Math.max(4, s.gaps)

    // Animations : multiplicateurs appliqués à toutes les durées (tk) et à tous les ressorts (sk, dk)
    readonly property string animMode: s.animations
    readonly property real tk: animMode === "aucune" ? 0 : animMode === "rapide" ? 0.6 : 1
    readonly property real sk: animMode === "aucune" ? 40 : animMode === "rapide" ? 2 : 1
    readonly property real dk: animMode === "aucune" ? 10 : animMode === "rapide" ? 2 : 1

    readonly property int fast: Math.round(140 * tk)
    readonly property int med: Math.round(260 * tk)
    readonly property int slow: Math.round(420 * tk)
    readonly property real spring: 3.6 * sk
    readonly property real damping: Math.min(1, 0.26 * dk)
    readonly property real mass: 1.0
}
