import QtQuick

// Curseur 0..1 : remplissage dégradé qui suit la valeur avec un ressort, poignée qui grossit au survol.
Item {
    id: root

    property real value: 0
    property bool dimmed: false
    property real step: 0          // 0 = continu ; ex. 0.25 pour un pas de 25 %
    property int notches: 0        // marks along the track, from 0 to this many
    signal moved(real v)

    implicitHeight: 24

    function clamp(v: real): real { return Math.max(0, Math.min(1, v)); }
    function quantize(v: real): real { return step > 0 ? Math.round(v / step) * step : v; }

    property real shown: clamp(value)
    Behavior on shown { enabled: !area.pressed; SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.4 * Theme.dk); epsilon: 0.001 } }

    Rectangle {
        id: track
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: area.containsMouse || area.pressed ? 10 : 6
        radius: height / 2
        color: Theme.surfaceHi
        Behavior on height { SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }

        Rectangle {
            width: Math.max(track.height, track.width * root.shown)
            height: parent.height
            radius: height / 2
            opacity: root.dimmed ? 0.35 : 1
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Theme.accent }
                GradientStop { position: 1; color: Theme.accent2 }
            }
            Behavior on opacity { NumberAnimation { duration: Theme.med } }
        }
    }

    Repeater {
        model: root.notches > 0 ? root.notches + 1 : 0
        Rectangle {
            required property int index
            width: 2; height: 5; radius: 1
            x: track.width * index / root.notches - 1
            y: root.height / 2 + 7
            color: index / root.notches <= root.shown + 0.001 ? Theme.accent : Theme.fgDim
            opacity: 0.6
        }
    }

    Rectangle {
        width: 16
        height: 16
        radius: 8
        anchors.verticalCenter: parent.verticalCenter
        x: track.width * root.shown - width / 2
        color: Theme.fg
        scale: area.pressed ? 1.25 : area.containsMouse ? 1 : 0
        Behavior on scale { SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.28 * Theme.dk) } }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        anchors.topMargin: -4
        anchors.bottomMargin: -4
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPressed: m => root.moved(root.quantize(root.clamp(m.x / width)))
        onPositionChanged: m => { if (pressed) root.moved(root.quantize(root.clamp(m.x / width))); }
        // In a page that scrolls, the wheel is the page's: a slider that passed under the pointer on the way would
        // take it, and a microphone end up at 0 with nobody noticing
        function inScrollingPage(): bool {
            for (let p = root.parent; p; p = p.parent)
                if (p instanceof Flickable && p.interactive && p.contentHeight > p.height + 1) return true;
            return false;
        }
        // A touchpad sends many small moves, then one of zero when the fingers leave: a notch is 120
        property real aim: 0
        property real turned: 0
        onWheel: w => {
            if (inScrollingPage()) { w.accepted = false; return; }
            if (w.angleDelta.y === 0) return;
            if (!wheeling.running) { aim = root.clamp(root.value); turned = 0; }
            wheeling.restart();
            const notches = w.angleDelta.y / 120;
            if (root.step > 0) {
                turned += notches;
                const whole = Math.trunc(turned);
                if (whole === 0) return;
                turned -= whole;
                aim = root.quantize(root.clamp(aim + whole * root.step));
            } else {
                aim = root.clamp(aim + notches * 0.05);
            }
            root.moved(aim);
        }
        Timer { id: wheeling; interval: 400 }
    }
}
