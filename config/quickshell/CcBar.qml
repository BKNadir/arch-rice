import QtQuick
import Quickshell.Widgets
import Quickshell.Services.SystemTray

// Centre de contrôle : barre du haut.
Column {
    id: root
    width: parent ? parent.width : 800
    spacing: 16
    readonly property var s: Settings.data

    SettingsPanel { width: Math.min(parent.width, 760); fixedTab: "barre" }

    CcCard {
        width: Math.min(parent.width, 760)
        title: I18n.t("Horloge")
        CcRow {
            icon: "󰥔"
            label: I18n.t("Format 24 heures")
            hint: I18n.t("Sinon 12 heures avec AM / PM.")
            separator: false
            Toggle { checked: root.s.clock24h; onToggled: root.s.clock24h = !root.s.clock24h }
        }
    }

    // Tray management: show / hide each icon and change its position (same data as the bar)
    readonly property var order: { try { return JSON.parse(s.trayOrder); } catch (e) { return []; } }
    readonly property var hidden: { try { return JSON.parse(s.trayHidden); } catch (e) { return []; } }
    function key(item): string { return item?.id || item?.title || ""; }
    readonly property var trayItems: SystemTray.items.values.slice().sort((a, b) => {
        const ia = order.indexOf(key(a)), ib = order.indexOf(key(b));
        return (ia < 0 ? 1e6 : ia) - (ib < 0 ? 1e6 : ib);
    })
    function move(item, delta: int): void {
        const keys = trayItems.map(key);
        const i = keys.indexOf(key(item)), j = i + delta;
        if (i < 0 || j < 0 || j >= keys.length) return;
        keys.splice(i, 1);
        keys.splice(j, 0, key(item));
        s.trayOrder = JSON.stringify(keys);
    }
    function toggleHidden(item): void {
        const k = key(item);
        const h = hidden.filter(x => x !== k);
        if (!hidden.includes(k)) h.push(k);
        s.trayHidden = JSON.stringify(h);
    }

    CcCard {
        width: Math.min(parent.width, 760)
        title: I18n.t("Zone de notification")
        hint: root.trayItems.length === 0 ? I18n.t("Aucune application en arrière-plan.")
            : I18n.t("Dans la barre : glisser une icône pour la déplacer, sur la flèche pour la cacher ; clic du milieu = cacher / afficher.")
        Repeater {
            model: root.trayItems
            CcRow {
                id: tr
                required property var modelData
                required property int index
                icon: " "     // reserves the icon column; the real tray icon is drawn below
                label: modelData.tooltipTitle || modelData.title || modelData.id
                hint: root.hidden.includes(root.key(modelData)) ? I18n.t("Caché dans le tiroir") : I18n.t("Affiché dans la barre")
                separator: index < root.trayItems.length - 1
                IconImage {
                    x: 2
                    parent: tr
                    anchors.verticalCenter: parent.verticalCenter
                    implicitSize: 20
                    source: tr.modelData.icon
                }
                Row {
                    spacing: 6
                    CcButton { icon: "󰁝"; text: ""; enabled: tr.index > 0; onClicked: root.move(tr.modelData, -1) }
                    CcButton { icon: "󰁅"; text: ""; enabled: tr.index < root.trayItems.length - 1; onClicked: root.move(tr.modelData, 1) }
                    Toggle {
                        anchors.verticalCenter: parent.verticalCenter
                        checked: !root.hidden.includes(root.key(tr.modelData))
                        onToggled: root.toggleHidden(tr.modelData)
                    }
                }
            }
        }
    }
}
