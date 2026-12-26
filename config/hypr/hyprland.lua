-- =====================================================================
--  Hyprland (config Lua, Hyprland 0.57+)
--  Toute l'interface est fournie par Quickshell (~/.config/quickshell).
--  Vérifier après modification :  Hyprland --verify-config
-- =====================================================================

local mod     = "SUPER"
local term    = "kitty"
local browser = os.getenv("HOME") .. "/.local/bin/qs-browser"   -- the default browser
-- Le gestionnaire de fichiers est fourni par Quickshell (qs ipc call files toggle).

-- Appel IPC vers Quickshell (barre, lanceur, menus…)
local function qs(args) return hl.dsp.exec_cmd("qs ipc call " .. args) end

-- Description d'un raccourci au format « Catégorie|Texte[|Touches affichées] » lu par l'aide
-- (Super + H) et la page Réglages → Raccourcis.
local function d(text, opts)
    local o = { description = text }
    for k, v in pairs(opts or {}) do o[k] = v end
    return o
end

-- ---------------------------------------------------------------------
--  Réglages du DE (générés par Quickshell : Réglages / Centre de contrôle)
-- ---------------------------------------------------------------------
-- Keyboard chosen when the system was installed, until another one is chosen in the settings
local function system_keyboard(what)
    local f = io.open("/etc/vconsole.conf")
    local text = f and f:read("*a") or ""
    if f then f:close() end
    return ("\n" .. text):match("\nXKB" .. what .. "=[\"']?([%w_,-]*)") or ""
end
local system_layout = system_keyboard("LAYOUT")
local ui = {
    accent = "8ab4ff", accent2 = "c4a7ff", glass = true, wobble = false,
    gaps = 8, rounding = 14, animations = "liquide", oled = false, dim_inactive = false,
    kb_layout = system_layout ~= "" and system_layout or "us", kb_variant = system_keyboard("VARIANT"), repeat_rate = 25, repeat_delay = 600, numlock = true,
    tap = true, natural_scroll = false, dwt = true, touchpad_speed = 0,
    mouse_speed = 0, mouse_accel = "adaptive", mouse_natural = false,
    display_mode = "", display_scale = 0,     -- fitted to the screen
    cursor_size = 24, cursor_theme = "Bibata-Modern-Ice",
}
do
    local ok, loaded = pcall(dofile, os.getenv("HOME") .. "/.config/hypr/qs-settings.lua")
    if ok and type(loaded) == "table" then
        for k, v in pairs(loaded) do ui[k] = v end
    end
end
_G.qs_ui = ui

-- ---------------------------------------------------------------------
--  Écran
-- ---------------------------------------------------------------------
-- A screen plugged in later: its own resolution, next to the others. Quickshell (Displays.qml) then writes
-- qs-screens.tsv for the screens that are there and calls qs_screens().
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "auto" })
local hypr = os.getenv("HOME") .. "/.config/hypr/"
local turned = nil      -- the built-in screen's rotation, given by the tablet script
function qs_screens(rotation)
    turned = rotation or turned
    local first = { mode = ui.display_mode ~= "" and ui.display_mode or nil, scale = ui.display_scale > 0 and ui.display_scale or nil }
    local lid = io.open((os.getenv("XDG_RUNTIME_DIR") or "") .. "/qs-lid")       -- written by Lid.qml
    local shut = lid and lid:read("l") == "closed"
    if lid then lid:close() end
    dofile(hypr .. "screens.lua").apply(hypr .. "qs-screens.tsv", first, turned, shut)
end
local screensOk, screensError = pcall(qs_screens)
if not screensOk then io.stderr:write("screens: " .. tostring(screensError) .. "\n") end

-- The pointer hides when it rests, also over the dark veil of the awake mode, but never in a game: there it may be
-- the sight, or moved by a controller. A game is said so by itself, by Steam, by Wine or by its menu category.
local gameNames
local function game_names()
    if gameNames then return gameNames end
    gameNames = {}
    local dirs = "/usr/share/applications /usr/local/share/applications /var/lib/flatpak/exports/share/applications "
        .. "\"$HOME/.local/share/applications\" \"$HOME/.local/share/flatpak/exports/share/applications\""
    local list = io.popen("grep -rlE '^Categories=(.*;)?Game(;|$)' " .. dirs .. " 2>/dev/null")
    for path in (list and list:read("*a") or ""):gmatch("[^\n]+") do
        local f = io.open(path)
        local text = "\n" .. (f and f:read("*a") or "")
        if f then f:close() end
        gameNames[(path:match("([^/]+)%.desktop$") or ""):lower()] = true
        gameNames[(text:match("\nStartupWMClass=([^\n]+)") or ""):lower()] = true
    end
    if list then list:close() end
    gameNames[""] = nil
    return gameNames
end
local function is_game(w)
    if not w then return false end
    local class = tostring(w.class or ""):lower()
    if w.content_type == "game" or class:find("^steam_app") or class:find("%.exe$") or class == "gamescope" then return true end
    if game_names()[class] then return true end
    local f = io.open("/proc/" .. tostring(w.pid or 0) .. "/environ")
    local env = f and f:read("*a") or ""
    if f then f:close() end
    return ("\0" .. env):find("\0SteamAppId=[1-9]") ~= nil
end
function qs_pointer_rest(w)
    hl.config({ cursor = { inactive_timeout = is_game(w or hl.get_active_window()) and 0 or 10 } })
end
hl.on("window.active", function(w) qs_pointer_rest(w) end)
hl.on("config.reloaded", function() qs_pointer_rest() end)

-- A screen plugged in shows a desktop that is already open rather than a new empty one: the one it had the last time,
-- whatever its socket, else the first that no screen shows. With none left to show, the new one stays.
local lastScreen = {}      -- desktop -> the screen it was last looked at on
local function noted(ws)
    if ws and ws.id and not ws.special and ws.monitor then lastScreen[ws.id] = ws.monitor.description end
end
function qs_fill_screen(name)
    local screen
    for _, m in ipairs(hl.get_monitors()) do if m.name == name then screen = m end end
    local shown = screen and screen.active_workspace
    if not shown or screen.is_mirror or shown.windows > 0 then return end
    local best
    for _, ws in ipairs(hl.get_workspaces()) do
        if ws.id and ws.id > 0 and not ws.special and not ws.visible and ws.windows > 0 then
            local mine, his = lastScreen[ws.id] == screen.description, best and lastScreen[best.id] == screen.description
            if not best or (mine and not his) or (mine == his and ws.id < best.id) then best = ws end
        end
    end
    if not best then return end
    local before, id = hl.get_active_monitor(), best.id
    hl.dispatch(hl.dsp.workspace.move({ workspace = tostring(id), monitor = name }))
    hl.dispatch(hl.dsp.focus({ workspace = tostring(id) }))
    if before and before.name ~= name then hl.dispatch(hl.dsp.focus({ monitor = before.name })) end
end
hl.on("workspace.active", noted)
hl.on("monitor.added", function(m)
    if not m or m.name:find("^HEADLESS") or m.name:find("^FALLBACK") then return end
    local name = m.name
    -- Once Hyprland has given it back its own desktops, and Displays.qml its place
    hl.timer(function() qs_fill_screen(name) end, { timeout = 1200, type = "oneshot" })
end)

-- Tablet mode, for any convertible: Quickshell (Tablet.qml) gives the way the PC is held and whether its keyboard is
-- folded away. The built-in screen turns with what touches it. A script of the custom folder may bring its own.
local function built_in_inputs()      -- the keyboard and the touchpad of the PC itself, never those plugged into it
    local f, names, bus, seen = io.open("/proc/bus/input/devices"), {}, nil, {}
    for line in f and f:lines() or function() end do
        bus = line:match("^I: Bus=(%x+)") or bus
        local name = line:match('^N: Name="(.*)"$')
        if name and (bus == "0011" or bus == "0018") then       -- inside the PC: i8042, I2C
            local low = name:lower()
            if low:find("keyboard") or low:find("touchpad") or low:find("mouse") or low:find("trackpoint") then
                low = low:gsub(" ", "-")                        -- as Hyprland names them
                if not seen[low] then names[#names + 1] = low end
                seen[low] = true
            end
        end
    end
    if f then f:close() end
    return names
end
local function any_tablet(st)
    local output = dofile(hypr .. "screens.lua").built_in()
    if not output then return end
    local t = st.transform or 0
    qs_screens(t)
    hl.config({ input = { touchdevice = { output = output, transform = t }, tablet = { output = output, transform = t } } })
    for _, name in ipairs(built_in_inputs()) do
        local device = { name = name, enabled = not st.inputs_off }
        if name:find("touchpad", 1, true) then device.sensitivity = ui.touchpad_speed end
        hl.device(device)
    end
end
qs_tablet = any_tablet

-- Le mode tablette (ASUS ZenBook Flip : écran interne, tactile, rotation, capot) est dans
-- ~/.config/hypr/custom/zenbook_flip_ux363ea.lua.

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
-- Asked by NVIDIA's driver, when its card is the only one
do
    local driver, other = false, false
    for i = 0, 9 do
        local f = io.open("/sys/class/drm/card" .. i .. "/device/uevent", "r")
        local text = f and f:read("*a") or ""
        if f then f:close() end
        if text:match("DRIVER=nvidia\n") then driver = true elseif text:match("DRIVER=") then other = true end
    end
    if driver and not other then
        hl.env("LIBVA_DRIVER_NAME", "nvidia")
        hl.env("__GLX_VENDOR_LIBRARY_NAME", "nvidia")
        hl.env("NVD_BACKEND", "direct")
    end
end

-- ---------------------------------------------------------------------
--  Démarrage
-- ---------------------------------------------------------------------
-- Started from the greeter: no pointer on the black screen before the desktop shows up.
-- Only for the start: the mark tells a later reload of this file to leave the pointer alone.
local startedMark = (os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/hypr-started-" .. (os.getenv("HYPRLAND_INSTANCE_SIGNATURE") or "")
local fromGreeter = os.getenv("QS_FROM_GREETER") == "1"
if fromGreeter then
    local mark = io.open(startedMark, "r")
    if mark then mark:close() else hl.config({ cursor = { invisible = true } }) end
end

hl.on("hyprland.start", function()
    -- Only there to start Hyprland faster (see simple-arch-greeter-session)
    local path = os.getenv("PATH") or ""
    local fast = "/usr/local/lib/simple-arch/fast-start:"
    if path:sub(1, #fast) == fast then hl.env("PATH", path:sub(#fast + 1)) end

    hl.exec_cmd("qs")       -- the desktop goes first
    if fromGreeter then
        local mark = io.open(startedMark, "w")
        if mark then mark:close() end
        hl.exec_cmd("sleep 1.5; hyprctl eval 'hl.config({cursor={invisible=false}})'")
    end
    hl.exec_cmd("dbus-update-activation-environment --systemd --all")
    hl.exec_cmd("pgrep -f '^python3 .*/bt-agent$' >/dev/null || ~/.local/bin/bt-agent")   -- Bluetooth pairing agent
    hl.exec_cmd("~/.local/bin/qs-autostart")   -- XDG autostart entries (~/.config/autostart)
    hl.exec_cmd("~/.local/bin/simple-arch-keyring auto")   -- unlock the keyring with the saved key (if any)
    hl.exec_cmd("~/.local/bin/qs-vpn auto")              -- VPNs that connect automatically
    hl.exec_cmd("~/.local/bin/qs-remote auto")           -- remote desktop, when it is turned on
    hl.exec_cmd("~/.local/bin/qs-battery-limit")         -- applique la limite de charge de la batterie
    hl.exec_cmd("~/.local/bin/qs-kitty-theme")           -- thème kitty aux couleurs du DE
    hl.exec_cmd("~/.local/bin/qs-window-state")          -- mémorise/restaure l'état des fenêtres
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
        -- Screens put out for being idle come back by themselves, also when the interface that put them out has
        -- been loaded again since, or does not answer any more.
        mouse_move_enables_dpms = true,
        key_press_enables_dpms  = true,
    },

    cursor = {
        no_hardware_cursors = false,
        hide_on_touch = true,          -- le curseur se cache quand on touche l'écran
        inactive_timeout = 10,         -- seconds without moving; see qs_pointer_rest for the games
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
    match = { namespace = "^qs-(bar|panel|launcher|notifications|osd|power|polkit|help|osk)$" },
    blur  = not ui.oled,
    ignore_alpha = 0.05,
})
hl.layer_rule({
    name  = "qs-no-anim",
    match = { namespace = "^qs-.*$" },
    no_anim = true,
})

hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })

-- Fenêtres natives Quickshell (Fichiers, Réglages) : flottantes et centrées,
-- gérées par Hyprland comme n'importe quelle fenêtre (déplacement, redimensionnement, pin…)
-- Terminals are see-through, except on the screens in OLED mode: pure black there.
for _, name in ipairs(ui.oled_screens or {}) do
    hl.window_rule({
        name = "qs-black-" .. name,
        match = { class = "^kitty$", workspace = "m[" .. name .. "]" },
        opaque = true,
        no_blur = true,
    })
end
-- Whatever the language of their title
hl.window_rule({ name = "qs-windows", match = { class = "^org\\.quickshell$" }, float = true, center = true })
hl.window_rule({
    name = "qs-files-window",
    match = { class = "^org\\.quickshell$", title = "^(Fichiers|Files)$" },
    float = true,
    center = true,
    size = "1320 860",
})
hl.window_rule({
    name = "qs-settings-window",
    match = { class = "^org\\.quickshell$", title = "^(Réglages|Settings)$" },
    float = true,
    center = true,
    size = "1240 800",
})
-- Écran et applis du téléphone (My Phone) : flottants, à la taille que la fenêtre demande
hl.window_rule({
    name = "my-phone-window",
    match = { class = "^my-phone$" },
    float = true,
    center = true,
})
-- ---------------------------------------------------------------------
--  Raccourcis
--  Chaque raccourci décrit porte « Catégorie|Texte » (et en option « |Touches affichées »).
--  La fenêtre d'aide Quickshell (Super + H) lit ces descriptions via `hyprctl binds -j` :
--  un raccourci ajouté ici avec une description y apparaît automatiquement.
--  La page Réglages → Raccourcis permet de réassigner chaque action : ses choix sont
--  enregistrés dans ~/.config/hypr/qs-keybinds.lua (id → combinaison, "" = désactivé).
-- ---------------------------------------------------------------------

local action_overrides = {}
do
    local ok, loaded = pcall(dofile, os.getenv("HOME") .. "/.config/hypr/qs-keybinds.lua")
    if ok and type(loaded) == "table" then action_overrides = loaded end
end

local actions = {}

-- Several keyboards (layouts): the letters of the shortcuts follow the letter, all other keys keep their place ("code:10"
-- is the first key of the number row). A keyboard with another alphabet has no such letters: they keep their place too.
local other_alphabets = " af am ara bd bg bt by eg et ge gr il in iq ir kg kh kz la lk ma mk mm mn mv my np pk rs ru sy th tj tz ua uz gn "
local function has_latin(layout, variant)
    return not other_alphabets:find(" " .. layout .. " ", 1, true) or (variant or ""):find("latin") ~= nil
end
local kb_layouts, kb_variants = {}, {}
for name in ui.kb_layout:gmatch("[^,]+") do kb_layouts[#kb_layouts + 1] = name end
for name in (ui.kb_variant .. ","):gmatch("([^,]*),") do kb_variants[#kb_variants + 1] = name end
local first_latin, all_latin = has_latin(kb_layouts[1] or "us", kb_variants[1]), true
for i, name in ipairs(kb_layouts) do all_latin = all_latin and has_latin(name, kb_variants[i]) end
hl.config({ input = { resolve_binds_by_sym = #kb_layouts > 1 and all_latin } })

local letter_places = { "QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM" }      -- from 24, 38 and 52
local belgian_places = { ampersand = 10, eacute = 11, quotedbl = 12, apostrophe = 13, parenleft = 14,
                         section = 15, egrave = 16, exclam = 17, ccedilla = 18, agrave = 19 }
local function placed(key)
    local mods, last = key:match("^(.*%+%s*)([^%+%s]+)%s*$")
    if not last then mods, last = "", key end
    if not first_latin and #last == 1 then
        for row, letters in ipairs(letter_places) do
            local at = letters:find(last:upper(), 1, true)
            if at then return mods .. "code:" .. (({ 24, 38, 52 })[row] + at - 1) end
        end
    end
    -- How the shortcuts of the number row used to be written
    if kb_layouts[1] == "be" and belgian_places[last] then return mods .. "code:" .. belgian_places[last] end
    return key
end

local function with_description(desc, opts)
    if not desc then return opts end
    local copy = {}
    if opts then for k, v in pairs(opts) do copy[k] = v end end
    copy.description = desc
    return copy
end

-- Enregistre une action assignable dans Réglages → Raccourcis et pose son bind.
-- Utilisable aussi par les scripts custom (~/.config/hypr/custom/*.lua) :
--   qs_bind({ id = "custom.exemple", key = "SUPER + Y", dispatcher = fn,
--             desc = "CAT_WIN|My action",
--             opts = { non_consuming = true } })
function qs_bind(a)
    if type(a) ~= "table" or not a.id or not a.dispatcher then return end
    local default_key = a.key or ""
    local key = default_key
    if action_overrides[a.id] ~= nil then key = tostring(action_overrides[a.id]) end
    local desc = a.desc
    local cat, lab = a.category, a.label
    if desc and desc ~= "" then
        local c, rest = desc:match("^([^|]*)|(.*)$")
        if c then
            if not cat or cat == "" then cat = c end
            if not lab or lab == "" then
                local t = rest:match("^([^|]*)")
                lab = (t ~= nil and t ~= "") and t or desc
            end
        elseif not lab or lab == "" then
            lab = desc
        end
    end
    table.insert(actions, {
        id = a.id,
        key = key,
        default = default_key,
        desc = desc or "",
        category = cat or "MISC",
        label = lab or a.id,
    })
    if key ~= "" then
        key = placed(key)
        local opts = with_description(desc, a.opts)
        if opts then
            hl.bind(key, a.dispatcher, opts)
        else
            hl.bind(key, a.dispatcher)
        end
    end
end

local function bind(id, key, dispatcher, desc, opts, label, category)
    qs_bind({ id = id, key = key, dispatcher = dispatcher, desc = desc, opts = opts,
              label = label, category = category })
end

-- Applications
bind("app.terminal", mod .. " + RETURN", hl.dsp.exec_cmd(term), "CAT_APPS|BIND_TERMINAL")
bind("app.browser",  mod .. " + B",      hl.dsp.exec_cmd(browser), "CAT_APPS|BIND_BROWSER")
bind("app.files",    mod .. " + E",      qs("files toggle"), "CAT_APPS|BIND_FILES")
bind("app.calculator", mod .. " + C",    qs("calculator toggle"), "CAT_APPS|CALCULATOR")
hl.bind("XF86Calculator", qs("calculator toggle"))      -- the key of some keyboards

-- Interface Quickshell
bind("ui.launcher",         mod .. " + D",             qs("launcher toggle"), "CAT_UI|BIND_UI_LAUNCHER")
hl.bind(mod .. " + CTRL + RETURN", qs("launcher toggle"))   -- alias fixe du lanceur
bind("ui.clipboard",        mod .. " + V",             qs("launcher clipboard"), "CAT_UI|BIND_UI_CLIPBOARD")
bind("ui.help",             mod .. " + H",             qs("help toggle"), "CAT_UI|BIND_UI_HELP")
bind("ui.wifi",             mod .. " + N",             qs("panel toggle wifi"), "CAT_UI|BIND_UI_WIFI")
bind("ui.control",          mod .. " + I",             qs("control toggle"), "CAT_UI|BIND_UI_CONTROL_CENTER")
bind("ui.settings",         mod .. " + SHIFT + I",     qs("panel toggle settings"), "CAT_UI|BIND_UI_QUICK_SETTINGS")
bind("ui.wallpaper.random", mod .. " + SHIFT + W",     qs("wallpaper random"), "CAT_UI|BIND_UI_RANDOM_WALLPAPER")
bind("ui.wallpaper.picker", mod .. " + W",             qs("wallpaper toggle"), "CAT_UI|WALLPAPER")
bind("ui.wallpaper.prev",   mod .. " + ALT + left",   qs("wallpaper prev"), "CAT_UI|PREV")
bind("ui.wallpaper.next",   mod .. " + ALT + right",  qs("wallpaper next"), "CAT_UI|NEXT")
bind("ui.system",           mod .. " + S",             qs("panel toggle system"), "CAT_UI|SYSTEM")
bind("ui.lock",             mod .. " + L",             qs("lock lock"), "CAT_UI|BIND_UI_LOCK")
bind("ui.power",            mod .. " + CTRL + Q",      qs("power toggle"), "CAT_UI|BIND_UI_POWER")
-- The power button of the PC: the same menu, instead of switching off at once
hl.bind("XF86PowerOff", hl.dsp.exec_cmd("~/.local/bin/qs-power-button press"))
hl.on("hyprland.start",  function() hl.exec_cmd("~/.local/bin/qs-power-button hold") end)
hl.on("config.reloaded", function() hl.exec_cmd("~/.local/bin/qs-power-button hold") end)
bind("ui.tasks",            "CTRL + SHIFT + Escape",   qs("tasks toggle"), "CAT_UI|TASK_MANAGER")
bind("ui.restart",          mod .. " + SHIFT + B",     hl.dsp.exec_cmd(os.getenv("HOME") .. "/.local/bin/qs-restart"),
     "CAT_UI|BIND_UI_RESTART")
-- Actions pratiques sans touche par défaut (à assigner dans Réglages → Raccourcis)
bind("ui.bluetooth", "", qs("panel toggle bluetooth"), nil, nil, "BT_MENU", "CAT_UI")
bind("ui.audio",     "", qs("panel toggle audio"),     nil, nil, "SOUND_MENU", "CAT_UI")
bind("ui.media",     "", qs("panel toggle media"),     nil, nil, "MEDIA_PANEL", "CAT_UI")
bind("ui.control.notifications", "", qs("control open notifications"), nil, nil,
     "CONTROL_CENTER_NOTIFS", "CAT_UI")

-- Captures d'écran (presse-papiers + ~/Images)
bind("capture.area",       mod .. " + SHIFT + S", hl.dsp.exec_cmd("grimblast --notify copysave area"),
     "CAT_CAPTURE|BIND_CAPTURE_AREA", nil, "BIND_CAPTURE_AREA")
bind("capture.area.print", "PRINT",               hl.dsp.exec_cmd("grimblast --notify copysave area"),
     "CAT_CAPTURE|BIND_CAPTURE_AREA", nil, "CAPTURE_AREA_PRINT")
bind("capture.output",     mod .. " + PRINT",     hl.dsp.exec_cmd("grimblast --notify copysave output"),
     "CAT_CAPTURE|BIND_CAPTURE_FULL")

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
        hl.exec_cmd([[notify-send -a "$(qs ipc call i18n text MUSIC)" -i audio-x-generic "$(qs ipc call i18n text PLAYING_IN_BACKGROUND)" "$(qs ipc call i18n text PLAYER_SHOW_AGAIN_HINT)"]])
    else
        hl.dispatch(hl.dsp.window.close())
    end
end
bind("win.close", mod .. " + Q", qs_close_or_background,
     "CAT_WIN|BIND_WIN_CLOSE")

-- Minimize the active window to the hidden "minimized" workspace: it appears as a
-- chip in the left bar island, clicking it restores it.
function qs_minimize()
    local w = hl.get_active_window()
    if not w then return end
    hl.dispatch(hl.dsp.window.move({ workspace = "special:minimized", follow = false }))
end
bind("win.minimize", mod .. " + X", qs_minimize, "CAT_WIN|WIN_MINIMIZE")
-- Super + M: shows / hides the players put in the background, or else opens the default one (Settings > Applications)
function qs_music()
    local hidden = hl.get_workspace("special:musique")
    if hidden and hidden.windows > 0 then hl.dispatch(hl.dsp.workspace.toggle_special("musique"))
    else hl.exec_cmd("~/.local/bin/qs-defaults play") end
end
bind("win.music",    mod .. " + M", qs_music, "CAT_WIN|BIND_WIN_MUSIC")
bind("win.kill",       mod .. " + SHIFT + Q", hl.dsp.window.kill(),                      "CAT_WIN|BIND_WIN_KILL")
bind("win.fullscreen", mod .. " + F",         hl.dsp.window.fullscreen(),                "CAT_WIN|BIND_WIN_FULLSCREEN")
bind("win.float",      mod .. " + T",         hl.dsp.window.float({ action = "toggle" }), "CAT_WIN|BIND_WIN_FLOAT")
bind("win.split.toggle", mod .. " + J",       hl.dsp.layout("togglesplit"),              "CAT_WIN|BIND_WIN_SPLIT_DIR")
bind("win.split.swap",   mod .. " + K",       hl.dsp.layout("swapsplit"),                "CAT_WIN|BIND_WIN_SPLIT_SWAP")
bind("win.group",        mod .. " + G",       hl.dsp.group.toggle(),                     "CAT_WIN|BIND_WIN_GROUP")

bind("win.pin", mod .. " + P", hl.dsp.window.pin(), "CAT_WIN|BIND_WIN_PIN")

local dirArrow = { left = "←", right = "→", up = "↑", down = "↓" }
for i, dir in ipairs({ "left", "right", "up", "down" }) do
    bind("win.focus." .. dir, mod .. " + " .. dir, hl.dsp.focus({ direction = dir }),
         i == 1 and "CAT_WIN|BIND_WIN_FOCUS|BIND_WIN_FOCUS_KEYS" or nil,
         nil, "WIN_SWITCH", "CAT_WIN")
end

-- Full screen hides the other windows of its desktop, and the client of a game is often there. This shortcut
-- puts it on a desktop of its own and shows what was behind; pressed again, it goes back to it.
local aside
function qs_fullscreen_aside()
    local ws = hl.get_active_workspace()
    local w = ws and ws.fullscreen_window
    if w then
        aside = w.address
        if #ws:get_windows() > 1 then
            hl.dispatch(hl.dsp.window.move({ workspace = "emptym", window = "address:" .. aside, follow = false }))
        else
            hl.dispatch(hl.dsp.focus({ workspace = "previous" }))
        end
        return
    end
    local back = aside and hl.get_window("address:" .. aside)
    if not back then
        for _, o in ipairs(hl.get_windows()) do
            if (o.fullscreen or 0) > 0 then back = o end
        end
    end
    if back then hl.dispatch(hl.dsp.focus({ window = "address:" .. back.address })) end
end
-- dont_inhibit: also when the game keeps the keyboard for itself
bind("win.aside", mod .. " + SHIFT + F", qs_fullscreen_aside, "CAT_WIN|BIND_WIN_ASIDE", { dont_inhibit = true })

-- Moves the window: among its neighbours, then to the screen on that side. A floating or full screen one goes
-- there at once.
function qs_move_window(dir, w)
    w = w or hl.get_active_window()
    if not w then return end
    local at = "address:" .. w.address
    if not w.floating and (w.fullscreen or 0) == 0 then
        hl.dispatch(hl.dsp.window.move({ direction = dir, window = at }))
        return
    end
    local here, best, gap = w.monitor, nil, nil
    if not here then return end
    local function size(m)
        local a, b = m.width / m.scale, m.height / m.scale
        if m.transform % 2 == 1 then a, b = b, a end
        return a, b
    end
    local hw, hh = size(here)
    for _, m in ipairs(hl.get_monitors()) do
        local mw, mh = size(m)
        local dx, dy = m.x + mw / 2 - here.x - hw / 2, m.y + mh / 2 - here.y - hh / 2
        local past = ({ left = m.x + mw <= here.x + 1, right = m.x >= here.x + hw - 1,
                        up = m.y + mh <= here.y + 1, down = m.y >= here.y + hh - 1 })[dir]
        if m.name ~= here.name and past and (not gap or dx * dx + dy * dy < gap) then
            best, gap = m, dx * dx + dy * dy
        end
    end
    if best then hl.dispatch(hl.dsp.window.move({ monitor = best.name, window = at })) end
end
for i, dir in ipairs({ "left", "right", "up", "down" }) do
    bind("win.move." .. dir, mod .. " + CTRL + " .. dir, function() qs_move_window(dir) end,
         i == 1 and "CAT_WIN|BIND_WIN_MOVE|BIND_WIN_MOVE_KEYS" or nil,
         { dont_inhibit = true }, "BIND_WIN_MOVE", "CAT_WIN")
end

local step = 100
local resizes = { right = { step, 0 }, left = { -step, 0 }, down = { 0, step }, up = { 0, -step } }
local first = true
for _, dir in ipairs({ "left", "right", "up", "down" }) do
    local v = resizes[dir]
    bind("win.resize." .. dir, mod .. " + SHIFT + " .. dir,
         hl.dsp.window.resize({ x = v[1], y = v[2], relative = true }),
         first and "CAT_WIN|BIND_WIN_RESIZE|BIND_WIN_RESIZE_KEYS" or nil,
         { repeating = true }, "RESIZE", "CAT_WIN")
    first = false
end

hl.bind(mod .. " + mouse:272", hl.dsp.window.drag(),   d("CAT_WIN|BIND_WIN_MOVE_MOUSE", { mouse = true }))
hl.bind(mod .. " + mouse:273", hl.dsp.window.resize(), d("CAT_WIN|BIND_WIN_RESIZE_MOUSE", { mouse = true }))

-- Workspaces: the number row, whatever its keys type
for i = 1, 10 do
    local key = "code:" .. (9 + i)
    bind("ws.focus." .. i, mod .. " + " .. key, hl.dsp.focus({ workspace = tostring(i) }),
         i == 1 and "CAT_WS|BIND_WS_GO_TO|BIND_WS_GO_TO_KEYS" or nil,
         nil, "BIND_WS_GO_TO", "CAT_WS")
    bind("ws.move." .. i, mod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = tostring(i) }),
         i == 1 and "CAT_WS|BIND_WS_SEND_TO|BIND_WS_SEND_TO_KEYS" or nil,
         nil, "BIND_WS_SEND_TO", "CAT_WS")
end

bind("ws.next", mod .. " + Tab",         hl.dsp.focus({ workspace = "m+1" }),   "CAT_WS|BIND_WS_NEXT")
bind("ws.prev", mod .. " + SHIFT + Tab", hl.dsp.focus({ workspace = "m-1" }),   "CAT_WS|BIND_WS_PREV")
bind("ws.wheel.down", mod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }),
     "CAT_WS|BIND_WS_WHEEL|BIND_WS_WHEEL_KEYS", nil, "WS_NEXT_WHEEL", "CAT_WS")
bind("ws.wheel.up",   mod .. " + mouse_up",   hl.dsp.focus({ workspace = "e-1" }),
     nil, nil, "WS_PREV_WHEEL", "CAT_WS")
bind("ws.empty", mod .. " + Home", hl.dsp.focus({ workspace = "empty" }), "CAT_WS|BIND_WS_FIRST_EMPTY")

-- Touches multimédia (actives aussi écran verrouillé)
local rep = { locked = true, repeating = true }
local lck = { locked = true }
bind("ui.keyboard", mod .. " + CTRL + K", qs("keyboard next"), "CAT_UI|KBD_SWITCH", lck)
-- The lid of a laptop (Lid.qml), whatever its maker calls it: the kernel tells which device has one
local function lids(path)
    local names, name, f = {}, nil, io.open(path or "/proc/bus/input/devices")
    if f then
        for line in f:lines() do
            name = line:match('^N: Name="(.*)"$') or name
            local low = line:match("^B: SW=.-(%x+)%s*$")        -- the first bit is the lid
            if low and tonumber(low:sub(-1), 16) % 2 == 1 then names[#names + 1] = name end
        end
        f:close()
    end
    return names
end
for _, name in ipairs(lids()) do
    hl.bind("switch:on:" .. name,  hl.dsp.exec_cmd("qs ipc call lid set true"),  lck)
    hl.bind("switch:off:" .. name, hl.dsp.exec_cmd("qs ipc call lid set false"), lck)
end

bind("media.volume.up",   "XF86AudioRaiseVolume",  hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"),
     "CAT_MEDIA|BIND_MEDIA_VOLUME|BIND_MEDIA_VOLUME_KEYS", rep, "VOL_UP", "CAT_MEDIA")
bind("media.volume.down", "XF86AudioLowerVolume",  hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),
     nil, rep, "VOL_DOWN", "CAT_MEDIA")
bind("media.mute",        "XF86AudioMute",         hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),
     "CAT_MEDIA|BIND_MEDIA_MUTE", lck)
bind("media.micmute",     "XF86AudioMicMute",      hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),
     "CAT_MEDIA|BIND_MEDIA_MUTE_MIC", lck)
bind("media.brightness.up",   "XF86MonBrightnessUp",   hl.dsp.exec_cmd("brightnessctl -q s +10%"),
     "CAT_MEDIA|BIND_MEDIA_BRIGHTNESS|BIND_MEDIA_BRIGHTNESS_KEYS", rep, "BRIGHTNESS_UP", "CAT_MEDIA")
bind("media.brightness.down", "XF86MonBrightnessDown", hl.dsp.exec_cmd("brightnessctl -q s 10%-"),
     nil, rep, "BRIGHTNESS_DOWN", "CAT_MEDIA")
bind("media.play",  "XF86AudioPlay",  hl.dsp.exec_cmd("playerctl play-pause"), "CAT_MEDIA|BIND_MEDIA_PLAY_PAUSE", lck)
bind("media.pause", "XF86AudioPause", hl.dsp.exec_cmd("playerctl pause"),      nil, lck, "PAUSE", "CAT_MEDIA")
bind("media.next",  "XF86AudioNext",  hl.dsp.exec_cmd("playerctl next"),       "CAT_MEDIA|BIND_MEDIA_NEXT", lck)
bind("media.prev",  "XF86AudioPrev",  hl.dsp.exec_cmd("playerctl previous"),   "CAT_MEDIA|BIND_MEDIA_PREV", lck)

-- Système
bind("sys.reload", mod .. " + SHIFT + R", hl.dsp.reload_config(), "CAT_SYSTEM|BIND_SYS_RELOAD")

-- ---------------------------------------------------------------------
--  Sous-carte de capture pour Réglages → Raccourcis (les binds globaux sont
--  suspendus pendant qu'on enregistre une nouvelle combinaison).
-- ---------------------------------------------------------------------
hl.define_submap("qs-capture", function()
    -- Échap annule la capture (et réveille la page Raccourcis)
    hl.bind("Escape", function()
        hl.dispatch(hl.dsp.submap("reset"))
        hl.exec_cmd("qs ipc call shortcuts cancel")
    end)
end)

-- ---------------------------------------------------------------------
--  Scripts custom : ~/.config/hypr/custom/*.lua — un fichier = une feature.
--  Chaque script est chargé avec pcall pour qu'une erreur n'empêche pas le reste.
-- ---------------------------------------------------------------------
do
    local dir = os.getenv("HOME") .. "/.config/hypr/custom"
    local p = io.popen("find '" .. dir .. "' -maxdepth 1 -type f -name '*.lua' 2>/dev/null | sort")
    if p then
        for file in p:lines() do
            local ok, err = pcall(dofile, file)
            if not ok then
                io.stderr:write("custom script " .. tostring(file) .. " failed: " .. tostring(err) .. "\n")
            end
        end
        p:close()
    end
end
-- Kept through a reload (a custom script that has its own sees to it itself)
if qs_tablet == any_tablet then
    local ok, st = pcall(dofile, hypr .. "qs-tablet-state.lua")
    if ok and type(st) == "table" then qs_tablet(st) end
end

-- Exporte les actions (id, libellé, description, touche, défaut, catégorie) pour la page
-- Réglages → Raccourcis.
do
    local f = io.open(os.getenv("HOME") .. "/.config/hypr/qs-actions.tsv", "w")
    if f then
        local function clean(s) return (tostring(s or ""):gsub("[\t\r\n]", " ")) end
        for _, a in ipairs(actions) do
            f:write(table.concat({
                clean(a.id), clean(a.label), clean(a.desc), clean(a.key), clean(a.default), clean(a.category)
            }, "\t") .. "\n")
        end
        f:close()
    end
end
