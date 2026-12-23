import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Services.Greetd
import Quickshell.Services.UPower
import Quickshell.Networking

// Login screen of the DE: clock, user, password, session chooser, power actions.
// Works in preview mode (floating window, simulated sign-in) and under greetd
// (fullscreen layer window, real authentication through Quickshell.Services.Greetd).
FocusScope {
    id: root

    property bool live: false
    property string username: GreeterInfo.user
    property string password: ""
    property string statusText: ""
    property bool busy: false
    property bool success: false
    property bool editingUser: false
    property bool showPassword: false
    property bool sessionOpen: false
    property bool langOpen: false
    property bool oskOpen: false
    property string pendingPower: ""
    property string toastText: ""
    property real shakeX: 0
    property real appear: 0
    // Welcome screen shown briefly between successful auth and the session start
    property bool welcoming: false
    property real welcomeAppear: 0

    readonly property bool demo: !root.live
    readonly property var session: Sessions.current
    readonly property real pad: Math.round(30 * Theme.ts)
    readonly property bool modal: sessionOpen || langOpen || pendingPower !== "" || success || welcoming

    onUsernameChanged: if (root.editingUser) userField.text = root.username

    // ───────────── Authentication ─────────────

    function submit(): void {
        if (root.busy || root.success || root.modal) return;
        if (root.username.trim() === "") {
            root.editingUser = true;
            userField.forceActiveFocus();
            return;
        }
        if (root.password === "") {
            root.fail(I18n.t("PWD_ENTER"));
            return;
        }
        if (!root.session) {
            root.fail(I18n.t("ERR_NO_SESSION"));
            return;
        }
        root.statusText = "";
        root.busy = true;
        if (root.demo) {
            demoDelay.restart();
        } else {
            Greetd.createSession(root.username.trim());
        }
    }

    function fail(message: string): void {
        root.statusText = message !== "" ? message : I18n.t("ERR_PWD_WRONG");
        root.busy = false;
        root.password = "";
        if (root.welcoming) {
            root.welcoming = false;
            launchTimer.stop();
            welcomeAnim.stop();
            root.showPointer(true);
        }
        shakeAnim.restart();
        if (!root.modal) field.forceActiveFocus();
    }

    // Our own Hyprland session shows its welcome screen itself: once is enough.
    function greetsItself(s): bool {
        return s !== null && s.session_type !== "x11"
            && [s.id, s.desktop_names || "", s.argv.join(" ")].join(" ").toLowerCase().includes("hyprland");
    }

    // The pointer is only there with something to point at.
    function showPointer(shown: bool): void {
        if (!root.demo)
            Quickshell.execDetached(["hyprctl", "eval", "hl.config({cursor={invisible=" + !shown + "}})"]);
    }

    // Command and environment handed to greetd for the selected session.
    function launchArgv(s): var {
        if (!s) return [];
        let argv = s.argv.slice();
        if (s.session_type === "x11" && argv.length > 0 && argv[0] !== "startx" && argv[0] !== "/usr/bin/startx")
            argv = ["startx"].concat(argv);
        // Hyprland: go through the session wrapper, which clears the console to black
        // while the compositor starts (no terminal output flash); the DE's Welcome
        // overlay then shows the same greeting as the greeter.
        if (root.greetsItself(s))
            argv = ["/usr/local/bin/arch-rice-greeter-session"].concat(argv);
        return argv;
    }

    function launchEnv(s): var {
        if (!s) return [];
        const names = (s.desktop_names || "").split(";").filter(x => x.length > 0);
        const desktop = names[0] || s.id;
        return [
            "XDG_SESSION_TYPE=" + (s.session_type === "x11" ? "x11" : "wayland"),
            "XDG_SESSION_DESKTOP=" + desktop,
            "XDG_CURRENT_DESKTOP=" + names.join(":"),
            "DESKTOP_SESSION=" + s.id,
            // Language, session name and user: used by the DE's Welcome overlay
            // shown right after Hyprland starts (replaces the old console message).
            "QS_GREETER_LANG=" + I18n.lang,
            "QS_GREETER_SESSION_NAME=" + (s.name || ""),
            "QS_GREETER_USER=" + root.username.trim(),
            "QS_GREETER_WELCOME=1",
            "QS_GREETER_WELCOME_TEXT=" + I18n.t("WELCOME"),
            "QS_GREETER_ACCENT=" + Settings.data.accent
        ];
    }

    // Smooth hand-off: the greeter fades to black, then greetd starts the session. The
    // session wrapper keeps the VT black until Hyprland starts and the DE says welcome.
    // Another desktop does not greet: it is done here, before the session starts.
    function startWelcome(): void {
        if (root.welcoming) return;
        root.welcoming = true;
        root.password = "";
        root.welcomeAppear = 0;
        root.showPointer(false);
        welcomeAnim.restart();
        launchTimer.restart();
    }

    function finishLaunch(): void {
        if (!root.session) return;
        Greetd.launch(root.launchArgv(root.session), root.launchEnv(root.session), true);
    }

    Timer {
        id: launchTimer
        interval: root.greetsItself(root.session) ? welcomeFade.duration + 40 : Math.round(1500 * Math.max(0.4, Theme.tk))
        onTriggered: root.finishLaunch()
    }

    SequentialAnimation {
        id: welcomeAnim
        running: false
        NumberAnimation {
            id: welcomeFade
            target: root
            property: "welcomeAppear"
            from: 0
            to: 1
            duration: Math.round(280 * Theme.tk)
            easing.type: Easing.OutCubic
        }
    }

    Timer {
        id: demoDelay
        interval: 850 * Theme.tk
        onTriggered: {
            root.busy = false;
            root.success = true;
            root.password = "";
        }
    }

    Connections {
        target: Greetd

        function onAuthMessage(message, error, responseRequired, echoResponse) {
            if (responseRequired) {
                Greetd.respond(root.password);
            } else if (error && message) {
                root.statusText = message;
            }
        }
        function onAuthFailure(message) {
            root.fail(message && message.length > 0 ? message : I18n.t("ERR_PWD_WRONG"));
        }
        function onReadyToLaunch() {
            if (!root.session) {
                root.fail(I18n.t("ERR_NO_SESSION"));
                return;
            }
            root.startWelcome();
        }
        function onError(error) {
            root.fail(error && error.length > 0 ? error : I18n.t("ERR_SIGN_IN"));
        }
        function onUserChanged() {
            if (Greetd.user && Greetd.user !== "") root.username = Greetd.user;
        }
    }

    // ───────────── Modal focus and navigation ─────────────

    function openSessions(): void {
        if (!root.session) return;
        root.sessionOpen = true;
        root.langOpen = false;
        overlayFocus.forceActiveFocus();
    }

    function closeSessions(): void {
        root.sessionOpen = false;
        if (!root.busy && !root.success) field.forceActiveFocus();
    }

    function openLanguages(): void {
        root.langOpen = !root.langOpen;
        root.sessionOpen = false;
        if (root.langOpen) overlayFocus.forceActiveFocus();
        else if (!root.busy && !root.success) field.forceActiveFocus();
    }

    function closeModal(): void {
        if (root.success) {
            root.success = false;
            root.statusText = "";
            root.password = "";
            field.forceActiveFocus();
        } else if (root.sessionOpen) {
            root.closeSessions();
        } else if (root.langOpen) {
            root.langOpen = false;
            field.forceActiveFocus();
        } else if (root.pendingPower !== "") {
            root.pendingPower = "";
            field.forceActiveFocus();
        } else if (root.editingUser) {
            userField.text = root.username;
            root.editingUser = false;
            field.forceActiveFocus();
        }
    }

    function confirmPower(): void {
        const action = root.pendingPower;
        root.pendingPower = "";
        if (action === "") return;
        if (root.demo) {
            GreeterInfo.simulated(action);
        } else {
            GreeterInfo.power(action);
        }
        field.forceActiveFocus();
    }

    function showToast(text: string): void {
        root.toastText = text;
        toastTimer.restart();
    }

    function powerIcon(action: string): string {
        return action === "suspend" ? "󰒲" : action === "reboot" ? "󰜉" : "󰐥";
    }

    function powerLabel(action: string): string {
        return action === "suspend" ? I18n.t("SUSPEND") : action === "reboot" ? I18n.t("RESTART") : I18n.t("POWER_OFF");
    }

    Connections {
        target: GreeterInfo
        function onSimulated(action) {
            root.showToast(root.powerLabel(action) + " — " + I18n.t("DEMO_ACTION"));
        }
    }

    // Text entry targets (password field, or user name field while editing it).
    function insertText(text: string): void {
        if (root.busy) return;
        const t = root.editingUser ? userField : field;
        t.insert(t.cursorPosition, text);
    }

    function backspace(): void {
        if (root.busy) return;
        const t = root.editingUser ? userField : field;
        if (t.cursorPosition > 0) t.remove(t.cursorPosition - 1, t.cursorPosition);
    }

    // ───────────── Status sources ─────────────

    SystemClock { id: clock; precision: SystemClock.Seconds }

    readonly property var netDevices: Networking.devices.values
    readonly property var wired: netDevices.find(d => d.type === DeviceType.Wired && d.connected) ?? null
    readonly property var wifiDev: netDevices.find(d => d.type === DeviceType.Wifi) ?? null
    readonly property var wifi: wifiDev ? (wifiDev.networks.values.find(n => n.connected) ?? null) : null
    readonly property real wifiStrength: wifi ? (wifi.signalStrength > 1 ? wifi.signalStrength / 100 : wifi.signalStrength) : 0
    readonly property string netIcon: wired ? "󰈀"
        : !Networking.wifiEnabled ? "󰤮"
        : !wifi ? "󰤯"
        : wifiStrength > 0.75 ? "󰤨"
        : wifiStrength > 0.5 ? "󰤥"
        : wifiStrength > 0.25 ? "󰤢" : "󰤟"
    readonly property bool netUp: wired !== null || wifi !== null

    readonly property var battery: UPower.displayDevice
    readonly property real batteryPct: battery ? (battery.percentage > 1 ? battery.percentage : battery.percentage * 100) : 0
    readonly property bool charging: battery?.state === UPowerDeviceState.Charging
                                  || battery?.state === UPowerDeviceState.FullyCharged
    readonly property string batteryIcon: charging ? "󰂄"
        : batteryPct > 90 ? "󰁹" : batteryPct > 70 ? "󰂁" : batteryPct > 50 ? "󰁿"
        : batteryPct > 30 ? "󰁽" : batteryPct > 15 ? "󰁻" : "󰂃"

    // ───────────── Entrance and feedback animations ─────────────

    Component.onCompleted: {
        entrance.start();
        root.showPointer(true);
        if (!root.busy) field.forceActiveFocus();
    }

    SequentialAnimation {
        id: entrance
        running: false
        alwaysRunToEnd: true
        NumberAnimation { target: root; property: "appear"; from: 0; to: 1; duration: 640 * Theme.tk; easing.type: Easing.OutCubic }
    }

    SequentialAnimation {
        id: shakeAnim
        NumberAnimation { target: root; property: "shakeX"; to: -12; duration: 55 }
        NumberAnimation { target: root; property: "shakeX"; to: 11; duration: 55 }
        NumberAnimation { target: root; property: "shakeX"; to: -8; duration: 55 }
        NumberAnimation { target: root; property: "shakeX"; to: 6; duration: 55 }
        NumberAnimation { target: root; property: "shakeX"; to: -3; duration: 50 }
        NumberAnimation { target: root; property: "shakeX"; to: 0; duration: 50 }
    }

    Timer {
        id: toastTimer
        interval: 2600
        onTriggered: root.toastText = ""
    }

    // Hidden focus holder that drives keyboard navigation while a modal is open.
    Item {
        id: overlayFocus
        anchors.fill: parent
        visible: false

        Keys.onEscapePressed: root.closeModal()
        Keys.onUpPressed: event => {
            if (root.sessionOpen) { Sessions.select(Math.max(0, Sessions.index - 1)); list.positionViewAtIndex(Sessions.index, ListView.Contain); }
            else if (root.langOpen) { langList.positionViewAtIndex(Math.max(0, currentLangIndex() - 1), ListView.Contain); }
            event.accepted = true;
        }
        Keys.onDownPressed: event => {
            if (root.sessionOpen) { Sessions.select(Math.min(Sessions.list.length - 1, Sessions.index + 1)); list.positionViewAtIndex(Sessions.index, ListView.Contain); }
            event.accepted = true;
        }
        Keys.onReturnPressed: event => {
            if (root.sessionOpen) root.closeSessions();
            else if (root.langOpen) root.langOpen = false;
            else if (root.pendingPower !== "") root.confirmPower();
            else if (root.success) root.closeModal();
            event.accepted = true;
        }
        Keys.onEnterPressed: event => {
            if (root.sessionOpen) root.closeSessions();
            else if (root.langOpen) root.langOpen = false;
            else if (root.pendingPower !== "") root.confirmPower();
            else if (root.success) root.closeModal();
            event.accepted = true;
        }
    }

    function currentLangIndex(): int {
        return Math.max(0, I18n.languages.findIndex(x => x.code === I18n.lang));
    }

    // ───────────── Background ─────────────

    Rectangle {
        anchors.fill: parent
        color: "#07080f"
    }

    Image {
        id: bgSource
        anchors.fill: parent
        source: (GreeterInfo.wallpaper !== "" && !(Settings.data.oled && Settings.data.blackWallpaper))
            ? "file://" + GreeterInfo.wallpaper : ""
        fillMode: Image.PreserveAspectCrop
        visible: false
        asynchronous: true
        cache: false
        sourceSize.width: root.width
        sourceSize.height: root.height
    }

    MultiEffect {
        anchors.fill: parent
        source: bgSource
        visible: bgSource.status === Image.Ready
        blurEnabled: true
        blur: 0.8
        blurMax: 64
        brightness: -0.2
        saturation: -0.04
    }

    // Tint: darkens the edges so the glass surfaces stay readable
    Rectangle {
        anchors.fill: parent
        visible: !(Settings.data.oled && Settings.data.blackWallpaper) && bgSource.status === Image.Ready
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0.02, 0.025, 0.06, 0.34) }
            GradientStop { position: 0.5; color: Qt.rgba(0.02, 0.025, 0.06, 0.12) }
            GradientStop { position: 1.0; color: Qt.rgba(0.02, 0.025, 0.06, 0.5) }
        }
    }

    // Slow liquid glow behind the card (accent + secondary accent)
    Item {
        id: glowLayer
        anchors.centerIn: card
        width: 700
        height: 620
        z: 0

        Rectangle {
            id: glowA
            width: 360
            height: 360
            radius: 180
            color: Theme.accent
            visible: false
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: -130
            anchors.verticalCenterOffset: -70
        }
        MultiEffect {
            anchors.fill: glowA
            source: glowA
            blurEnabled: true
            blur: 1.0
            blurMax: 96
            opacity: Settings.data.oled ? 0 : 0.20

            SequentialAnimation on scale {
                running: Theme.animMode !== "aucune"
                loops: Animation.Infinite
                NumberAnimation { to: 1.12; duration: Math.round(5200 * Theme.tk); easing.type: Easing.InOutSine }
                NumberAnimation { to: 0.94; duration: Math.round(5200 * Theme.tk); easing.type: Easing.InOutSine }
            }
        }

        Rectangle {
            id: glowB
            width: 300
            height: 300
            radius: 150
            color: Theme.accent2
            visible: false
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: 150
            anchors.verticalCenterOffset: 90
        }
        MultiEffect {
            anchors.fill: glowB
            source: glowB
            blurEnabled: true
            blur: 1.0
            blurMax: 96
            opacity: Settings.data.oled ? 0 : 0.16

            SequentialAnimation on scale {
                running: Theme.animMode !== "aucune"
                loops: Animation.Infinite
                NumberAnimation { to: 0.92; duration: Math.round(6100 * Theme.tk); easing.type: Easing.InOutSine }
                NumberAnimation { to: 1.10; duration: Math.round(6100 * Theme.tk); easing.type: Easing.InOutSine }
            }
        }
    }

    // ───────────── Top bar: host, preview badge, status chips ─────────────

    Item {
        id: topBar
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: 22
        anchors.leftMargin: 26
        anchors.rightMargin: 26
        height: 40
        opacity: root.appear

        Row {
            id: topLeft
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10

        Glass {
            radius: height / 2
            height: 40
            width: hostRow.implicitWidth + 26

            Row {
                id: hostRow
                anchors.centerIn: parent
                spacing: 8
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "󰣇"
                    color: Theme.accent
                    font.family: Theme.iconFont
                    font.pixelSize: 18
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: GreeterInfo.hostname !== "" ? GreeterInfo.hostname : "ArchLinux"
                    color: Theme.fg
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize + 1
                    font.weight: Font.DemiBold
                }
            }
        }

        Glass {
            visible: root.demo
            radius: height / 2
            height: 40
            width: demoRow.implicitWidth + 26

            Row {
                id: demoRow
                anchors.centerIn: parent
                spacing: 8

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 8
                    height: 8
                    radius: 4
                    color: Theme.accent

                    SequentialAnimation on opacity {
                        running: Theme.animMode !== "aucune"
                        loops: Animation.Infinite
                        NumberAnimation { to: 0.35; duration: 1200; easing.type: Easing.InOutSine }
                        NumberAnimation { to: 1.0; duration: 1200; easing.type: Easing.InOutSine }
                    }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: I18n.t("DEMO_PREVIEW")
                    color: Theme.fg
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize - 1
                    font.weight: Font.Medium
                }
            }
        }
        }

        Row {
            id: topRight
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10

        // Network + battery
        Glass {
            radius: height / 2
            height: 40
            width: statusRow.implicitWidth + 26

            Row {
                id: statusRow
                anchors.centerIn: parent
                spacing: 8

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.netIcon
                    color: root.netUp ? Theme.fg : Theme.fgDim
                    font.family: Theme.iconFont
                    font.pixelSize: 16
                }
                Rectangle {
                    visible: root.battery !== null
                    anchors.verticalCenter: parent.verticalCenter
                    width: 1
                    height: 16
                    color: Theme.border
                }
                Row {
                    visible: root.battery !== null
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 5

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.batteryIcon
                        color: root.charging ? Theme.good
                             : root.batteryPct <= 15 ? Theme.bad
                             : root.batteryPct <= 30 ? Theme.warn : Theme.fg
                        font.family: Theme.iconFont
                        font.pixelSize: 16
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Math.round(root.batteryPct) + "%"
                        color: Theme.fg
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize - 1
                    }
                }
            }
        }

        // Language
        MouseArea {
            id: langBtn
            width: langPill.width
            height: langPill.height
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.openLanguages()

            Glass {
                id: langPill
                radius: height / 2
                height: 40
                width: langRow.implicitWidth + 26
                highlighted: langBtn.containsMouse || root.langOpen

                Row {
                    id: langRow
                    anchors.centerIn: parent
                    spacing: 7

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "󰗊"
                        color: root.langOpen ? Theme.accent : Theme.fg
                        font.family: Theme.iconFont
                        font.pixelSize: 16
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: I18n.lang.toUpperCase()
                        color: Theme.fg
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize - 1
                        font.weight: Font.DemiBold
                    }
                }
            }
        }
        }
    }

    // ───────────── Clock ─────────────

    Column {
        id: clockBlock
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: card.top
        anchors.bottomMargin: 22
        spacing: 2
        opacity: root.appear
        transform: Translate { y: (1 - root.appear) * -16 }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.formatDateTime(clock.date, Settings.data.clock24h ? "HH:mm" : I18n.t("TIME_FORMAT_AP"))
            color: Theme.fg
            font.family: Theme.font
            font.pixelSize: Math.round((root.height < 700 ? 72 : 86) * Theme.ts)
            font.bold: true
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: clock.date.toLocaleString(Qt.locale(I18n.locale), "dddd d MMMM")
            color: Theme.fgDim
            font.family: Theme.font
            font.pixelSize: Math.round(19 * Theme.ts)
        }
    }

    // ───────────── Main card ─────────────

    Glass {
        id: card
        anchors.centerIn: parent
        anchors.verticalCenterOffset: 52
        strong: true
        width: Math.min(root.width - 2 * root.pad, Math.round(430 * Theme.ts))
        height: cardCol.implicitHeight + 2 * root.pad
        opacity: root.appear
        scale: 0.94 + 0.06 * root.appear
        transform: Translate { x: root.shakeX }

        Column {
            id: cardCol
            x: root.pad
            y: root.pad
            width: parent.width - 2 * root.pad
            spacing: 14

            // Avatar with gradient ring
            Item {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 84
                height: 84

                Rectangle {
                    anchors.centerIn: parent
                    width: 84
                    height: 84
                    radius: 42
                    color: "transparent"
                    border.width: 2
                    border.color: Theme.accentLine
                }
                Rectangle {
                    anchors.centerIn: parent
                    width: 72
                    height: 72
                    radius: 36
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: Theme.accent }
                        GradientStop { position: 1; color: Theme.accent2 }
                    }
                    Text {
                        anchors.centerIn: parent
                        text: (root.username.trim().charAt(0) || "?").toUpperCase()
                        color: Theme.accentInk
                        font.family: Theme.font
                        font.pixelSize: 32
                        font.bold: true
                    }
                }
            }

            // User name and "another account" toggle
            Column {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 4

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: !root.editingUser
                    text: root.username !== "" ? root.username : I18n.t("USER_NAME")
                    color: Theme.fg
                    font.family: Theme.font
                    font.pixelSize: Math.round(22 * Theme.ts)
                    font.weight: Font.DemiBold
                }

                MouseArea {
                    id: userToggle
                    visible: !root.editingUser
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: userToggleRow.implicitWidth + 12
                    height: 22
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.editingUser = true;
                        userField.text = root.username;
                        userField.forceActiveFocus();
                    }

                    Row {
                        id: userToggleRow
                        anchors.centerIn: parent
                        spacing: 5
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "󰀄"
                            color: userToggle.containsMouse ? Theme.accent : Theme.fgDim
                            font.family: Theme.iconFont
                            font.pixelSize: 12
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: I18n.t("OTHER_ACCOUNT")
                            color: userToggle.containsMouse ? Theme.accent : Theme.fgDim
                            font.family: Theme.font
                            font.pixelSize: Theme.fontSize - 2
                        }
                    }
                }

                // Editable user name
                Rectangle {
                    visible: root.editingUser
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: cardCol.width
                    height: 46
                    radius: 23
                    color: Theme.oled ? "#0b0b12" : Qt.rgba(1, 1, 1, 0.06)
                    border.width: userField.activeFocus ? 2 : 1
                    border.color: userField.activeFocus ? Theme.accent : Theme.border
                    Behavior on border.color { ColorAnimation { duration: Theme.fast } }

                    TextInput {
                        id: userField
                        anchors.fill: parent
                        anchors.leftMargin: 18
                        anchors.rightMargin: 18
                        verticalAlignment: TextInput.AlignVCenter
                        horizontalAlignment: TextInput.AlignHCenter
                        color: Theme.fg
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize + 2
                        selectionColor: Theme.accentLine
                        onTextChanged: if (root.editingUser) root.username = text
                        onAccepted: {
                            root.editingUser = false;
                            if (root.password === "" && !root.busy) field.forceActiveFocus();
                        }
                        Keys.onEscapePressed: {
                            root.editingUser = false;
                            field.forceActiveFocus();
                        }
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: userField.text === ""
                        text: I18n.t("USERNAME")
                        color: Theme.fgDim
                        font: userField.font
                    }
                }
            }

            // Password field
            Rectangle {
                id: passBox
                width: parent.width
                height: Math.round(54 * Theme.ts)
                radius: height / 2
                color: Theme.oled ? "#0b0b12" : Qt.rgba(1, 1, 1, 0.06)
                border.width: field.activeFocus ? 2 : 1
                border.color: root.statusText !== "" ? Theme.bad
                            : field.activeFocus ? Theme.accent : Theme.border
                Behavior on border.color { ColorAnimation { duration: Theme.fast } }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.leftMargin: 18
                    text: "󰌾"
                    color: field.activeFocus ? Theme.accent : Theme.fgDim
                    font.family: Theme.iconFont
                    font.pixelSize: 18
                    Behavior on color { ColorAnimation { duration: Theme.fast } }
                }

                TextInput {
                    id: field
                    anchors.fill: parent
                    anchors.leftMargin: 48
                    anchors.rightMargin: 48
                    verticalAlignment: TextInput.AlignVCenter
                    echoMode: root.showPassword ? TextInput.Normal : TextInput.Password
                    passwordCharacter: "●"
                    color: Theme.fg
                    font.family: Theme.font
                    font.pixelSize: Math.round(17 * Theme.ts)
                    selectionColor: Theme.accentLine
                    focus: true
                    enabled: !root.busy
                    text: root.password
                    onTextChanged: root.password = text
                    onAccepted: root.submit()
                    Keys.onEscapePressed: if (root.editingUser) { root.editingUser = false; root.username = userField.text; field.forceActiveFocus(); }
                    Component.onCompleted: forceActiveFocus()
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: field.text === ""
                    text: root.busy ? I18n.t("CHECKING") : I18n.t("PWD")
                    color: Theme.fgDim
                    font.family: Theme.font
                    font.pixelSize: Math.round(16 * Theme.ts)
                }

                // Show / hide password
                MouseArea {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.right: parent.right
                    anchors.rightMargin: 10
                    width: 36
                    height: 36
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    enabled: field.text !== "" && !root.busy
                    visible: field.text !== ""
                    onClicked: {
                        root.showPassword = !root.showPassword;
                        field.forceActiveFocus();
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: 18
                        color: eyeArea.containsMouse ? Theme.surfaceHi : "transparent"
                        Behavior on color { ColorAnimation { duration: Theme.fast } }
                    }
                    Text {
                        anchors.centerIn: parent
                        text: root.showPassword ? "󰈉" : "󰈈"
                        color: eyeArea.containsMouse ? Theme.fg : Theme.fgDim
                        font.family: Theme.iconFont
                        font.pixelSize: 16
                    }
                    // Tooltip
                    Rectangle {
                        visible: eyeArea.containsMouse
                        anchors.bottom: parent.top
                        anchors.bottomMargin: 8
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: eyeTip.implicitWidth + 16
                        height: 24
                        radius: 12
                        color: Theme.oled ? "#15151f" : Qt.rgba(0.09, 0.09, 0.14, 0.96)
                        border.width: 1
                        border.color: Theme.border

                        Text {
                            id: eyeTip
                            anchors.centerIn: parent
                            text: root.showPassword ? I18n.t("PWD_HIDE") : I18n.t("PWD_SHOW")
                            color: Theme.fg
                            font.family: Theme.font
                            font.pixelSize: Theme.fontSize - 2
                        }
                    }
                    id: eyeArea
                }
            }

            // Error / status line (fixed height so the card does not jump)
            Item {
                width: parent.width
                height: Math.round(20 * Theme.ts)

                Text {
                    anchors.centerIn: parent
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: root.statusText
                    color: Theme.bad
                    font.family: Theme.font
                    font.pixelSize: Math.round(Theme.fontSize * Theme.ts)
                    opacity: root.statusText !== "" ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Theme.fast } }
                }
            }

            // Session selector
            Rectangle {
                id: sessBox
                width: parent.width
                height: Math.round(64 * Theme.ts)
                radius: 18
                color: sessArea.containsMouse || root.sessionOpen ? Theme.surfaceHi : Theme.surface
                border.width: 1
                border.color: sessArea.containsMouse || root.sessionOpen ? Theme.accentLine : Theme.border
                Behavior on color { ColorAnimation { duration: Theme.fast } }
                Behavior on border.color { ColorAnimation { duration: Theme.fast } }
                opacity: root.busy ? 0.55 : 1

                MouseArea {
                    id: sessArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    enabled: !root.busy
                    onClicked: root.openSessions()
                }

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 12

                    // Session monogram
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.round(40 * Theme.ts)
                        height: Math.round(40 * Theme.ts)
                        radius: width / 2
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Theme.accent }
                            GradientStop { position: 1; color: Theme.accent2 }
                        }
                        Text {
                            anchors.centerIn: parent
                            text: (root.session?.name ?? "?").charAt(0).toUpperCase()
                            color: Theme.accentInk
                            font.family: Theme.font
                            font.pixelSize: Math.round(18 * Theme.ts)
                            font.bold: true
                        }
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 40 * Theme.ts - 12 - 24
                        spacing: 2

                        Text {
                            width: parent.width
                            elide: Text.ElideRight
                            text: Sessions.loading ? I18n.t("SESSION") : (root.session?.name ?? I18n.t("ERR_NO_SESSION"))
                            color: Theme.fg
                            font.family: Theme.font
                            font.pixelSize: Math.round((Theme.fontSize + 2) * Theme.ts)
                            font.weight: Font.DemiBold
                        }
                        Text {
                            width: parent.width
                            elide: Text.ElideRight
                            text: {
                                if (!root.session) return root.demo ? I18n.t("DEMO_NO_SESSION_HINT") : "";
                                const kind = root.session.session_type === "x11" ? "X11" : "Wayland";
                                return root.session.comment !== "" ? kind + " · " + root.session.comment : kind;
                            }
                            color: Theme.fgDim
                            font.family: Theme.font
                            font.pixelSize: Math.round((Theme.fontSize - 2) * Theme.ts)
                        }
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        rotation: root.sessionOpen ? 180 : 0
                        text: "󰅀"
                        color: Theme.fgDim
                        font.family: Theme.iconFont
                        font.pixelSize: 14
                        Behavior on rotation { SpringAnimation { spring: 5 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }
                    }
                }
            }

            // Sign-in button
            Rectangle {
                id: loginBtn
                width: parent.width
                height: Math.round(52 * Theme.ts)
                radius: height / 2
                opacity: root.busy ? 0.82 : 1
                scale: loginArea.pressed ? 0.97 : loginArea.containsMouse ? 1.02 : 1
                Behavior on scale { SpringAnimation { spring: 4.5 * Theme.sk; damping: Math.min(1, 0.28 * Theme.dk) } }
                Behavior on opacity { NumberAnimation { duration: Theme.fast } }

                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: Theme.accent }
                    GradientStop { position: 1; color: Theme.accent2 }
                }

                MouseArea {
                    id: loginArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    enabled: !root.busy
                    onClicked: root.submit()
                }

                Row {
                    anchors.centerIn: parent
                    spacing: 10

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.busy
                        text: "󰑐"
                        color: Theme.accentInk
                        font.family: Theme.iconFont
                        font.pixelSize: 18

                        RotationAnimator on rotation {
                            from: 0
                            to: 360
                            duration: 900
                            loops: Animation.Infinite
                            running: root.busy
                        }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.busy ? I18n.t("SIGNING_IN") : I18n.t("SIGN_IN")
                        color: Theme.accentInk
                        font.family: Theme.font
                        font.pixelSize: Math.round((Theme.fontSize + 2) * Theme.ts)
                        font.weight: Font.DemiBold
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !root.busy
                        text: "󰁔"
                        color: Theme.accentInk
                        font.family: Theme.iconFont
                        font.pixelSize: 16
                    }
                }
            }
        }
    }

    // ───────────── Bottom bar: power actions + on-screen keyboard ─────────────

    Item {
        id: bottomBar
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottomMargin: 22
        anchors.leftMargin: 26
        anchors.rightMargin: 26
        height: Math.round(44 * Theme.ts)
        opacity: root.appear

        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10

        Repeater {
            model: [
                { action: "osk", icon: "󰌌", label: I18n.t("KBD_ONSCREEN") },
                { action: "suspend", icon: "󰒲", label: I18n.t("SUSPEND") },
                { action: "reboot", icon: "󰜉", label: I18n.t("RESTART") },
                { action: "poweroff", icon: "󰐥", label: I18n.t("POWER_OFF") }
            ]

            delegate: MouseArea {
                id: pwr
                required property var modelData

                width: 44 * Theme.ts
                height: 44 * Theme.ts
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (pwr.modelData.action === "osk") {
                        root.oskOpen = !root.oskOpen;
                        if (!root.oskOpen && !root.modal) field.forceActiveFocus();
                    } else {
                        root.pendingPower = pwr.modelData.action;
                        overlayFocus.forceActiveFocus();
                    }
                }

                Glass {
                    anchors.fill: parent
                    radius: width / 2
                    strong: true
                    highlighted: pwr.containsMouse || (pwr.modelData.action === "osk" && root.oskOpen)

                    scale: pwr.pressed ? 0.92 : pwr.containsMouse ? 1.08 : 1
                    Behavior on scale { SpringAnimation { spring: 4.5 * Theme.sk; damping: Math.min(1, 0.28 * Theme.dk) } }
                }

                Text {
                    anchors.centerIn: parent
                    text: pwr.modelData.icon
                    color: pwr.modelData.action === "poweroff" && pwr.containsMouse ? Theme.bad
                         : (pwr.modelData.action === "osk" && root.oskOpen) ? Theme.accent
                         : Theme.fg
                    font.family: Theme.iconFont
                    font.pixelSize: Math.round(17 * Theme.ts)
                    Behavior on color { ColorAnimation { duration: Theme.fast } }
                }

                // Tooltip above the button
                Rectangle {
                    visible: pwr.containsMouse && root.pendingPower === ""
                    anchors.bottom: parent.top
                    anchors.bottomMargin: 10
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: pwrTip.implicitWidth + 18
                    height: 26
                    radius: 13
                    color: Theme.oled ? "#15151f" : Qt.rgba(0.09, 0.09, 0.14, 0.96)
                    border.width: 1
                    border.color: Theme.border

                    Text {
                        id: pwrTip
                        anchors.centerIn: parent
                        text: pwr.modelData.label
                        color: Theme.fg
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize - 2
                    }
                }
            }
        }
        }
    }

    // ───────────── Toast ─────────────

    Glass {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 84
        radius: height / 2
        height: 38
        width: toastRow.implicitWidth + 30
        strong: true
        opacity: root.toastText !== "" ? 1 : 0
        visible: opacity > 0.01
        transform: Translate { y: (1 - opacity) * 10 }
        Behavior on opacity { NumberAnimation { duration: Theme.med; easing.type: Easing.OutCubic } }

        Row {
            id: toastRow
            anchors.centerIn: parent
            spacing: 8
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "󰄬"
                color: Theme.accent
                font.family: Theme.iconFont
                font.pixelSize: 14
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: root.toastText
                color: Theme.fg
                font.family: Theme.font
                font.pixelSize: Theme.fontSize
            }
        }
    }

    // ───────────── Session picker popover ─────────────

    Item {
        id: sessionLayer
        anchors.fill: parent
        visible: root.sessionOpen || sessionBox.opacity > 0.01
        z: 10

        Rectangle {
            anchors.fill: parent
            color: "#000000"
            opacity: root.sessionOpen ? 0.42 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.med; easing.type: Easing.OutCubic } }
            MouseArea { anchors.fill: parent; onClicked: root.closeSessions() }
        }

        Glass {
            id: sessionBox
            anchors.centerIn: parent
            width: Math.min(root.width - 80, Math.round(500 * Theme.ts))
            height: Math.min(root.height - 140, 84 + Math.max(1, Sessions.list.length) * (Math.round(64 * Theme.ts) + 6) + 26)
            strong: true
            opacity: root.sessionOpen ? 1 : 0
            scale: root.sessionOpen ? 1 : 0.93
            Behavior on opacity { NumberAnimation { duration: Theme.med; easing.type: Easing.OutCubic } }
            Behavior on scale { SpringAnimation { spring: 4.5 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }
            MouseArea { anchors.fill: parent }

            Column {
                id: header
                x: 20
                y: 18
                width: parent.width - 40
                spacing: 2

                Text {
                    text: I18n.t("SESSION_CHOOSE")
                    color: Theme.fg
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize + 3
                    font.weight: Font.DemiBold
                }
                Text {
                    text: Sessions.list.length === 1
                        ? I18n.t("X_SESSION", [1])
                        : I18n.t("X_SESSIONS", [Sessions.list.length])
                    color: Theme.fgDim
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize - 2
                }
            }

            ListView {
                id: list
                anchors.top: header.bottom
                anchors.topMargin: 12
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                anchors.bottomMargin: 14
                clip: true
                spacing: 6
                model: Sessions.list
                currentIndex: Sessions.index

                delegate: Rectangle {
                    id: row
                    required property var modelData
                    required property int index

                    readonly property bool selected: index === Sessions.index

                    width: ListView.view.width
                    height: Math.round(64 * Theme.ts)
                    radius: 16
                    color: rowArea.containsMouse && !selected ? Theme.surfaceHi
                         : selected ? Theme.accentSoft : "transparent"
                    border.width: 1
                    border.color: selected ? Theme.accentLine
                                : rowArea.containsMouse ? Theme.borderHi : "transparent"
                    Behavior on color { ColorAnimation { duration: Theme.fast } }
                    Behavior on border.color { ColorAnimation { duration: Theme.fast } }

                    MouseArea {
                        id: rowArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            Sessions.select(row.index);
                            root.closeSessions();
                        }
                        onDoubleClicked: {
                            Sessions.select(row.index);
                            root.closeSessions();
                            root.submit();
                        }
                    }

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 12

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.round(38 * Theme.ts)
                            height: Math.round(38 * Theme.ts)
                            radius: width / 2
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: Theme.accent }
                                GradientStop { position: 1; color: Theme.accent2 }
                            }
                            Text {
                                anchors.centerIn: parent
                                text: row.modelData.name.charAt(0).toUpperCase()
                                color: Theme.accentInk
                                font.family: Theme.font
                                font.pixelSize: Math.round(17 * Theme.ts)
                                font.bold: true
                            }
                        }

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 38 * Theme.ts - 12 - 28
                            spacing: 2

                            Text {
                                width: parent.width
                                elide: Text.ElideRight
                                text: row.modelData.name
                                color: Theme.fg
                                font.family: Theme.font
                                font.pixelSize: Math.round((Theme.fontSize + 1) * Theme.ts)
                                font.weight: row.selected ? Font.DemiBold : Font.Normal
                            }
                            Text {
                                width: parent.width
                                elide: Text.ElideRight
                                text: {
                                    const kind = row.modelData.session_type === "x11" ? "X11" : "Wayland";
                                    return row.modelData.comment !== "" ? kind + " · " + row.modelData.comment : kind;
                                }
                                color: Theme.fgDim
                                font.family: Theme.font
                                font.pixelSize: Math.round((Theme.fontSize - 2) * Theme.ts)
                            }
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: row.selected
                            text: "󰄬"
                            color: Theme.accent
                            font.family: Theme.iconFont
                            font.pixelSize: 16
                        }
                    }
                }
            }

            Text {
                anchors.centerIn: parent
                visible: !Sessions.loading && Sessions.list.length === 0
                text: I18n.t("ERR_NO_SESSION")
                color: Theme.fgDim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize + 1
            }
        }
    }

    // ───────────── Language picker popover ─────────────

    Item {
        id: langLayer
        anchors.fill: parent
        visible: root.langOpen || langBox.opacity > 0.01
        z: 10

        Rectangle {
            anchors.fill: parent
            color: "#000000"
            opacity: root.langOpen ? 0.25 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.med } }
            MouseArea { anchors.fill: parent; onClicked: { root.langOpen = false; if (!root.busy && !root.success) field.forceActiveFocus(); } }
        }

        Glass {
            id: langBox
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: 70
            anchors.rightMargin: 26
            width: Math.round(270 * Theme.ts)
            height: Math.min(root.height - 160, 400)
            strong: true
            opacity: root.langOpen ? 1 : 0
            scale: root.langOpen ? 1 : 0.95
            transformOrigin: Item.TopRight
            Behavior on opacity { NumberAnimation { duration: Theme.med; easing.type: Easing.OutCubic } }
            Behavior on scale { SpringAnimation { spring: 4.5 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }
            MouseArea { anchors.fill: parent }

            Text {
                id: langTitle
                x: 18
                y: 14
                text: I18n.t("LANG")
                color: Theme.fg
                font.family: Theme.font
                font.pixelSize: Theme.fontSize + 2
                font.weight: Font.DemiBold
            }

            ListView {
                id: langList
                anchors.top: langTitle.bottom
                anchors.topMargin: 8
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 10
                clip: true
                spacing: 2
                model: I18n.languages
                currentIndex: root.currentLangIndex()
                onCurrentIndexChanged: if (root.langOpen) positionViewAtIndex(currentIndex, ListView.Contain)

                delegate: Rectangle {
                    id: langRow
                    required property var modelData
                    required property int index

                    readonly property bool selected: modelData.code === I18n.lang

                    width: ListView.view.width
                    height: Math.round(38 * Theme.ts)
                    radius: 12
                    color: selected ? Theme.accentSoft : langArea.containsMouse ? Theme.surfaceHi : "transparent"
                    border.width: selected ? 1 : 0
                    border.color: Theme.accentLine
                    Behavior on color { ColorAnimation { duration: Theme.fast } }

                    MouseArea {
                        id: langArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            I18n.overrideLang = langRow.modelData.code;
                            root.langOpen = false;
                            if (!root.busy && !root.success) field.forceActiveFocus();
                        }
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        text: langRow.modelData.name
                        color: Theme.fg
                        font.family: Theme.font
                        font.pixelSize: Math.round((Theme.fontSize + 1) * Theme.ts)
                        font.weight: langRow.selected ? Font.DemiBold : Font.Normal
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.right: parent.right
                        anchors.rightMargin: 12
                        text: langRow.selected ? "󰄬" : langRow.modelData.code.toUpperCase()
                        color: langRow.selected ? Theme.accent : Theme.fgDim
                        font.family: langRow.selected ? Theme.iconFont : Theme.font
                        font.pixelSize: langRow.selected ? 14 : Theme.fontSize - 2
                    }
                }
            }
        }
    }

    // ───────────── Power confirmation dialog ─────────────

    Item {
        id: powerLayer
        anchors.fill: parent
        visible: root.pendingPower !== "" || powerBox.opacity > 0.01
        z: 12

        Rectangle {
            anchors.fill: parent
            color: "#000000"
            opacity: root.pendingPower !== "" ? 0.45 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.med } }
            MouseArea { anchors.fill: parent; onClicked: root.closeModal() }
        }

        Glass {
            id: powerBox
            anchors.centerIn: parent
            width: Math.min(root.width - 80, Math.round(380 * Theme.ts))
            height: powerCol.implicitHeight + 44
            strong: true
            opacity: root.pendingPower !== "" ? 1 : 0
            scale: root.pendingPower !== "" ? 1 : 0.92
            Behavior on opacity { NumberAnimation { duration: Theme.med; easing.type: Easing.OutCubic } }
            Behavior on scale { SpringAnimation { spring: 4.5 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }
            MouseArea { anchors.fill: parent }

            Column {
                id: powerCol
                x: 24
                y: 24
                width: parent.width - 48
                spacing: 14

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 58
                    height: 58
                    radius: 29
                    color: root.pendingPower === "poweroff" ? Qt.rgba(1, 0.56, 0.64, 0.16) : Theme.accentSoft

                    Text {
                        anchors.centerIn: parent
                        text: root.powerIcon(root.pendingPower)
                        color: root.pendingPower === "poweroff" ? Theme.bad : Theme.accent
                        font.family: Theme.iconFont
                        font.pixelSize: 24
                    }
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.powerLabel(root.pendingPower)
                    color: Theme.fg
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize + 5
                    font.weight: Font.DemiBold
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: root.demo ? I18n.t("DEMO_NO_SESSION_HINT") : ""
                    visible: root.demo
                    color: Theme.fgDim
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize
                }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 10
                    topPadding: 4

                    // Cancel
                    Rectangle {
                        width: 150
                        height: 44
                        radius: 22
                        color: cancelArea.containsMouse ? Theme.surfaceHi : Theme.surface
                        border.width: 1
                        border.color: Theme.border

                        MouseArea {
                            id: cancelArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.closeModal()
                        }
                        Text {
                            anchors.centerIn: parent
                            text: I18n.t("CANCEL")
                            color: Theme.fg
                            font.family: Theme.font
                            font.pixelSize: Theme.fontSize + 1
                        }
                    }

                    // Confirm
                    Rectangle {
                        width: 150
                        height: 44
                        radius: 22
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Theme.accent }
                            GradientStop { position: 1; color: Theme.accent2 }
                        }
                        opacity: confirmArea.pressed ? 0.85 : 1

                        MouseArea {
                            id: confirmArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.confirmPower()
                        }
                        Text {
                            anchors.centerIn: parent
                            text: I18n.t("CONFIRM")
                            color: Theme.accentInk
                            font.family: Theme.font
                            font.pixelSize: Theme.fontSize + 1
                            font.weight: Font.DemiBold
                        }
                    }
                }
            }
        }
    }

    // ───────────── Simulated sign-in result (preview only) ─────────────

    Item {
        id: successLayer
        anchors.fill: parent
        visible: root.success || successBox.opacity > 0.01
        z: 14

        Rectangle {
            anchors.fill: parent
            color: "#000000"
            opacity: root.success ? 0.48 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.med } }
            MouseArea { anchors.fill: parent; onClicked: root.closeModal() }
        }

        Glass {
            id: successBox
            anchors.centerIn: parent
            width: Math.min(root.width - 80, Math.round(500 * Theme.ts))
            height: successCol.implicitHeight + 48
            strong: true
            opacity: root.success ? 1 : 0
            scale: root.success ? 1 : 0.92
            Behavior on opacity { NumberAnimation { duration: Theme.med; easing.type: Easing.OutCubic } }
            Behavior on scale { SpringAnimation { spring: 4.5 * Theme.sk; damping: Math.min(1, 0.3 * Theme.dk) } }
            MouseArea { anchors.fill: parent }

            Column {
                id: successCol
                x: 26
                y: 26
                width: parent.width - 52
                spacing: 14

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 62
                    height: 62
                    radius: 31
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: Theme.accent }
                        GradientStop { position: 1; color: Theme.accent2 }
                    }
                    Text {
                        anchors.centerIn: parent
                        text: "󰄬"
                        color: Theme.accentInk
                        font.family: Theme.iconFont
                        font.pixelSize: 28
                    }
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: I18n.t("DEMO_SIGN_IN")
                    color: Theme.fg
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize + 6
                    font.weight: Font.DemiBold
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: (root.session?.name ?? "") + " · " + (root.session?.session_type === "x11" ? "X11" : "Wayland")
                    color: Theme.fg
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize + 1
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    visible: root.demo
                    text: I18n.t("DEMO_NO_SESSION_HINT")
                    color: Theme.fgDim
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize
                }

                // What greetd would receive: command then environment
                Rectangle {
                    width: parent.width
                    height: codeCol.implicitHeight + 24
                    radius: 16
                    color: Theme.oled ? "#0b0b12" : Qt.rgba(1, 1, 1, 0.055)
                    border.width: 1
                    border.color: Theme.border

                    Column {
                        id: codeCol
                        x: 16
                        y: 12
                        width: parent.width - 32
                        spacing: 6

                        Text {
                            text: I18n.t("DEMO_SENT_TO_GREETD")
                            color: Theme.fgDim
                            font.family: Theme.font
                            font.pixelSize: Theme.fontSize - 2
                        }
                        Text {
                            width: parent.width
                            wrapMode: Text.WrapAnywhere
                            text: root.launchArgv(root.session).join(" ")
                            color: Theme.accent
                            font.family: Theme.iconFont
                            font.pixelSize: Theme.fontSize - 1
                        }
                        Text {
                            width: parent.width
                            wrapMode: Text.WrapAnywhere
                            text: root.launchEnv(root.session).join("\n")
                            color: Theme.fgDim
                            font.family: Theme.iconFont
                            font.pixelSize: Math.max(10, Theme.fontSize - 3)
                        }
                    }
                }

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 170
                    height: 44
                    radius: 22
                    color: backArea.containsMouse ? Theme.surfaceHi : Theme.surface
                    border.width: 1
                    border.color: Theme.borderHi

                    MouseArea {
                        id: backArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.closeModal()
                    }
                    Text {
                        anchors.centerIn: parent
                        text: I18n.t("BACK")
                        color: Theme.fg
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize + 1
                        font.weight: Font.Medium
                    }
                }
            }
        }
    }

    // ───────────── Welcome transition (real sign-in) ─────────────

    // Covers the greeter right after authentication, then greetd starts the session.
    Item {
        id: welcomeLayer
        anchors.fill: parent
        visible: root.welcoming
        z: 30
        opacity: root.welcomeAppear

        Rectangle {
            anchors.fill: parent
            color: "#000000"
        }

        Column {
            visible: !root.greetsItself(root.session)
            anchors.centerIn: parent
            spacing: 12
            transform: Translate { y: (1 - root.welcomeAppear) * 18 }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: I18n.t("WELCOME")
                color: Theme.fg
                font.family: Theme.font
                font.pixelSize: Math.round(64 * Theme.ts)
                font.bold: true
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.username
                color: Theme.accent
                font.family: Theme.font
                font.pixelSize: Math.round(24 * Theme.ts)
                font.weight: Font.DemiBold
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: root.session !== null
                text: root.session ? (root.session.name + " · " + (root.session.session_type === "x11" ? "X11" : "Wayland")) : ""
                color: Theme.fgDim
                font.family: Theme.font
                font.pixelSize: Math.round(15 * Theme.ts)
            }
        }
    }

    // qs ipc call -i <instance> greeter pickSession | pickLanguage | power suspend|reboot|poweroff
    //   | keyboard | selectSession <id> | close
    IpcHandler {
        target: "greeter"
        function pickSession(): void { root.openSessions(); }
        function pickLanguage(): void { root.openLanguages(); }
        function keyboard(): void { root.oskOpen = !root.oskOpen; }
        function power(action: string): void {
            if (action === "suspend" || action === "reboot" || action === "poweroff") {
                root.pendingPower = action;
                overlayFocus.forceActiveFocus();
            }
        }
        function selectSession(id: string): void {
            const i = Sessions.list.findIndex(s => s.id === id);
            if (i >= 0) Sessions.select(i);
        }
        function close(): void { root.closeModal(); }
    }

    // ───────────── On-screen keyboard (tablet mode) ─────────────

    Item {
        id: oskLayer
        anchors.fill: parent
        visible: root.oskOpen || oskBox.opacity > 0.01
        z: 8

        Glass {
            id: oskBox
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Math.round(80 * Theme.ts)
            width: Math.min(root.width - 60, Math.round(980 * Theme.ts))
            height: kb.implicitHeight + 28
            strong: true
            opacity: root.oskOpen ? 1 : 0
            transform: Translate { y: (1 - oskBox.opacity) * 24 }
            Behavior on opacity { NumberAnimation { duration: Theme.med; easing.type: Easing.OutCubic } }
            MouseArea { anchors.fill: parent }

            Keyboard {
                id: kb
                anchors.fill: parent
                anchors.margins: 14
                showFunctionRow: false
                showHide: true
                onTextKey: (text, ctrl, alt) => root.insertText(text)
                onSpecialKey: (keysym, ctrl, alt) => {
                    if (keysym === "BackSpace") root.backspace();
                    else if (keysym === "Return") {
                        if (root.editingUser) { root.editingUser = false; root.username = userField.text; field.forceActiveFocus(); }
                        else root.submit();
                    }
                }
                onHideRequested: {
                    root.oskOpen = false;
                    if (!root.modal) field.forceActiveFocus();
                }
            }
        }
    }
}
