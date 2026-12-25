-- =====================================================================
--  Hyprland minimal for the simple-arch greeter (login screen).
--  Started by greetd on the login VT; Quickshell draws the whole greeter
--  as a fullscreen wlr-layer-shell surface (see shell.qml), so there is no
--  window, no decoration and no frame around it. Hyprland handles the
--  display scale natively (wl_output scale), like in the DE.
--  Validate with:  Hyprland --verify-config -c <this file>
-- =====================================================================

local state = "/var/lib/simple-arch-greeter"

local function read_theme(key, default)
    local f = io.open(state .. "/theme.json", "r")
    if not f then return default end
    local data = f:read("*a") or ""
    f:close()
    local v = data:match('"' .. key .. '"%s*:%s*"([^"]*)"')
    if v == nil then return default end
    return v
end

local function read_num(path, default)
    local f = io.open(path, "r")
    if not f then return default end
    local v = tonumber((f:read("*l") or ""):match("^%s*([%d%.]+)"))
    f:close()
    if v and v >= 0.5 and v <= 4 then return v end
    return default
end

local function read_theme_num(key, default)
    local f = io.open(state .. "/theme.json", "r")
    if not f then return default end
    local data = f:read("*a") or ""
    f:close()
    local v = tonumber(data:match('"' .. key .. '"%s*:%s*([%d%.]+)'))
    if v == nil then return default end
    return v
end

local csize = read_num(state .. "/cursor-size", read_theme_num("cursorSize", 24))
local ctheme = read_theme("cursorTheme", "Bibata-Modern-Ice")
-- Keyboard: the one chosen in the DE, else the one chosen when the system was installed
local function system_keyboard(what)
    local f = io.open("/etc/vconsole.conf")
    local text = f and f:read("*a") or ""
    if f then f:close() end
    return ("\n" .. text):match("\nXKB" .. what .. "=[\"']?([%w_,-]*)") or ""
end
local kblayout = read_theme("kbLayout", system_keyboard("LAYOUT"))
local kbvariant = read_theme("kbVariant", system_keyboard("VARIANT"))
-- Only the first one: nothing here goes to the next
kblayout, kbvariant = kblayout:match("^[^,]*"), kbvariant:match("^[^,]*")
if kblayout == "" then kblayout = "us" end

-- Display: the screens as arranged in the DE (synced by simple-arch-greeter-sync), else fitted to each screen
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "auto" })
pcall(function() dofile("/usr/share/simple-arch-greeter/screens.lua").apply(state .. "/screens.tsv", { scale = read_num(state .. "/display-scale", nil) }) end)

hl.env("XCURSOR_THEME", ctheme)
hl.env("XCURSOR_SIZE", tostring(math.floor(csize)))
hl.env("HYPRCURSOR_THEME", ctheme)
hl.env("HYPRCURSOR_SIZE", tostring(math.floor(csize)))

hl.config({
    general = {
        gaps_in = 0,
        gaps_out = 0,
        border_size = 0,
    },
    decoration = {
        rounding = 0,
        shadow = { enabled = false },
        blur = { enabled = false },
    },
    animations = { enabled = false },
    xwayland = { enabled = false },         -- nothing here needs it
    cursor = { invisible = true },          -- shown by the greeter once it is drawn
    misc = {
        disable_hyprland_logo    = true,
        disable_splash_rendering = true,
        force_default_wallpaper  = 0,
        background_color = "rgb(000000)",
        disable_autoreload = true,
        -- Suppress the "launched without start-hyprland" warning: this minimal
        -- session is started directly by simple-arch-greeter (no watchdog needed).
        disable_watchdog_warning = true,
    },
    input = {
        kb_layout  = kblayout,
        kb_variant = kbvariant,
        follow_mouse = 0,
    },
})

-- Quickshell draws the greeter as a fullscreen overlay layer surface
hl.on("hyprland.start", function()
    -- Quickshell quits once the session is handed to greetd; nothing is left to show then.
    -- Hyprland lingers when asked to leave, on a black screen: it has nothing to save, so it is not asked.
    hl.exec_cmd([[qs -p /usr/share/simple-arch-greeter/shell.qml && touch "$HOME/signed-in"
        kill -9 "$(cat "$HOME/hyprland.pid")"]])
    hl.exec_cmd("sleep 8; hyprctl eval 'hl.config({cursor={invisible=false}})'")   -- in any case
end)
