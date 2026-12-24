import QtQuick

// The weather, drawn: the sun turns, the clouds drift, the rain and the snow fall, the lightning strikes.
// The same on every screen: in color, moving or not, or in shades of the theme's colors, still (settings).
Canvas {
    id: root
    property string kind: "clear"      // clear | partly | cloudy | fog | drizzle | rain | snow | thunder
    property bool day: true
    property bool colorful: Settings.data.weatherColor
    property bool still: !colorful || !Settings.data.weatherAnimated
    property int pace: 80              // milliseconds between two pictures
    readonly property bool moving: visible && !still && Theme.tk > 0 && !ShellState.locked
    property real t: 1.7               // seconds; also the pose when nothing moves

    readonly property color sun: !colorful ? Theme.accent : "#ffc84a"
    readonly property color sunEdge: !colorful ? Theme.accent2 : "#ff9d3c"
    readonly property color moon: !colorful ? Theme.accent : "#dfe5ff"
    readonly property color moonEdge: !colorful ? Theme.accent2 : "#a9b6f5"
    readonly property color cloud: !colorful ? Qt.tint("#a4abc4", Theme.accentLine) : "#f1f4ff"
    readonly property color cloudEdge: !colorful ? Qt.darker(Theme.accent2, 1.7) : "#a9b4d0"
    readonly property color water: !colorful ? Theme.accent : "#62b6ff"
    readonly property color flake: !colorful ? Theme.fg : "#ffffff"
    readonly property color bolt: !colorful ? Theme.accent2 : "#ffd54a"

    implicitWidth: 24
    implicitHeight: 24
    onKindChanged: requestPaint()
    onDayChanged: requestPaint()
    onStillChanged: requestPaint()
    onColorfulChanged: requestPaint()
    onSunChanged: requestPaint()
    onSunEdgeChanged: requestPaint()
    onTChanged: requestPaint()
    Timer { interval: root.pace; repeat: true; running: root.moving; onTriggered: root.t += interval / 1000 }

    onPaint: {
        const c = getContext("2d"), u = Math.min(width, height) / 24, t = root.t;
        c.reset();
        c.scale(u, u);                 // everything below is drawn on 24 by 24
        c.lineCap = "round";
        const fill = (x0, y0, x1, y1, a, b) => { const g = c.createLinearGradient(x0, y0, x1, y1); g.addColorStop(0, a); g.addColorStop(1, b); return g; };
        const disc = (x, y, r) => { c.beginPath(); c.arc(x, y, r, 0, 2 * Math.PI); c.fill(); };

        const drawSun = (x, y, r) => {
            c.save();
            c.translate(x, y);
            c.rotate(t * 0.35);
            c.strokeStyle = root.sun;
            c.lineWidth = r * 0.34;
            for (let i = 0; i < 8; i++) {
                const from = r * 1.5, to = r * (1.95 + (root.still ? 0 : 0.14 * Math.sin(t * 2 + i * Math.PI)));
                c.rotate(Math.PI / 4);
                c.beginPath(); c.moveTo(from, 0); c.lineTo(to, 0); c.stroke();
            }
            c.restore();
            c.fillStyle = fill(x - r, y - r, x + r, y + r, root.sun, root.sunEdge);
            disc(x, y, r);
        };
        const drawMoon = (x, y, r) => {
            c.save();
            c.translate(x, y);
            c.rotate(root.still ? -0.3 : -0.3 + 0.1 * Math.sin(t * 0.8));
            c.fillStyle = fill(-r, -r, r, r, root.moon, root.moonEdge);
            c.beginPath();
            c.arc(0, 0, r, -0.35 * Math.PI, 0.85 * Math.PI, false);
            c.bezierCurveTo(-r * 0.1, r * 0.55, r * 0.55, -r * 0.1, r * Math.cos(-0.35 * Math.PI), r * Math.sin(-0.35 * Math.PI));
            c.fill();
            c.restore();
        };
        const drawSky = (x, y, r) => root.day ? drawSun(x, y, r) : drawMoon(x, y, r * 1.45);
        const drawCloud = (x, y, k, dim) => {          // x, y: the middle of its flat bottom
            c.save();
            c.translate(x + (root.still ? 0 : 0.7 * Math.sin(t * 0.7 + (dim ? 2 : 0))), y);
            c.scale(k, k);
            c.globalAlpha = dim ? 0.55 : 1;
            c.fillStyle = fill(0, -10, 0, 0, root.cloud, root.cloudEdge);
            c.beginPath();
            c.moveTo(-5.5, 0);
            c.arc(-5.2, -3, 3, 0.5 * Math.PI, 1.42 * Math.PI, false);
            c.arc(-0.8, -5.4, 4.3, 1.12 * Math.PI, 1.86 * Math.PI, false);
            c.arc(5, -3.2, 3.2, 1.42 * Math.PI, 0.5 * Math.PI, false);
            c.closePath();
            c.fill();
            c.restore();
        };
        // Drops or flakes under the cloud: each falls again from the top, fading at both ends
        const fall = (count, speed, draw) => {
            for (let i = 0; i < count; i++) {
                const p = (t * speed + i * 0.37) % 1;
                c.globalAlpha = root.still ? 1 : Math.min(1, 4 * p, 4 * (1 - p));
                draw(12 + (i - (count - 1) / 2) * (count > 3 ? 3.2 : 4.2), root.still ? 18.4 + (i % 2) * 1.6 : 16 + p * 6.5, i);
            }
            c.globalAlpha = 1;
        };
        const drop = length => (x, y) => {
            c.strokeStyle = root.water; c.lineWidth = 1.5;
            c.beginPath(); c.moveTo(x + 0.4 * length * 0.4, y - length / 2); c.lineTo(x - 0.4 * length * 0.4, y + length / 2); c.stroke();
        };

        switch (root.kind) {
        case "clear":
            if (root.day) drawSun(12, 12, 5.2); else drawMoon(12, 12, 8);
            break;
        case "partly":
            drawSky(15.5, 8.5, 3.9);
            drawCloud(10.5, 19.5, 0.95, false);
            break;
        case "cloudy":
            drawCloud(15, 13.5, 0.75, true);
            drawCloud(10.8, 19.5, 1, false);
            break;
        case "fog":
            drawCloud(12, 13.5, 0.95, false);
            c.strokeStyle = root.cloudEdge; c.lineWidth = 1.6;
            for (let i = 0; i < 2; i++) {
                const move = root.still ? 0 : 1.4 * Math.sin(t * 0.9 + i * 2);
                c.beginPath(); c.moveTo(5 + i * 1.5 + move, 17 + i * 3.4); c.lineTo(18 + i + move, 17 + i * 3.4); c.stroke();
            }
            break;
        case "drizzle": fall(3, 0.7, drop(1.4)); drawCloud(12, 14.5, 1, false); break;
        case "rain":    fall(4, 1.3, drop(3)); drawCloud(12, 14.5, 1, false); break;
        case "snow":
            fall(3, 0.35, (x, y, i) => { c.fillStyle = root.flake; disc(x + (root.still ? 0 : 0.9 * Math.sin(t * 1.6 + i * 2)), y, 1.15); });
            drawCloud(12, 14.5, 1, false);
            break;
        case "thunder": {
            fall(4, 1.3, (x, y, i) => { if (i === 0 || i === 3) drop(2.6)(x, y); });
            drawCloud(12, 14.5, 1, false);
            const beat = t % 3.2;                      // two flashes, then a rest
            c.globalAlpha = root.still || beat < 0.16 || (beat > 0.32 && beat < 0.8) ? 1 : 0.35;
            c.fillStyle = root.bolt;
            c.beginPath();
            c.moveTo(13.2, 11.5); c.lineTo(9.4, 17.6); c.lineTo(12, 17.6); c.lineTo(10.6, 22.8); c.lineTo(15.2, 15.9); c.lineTo(12.5, 15.9);
            c.closePath(); c.fill();
            c.globalAlpha = 1;
            break;
        }
        }
    }
}
