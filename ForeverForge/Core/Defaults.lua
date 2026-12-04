--[[---------------------------------------------------------------------------
    ForeverForge - Core/Defaults.lua

    One place for the suite's shared setting values, and builders that turn
    them into settings-schema entries - so every module's scale slider, font
    picker, colour swatch and bar picker looks and behaves the same, with
    the same ranges and defaults.

      F.Defaults   shared values (ranges are { min, max, step, default, unit })
      F.Options    schema-entry builders: F.Options.Scale("window.scale",
                   { name = "Window scale", desc = "..." }) returns the option
                   table. Anything in the second argument is merged on top
                   (name, desc, keywords, requires, enabledIf, indent, get,
                   set, width, and overrides like default/min/max).

    Keys never change: a builder only fills in type, range and default.

    The fine cosmetic builders (Font, Bar, Color, Outline, Justify, Anchor,
    BorderSize, and a TextStyle's rows other than its size) mark their row
    advanced = true: the settings window's SIMPLE view leaves it out, and
    the row keeps its saved value. Pass easy = true to keep one showing.
    Modules load after core, so they can call these at file scope (LFG runs
    without core too and keeps literal fallbacks).

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge

local D = {}
F.Defaults = D

-------------------------------------------------------------------- Values

D.scale = {
    -- Main windows and on-screen panels (13 of the suite's 19 sliders used
    -- this already).
    window   = { min = 50, max = 150, step = 5, default = 100, unit = "%" },
    -- The settings window (its base size is already 60% x 70% of the
    -- screen; 150% would put its edges off screen).
    settings = { min = 50, max = 130, step = 5, default = 100, unit = "%" },
    -- What's inside a settings-like pane.
    content  = { min = 50, max = 120, step = 5, default = 80, unit = "%" },
    clamp    = { 0.5, 1.5 },     -- a window's own scale, as a fraction
    product  = { 0.3, 2.0 },     -- a master scale times a window's own
}

D.font = "Friz Quadrata TT"
-- Names other modules saved for the same files (resolved by M:Fetch).
D.fontAliases = {
    ["Standard (Friz)"] = "Friz Quadrata TT",
    ["Friz Quadrata"] = "Friz Quadrata TT",
    ["Arial"] = "Arial Narrow",
}
D.fontSize = { min = 6, max = 32, step = 1, default = 12, unit = "pt" }
D.fontOutline = {
    values = { { "NONE", "None" }, { "OUTLINE", "Outline" }, { "THICKOUTLINE", "Thick" } },
    default = "OUTLINE",
}
D.statusbar = "ForeverForge Smooth"
D.opacity = { min = 0, max = 100, step = 5, default = 50, unit = "%" }
D.fade = { min = 10, max = 90, step = 5, unit = "%" }          -- each caller gives its default
D.borderSize = { min = 1, max = 6, step = 1, default = 3, unit = "px" }
D.slotSize = 44
D.hudList = {
    width     = { min = 50, max = 400, step = 5, default = 170, unit = "px" },
    rowHeight = { min = 10, max = 40, step = 1, default = 18, unit = "px" },
    spacing   = { min = 0, max = 10, step = 1, default = 2, unit = "px" },
}
D.color = {
    text = { 1, 1, 1, 1 },
    backdrop = { 0, 0.09, 0.106, 0.9 },
}
D.swatch = { row = 20, list = 16 }

-- Anchor points, labelled, in reading order (F.Options.Anchor).
D.points = {
    { "TOPLEFT", "Top left" }, { "TOP", "Top" }, { "TOPRIGHT", "Top right" },
    { "LEFT", "Left" }, { "CENTER", "Center" }, { "RIGHT", "Right" },
    { "BOTTOMLEFT", "Bottom left" }, { "BOTTOM", "Bottom" }, { "BOTTOMRIGHT", "Bottom right" },
}
-- Which way something grows (F.Options.Grow): across, up or down, or from
-- a corner that stays put. `auto` is the optional "its screen corner" pick.
D.grow = {
    x = { { "RIGHT", "Left to right" }, { "LEFT", "Right to left" } },
    y = { { "UP", "Up" }, { "DOWN", "Down" } },
    corner = {
        { "BOTTOMRIGHT", "Bottom right (grows up and left)" },
        { "BOTTOMLEFT", "Bottom left (grows up and right)" },
        { "TOPRIGHT", "Top right (grows down and left)" },
        { "TOPLEFT", "Top left (grows down and right)" },
    },
    auto = { "AUTO", "Auto (its screen corner)" },
}
-- Text alignment (F.Options.Justify). No shared default: each caller
-- passes what its text does today.
D.justify = { values = { { "LEFT", "Left" }, { "CENTER", "Center" }, { "RIGHT", "Right" } } }
-- The sound a sound picker starts on (M:SoundList has the rest).
D.sound = "ForeverForge Cash Register"
D.disabledAlpha = 0.4
D.inheritLabel = "Use global"

-------------------------------------------------------------------- Builders

local O = {}
F.Options = O

local function copy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = copy(x) end
    return out
end

--- An option table: `base`, then the range's fields, then the caller's.
local function build(key, base, range, opts)
    local o = { key = key }
    for k, v in pairs(base) do o[k] = v end
    if range then
        o.min, o.max, o.step, o.unit = range.min, range.max, range.step, range.unit
        if range.default ~= nil then o.default = range.default end
    end
    for k, v in pairs(opts or {}) do o[k] = copy(v) end
    return o
end

--- A scale slider, in percent. opts.preset = "window" (default) | "settings".
function O.Scale(key, opts)
    local preset = opts and opts.preset or "window"
    local o = build(key, { type = "slider", name = "Scale" }, D.scale[preset] or D.scale.window, opts)
    o.preset = nil
    return o
end

function O.ContentScale(key, opts)
    return build(key, { type = "slider", name = "Content size" }, D.scale.content, opts)
end

function O.FontSize(key, opts)
    return build(key, { type = "slider", name = "Text size" }, D.fontSize, opts)
end

function O.Opacity(key, opts)
    return build(key, { type = "slider", name = "Opacity" }, D.opacity, opts)
end

--- A "fade to" slider; opts.default is required (each use has its own).
function O.Fade(key, opts)
    return build(key, { type = "slider", name = "Fade to" }, D.fade, opts)
end

function O.BorderSize(key, opts)
    return build(key, { type = "slider", name = "Border size", advanced = true }, D.borderSize, opts)
end

--- kind = "width" | "rowHeight" | "spacing" (on-screen list panels).
function O.Size(key, kind, opts)
    local names = { width = "Width", rowHeight = "Row height", spacing = "Spacing" }
    return build(key, { type = "slider", name = names[kind] or "Size" }, D.hudList[kind] or D.hudList.width, opts)
end

--- opts.inherit = true | "label": a first item meaning "use the global one".
function O.Outline(key, opts)
    local values = {}
    if opts and opts.inherit then
        values[1] = { "__inherit", type(opts.inherit) == "string" and opts.inherit or D.inheritLabel }
    end
    for _, v in ipairs(D.fontOutline.values) do values[#values + 1] = v end
    local o = build(key, { type = "select", name = "Outline", values = values, default = D.fontOutline.default,
        advanced = true }, nil, opts)
    o.inherit = nil
    return o
end

--- A font picker (settings type "font"). Stores a media name, or with
--- opts.format = "path" a font file path. opts.inherit adds "Use global".
function O.Font(key, opts)
    return build(key, { type = "font", name = "Font", default = D.font, advanced = true }, nil, opts)
end

--- A bar texture picker (settings type "statusbar"). opts.inherit as Font.
function O.Bar(key, opts)
    return build(key, { type = "statusbar", name = "Bar texture", default = D.statusbar, advanced = true }, nil, opts)
end

--- A colour swatch (settings type "color").
---   opts.alpha  = true to pick opacity too
---   opts.format = "array" {r,g,b,a} (default) | "rgb" {r=,g=,b=}
---   opts.unset  = true: nil is a value ("Default", with a clear button)
function O.Color(key, opts)
    return build(key, { type = "color", name = "Color", default = copy(D.color.text), advanced = true }, nil, opts)
end

--- Where something sits: one of the 9 anchor points (settings "select").
--- opts.default (else "CENTER", or "TOPLEFT" with noCenter); opts.noCenter leaves Centre out (a spot
--- round the edge, like the minimap's).
function O.Anchor(key, opts)
    local values = {}
    for _, p in ipairs(D.points) do
        if not (opts and opts.noCenter and p[1] == "CENTER") then values[#values + 1] = p end
    end
    -- Without Centre the fallback is the list's first point (Top left).
    local fallback = (opts and opts.noCenter) and values[1][1] or "CENTER"
    local o = build(key, { type = "select", name = "Anchor", values = values, default = fallback,
        advanced = true }, nil, opts)
    o.noCenter = nil
    return o
end

--- Which way something grows.
---   opts.kind = "corner" (default; a select of the 4 corners), "x" (left
---               to right / right to left) or "y" (up / down) - those two
---               are segmented
---   opts.auto = true: "Auto (its screen corner)" first (corner only)
---   opts.default: what it does today (else the list's first)
function O.Grow(key, opts)
    local kind = opts and opts.kind or "corner"
    local list = D.grow[kind] or D.grow.corner
    local values = {}
    if kind == "corner" and opts and opts.auto then values[1] = D.grow.auto end
    for _, v in ipairs(list) do values[#values + 1] = v end
    local base = { type = (kind == "corner") and "select" or "segmented", name = "Grows",
        values = values, default = values[1][1] }
    local o = build(key, base, nil, opts)
    o.kind, o.auto = nil, nil
    return o
end

--- Left / Centre / Right for a piece of text (settings "segmented").
--- opts.default is REQUIRED: what that text does today. A missing one
--- reports an error (and falls back to "LEFT") so it is caught in testing.
function O.Justify(key, opts)
    if not (opts and opts.default) then
        local report = geterrorhandler and geterrorhandler()
        if report then pcall(report, "F.Options.Justify(" .. tostring(key) .. "): opts.default is required") end
    end
    return build(key, { type = "segmented", name = "Align", values = D.justify.values, default = "LEFT",
        advanced = true }, nil, opts)
end

--- A sound picker (settings type "sound"): the sound list with a play
--- button. Stores a sound name (M:PlaySound plays it).
---   opts.none = true: "None" first (no sound)
---   opts.channel: the channel the play button uses ("Master")
function O.Sound(key, opts)
    return build(key, { type = "sound", name = "Sound", default = D.sound }, nil, opts)
end

--- A section heading row (settings type "header"): no key, no default.
function O.Header(text, opts)
    local o = { type = "header", name = text, header = true }
    for k, v in pairs(opts or {}) do o[k] = v end
    return o
end

----------------------------------------------------------- Text styles

-- One "font control" everywhere a piece of text can be styled: font, size,
-- colour, outline and where it sits (the 9 anchor points). Saved under
-- prefix.font / .size / .color / .outline / .point / .x / .y. Nothing saved
-- means today's look: the skin's font, the caller's size and colour, the
-- caller's spot.

-- How a cooldown shows (F.Options.CooldownStyle): the clock sweep (the
-- grey that turns back like a clock hand), the countdown numbers, or both.
D.cooldownStyle = {
    values = { { "both", "Both" }, { "swipe", "Clock sweep" }, { "numbers", "Countdown" } },
    default = "both",
}

--- The text-style options for one piece of text, as a list to splice into
--- a settings section.
---   opts.name       what the text is ("Stack count"): the rows read
---                   "Stack count font", "... size" and so on
---   opts.size       its size today (the slider's default)
---   opts.point      where it sits today (default "BOTTOMRIGHT")
---   opts.autoSize   true: a "size follows ..." switch first (opts.autoName),
---                   on by default; the size slider only counts when it's off
---   opts.fontLabel  the "nothing picked" font entry ("Skin font")
---   opts.offset     true: X / Y nudge sliders too (opts.offsetRange, 20)
---   opts.requires / enabledIf / parent / indent: passed to every row
---                   (parent: the option an enabledIf reads, so changing
---                   it redraws these rows)
function O.TextStyle(prefix, opts)
    opts = opts or {}
    local label = opts.name or "Text"
    local out = {}
    local function add(o)
        o.requires = o.requires or opts.requires
        if opts.enabledIf and not o.enabledIf then o.enabledIf = opts.enabledIf end
        if opts.parent and not o.parent then o.parent = opts.parent end
        if opts.indent then o.indent = opts.indent end
        out[#out + 1] = o
    end
    local font = O.Font(prefix .. ".font", {
        name = label .. " font", inherit = opts.fontLabel or "Skin font",
        desc = "The font for " .. string.lower(label) .. ". " .. (opts.fontLabel or "Skin font") .. " keeps the look it has now.",
        keywords = "font text typeface " .. string.lower(label),
    })
    font.default = nil
    add(font)
    if opts.autoSize then
        add({ key = prefix .. ".autoSize", type = "toggle", default = true,
            name = opts.autoName or (label .. " size follows the slot"),
            desc = "On, the size goes with the slot size. Off, the size below is used.",
            keywords = "size auto font text " .. string.lower(label) })
    end
    local size = O.FontSize(prefix .. ".size", {
        name = label .. " size", default = opts.size or D.fontSize.default,
        keywords = "size font text big small " .. string.lower(label),
    })
    -- Under "size follows ...": indented, and only on while that is off.
    if opts.autoSize then size.requiresOff = prefix .. ".autoSize" end
    add(size)
    local color = O.Color(prefix .. ".color", {
        name = label .. " color", unset = true, alpha = true,
        desc = "Leave it on Default for the color it has now.",
        keywords = "colour color text " .. string.lower(label),
    })
    color.default = nil
    add(color)
    add(O.Outline(prefix .. ".outline", {
        name = label .. " outline",
        keywords = "outline shadow border text " .. string.lower(label),
    }))
    add(O.Anchor(prefix .. ".point", {
        name = label .. " position", default = opts.point or "BOTTOMRIGHT",
        desc = "Which corner, edge or the middle it sits at.",
        keywords = "position place corner anchor where " .. string.lower(label),
    }))
    if opts.offset then
        local r = opts.offsetRange or 20
        for _, axis in ipairs({ "x", "y" }) do
            add({ key = prefix .. "." .. axis, type = "slider", default = (opts[axis] or 0),
                min = -r, max = r, step = 1, unit = "px", advanced = true,
                name = label .. " nudge " .. string.upper(axis),
                keywords = "offset nudge move " .. axis .. " " .. string.lower(label) })
        end
    end
    return out
end

--- Read a text style back: { font = file path or nil, size, color or nil,
--- outline, point, x, y }. `defaults` = { size, point, x, y, outline }.
--- font nil means "the skin's"; color nil means "the caller's own".
function O.ReadTextStyle(store, prefix, defaults)
    defaults = defaults or {}
    local M = F.Media
    local name = store:Get(prefix .. ".font")
    local s = {
        font = (name and M and M.Fetch) and M:Fetch("font", name) or nil,
        size = store:Get(prefix .. ".size", defaults.size or D.fontSize.default),
        autoSize = store:Get(prefix .. ".autoSize", true) ~= false,
        color = store:Get(prefix .. ".color"),
        outline = store:Get(prefix .. ".outline", defaults.outline or D.fontOutline.default),
        point = store:Get(prefix .. ".point", defaults.point or "BOTTOMRIGHT"),
        x = store:Get(prefix .. ".x", defaults.x or 0),
        y = store:Get(prefix .. ".y", defaults.y or 0),
    }
    if s.outline == "NONE" then s.outline = "" end
    return s
end

--- Has anything of this text style been saved? (Nothing: leave the text
--- exactly as the game or the addon draws it.)
function O.HasTextStyle(store, prefix)
    for _, k in ipairs({ "font", "size", "color", "outline", "point", "x", "y" }) do
        local path = prefix .. "." .. k
        if store.IsSaved then
            if store:IsSaved(path) then return true end
        elseif store:Get(path) ~= nil then
            return true
        end
    end
    return false
end

--- How cooldowns show: Both / Clock sweep / Countdown (settings
--- "segmented"). opts.default: what it does today.
function O.CooldownStyle(key, opts)
    return build(key, { type = "segmented", name = "Cooldowns show", values = D.cooldownStyle.values,
        default = D.cooldownStyle.default,
        desc = "The clock sweep is the shade that turns back like a clock hand (as on the Hearthstone); the countdown is the time left in numbers.",
        keywords = "cooldown sweep swipe clock countdown timer numbers time left" }, nil, opts)
end

--- Splice option lists: O.Join(a, { b, c }, O.TextStyle(...)) -> one list.
function O.Join(...)
    local out = {}
    for i = 1, select("#", ...) do
        local part = select(i, ...)
        if type(part) == "table" then
            if part.key or part.type then
                out[#out + 1] = part
            else
                for _, o in ipairs(part) do out[#out + 1] = o end
            end
        end
    end
    return out
end
