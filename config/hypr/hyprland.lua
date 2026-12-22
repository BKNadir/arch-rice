-- =====================================================================
--  Hyprland (config Lua, Hyprland 0.57+)
--  Toute l'interface est fournie par Quickshell (~/.config/quickshell).
--  Vérifier après modification :  Hyprland --verify-config
-- =====================================================================

local mod     = "SUPER"
local term    = "kitty"
local browser = "firefox"
local files   = "nautilus"

-- Appel IPC vers Quickshell (barre, lanceur, menus…)
local function qs(args) return hl.dsp.exec_cmd("qs ipc call " .. args) end

-- ---------------------------------------------------------------------
--  Réglages du DE (générés par Quickshell : Réglages / Centre de contrôle)
-- ---------------------------------------------------------------------
local ui = {
    accent = "8ab4ff", accent2 = "c4a7ff", glass = true, wobble = false,
    gaps = 8, rounding = 14, animations = "liquide", oled = false, dim_inactive = false,
    kb_layout = "be", kb_variant = "", repeat_rate = 25, repeat_delay = 600, numlock = true,
    tap = true, natural_scroll = false, dwt = true, touchpad_speed = 0,
    mouse_speed = 0, mouse_accel = "adaptive", mouse_natural = false,
    display_mode = "1920x1080", display_scale = 1, cursor_size = 24, cursor_theme = "Bibata-Modern-Ice",
}
do
    local ok, loaded = pcall(dofile, os.getenv("HOME") .. "/.config/hypr/qs-settings.lua")
    if ok and type(loaded) == "table" then
        for k, v in pairs(loaded) do ui[k] = v end
    end
end

-- ---------------------------------------------------------------------
--  Écran
-- ---------------------------------------------------------------------
hl.monitor({
    output   = "",
    mode     = "1920x1080",
    position = "auto",
    scale    = 1,
})

-- ---------------------------------------------------------------------
--  Mode tablette (ASUS ZenBook Flip) : rotation de l'écran interne, du tactile et du stylet,
--  clavier et pavé tactile désactivés quand l'écran est replié.
--  Quickshell (Tablet.qml) appelle qs_tablet({ transform = 0..3, inputs_off = bool }) via
--  `hyprctl eval` et enregistre l'état dans qs-tablet-state.lua, relu ici au rechargement.
-- ---------------------------------------------------------------------
local internal = { output = "eDP-1", mode = ui.display_mode, position = "0x0", scale = ui.display_scale }
local builtin_inputs = { "at-translated-set-2-keyboard", "asue140a:00-04f3:3134-touchpad",
                         "asue140a:00-04f3:3134-mouse", "asue140a:00-04f3:3134-keyboard" }

function qs_tablet(st)
    local t = st.transform or 0
    hl.monitor({ output = internal.output, mode = internal.mode, position = internal.position,
                 scale = internal.scale, transform = t })
    hl.config({ input = {
        touchdevice = { output = internal.output, transform = t },
        tablet      = { output = internal.output, transform = t },
    } })
    for _, name in ipairs(builtin_inputs) do
        local dev = { name = name, enabled = not st.inputs_off }
        if name:find("touchpad", 1, true) then dev.sensitivity = ui.touchpad_speed end
        hl.device(dev)
    end
end

do
    local ok, st = pcall(dofile, os.getenv("HOME") .. "/.config/hypr/qs-tablet-state.lua")
    qs_tablet(ok and type(st) == "table" and st or {})
end

-- ---------------------------------------------------------------------
--  Environnement
-- ---------------------------------------------------------------------
hl.env("XCURSOR_THEME", ui.cursor_theme)
hl.env("XCURSOR_SIZE", tostring(ui.cursor_size))
hl.env("HYPRCURSOR_THEME", ui.cursor_theme)
hl.env("HYPRCURSOR_SIZE", tostring(ui.cursor_size))
hl.env("QT_QPA_PLATFORM", "wayland;xcb")
hl.env("QT_QPA_PLATFORMTHEME", "qt6ct")
hl.env("QT_WAYLAND_DISABLE_WINDOWDECORATION", "1")
hl.env("GDK_BACKEND", "wayland,x11,*")
hl.env("SDL_VIDEODRIVER", "wayland")
hl.env("ELECTRON_OZONE_PLATFORM_HINT", "auto")
hl.env("MOZ_ENABLE_WAYLAND", "1")

-- ---------------------------------------------------------------------
--  Démarrage
-- ---------------------------------------------------------------------
hl.on("hyprland.start", function()
    -- Session started from the arch-rice greeter: show the welcome screen at once
    -- (lightweight Quickshell config) while the main Quickshell config loads, and
    -- hide the pointer until the welcome overlay is up. The cursor is restored by
    -- Welcome.qml / the minimal welcome, with a safety delay as fallback.
    local fromGreeter = os.getenv("QS_GREETER_WELCOME") == "1"
    if fromGreeter then
        hl.exec_cmd("hyprctl eval 'hl.config({cursor={invisible=true}})'")
        hl.exec_cmd("(sleep 20; hyprctl eval 'hl.config({cursor={invisible=false}})') >/dev/null 2>&1 &")
        hl.exec_cmd("qs -p " .. os.getenv("HOME") .. "/.config/quickshell-welcome")
    end
    hl.exec_cmd("dbus-update-activation-environment --systemd --all")
    -- QS_GREETER_FIRST marks only this first launch: restarting Quickshell later
    -- (qs-restart) must not show the welcome overlay again.
    hl.exec_cmd(fromGreeter and "QS_GREETER_FIRST=1 qs" or "qs")
    hl.exec_cmd("pgrep -f '/bt-agent$' >/dev/null || ~/.local/bin/bt-agent")   -- Bluetooth pairing agent
    hl.exec_cmd("~/.local/bin/qs-autostart")   -- XDG autostart entries (~/.config/autostart)
    hl.exec_cmd("~/.local/bin/arch-rice-keyring auto")   -- unlock the keyring with the saved key (if any)
    hl.exec_cmd("wl-paste --type text --watch cliphist store")
    hl.exec_cmd("wl-paste --type image --watch cliphist store")
end)

-- ---------------------------------------------------------------------
--  Apparence
-- ---------------------------------------------------------------------
hl.config({
    general = {
        gaps_in  = math.floor(ui.gaps / 2),
        gaps_out = ui.gaps,
        border_size = 2,
        col = {
            active_border   = { colors = { "rgb(" .. ui.accent .. ")", "rgb(" .. ui.accent2 .. ")" }, angle = 45 },
            inactive_border = ui.oled and "rgba(ffffff10)" or "rgba(ffffff18)",
        },
        resize_on_border = true,
        layout = "dwindle",
    },

    decoration = {
        rounding = ui.rounding,
        rounding_power = 2.5,
        active_opacity   = 1.0,
        inactive_opacity = 1.0,
        dim_inactive = ui.dim_inactive,
        dim_strength = 0.18,
        shadow = {
            enabled      = not ui.oled,
            range        = 22,
            render_power = 3,
            color        = 0x55000000,
        },
        blur = {
            enabled  = not ui.oled,
            variant  = ui.glass and 1 or 0,   -- 1 = verre (réfraction), 0 = flou classique
            size     = 7,
            passes   = 3,
            noise    = 0.02,
            vibrancy = 0.2,
            glass = {
                refraction = 0.6,
                roughness  = 0.15,
            },
        },
        wobble = {
            enabled   = ui.wobble,
            stiffness = 180,
            damping   = 14,
        },
    },

    animations = { enabled = ui.animations ~= "aucune" },

    dwindle = { preserve_split = true },

    misc = {
        disable_hyprland_logo    = true,
        disable_splash_rendering = true,
        force_default_wallpaper  = 0,
        background_color = "rgb(000000)",
        -- Si Quickshell plante pendant le verrouillage, le relancer suffit à récupérer la session.
        allow_session_lock_restore = true,
    },

    cursor = {
        no_hardware_cursors = false,
        hide_on_touch = true,          -- le curseur se cache quand on touche l'écran
    },

    input = {
        kb_layout = ui.kb_layout,
        kb_variant = ui.kb_variant,
        repeat_rate = ui.repeat_rate,
        repeat_delay = ui.repeat_delay,
        numlock_by_default = ui.numlock,
        follow_mouse = 1,
        sensitivity = ui.mouse_speed,
        accel_profile = ui.mouse_accel,
        natural_scroll = ui.mouse_natural,
        touchpad = {
            natural_scroll = ui.natural_scroll,
            tap_to_click = ui.tap,
            disable_while_typing = ui.dwt,
        },
    },
    -- Écran tactile : glisser à 3 doigts change de workspace
    gestures = { workspace_swipe_touch = true },
})

-- Animations : ressorts pour un rendu « liquide », ou courbes vives en mode rapide
local fastMode = ui.animations == "rapide"
hl.curve("smooth", { type = "bezier", points = { {0.25, 0.1}, {0.25, 1} } })
hl.curve("snap",   { type = "bezier", points = { {0.2, 0.9}, {0.1, 1} } })
hl.curve("jelly",  { type = "spring", mass = 1, stiffness = 220, damping = 17 })
hl.curve("drip",   { type = "spring", mass = 1, stiffness = 160, damping = 15 })

if fastMode then
    hl.animation({ leaf = "windows",    enabled = true, speed = 3, bezier = "snap", style = "popin 90%" })
    hl.animation({ leaf = "workspaces", enabled = true, speed = 3, bezier = "snap", style = "slide" })
else
    hl.animation({ leaf = "windowsIn",   enabled = true, speed = 5, spring = "jelly", style = "popin 80%" })
    hl.animation({ leaf = "windowsMove", enabled = true, speed = 5, spring = "jelly" })
    hl.animation({ leaf = "windowsOut",  enabled = true, speed = 3, bezier = "smooth", style = "popin 85%" })
    hl.animation({ leaf = "workspaces",  enabled = true, speed = 5, spring = "drip", style = "slidefade 15%" })
end
hl.animation({ leaf = "border",     enabled = true, speed = 6, bezier = "smooth" })
hl.animation({ leaf = "fade",       enabled = true, speed = 4, bezier = "smooth" })
-- Les surfaces Quickshell animent elles-mêmes leur apparition
hl.animation({ leaf = "layers",     enabled = true, speed = 2, bezier = "smooth", style = "fade" })

-- Flou « verre » derrière les surfaces Quickshell (zones transparentes ignorées)
hl.layer_rule({
    name  = "qs-glass",
    match = { namespace = "^qs-(bar|panel|launcher|notifications|osd|power|polkit|help|osk|control)$" },
    blur  = not ui.oled,
    ignore_alpha = 0.05,
})
hl.layer_rule({
    name  = "qs-no-anim",
    match = { namespace = "^qs-.*$" },
    no_anim = true,
})

hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })

-- ---------------------------------------------------------------------
--  Raccourcis
--  Chaque raccourci décrit porte « Catégorie|Texte » (et en option « |Touches affichées »).
--  La fenêtre d'aide Quickshell (Super + H) lit ces descriptions via `hyprctl binds -j` :
--  un raccourci ajouté ici avec une description y apparaît automatiquement.
-- ---------------------------------------------------------------------
local function d(text, opts)
    local o = { description = text }
    for k, v in pairs(opts or {}) do o[k] = v end
    return o
end

-- Applications
hl.bind(mod .. " + RETURN", hl.dsp.exec_cmd(term),    d("Applications|Terminal"))
hl.bind(mod .. " + B",      hl.dsp.exec_cmd(browser), d("Applications|Navigateur"))
hl.bind(mod .. " + E",      hl.dsp.exec_cmd(files),   d("Applications|Fichiers"))

-- Interface Quickshell
hl.bind(mod .. " + D",               qs("launcher toggle"),       d("Interface|Lanceur d'applications"))
hl.bind(mod .. " + CTRL + RETURN",   qs("launcher toggle"))
hl.bind(mod .. " + V",               qs("launcher clipboard"),    d("Interface|Historique du presse-papiers"))
hl.bind(mod .. " + H",               qs("help toggle"),           d("Interface|Aide : raccourcis clavier"))
hl.bind(mod .. " + N",               qs("panel toggle wifi"),     d("Interface|Menu Wi-Fi"))
hl.bind(mod .. " + I",               qs("control toggle"),        d("Interface|Centre de contrôle (tous les réglages)"))
hl.bind(mod .. " + SHIFT + I",       qs("panel toggle settings"), d("Interface|Réglages rapides de l'interface"))
hl.bind(mod .. " + SHIFT + W",       qs("wallpaper random"),      d("Interface|Fond d'écran au hasard"))
hl.bind(mod .. " + W",               qs("wallpaper toggle"),      d("Interface|Fond d'écran"))
hl.bind(mod .. " + ALT + left",      qs("wallpaper prev"),        d("Interface|Précédent"))
hl.bind(mod .. " + ALT + right",     qs("wallpaper next"),        d("Interface|Suivant"))
hl.bind(mod .. " + S",               qs("panel toggle system"),   d("Interface|Système"))
hl.bind(mod .. " + L",               qs("lock lock"),             d("Interface|Verrouiller la session"))
hl.bind(mod .. " + CTRL + Q",        qs("power toggle"),          d("Interface|Menu d'alimentation"))
-- Redémarre Quickshell : arrête chaque instance (y compris celle relancée par le gestionnaire de crash) puis en démarre une
hl.bind(mod .. " + SHIFT + B",       hl.dsp.exec_cmd(os.getenv("HOME") .. "/.local/bin/qs-restart"),
        d("Interface|Redémarrer l'interface"))

-- Captures d'écran (presse-papiers + ~/Images)
hl.bind(mod .. " + SHIFT + S", hl.dsp.exec_cmd("grimblast --notify copysave area"),   d("Captures|Zone de l'écran"))
hl.bind("PRINT",               hl.dsp.exec_cmd("grimblast --notify copysave area"),   d("Captures|Zone de l'écran"))
hl.bind(mod .. " + PRINT",     hl.dsp.exec_cmd("grimblast --notify copysave output"), d("Captures|Écran entier"))

-- Fenêtres
-- Super + Q : un lecteur en cours de lecture (Tidal, Spotify…) n'est pas fermé mais rangé dans
-- l'espace caché « musique » : la lecture continue. Super + M l'affiche / le masque.
local playing_check = os.getenv("HOME") .. "/.local/bin/media-playing-pid"
function qs_close_or_background()
    local w = hl.get_active_window()
    if not w then return end
    -- io.popen + sortie texte : Hyprland récupère lui-même ses processus enfants, donc le code
    -- de retour d'os.execute n'est pas fiable ici
    local f = io.popen("timeout 0.5 " .. playing_check .. " " .. tostring(w.pid) .. " && echo yes")
    local playing = f and f:read("*l") == "yes"
    if f then f:close() end
    if playing then
        hl.dispatch(hl.dsp.window.move({ workspace = "special:musique", follow = false }))
        hl.exec_cmd("notify-send -a Musique -i audio-x-generic 'Lecture en arrière-plan' 'Super + M pour réafficher le lecteur'")
    else
        hl.dispatch(hl.dsp.window.close())
    end
end
hl.bind(mod .. " + Q", qs_close_or_background, d("Fenêtres|Fermer (un lecteur qui joue passe en arrière-plan)"))

-- Ctrl + Q in the DarkOrbit window (Unity under Wine ignores it): close the game through the
-- OpenOrbit client's API so it releases the save and stops the relay; if the client is not
-- running, close the window. Other windows keep Ctrl + Q (non_consuming passes the key to them).
local openorbit_api = "http://127.0.0.1:" .. (os.getenv("OOC_PORT") or "8078") .. "/api/stop"
function qs_game_ctrl_q()
    local w = hl.get_active_window()
    if not w then return end
    local cls = tostring(w.class or ""):lower()
    if not cls:find("darkorbit", 1, true) then return end
    local f = io.popen("curl -sf -m 5 -X POST " .. openorbit_api .. " -H 'Content-Type: application/json' -d '{}' 2>/dev/null")
    local out = f and f:read("*a") or ""
    if f then f:close() end
    if not out:find('"running"', 1, true) then                 -- no OpenOrbit client answering
        hl.dispatch(hl.dsp.window.kill())
    end
end
hl.bind("CTRL + Q", qs_game_ctrl_q, d("Fenêtres|Quitter le jeu OpenOrbit", { non_consuming = true }))

-- Minimize the active window to the hidden "minimized" workspace: it appears as a
-- chip in the left bar island, clicking it restores it.
function qs_minimize()
    local w = hl.get_active_window()
    if not w then return end
    hl.dispatch(hl.dsp.window.move({ workspace = "special:minimized", follow = false }))
end
hl.bind(mod .. " + SHIFT + M", qs_minimize, d("Fenêtres|Réduire la fenêtre dans la barre"))
hl.bind(mod .. " + M", hl.dsp.workspace.toggle_special("musique"), d("Fenêtres|Afficher / masquer les lecteurs en arrière-plan"))
hl.bind(mod .. " + SHIFT + Q", hl.dsp.window.kill(),                      d("Fenêtres|Forcer la fermeture"))
hl.bind(mod .. " + F",         hl.dsp.window.fullscreen(),                d("Fenêtres|Plein écran"))
hl.bind(mod .. " + T",         hl.dsp.window.float({ action = "toggle" }), d("Fenêtres|Flottante / en mosaïque"))
hl.bind(mod .. " + J",         hl.dsp.layout("togglesplit"),              d("Fenêtres|Changer l'orientation de la division"))
hl.bind(mod .. " + K",         hl.dsp.layout("swapsplit"),                d("Fenêtres|Échanger les deux côtés"))
hl.bind(mod .. " + G",         hl.dsp.group.toggle(),                     d("Fenêtres|Grouper en onglets"))

for i, dir in ipairs({ "left", "right", "up", "down" }) do
    hl.bind(mod .. " + " .. dir, hl.dsp.focus({ direction = dir }),
            i == 1 and d("Fenêtres|Changer de fenêtre|Super + ← ↑ → ↓") or nil)
end

local step = 100
local resizes = { right = { step, 0 }, left = { -step, 0 }, down = { 0, step }, up = { 0, -step } }
local first = true
for _, dir in ipairs({ "left", "right", "up", "down" }) do
    local v = resizes[dir]
    hl.bind(mod .. " + SHIFT + " .. dir, hl.dsp.window.resize({ x = v[1], y = v[2], relative = true }),
            first and d("Fenêtres|Redimensionner|Super + Shift + ← ↑ → ↓", { repeating = true }) or { repeating = true })
    first = false
end

hl.bind(mod .. " + mouse:272", hl.dsp.window.drag(),   d("Fenêtres|Déplacer à la souris", { mouse = true }))
hl.bind(mod .. " + mouse:273", hl.dsp.window.resize(), d("Fenêtres|Redimensionner à la souris", { mouse = true }))

-- Workspaces (rangée de chiffres AZERTY belge)
local wsKeys = { "ampersand", "eacute", "quotedbl", "apostrophe", "parenleft",
                 "section", "egrave", "exclam", "ccedilla", "agrave" }

for i, key in ipairs(wsKeys) do
    hl.bind(mod .. " + " .. key,         hl.dsp.focus({ workspace = tostring(i) }),
            i == 1 and d("Workspaces|Aller au workspace 1 à 10|Super + & … à") or nil)
    hl.bind(mod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = tostring(i) }),
            i == 1 and d("Workspaces|Y envoyer la fenêtre|Super + Shift + & … à") or nil)
end

hl.bind(mod .. " + Tab",         hl.dsp.focus({ workspace = "m+1" }),   d("Workspaces|Suivant"))
hl.bind(mod .. " + SHIFT + Tab", hl.dsp.focus({ workspace = "m-1" }),   d("Workspaces|Précédent"))
hl.bind(mod .. " + mouse_down",  hl.dsp.focus({ workspace = "e+1" }),   d("Workspaces|Parcourir à la molette|Super + Molette"))
hl.bind(mod .. " + mouse_up",    hl.dsp.focus({ workspace = "e-1" }))
hl.bind(mod .. " + CTRL + down", hl.dsp.focus({ workspace = "empty" }), d("Workspaces|Premier workspace vide"))

-- Touches multimédia (actives aussi écran verrouillé)
local rep = { locked = true, repeating = true }
local lck = { locked = true }

hl.bind("XF86AudioRaiseVolume",  hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"), d("Multimédia|Volume|Vol+ / Vol−", rep))
hl.bind("XF86AudioLowerVolume",  hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),      rep)
hl.bind("XF86AudioMute",         hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),     d("Multimédia|Couper le son", lck))
hl.bind("XF86AudioMicMute",      hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),   d("Multimédia|Couper le micro", lck))
hl.bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd("brightnessctl -q s +10%"),                        d("Multimédia|Luminosité|Lum+ / Lum−", rep))
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("brightnessctl -q s 10%-"),                        rep)
hl.bind("XF86AudioPlay",         hl.dsp.exec_cmd("playerctl play-pause"),                           d("Multimédia|Lecture / pause", lck))
hl.bind("XF86AudioPause",        hl.dsp.exec_cmd("playerctl pause"),                                lck)
hl.bind("XF86AudioNext",         hl.dsp.exec_cmd("playerctl next"),                                 d("Multimédia|Piste suivante", lck))
hl.bind("XF86AudioPrev",         hl.dsp.exec_cmd("playerctl previous"),                             d("Multimédia|Piste précédente", lck))

-- Écran replié / déplié (secours si tablet-switch-watch n'a pas accès à l'interrupteur)
hl.bind("switch:on:Intel HID switches",  qs("tablet hardware true"),  lck)
hl.bind("switch:off:Intel HID switches", qs("tablet hardware false"), lck)

-- Verrouiller à la fermeture du capot
hl.bind("switch:on:Lid Switch", qs("lock lock"), d("Système|Verrouiller|Fermer le capot", lck))
hl.bind(mod .. " + SHIFT + R",  hl.dsp.reload_config(), d("Système|Recharger la config Hyprland"))
