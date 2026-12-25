pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// The face and the fingers that open this PC (bin/qs-face, bin/qs-finger).
// The face only unlocks the screen; a finger can also replace the password of sudo.
Singleton {
    id: root

    readonly property string bin: Quickshell.env("HOME") + "/.local/bin/"

    property var face: ({ camera: null, library: false, models: false, faces: [] })
    property var finger: ({ reader: false, installed: false, works: false, fingers: [], sudo: false })
    readonly property bool hasCamera: face.camera !== null
    readonly property bool hasReader: finger.reader
    readonly property bool supported: hasCamera || hasReader

    // On the lock screen
    readonly property bool faceReady: Settings.data.faceUnlock && hasCamera && face.library && face.models && face.faces.length > 0
    readonly property bool fingerReady: Settings.data.fingerUnlock && finger.works && finger.fingers.length > 0

    function refresh(): void {
        faceStatus.run([bin + "qs-face", "status"]);
        fingerStatus.run([bin + "qs-finger", "status"]);
    }
    function read(out: string, old: var): var {
        try { return JSON.parse(out); } catch (e) { return old; }
    }
    Cmd { id: faceStatus; onDone: out => root.face = root.read(out, root.face) }
    Cmd { id: fingerStatus; onDone: out => root.finger = root.read(out, root.finger) }
    Component.onCompleted: refresh()

    // ---- Learning: `last` is the latest event of the tool, `learning` is "face", "finger" or ""
    property string learning: ""
    property string which: ""        // the finger
    property var last: ({})
    property string picture: ""
    property string outcome: ""      // "", "done" or the reason of a failure

    function learnFace(): void { start("face", "", [bin + "qs-face", "enroll"]); }
    function learnFinger(name: string): void { start("finger", name, [bin + "qs-finger", "enroll", name]); }
    function start(kind: string, name: string, args: var): void {
        if (learner.running) return;
        last = {};
        picture = "";
        outcome = "";
        which = name;
        learning = kind;
        learner.command = args;
        learner.running = true;
    }
    function stop(): void {
        learner.running = false;
        learning = "";
        picture = "";
    }
    Process {
        id: learner
        stdout: SplitParser {
            onRead: line => {
                const event = root.read(line, null);
                if (!event || root.learning === "") return;
                if (event.image) root.picture = event.image;
                if (event.done) root.outcome = "done";
                else if (event.error) root.outcome = event.error;
                else root.last = event;
            }
        }
        onExited: {
            if (root.learning !== "" && root.outcome === "") root.outcome = "failed";
            root.learning = "";
            root.picture = "";
            root.refresh();
        }
    }

    function removeFace(id: int): void { change.run([bin + "qs-face", "remove", String(id)]); }
    function removeFinger(name: string): void { change.run([bin + "qs-finger", "remove", name]); }
    function setSudo(on: bool): void { change.run([bin + "qs-finger", "sudo", on ? "on" : "off"]); }
    readonly property bool changing: change.busy
    Cmd { id: change; onDone: root.refresh() }
}
