pragma Singleton
import QtQuick
import Quickshell

// The pages of the settings: for their window, and for the search of the launcher.
Singleton {
    // Group, name, icon, title, words for the search, file
    readonly property var all: [
        { group: "CONNECTIONS", id: "reseau", icon: "󰖩", label: "NET_INTERNET", file: "CcNetwork", kw: "KW_NET" },
        { group: "CONNECTIONS", id: "bluetooth", icon: "󰂯", label: "BLUETOOTH", file: "CcBluetooth", kw: "KW_BLUETOOTH" },
        { group: "CONNECTIONS", id: "telephone", icon: "󰏲", label: "MY_PHONE", file: "CcPhone", kw: "KW_PHONE" },
        { group: "CONNECTIONS", id: "imprimantes", icon: "󰐪", label: "PRINTERS", file: "CcPrinters", kw: "KW_PRINTERS" },
        { group: "CUSTOMIZATION", id: "apparence", icon: "󰏘", label: "APPEARANCE", file: "CcAppearance", kw: "KW_APPEARANCE" },
        { group: "CUSTOMIZATION", id: "fond", icon: "󰸉", label: "WALLPAPER", file: "CcWallpaper", kw: "KW_WALLPAPER" },
        { group: "CUSTOMIZATION", id: "animations", icon: "󰖌", label: "ANIMATIONS", file: "CcAnimations", kw: "KW_ANIMATIONS" },
        { group: "CUSTOMIZATION", id: "fenetres", icon: "󰖯", label: "WIN", file: "CcWindows", kw: "KW_WIN" },
        { group: "CUSTOMIZATION", id: "barre", icon: "󰍜", label: "BAR", file: "CcBar", kw: "KW_BAR" },
        { group: "CUSTOMIZATION", id: "notifications", icon: "󰂚", label: "NOTIFS", file: "CcNotifications", kw: "KW_NOTIFICATIONS" },
        { group: "HARDWARE", id: "son", icon: "󰕾", label: "SOUND", file: "CcSound", kw: "KW_SOUND" },
        { group: "HARDWARE", id: "ecran", icon: "󰍹", label: "SCREEN", file: "CcDisplay", kw: "KW_SCREEN", more: "KW_OLED" },
        { group: "HARDWARE", id: "energie", icon: "󰁹", label: "POWER_BATTERY", file: "CcPower", kw: "KW_POWER" },
        { group: "HARDWARE", id: "clavier", icon: "󰌌", label: "KBD", file: "CcKeyboard", kw: "KW_KBD" },
        { group: "HARDWARE", id: "souris", icon: "󰍽", label: "MOUSE_TOUCHPAD", file: "CcMouse", kw: "KW_MOUSE" },
        { group: "HARDWARE", id: "tablette", icon: "󰓶", label: "TABLET_TOUCH", file: "CcTablet", kw: "KW_TABLET", needsTablet: true },
        { group: "SYSTEM", id: "applications", icon: "󰀻", label: "APPS", file: "CcApps", kw: "KW_APPS" },
        { group: "SYSTEM", id: "region", icon: "󰗊", label: "REGION_LANG", file: "CcRegion", kw: "KW_REGION" },
        { group: "SYSTEM", id: "date", icon: "󰥔", label: "DATE_TIME", file: "CcDateTime", kw: "KW_DATE" },
        { group: "SYSTEM", id: "comptes", icon: "󰀄", label: "USERS", file: "CcUsers", kw: "KW_USERS" },
        { group: "SYSTEM", id: "identite", icon: "󰈷", label: "FACE_FINGERPRINT", file: "CcIdentity", kw: "KW_FACE_FINGER", needsIdentity: true },
        { group: "SYSTEM", id: "securite", icon: "󰒃", label: "SECURITY_PRIVACY", file: "CcPrivacy", kw: "KW_SECURITY" },
        { group: "SYSTEM", id: "distance", icon: "󰢹", label: "REMOTE_ACCESS", file: "CcRemote", kw: "KW_REMOTE" },
        { group: "SYSTEM", id: "stockage", icon: "󰋊", label: "STORAGE", file: "CcStorage", kw: "KW_STORAGE" },
        { group: "SYSTEM", id: "majs", icon: "󰚰", label: "UPDATES", file: "CcUpdates", kw: "KW_UPDATES" },
        { group: "SYSTEM", id: "accessibilite", icon: "󰖽", label: "ACCESSIBILITY", file: "CcAccessibility", kw: "KW_ACCESSIBILITY" },
        { group: "SYSTEM", id: "raccourcis", icon: "󰌓", label: "SHORTCUTS", file: "CcShortcuts", kw: "KW_SHORTCUTS" },
        { group: "SYSTEM", id: "custom", icon: "󰢱", label: "CUSTOM_LUA", file: "CcCustom", kw: "KW_CUSTOM" },
        { group: "SYSTEM", id: "systeme", icon: "󰋼", label: "SYSTEM_ABOUT", file: "CcAbout", kw: "KW_SYSTEM" }
    ]
    readonly property var pages: all.filter(p => (!p.needsTablet || Tablet.supported) && (!p.needsIdentity || Biometrics.supported))
}
