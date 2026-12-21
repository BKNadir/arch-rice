import QtQuick

// Centre de contrôle : reprend la catégorie « animations » du panneau Réglages.
Column {
    width: parent ? parent.width : 800
    spacing: 16
    SettingsPanel { width: Math.min(parent.width, 760); fixedTab: "animations" }
}
