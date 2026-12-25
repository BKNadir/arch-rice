-- The screens, for the desktop and the login screen: what was arranged in Settings > Screen when these screens
-- are known, else the screen's own resolution and a scale that suits its size.
--
-- The arrangement is plain text, one screen per line, tab separated (the login screen must not run the user's code):
--   output  use  mode  scale  transform  x  y  width  height  vrr  main
-- use: on, off, or the output it copies. Width and height are what the screen takes on the desktop.
local M = {}

-- Every kind of socket the kernel names. A screen behind an adapter takes the name of the socket it ends in; a hub
-- adds DP ones as it is plugged again, and "DVI-I" is also what a USB graphics adapter gives.
local OUTPUTS = {}
for _, kind in ipairs({ "eDP", "DP", "HDMI-A", "HDMI-B", "DVI-D", "DVI-I", "DVI-A", "VGA", "DSI", "LVDS", "USB", "DPI", "SPI",
                        "TV", "Composite", "SVIDEO", "Component", "DIN", "Virtual", "Unknown" }) do
    for n = 1, kind == "DP" and 32 or 8 do OUTPUTS[#OUTPUTS + 1] = kind .. "-" .. n end
end

local function built_in(output) return output:find("^eDP") or output:find("^DSI") or output:find("^LVDS") end

local function read(output, name, mode)
    for card = 0, 7 do
        local file = io.open("/sys/class/drm/card" .. card .. "-" .. output .. "/" .. name, "rb")
        if file then
            local data = file:read(mode)
            file:close()
            return data
        end
    end
end

local function plugged(output) return read(output, "status", "l") == "connected" end

-- The screen of a laptop or a tablet, if there is one
function M.built_in()
    for _, output in ipairs(OUTPUTS) do if built_in(output) and plugged(output) then return output end end
end

-- The screen's own resolution and its width in millimetres, from the first timing of its EDID.
local function own(output)
    local edid = read(output, "edid", "a")
    if not edid or #edid < 128 then return end
    local function byte(n) return edid:byte(n + 1) end
    local w, h = byte(56) + (byte(58) >> 4 << 8), byte(59) + (byte(61) >> 4 << 8)
    if w > 0 and h > 0 then return w, h, byte(66) + (byte(68) >> 4 << 8) end
end

-- The closest scale that leaves whole pixels, as Hyprland asks for (it counts in 120ths).
function M.whole(w, h, scale)
    local near = math.floor(scale * 120 + 0.5)
    for off = 0, 6 do
        for _, k in ipairs({ near - off, near + off }) do
            if w * 120 % k == 0 and h * 120 % k == 0 then return k / 120 end
        end
    end
end

-- Text as large as on an ordinary screen: about 108 dots per inch on a desk, 150 on a laptop, looked at closer.
-- A television is looked at from afar: as much room as on a Full HD one. Kept the same in Displays.qml.
function M.fitting(w, h, mm, near)
    local want
    if mm < 100 then want = near and h / 1080 or h / 1440
    elseif mm > 1000 then want = w / 1920
    else want = w / (mm / 25.4) / (near and 150 or 108) end
    local best, gap = 1, math.abs(want - 1)
    for _, choice in ipairs({ 1.25, 1.5, 1.75, 2, 2.5, 3 }) do
        local scale = M.whole(w, h, choice)
        if scale and math.abs(want - scale) < gap then best, gap = scale, math.abs(want - scale) end
    end
    return best
end

local function load(path)
    local screens, file = {}, io.open(path)
    if not file then return screens end
    for line in file:lines() do
        local v = {}
        for value in (line .. "\t"):gmatch("([^\t]*)\t") do v[#v + 1] = value end
        if v[1] and v[1]:find("^[%w-]+$") and #v >= 11 then
            screens[v[1]] = {
                use = v[2], mode = v[3]:match("^%d+x%d+@?[%d.]*$"), scale = tonumber(v[4]), transform = tonumber(v[5]) or 0,
                x = tonumber(v[6]), y = tonumber(v[7]), w = tonumber(v[8]), h = tonumber(v[9]), vrr = v[10] == "1", main = v[11] == "1",
            }
        end
    end
    file:close()
    return screens
end

-- Sets every screen plugged in. `first` is what the built-in one takes when nothing is known (mode and scale may be
-- missing), `turned` its rotation when the tablet mode sees to it. `shut`: the lid is closed.
function M.apply(path, first, turned, shut)
    local saved, all = load(path), {}
    for _, output in ipairs(OUTPUTS) do
        if plugged(output) then
            local s = saved[output] or (built_in(output) and { use = "on", mode = first.mode, scale = first.scale, x = 0, y = 0 }) or { use = "on" }
            s.output, s.transform = output, s.transform or 0
            if not s.scale then
                local w, h, mm = own(output)
                if s.mode then w, h = s.mode:match("(%d+)x(%d+)") end
                if w then s.scale = M.fitting(tonumber(w), tonumber(h), mm or 0, built_in(output))
                -- A cheap adapter tells nothing of its screen: small modes only, that "auto" would double.
                elseif not built_in(output) then s.scale = 1 end
            end
            all[#all + 1] = s
        end
    end
    -- Lid closed: the built-in screen is off, and what depended on it stands alone.
    local inside, outside
    for _, s in ipairs(all) do
        if built_in(s.output) then inside = inside or s elseif s.use ~= "off" and not outside then outside = s end
    end
    if shut and inside and outside then
        for _, s in ipairs(all) do if s.use == inside.output then s.use = "on" end end
        if inside.main then inside.main, outside.main = false, true end
        inside.use = "off"
    end
    -- A screen is only left off, or made a copy, while another one is there.
    local lit = {}
    for _, s in ipairs(all) do if s.use == "on" then lit[s.output] = true end end
    -- The built-in screen turned on its side takes another room: what is after it moves along.
    local from, dx, dy
    for _, s in ipairs(all) do
        if turned and built_in(s.output) then
            if s.w and (turned - s.transform) % 2 == 1 then from, dx, dy = s, s.h - s.w, s.w - s.h end
            s.transform = turned
        end
    end
    for _, s in ipairs(all) do
        local x, y = s.x, s.y
        if from and s ~= from and x and y then
            if x >= from.x + from.w then x = x + dx elseif y >= from.y + from.h then y = y + dy end
        end
        if s.use ~= "off" or not next(lit) then
            hl.monitor({
                -- Said in full: a screen that was off, or a copy, stays so otherwise.
                output = s.output, disabled = false, mode = s.mode or "preferred", scale = s.scale or "auto", transform = s.transform,
                position = x and y and string.format("%dx%d", x, y) or "auto",
                mirror = lit[s.use] and s.use or "", vrr = s.vrr and 1 or 0,
            })
        end
        if s.main and s.use == "on" then
            hl.config({ cursor = { default_monitor = s.output } })
            hl.workspace_rule({ workspace = "1", monitor = s.output, default = true })
        end
    end
    -- Last, once the others are on.
    for _, s in ipairs(all) do
        if s.use == "off" and next(lit) then hl.monitor({ output = s.output, disabled = true }) end
    end
end

return M
