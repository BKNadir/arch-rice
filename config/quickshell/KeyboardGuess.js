.pragma library

// Recognises a keyboard from the place of a few of its keys. A candidate is a group of layouts with the same keys.
// The next key asked for is the one that tells the most of them apart.

function start(all, otherAlphabet) {
    const groups = {};
    for (const l of all) {
        if (Object.values(l.keys).includes("e") === otherAlphabet) continue;
        const id = JSON.stringify([l.keys, l.shift]);
        if (!groups[id]) groups[id] = { keys: l.keys, shift: l.shift, alt: l.alt, layouts: [] };
        groups[id].layouts.push({ layout: l.layout, variant: l.variant, label: l.label });
    }
    return Object.values(groups);
}

// The keys a sign is printed on, without AltGr
function places(group, sign) {
    return Object.keys(group.keys).filter(c => group.keys[c] === sign || group.shift[c] === sign);
}

function kindOf(sign) {
    if (/^[a-z]$/.test(sign)) return 0;
    if (sign.toLowerCase() !== sign.toUpperCase()) return 1;
    return /^[0-9]$/.test(sign) ? 3 : 2;
}

// The next sign to look for, "" when nothing tells the candidates apart any more
function question(groups, asked) {
    if (groups.length < 2) return "";
    const latin = Object.values(groups[0].keys).includes("e");
    const signs = new Set();
    for (const g of groups) for (const s of Object.values(g.keys).concat(Object.values(g.shift))) signs.add(s);
    let best = "", bestCost = Infinity;
    for (const s of signs) {
        if (asked.includes(s) || s.length > 1 || "`´¨^~¸ˇ˘˙°˛˝¯'\",.-_|".includes(s)) continue;       // too small, or alike
        if (s !== s.toLowerCase()) continue;
        if (latin && !/^[a-z0-9!"#$%&()*+/:;<=>?@[\\\]{}£§µ²éèçàùñßäöüåøæışğőűžščýłþðãõ]$/.test(s)) continue;     // seldom seen
        const parts = {};
        let unsure = false;
        for (const g of groups) {
            const at = places(g, s);
            // Printed on the key for AltGr: its owner would show it, and be misunderstood
            if (at.length === 0 && g.alt.includes(s)) { unsure = true; break; }
            const id = at.join();
            parts[id] = (parts[id] ?? 0) + 1;
        }
        const sizes = Object.values(parts);
        if (unsure || sizes.length < 2) continue;
        // How many are left on average; a plain letter is easier to find
        const cost = sizes.reduce((sum, n) => sum + n * n, 0) / groups.length + kindOf(s) * 0.4;
        if (cost < bestCost) { best = s; bestCost = cost; }
    }
    return best;
}

// `code` 0: the keyboard has no such key
function answer(groups, sign, code) {
    return groups.filter(g => {
        const at = places(g, sign);
        return code === 0 ? at.length === 0 : at.includes(String(code));
    });
}

// The layouts left, the likely ones first: those of the country, then the most common ones
function result(groups, country) {
    const common = ["us", "gb", "fr", "be", "de", "ch", "es", "it", "pt", "br", "latam", "ca", "nl", "se", "no", "dk", "fi", "pl", "cz", "ru", "ua", "gr"];
    const rank = l => (l.layout === country ? 0 : 1 + (common.indexOf(l.layout) + 1 || 50)) + (l.variant === "" ? 0 : 0.5);
    return groups.reduce((all, g) => all.concat(g.layouts), []).sort((a, b) => rank(a) - rank(b) || a.label.localeCompare(b.label));
}
