pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.UPower

// The icons of the right island: their order, and the ones the user does not want to see.
// Kept in the settings (barOrder, barHidden); an icon the settings do not know takes its default place.
Singleton {
    id: root

    // With a battery, the awake mode is in its menu; without one there is no such menu, and it has its own icon
    readonly property bool battery: UPower.displayDevice?.isLaptopBattery ?? false
    // From left to right
    readonly property var all: [
        { id: "tray",      icon: "󰀻", label: "TRAY_AREA" },
        { id: "tablet",    icon: "󰓶", label: "TABLET" },
        { id: "notes",     icon: "󰂚", label: "NOTIFS" },
        { id: "keyboard",  icon: "󰌌", label: "BAR_LAYOUT" },
        { id: "updates",   icon: "󰚰", label: "UPDATES" },
        { id: "phone",     icon: "󰏲", label: "MY_PHONE" },
        { id: "bluetooth", icon: "󰂯", label: "BLUETOOTH" },
        { id: "wifi",      icon: "󰤨", label: "WIFI" },
        { id: "sound",     icon: "󰕾", label: "SOUND" },
        { id: "awake",     icon: "󰅶", label: "BAR_AWAKE" },
        { id: "battery",   icon: "󰁹", label: "BATTERY" },
        { id: "power",     icon: "⏻", label: "BIND_UI_POWER" }
    ].filter(i => i.id !== (battery ? "awake" : "battery"))
    readonly property var ids: all.map(i => i.id)

    function list(text: string): var {
        try { const l = JSON.parse(text); return Array.isArray(l) ? l.filter((id, n) => ids.includes(id) && l.indexOf(id) === n) : []; } catch (e) { return []; }
    }
    readonly property var hidden: list(Settings.data.barHidden)
    readonly property var order: {
        const known = list(Settings.data.barOrder);
        ids.forEach((id, n) => { if (!known.includes(id)) known.splice(n === 0 ? 0 : known.indexOf(ids[n - 1]) + 1, 0, id); });
        return known;
    }
    readonly property var shown: order.filter(id => !hidden.includes(id))
    readonly property bool custom: hidden.length > 0 || order.join() !== ids.join()

    function about(id: string): var { return all.find(i => i.id === id); }
    function show(id: string, on: bool): void {
        Settings.data.barHidden = JSON.stringify(hidden.filter(h => h !== id).concat(on ? [] : [id]));
    }
    function move(id: string, to: int): void {
        const next = order.filter(o => o !== id);
        next.splice(Math.max(0, Math.min(next.length, to)), 0, id);
        Settings.data.barOrder = JSON.stringify(next);
    }
    function reset(): void { Settings.data.barOrder = "[]"; Settings.data.barHidden = "[]"; }
}
