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
--  Écran
-- ---------------------------------------------------------------------
hl.monitor({
    output   = "",
    mode     = "1920x1080",
    position = "auto",
    scale    = 1,
})

-- ---------------------------------------------------------------------
--  Environnement
-- ---------------------------------------------------------------------
hl.env("XCURSOR_THEME", "Bibata-Modern-Ice")
hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_THEME", "Bibata-Modern-Ice")
hl.env("HYPRCURSOR_SIZE", "24")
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
    hl.exec_cmd("dbus-update-activation-environment --systemd --all")
    hl.exec_cmd("qs")
    hl.exec_cmd("wl-paste --type text --watch cliphist store")
    hl.exec_cmd("wl-paste --type image --watch cliphist store")
end)

-- ---------------------------------------------------------------------
--  Réglages de l'interface (générés par le panneau « Réglages » de Quickshell)
-- ---------------------------------------------------------------------
local ui = {
    accent = "8ab4ff", accent2 = "c4a7ff", glass = true, wobble = false,
    gaps = 8, rounding = 14, animations = "liquide", oled = false, dim_inactive = false,
}
do
    local ok, loaded = pcall(dofile, os.getenv("HOME") .. "/.config/hypr/qs-settings.lua")
    if ok and type(loaded) == "table" then
        for k, v in pairs(loaded) do ui[k] = v end
    end
end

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
    },

    input = {
        kb_layout = "be",
        numlock_by_default = true,
        follow_mouse = 1,
        sensitivity = 0,
        touchpad = { natural_scroll = false },
    },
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
    match = { namespace = "^qs-(bar|panel|launcher|notifications|osd|power|polkit)$" },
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
--  Raccourcis — applications et interface Quickshell
-- ---------------------------------------------------------------------
hl.bind(mod .. " + RETURN", hl.dsp.exec_cmd(term))
hl.bind(mod .. " + B",      hl.dsp.exec_cmd(browser))
hl.bind(mod .. " + E",      hl.dsp.exec_cmd(files))

hl.bind(mod .. " + D",               qs("launcher toggle"))
hl.bind(mod .. " + CTRL + RETURN",   qs("launcher toggle"))
hl.bind(mod .. " + V",               qs("launcher clipboard"))
hl.bind(mod .. " + CTRL + Q",        qs("power toggle"))
hl.bind(mod .. " + L",               qs("lock lock"))
hl.bind(mod .. " + N",               qs("panel toggle wifi"))
hl.bind(mod .. " + I",               qs("panel toggle settings"))
hl.bind(mod .. " + SHIFT + W",       qs("wallpaper random"))
-- Redémarre Quickshell sans risque de doublon (le gestionnaire de crash peut l'avoir déjà relancé)
hl.bind(mod .. " + SHIFT + B",       hl.dsp.exec_cmd("qs kill; sleep 2; pgrep -x quickshell >/dev/null || qs -d"))

-- Captures d'écran (presse-papiers + ~/Images)
hl.bind(mod .. " + PRINT",     hl.dsp.exec_cmd("grimblast --notify copysave output"))
hl.bind(mod .. " + SHIFT + S", hl.dsp.exec_cmd("grimblast --notify copysave area"))
hl.bind("PRINT",               hl.dsp.exec_cmd("grimblast --notify copysave area"))

-- ---------------------------------------------------------------------
--  Raccourcis — fenêtres
-- ---------------------------------------------------------------------
hl.bind(mod .. " + Q",         hl.dsp.window.close())
hl.bind(mod .. " + SHIFT + Q", hl.dsp.window.kill())
hl.bind(mod .. " + F",         hl.dsp.window.fullscreen())
hl.bind(mod .. " + T",         hl.dsp.window.float({ action = "toggle" }))
hl.bind(mod .. " + J",         hl.dsp.layout("togglesplit"))
hl.bind(mod .. " + K",         hl.dsp.layout("swapsplit"))
hl.bind(mod .. " + G",         hl.dsp.group.toggle())
hl.bind(mod .. " + SHIFT + R", hl.dsp.reload_config())

for _, dir in ipairs({ "left", "right", "up", "down" }) do
    hl.bind(mod .. " + " .. dir, hl.dsp.focus({ direction = dir }))
end

hl.bind(mod .. " + SHIFT + right", hl.dsp.window.resize({ x = 100,  y = 0,    relative = true }), { repeating = true })
hl.bind(mod .. " + SHIFT + left",  hl.dsp.window.resize({ x = -100, y = 0,    relative = true }), { repeating = true })
hl.bind(mod .. " + SHIFT + down",  hl.dsp.window.resize({ x = 0,    y = 100,  relative = true }), { repeating = true })
hl.bind(mod .. " + SHIFT + up",    hl.dsp.window.resize({ x = 0,    y = -100, relative = true }), { repeating = true })

hl.bind(mod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
hl.bind(mod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- ---------------------------------------------------------------------
--  Raccourcis — workspaces (rangée de chiffres AZERTY belge)
-- ---------------------------------------------------------------------
local wsKeys = { "ampersand", "eacute", "quotedbl", "apostrophe", "parenleft",
                 "section", "egrave", "exclam", "ccedilla", "agrave" }

for i, key in ipairs(wsKeys) do
    hl.bind(mod .. " + " .. key,             hl.dsp.focus({ workspace = tostring(i) }))
    hl.bind(mod .. " + SHIFT + " .. key,     hl.dsp.window.move({ workspace = tostring(i) }))
end

hl.bind(mod .. " + Tab",         hl.dsp.focus({ workspace = "m+1" }))
hl.bind(mod .. " + SHIFT + Tab", hl.dsp.focus({ workspace = "m-1" }))
hl.bind(mod .. " + mouse_down",  hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mod .. " + mouse_up",    hl.dsp.focus({ workspace = "e-1" }))
hl.bind(mod .. " + CTRL + down", hl.dsp.focus({ workspace = "empty" }))

-- ---------------------------------------------------------------------
--  Touches multimédia (actives aussi écran verrouillé)
-- ---------------------------------------------------------------------
local rep = { locked = true, repeating = true }
local lck = { locked = true }

hl.bind("XF86AudioRaiseVolume",  hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"), rep)
hl.bind("XF86AudioLowerVolume",  hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),      rep)
hl.bind("XF86AudioMute",         hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),     lck)
hl.bind("XF86AudioMicMute",      hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),   lck)
hl.bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd("brightnessctl -q s +10%"),                        rep)
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("brightnessctl -q s 10%-"),                        rep)
hl.bind("XF86AudioPlay",         hl.dsp.exec_cmd("playerctl play-pause"),                           lck)
hl.bind("XF86AudioPause",        hl.dsp.exec_cmd("playerctl pause"),                                lck)
hl.bind("XF86AudioNext",         hl.dsp.exec_cmd("playerctl next"),                                 lck)
hl.bind("XF86AudioPrev",         hl.dsp.exec_cmd("playerctl previous"),                             lck)

-- Verrouiller à la fermeture du capot
hl.bind("switch:on:Lid Switch", qs("lock lock"), lck)
