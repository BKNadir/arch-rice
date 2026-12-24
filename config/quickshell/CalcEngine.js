.pragma library
// The calculator's own reader of expressions: text in, function out. Nothing is ever run as code.
//   compile(text, env) -> { value: x => number }             an expression, x being the variable of the curves
//                      -> { name, value }                    a = ...
//                      -> { name, params, value: (...) }     f(x) = ...
// env: { vars: { name: number }, funcs: { name: function }, deg: bool }
// What cannot be read throws { bad: true, end: bool }: end when the text only seems unfinished.

const constants = { pi: Math.PI, "π": Math.PI, e: Math.E, phi: (1 + Math.sqrt(5)) / 2, tau: 2 * Math.PI, inf: Infinity, "∞": Infinity };

function near0(v) { return Math.abs(v) < 4e-16 ? 0 : v; }
function whole(v) { return Number.isInteger(v) ? v : NaN; }
function gcd(a, b) { a = Math.abs(whole(a)); b = Math.abs(whole(b)); while (b) [a, b] = [b, a % b]; return a; }
function mod(a, b) { return b === 0 ? NaN : a - b * Math.floor(a / b); }

// Lanczos, for the factorial of a number that is not whole
function gamma(z) {
    if (z < 0.5) return Math.PI / (Math.sin(Math.PI * z) * gamma(1 - z));
    const g = [0.99999999999980993, 676.5203681218851, -1259.1392167224028, 771.32342877765313, -176.61502916214059,
               12.507343278686905, -0.13857109526572012, 9.9843695780195716e-6, 1.5056327351493116e-7];
    z -= 1;
    let a = g[0];
    for (let i = 1; i < 9; i++) a += g[i] / (z + i);
    const t = z + 7.5;
    return Math.sqrt(2 * Math.PI) * Math.pow(t, z + 0.5) * Math.exp(-t) * a;
}
function factorial(n) {
    if (!Number.isInteger(n)) return gamma(n + 1);
    if (n < 0) return NaN;
    if (n > 170) return Infinity;
    let r = 1;
    for (let i = 2; i <= n; i++) r *= i;
    return r;
}
function arrange(n, k) {
    if (!Number.isInteger(n) || !Number.isInteger(k) || k < 0 || n < 0) return NaN;
    if (k > n) return 0;
    if (k > 10000) return Infinity;
    let r = 1;
    for (let i = 0; i < k; i++) r *= n - i;
    return r;
}
function choose(n, k) {
    if (!Number.isInteger(n) || !Number.isInteger(k) || k < 0 || n < 0) return NaN;
    if (k > n) return 0;
    k = Math.min(k, n - k);
    if (k > 10000) return Infinity;
    let r = 1;
    for (let i = 1; i <= k; i++) r = r * (n - k + i) / i;
    return Math.round(r);
}
function power(a, b) {
    const r = Math.pow(a, b);
    if (!isNaN(r) || a >= 0) return r;
    const n = Math.round(1 / b);        // (-8)^(1/3): an odd root of a negative number exists
    return Math.abs(1 / b - n) < 1e-12 && n % 2 !== 0 ? -Math.pow(-a, b) : NaN;
}

// name: [fewest arguments, most, function]
const plain = {
    sqrt: [1, 1, Math.sqrt], cbrt: [1, 1, Math.cbrt], root: [2, 2, (v, n) => power(v, 1 / n)],
    exp: [1, 1, Math.exp], ln: [1, 1, Math.log], log: [1, 2, (v, b) => b === undefined ? Math.log10(v) : Math.log(v) / Math.log(b)],
    log2: [1, 1, Math.log2], abs: [1, 1, Math.abs], sign: [1, 1, Math.sign],
    floor: [1, 1, Math.floor], ceil: [1, 1, Math.ceil], frac: [1, 1, v => v - Math.trunc(v)],
    round: [1, 2, (v, n) => { const p = Math.pow(10, n ?? 0); return Math.round(v * p) / p; }],
    min: [1, 99, (...l) => Math.min(...l)], max: [1, 99, (...l) => Math.max(...l)],
    mean: [1, 99, (...l) => l.reduce((a, b) => a + b, 0) / l.length],
    gcd: [2, 2, gcd], lcm: [2, 2, (a, b) => a === 0 || b === 0 ? 0 : Math.abs(a * b) / gcd(a, b)],
    mod: [2, 2, mod], fact: [1, 1, factorial], ncr: [2, 2, choose], npr: [2, 2, arrange], rand: [0, 0, Math.random],
    sinh: [1, 1, Math.sinh], cosh: [1, 1, Math.cosh], tanh: [1, 1, Math.tanh],
    asinh: [1, 1, Math.asinh], acosh: [1, 1, Math.acosh], atanh: [1, 1, Math.atanh]
};
const turns = { sin: v => near0(Math.sin(v)), cos: v => near0(Math.cos(v)), tan: v => near0(Math.cos(v)) === 0 ? NaN : near0(Math.tan(v)) };
const angles = { asin: Math.asin, acos: Math.acos, atan: Math.atan };
// Their first argument is an expression in x: deriv(x^2, 3), integral(sin(x), 0, pi), sum(1/x, 1, 10), solve(x^2-2, 0, 5)
const over = {
    deriv: [2, 2, (f, a) => derivative(f, a)],
    integral: [3, 3, integral],
    sum: [3, 3, (f, a, b) => gather(f, a, b, 0, (r, v) => r + v)],
    prod: [3, 3, (f, a, b) => gather(f, a, b, 1, (r, v) => r * v)],
    solve: [3, 3, (f, a, b) => roots(f, a, b, 400)[0] ?? NaN]
};
const functionNames = Object.keys(plain).concat(Object.keys(turns), Object.keys(angles), Object.keys(over));

function gather(f, a, b, start, join) {
    if (!Number.isInteger(a) || !Number.isInteger(b) || b - a > 200000) return NaN;
    let r = start;
    for (let i = a; i <= b; i++) r = join(r, f(i));
    return r;
}
function derivative(f, x) {
    const h = 1e-3 * Math.max(1, Math.abs(x));
    return (f(x - 2 * h) - 8 * f(x - h) + 8 * f(x + h) - f(x + 2 * h)) / (12 * h);
}
function integral(f, a, b) {
    if (!isFinite(a) || !isFinite(b)) return NaN;
    let left = 60000;
    const simpson = (fa, fm, fb, w) => w / 6 * (fa + 4 * fm + fb);
    function part(a, b, fa, fm, fb, all, eps, depth) {
        const m = (a + b) / 2, fl = f((a + m) / 2), fr = f((m + b) / 2);
        const l = simpson(fa, fl, fm, m - a), r = simpson(fm, fr, fb, b - m), d = l + r - all;
        left -= 2;
        if (depth <= 0 || left < 0 || Math.abs(d) <= 15 * eps) return l + r + d / 15;
        return part(a, m, fa, fl, fm, l, eps / 2, depth - 1) + part(m, b, fm, fr, fb, r, eps / 2, depth - 1);
    }
    let r = 0;
    const pieces = 16, w = (b - a) / pieces;
    for (let i = 0; i < pieces; i++) {
        const p = a + i * w, q = p + w, fp = f(p), fm = f((p + q) / 2), fq = f(q);
        r += part(p, q, fp, fm, fq, simpson(fp, fm, fq, w), 1e-12, 24);
    }
    return Math.abs(r) < 1e-13 ? 0 : r;
}

// ---- Reading

function fail(end) { throw { bad: true, end: !!end }; }

function tokens(text, known) {
    const s = text.replace(/×|·|⋅/g, "*").replace(/÷|∕/g, "/").replace(/−|–/g, "-").replace(/\*\*/g, "^");
    const out = [], inCall = [];
    const small = { "²": 2, "³": 3, "⁴": 4 };
    let i = 0;
    while (i < s.length) {
        const rest = s.slice(i);
        let m;
        if ((m = /^\s+/.exec(rest))) { i += m[0].length; continue; }
        if ((m = /^0(x[0-9a-f]+|b[01]+|o[0-7]+)(?![\w.])/i.exec(rest))) { out.push({ n: Number(m[0].toLowerCase()) }); i += m[0].length; continue; }
        // A comma between two digits is a decimal one, unless it separates the arguments of a function
        const sep = inCall.includes(true) ? "\\." : "[.,]";
        if ((m = new RegExp("^(\\d+(" + sep + "\\d*)?|\\.\\d+)(e[+-]?\\d+)?", "i").exec(rest))) {
            out.push({ n: Number(m[0].replace(",", ".")) }); i += m[0].length; continue;
        }
        if ((m = /^[a-zA-Zπτφ∞_][a-zA-Z0-9_πτφ∞]*/.exec(rest))) {
            for (const w of words(m[0], known)) out.push(w);
            i += m[0].length; continue;
        }
        const c = s[i++];
        if (small[c]) { out.push({ op: "^" }, { n: small[c] }); continue; }
        if (c === "√") { out.push({ id: "sqrt" }); continue; }
        if (c === "(") {
            const before = out[out.length - 1];
            inCall.push(before?.id !== undefined && known.isFunction(before.id));
        } else if (c === ")") inCall.pop();
        if (!"+-*/^()!%=,;|".includes(c)) fail();
        out.push({ op: c === ";" ? "," : c });
    }
    return out;
}
// "2pix" is 2 pi x: a word that is not known is cut into the longest known ones
function words(word, known) {
    if (known.has(word)) return [{ id: known.real(word) }];
    const out = [];
    let i = 0;
    while (i < word.length) {
        const digits = /^\d+/.exec(word.slice(i));
        if (digits && out.length > 0) { out.push({ n: Number(digits[0]) }); i += digits[0].length; continue; }
        let n = word.length - i;
        while (n > 0 && !known.has(word.slice(i, i + n))) n--;
        if (n === 0) return [{ id: word, unknown: true }];
        out.push({ id: known.real(word.slice(i, i + n)) });
        i += n;
    }
    return out;
}

function compile(text, env) {
    let m = /^\s*([a-zA-Z][a-zA-Z0-9_]*)\s*(?:\(\s*([a-zA-Z]\w*(?:\s*[,;]\s*[a-zA-Z]\w*)*)\s*\))?\s*=(.*)$/.exec(text);
    if (m) {
        const name = m[1], params = m[2] ? m[2].split(/[,;]/).map(p => p.trim()) : null;
        if (name === "y" && !params) return { value: expression(m[3], env, ["x"]) };
        if (constants[name] !== undefined || functionNames.includes(name.toLowerCase()) || name === "x" || name === "ans") fail();
        if (!params) {
            const f = expression(m[3], env, []);
            return { name: name, value: f() };
        }
        // What it uses is looked up when it is called, so f(x) = a*x follows a. Not itself: that has no end.
        if (new RegExp("(^|[^a-zA-Z_])" + name + "\\s*\\(").test(m[3])) fail();
        return { name: name, params: params, value: expression(m[3], env, params) };
    }
    return { value: expression(text, env, ["x"]) };
}

function expression(text, env, params) {
    const known = {
        has: w => params.includes(w) || env.vars[w] !== undefined || !!env.funcs[w] || constants[w] !== undefined || functionNames.includes(w.toLowerCase()),
        real: w => params.includes(w) || env.vars[w] !== undefined || env.funcs[w] || constants[w] !== undefined ? w : w.toLowerCase(),
        isFunction: w => !params.includes(w) && (!!env.funcs[w] || functionNames.includes(w))
    };
    const list = tokens(text, known);
    let at = 0, bars = 0;
    const deg = env.deg ? Math.PI / 180 : 1;
    const op = c => list[at]?.op === c;
    const eat = c => { if (!op(c)) fail(at >= list.length); at++; };

    // Each reader gives a function of the scope, the array of the values of params
    function sum() {
        let left = product();
        while (op("+") || op("-")) {
            const sign = list[at++].op === "+" ? 1 : -1, a = left, b = product();
            left = b.percent ? s => { const v = a(s); return v + sign * v * b(s); }      // 200 + 10 %
                 : s => a(s) + sign * b(s);
        }
        return left;
    }
    function starts() {
        const t = list[at];
        return t !== undefined && (t.n !== undefined || t.id !== undefined || t.op === "(" || (t.op === "|" && bars === 0));
    }
    function product() {
        let left = signed();
        for (;;) {
            const a = left;
            if (op("*")) { at++; const b = signed(); left = s => a(s) * b(s); }
            else if (op("/")) { at++; const b = signed(); left = s => a(s) / b(s); }
            else if (op("%")) { at++; const b = signed(); left = s => mod(a(s), b(s)); }
            else if (starts()) { const b = raised(); left = s => a(s) * b(s); }
            else return left;
        }
    }
    function signed() {
        if (op("-")) { at++; const v = signed(); const r = s => -v(s); r.percent = v.percent; return r; }
        if (op("+")) { at++; return signed(); }
        return raised();
    }
    function raised() {
        const a = after();
        if (!op("^")) return a;
        at++;
        const b = signed();
        return s => power(a(s), b(s));
    }
    function after() {
        let v = one();
        for (;;) {
            const a = v;
            if (op("!")) { at++; v = s => factorial(a(s)); }
            else if (op("%")) {
                const next = list[at + 1];      // 10 % 3 is what is left of the division, 10 % is a tenth
                if (next && (next.n !== undefined || next.id !== undefined || next.op === "(")) return v;
                at++;
                v = s => a(s) / 100;
                v.percent = true;
            } else return v;
        }
    }
    function one() {
        const t = list[at++];
        if (t === undefined) fail(true);
        if (t.n !== undefined) return () => t.n;
        if (t.op === "(") {
            const outside = bars;
            bars = 0;
            const v = sum();
            if (at < list.length) eat(")");       // one left open at the end closes by itself
            bars = outside;
            return s => v(s);
        }
        if (t.op === "|") {
            bars++;
            const v = sum();
            eat("|");
            bars--;
            return s => Math.abs(v(s));
        }
        if (t.id === undefined) fail();
        const id = t.id;
        if (t.unknown) fail(at >= list.length);
        if (params.includes(id)) { const i = params.indexOf(id); return s => s[i]; }
        if (known.isFunction(id)) return call(id);
        if (env.vars[id] !== undefined) return () => env.vars[id];
        return () => constants[id];
    }
    function call(id) {
        let args = [];
        const own = env.funcs[id];
        const inX = !own && over[id];
        if (op("(")) {
            at++;
            const outside = bars;
            bars = 0;
            if (!op(")")) {
                args.push(sum());
                while (op(",")) { at++; args.push(sum()); }
            }
            if (at < list.length) eat(")");
            bars = outside;
        } else if (plain[id]?.[1] === 0) {
            args = [];
        } else {
            if (inX) fail(at >= list.length);
            args.push(raised());        // sin x
        }
        if (own) {
            if (args.length !== own.params.length) fail(at >= list.length);
            return s => (env.funcs[id] ?? own).value(...args.map(a => a(s)));
        }
        if (turns[id] || angles[id]) {
            if (args.length !== 1) fail();
            const a = args[0], f = turns[id] ?? angles[id];
            return turns[id] ? s => f(a(s) * deg) : s => f(a(s)) / deg;
        }
        const [least, most, f] = plain[id] ?? inX;
        if (args.length < least) fail(at >= list.length);
        if (args.length > most) fail();
        if (inX) {
            const i = params.indexOf("x");
            if (i < 0) fail();
            return s => f(v => { const own = s.slice(); own[i] = v; return args[0](own); }, ...args.slice(1).map(a => a(s)));
        }
        return s => f(...args.map(a => a(s)));
    }

    if (list.length === 0) fail(true);
    const v = sum();
    if (at < list.length) fail();
    return (...s) => v(params.map((p, i) => s[i] ?? NaN));
}

// ---- Curves

// Where f crosses zero between a and b, looked for in n steps
function roots(f, a, b, n) {
    const out = [], w = (b - a) / n;
    let x0 = a, y0 = f(a);
    if (y0 === 0) out.push(a);
    for (let i = 1; i <= n; i++) {
        const x1 = a + i * w, y1 = f(x1);
        if (y1 === 0) out.push(x1);
        else if (y0 * y1 < 0) {
            let l = x0, r = x1, yl = y0;
            for (let k = 0; k < 60; k++) {
                const m = (l + r) / 2, y = f(m);
                if (y === 0) { l = r = m; break; }
                if (y * yl < 0) r = m; else { l = m; yl = y; }
            }
            const x = (l + r) / 2;
            // 1/x changes sign without crossing
            if (Math.abs(f(x)) <= Math.max(Math.abs(y0), Math.abs(y1)) * 1e-3 + 1e-9) out.push(x);
        }
        x0 = x1; y0 = y1;
    }
    return out.map(x => neat(x, w, f));
}
// 1.9999999999 found by halving is 2, if 2 does as well
function neat(x, w, f) {
    const r = Number(x.toPrecision(10)), z = Math.abs(r) < Math.abs(w) * 1e-6 ? 0 : r;
    return Math.abs(f(z)) <= Math.abs(f(x)) + 1e-9 ? z : x;
}
// Tops and bottoms: [{ x, y, top }]
function extrema(f, a, b, n) {
    const out = [], w = (b - a) / n;
    let y0 = f(a), y1 = f(a + w);
    for (let i = 2; i <= n; i++) {
        const y2 = f(a + i * w), top = y1 > y0 && y1 >= y2, bottom = y1 < y0 && y1 <= y2;
        if ((top || bottom) && isFinite(y0 + y1 + y2)) {
            let l = a + (i - 2) * w, r = a + i * w;
            const s = top ? 1 : -1;
            for (let k = 0; k < 80; k++) {
                const p = l + (r - l) * 0.382, q = l + (r - l) * 0.618;
                if (s * f(p) > s * f(q)) r = q; else l = p;
            }
            let x = (l + r) / 2;
            const near = Number(x.toFixed(Math.max(0, Math.min(12, 3 - Math.floor(Math.log10(w))))));
            if (Math.abs(f(near) - f(x)) <= 1e-9 * Math.max(1, Math.abs(f(x)))) x = near;
            const y = f(x);
            if (isFinite(y) && Math.abs(y - y1) <= 4 * Math.max(Math.abs(y1 - y0), Math.abs(y1 - y2)) + 1e-9) out.push({ x: x === 0 ? 0 : x, y: y, top: top });
        }
        y0 = y1; y1 = y2;
    }
    return out;
}
// Whether the curve is cut between two points (tan, 1/x, floor), rather than steep
function cut(f, a, ya, b, yb) {
    const jump = Math.abs(yb - ya);
    for (let k = 0; k < 24; k++) {
        const m = (a + b) / 2, y = f(m);
        if (!isFinite(y)) return true;
        if (Math.abs(y - ya) > Math.abs(yb - y)) { b = m; yb = y; } else { a = m; ya = y; }
    }
    return Math.abs(yb - ya) > jump * 0.4;
}

// ---- Writing

function format(v, digits) {
    if (isNaN(v)) return "";
    if (!isFinite(v)) return v > 0 ? "∞" : "-∞";
    if (Number.isInteger(v) && Math.abs(v) < 1e15) return String(v === 0 ? 0 : v);
    const r = Number(v.toPrecision(digits ?? 12));
    return String(r).replace("e+", "e");
}
// 255 -> "0xFF · 0b11111111"
function bases(v) {
    if (!Number.isInteger(v) || Math.abs(v) < 2 || Math.abs(v) > 0xffffffff) return "";
    const sign = v < 0 ? "-" : "", n = Math.abs(v);
    return sign + "0x" + n.toString(16).toUpperCase() + (n < 65536 ? "  ·  " + sign + "0b" + n.toString(2) : "");
}
