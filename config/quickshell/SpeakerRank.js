.pragma library

// How good an output is to fall back to, from what "pactl -f json list sinks" tells of it: the lowest first,
// 0 when it cannot be used. The PC's own speakers, then those on USB, the line out, the optical output, a
// Bluetooth speaker, a screen, and headphones last: nobody may be wearing them.
const KINDS = ["", "built-in", "usb", "line", "line?", "spdif", "bluetooth", "other", "screen", "headphones"];

function kind(sink) {
    const p = sink.properties || {}, ports = sink.ports || [];
    const bus = p["device.bus"] || (p["device.api"] === "bluez5" ? "bluetooth" : "");
    if (!bus && !p["device.api"]) return "";                                  // made by a program
    const active = ports.find(o => o.name === sink.active_port);
    if (active && active.availability === "not available") return "";
    const type = active ? active.type : "", shape = p["device.form_factor"] || p["device.form-factor"] || "";
    const all = [sink.name, sink.description, p["device.product.name"], p["device.profile.name"]].join(" ");

    if (type === "HDMI" || /hdmi|displayport/i.test(all)) return "screen";
    if (/^(headset|headphone|hands-free|handset)$/.test(shape) || /^(Headphones|Headset|Handsfree|Earpiece|Handset)$/.test(type)
        || /head(set|phone)|earphone|earbud|buds|casque|webcam/i.test(all)) return "headphones";
    if (bus === "bluetooth") return "bluetooth";
    if (type === "SPDIF" || /iec958|s\/?pdif|optical/i.test(all)) return bus === "usb" ? "usb" : "spdif";
    if (bus === "usb") return "usb";
    if (type === "Speaker" || shape === "internal") return "built-in";
    if (type === "Line" || type === "Analog") return active.availability === "available" ? "line" : "line?";
    return "other";
}

function best(sinks) {
    return sinks.map(s => ({ name: s.name, rank: KINDS.indexOf(kind(s)) })).filter(s => s.rank > 0)
        .sort((a, b) => a.rank - b.rank || (a.name < b.name ? -1 : 1))[0]?.name ?? "";
}
