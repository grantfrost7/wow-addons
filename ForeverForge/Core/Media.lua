--[[---------------------------------------------------------------------------
    ForeverForge - Core/Media.lua

    The shared "Forged Slate" theme: palette, metrics, fonts and the panel and
    quality-border builders every module draws with.

    Rounded corners are real now. WoW has no border-radius, so the curve lives
    in a texture's alpha channel and panels are nine-sliced from it: four
    corners drawn at the radius, four edges stretched between them, one centre
    filling the rest. That keeps the radius constant at any panel size.

    Slots skip the nine-slice. They are all the same size, so a single rounded
    texture stretched to fit costs one texture object instead of nine, which
    matters when a full bag draws a hundred of them.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local M = {}
F.Media = M

M.VERSION = "1.5.0"

-------------------------------------------------------------------- 1. Palette

local function rgb(hex, a)
    local n = tonumber(hex, 16)
    return {
        math.floor(n / 65536) % 256 / 255,
        math.floor(n / 256) % 256 / 255,
        n % 256 / 255,
        a or 1,
    }
end
M.rgb = rgb

M.color = {
    backdrop     = rgb("070A0E"),
    panel        = rgb("0E1720"),
    panelTop     = rgb("121C25"),
    panelBottom  = rgb("0B1219"),
    header       = rgb("15212C"),
    inset        = rgb("080D12"),
    slotEmpty    = rgb("0C141B"),

    border       = rgb("2A4557"),
    borderSubtle = rgb("1E3341"),
    divider      = rgb("1B2C38"),
    rowLine      = rgb("121D26"),

    accent       = rgb("4FD6D2"),
    accentDim    = rgb("2A8F8B"),
    accentSoft   = rgb("4FD6D2", 0.16),
    blue         = rgb("6FB4E8"),
    blueSoft     = rgb("6FB4E8", 0.16),
    green        = rgb("5FCF8E"),
    amber        = rgb("E8B54A"),
    gold         = rgb("C9A227"),
    danger       = rgb("E06A7A"),
    dangerEdge   = rgb("4A2630"),

    text         = rgb("E4EEF2"),
    textBright   = rgb("9FF0EC"),
    textMuted    = rgb("88A6B4"),
    textFaint    = rgb("4A6B7B"),
    textDim      = rgb("6E8C9B"),
}

------------------------------------------------------- 2. Item quality colours

M.quality = {
    [0] = rgb("9D9D9D"), [1] = rgb("FFFFFF"), [2] = rgb("1EFF00"), [3] = rgb("0070DD"),
    [4] = rgb("A335EE"), [5] = rgb("FF8000"), [6] = rgb("E6CC80"), [7] = rgb("00CCFF"),
}

M.qualityBorder = {
    [0] = rgb("6E7276"), [1] = rgb("EDF3F6"), [2] = rgb("4BE83C"), [3] = rgb("3D9BFF"),
    [4] = rgb("C069FF"), [5] = rgb("FF9A2E"), [6] = rgb("F0DCA0"), [7] = rgb("4FDCFF"),
}

-- Additive, so it reads as light around the slot. It needs to be strong
-- enough to be obviously different from a plain border at a glance.
M.qualityGlow = {}
for q, c in pairs(M.qualityBorder) do
    M.qualityGlow[q] = { c[1], c[2], c[3], 0.85 }
end



M.qualityNames = {
    [0] = "Poor", [1] = "Common", [2] = "Uncommon",
    [3] = "Rare", [4] = "Epic", [5] = "Legendary",
    [6] = "Artifact", [7] = "Heirloom",
}

-------------------------------------------------------------------- 3. Metrics

M.radius  = { window = 12, panel = 10, control = 8, slot = 8 }
M.border  = { window = 1, panel = 1, slotThin = 2, slotNormal = 3, slotThick = 4 }
M.spacing = {
    windowPad = 18, sectionGap = 14, slotGap = 7, slotSize = 44,
    rowHeight = 30, controlH = 32, headerH = 58, footerH = 46,
}

---------------------------------------------------------------------- 4. Fonts

local defaultFont = (GameFontNormal and GameFontNormal:GetFont()) or "Fonts\\FRIZQT__.TTF"

M.font = {
    display  = defaultFont,
    body     = defaultFont,
    mono     = defaultFont,
    fallback = "Fonts\\FRIZQT__.TTF",
}

M.fontSize = { title = 15, label = 11, body = 13, number = 12, tiny = 10 }

------------------------------------------------------------------- 5. Textures

local TEX = "Interface\\AddOns\\ForeverForge\\Media\\Textures\\"

M.texture = {
    blank     = "Interface\\Buttons\\WHITE8X8",
    panelFill = TEX .. "PanelFill",
    panelEdge = TEX .. "PanelEdge",
    slotFill  = TEX .. "SlotFill",
    slotEdge  = TEX .. "SlotEdge",
    glowSoft  = TEX .. "GlowSoft",
    panelGlow = TEX .. "PanelGlow",   -- soft rounded glow ring (window glows)
    circle    = TEX .. "Circle",
    logo      = TEX .. "Logo",
    minimap   = TEX .. "Minimap",
    info      = TEX .. "Info",   -- speech bubble with an "i" (white, tint it)
}

-- Item qualities this client actually has. Artifact (6) arrived in Legion and
-- Heirloom (7) in Wrath, so neither exists on a Classic-era lineage and
-- neither belongs in a colour picker here. The colours stay defined below in
-- case an item ever reports one, but nothing offers them as a choice.
M.MAX_QUALITY = 5

-- The rounded corner occupies the first quarter of the panel textures.
local CORNER = 0.25

-- Slots use a tighter corner: one eighth. The radius has to stay small enough
-- that a square icon can sit inside it without much inset, or the inset floor
-- swallows the border thickness setting entirely.
local SLOT_CORNER = 0.125

-------------------------------------------------------------------- 6. Helpers

local function unpackColor(c)
    return c[1], c[2], c[3], c[4] or 1
end
M.unpackColor = unpackColor

--- Just r, g, b - for GameTooltip:AddLine(text, r, g, b, wrap), where a
--- fourth value would land in the wrap argument.
function M:RGB(c)
    return c[1], c[2], c[3]
end

------------------------------------------------------------------- 6a. Skins

--[[ Skins. "forge" is ForeverForge's own look. "blizzard" looks like the
game's own windows on this client (the Mainline art Forever ships): bronze
metal frames drawn slimmer than Blizzard's, dark stone, gold titles, white
text, red buttons, Blizzard checkboxes, sliders, dropdowns and input boxes.
More skins register themselves (see "Skin registry" below and Skins/*.lua);
each draws like one of these two (its family).

The skin is read once, at core ADDON_LOADED (Core/Init.lua), and changes
after a reload. That moment is after every core file has run and before
any module's files run, so:
  - M.color keeps its tables; ApplyLook copies the skin's values INTO them,
    so references captured earlier (BUTTON_VARIANTS.edge, a module's
    `local ACCENT = M.color.accent`) follow.
  - Module files may read the skin at load time (M:IsBlizzard()).
  - Core files must not: they run before it is known.

Colours written as literals (M.rgb("4FD6D2"), { 0.31, 0.84, 0.82 }) are
ForeverForge's teal and slate. In the Blizzard skin M.rgb tones them to
gold and warm stone (M:Tone). Semantic colours that must keep their hue
(item quality, class, a user's own pick) use M.rgbRaw.

The UI module can pick its own skin; everything here takes an optional
`look` argument for that ("forge" / "blizzard", default: the suite's). ]]

M.look = "forge"
M.LOOKS = { { "forge", "ForeverForge" }, { "blizzard", "WoW Forever" } }

-- Roles added for the skins. The ForeverForge values are exactly what the
-- code used before, so pointing a literal at a role changes nothing there.
local EXTRA_ROLES = {
    title        = rgb("E4EEF2"),
    tipTitle     = { 1, 1, 1, 1 },
    tipBody      = { 0.6, 0.7, 0.76, 1 },
    tipAccent    = { 0.31, 0.84, 0.82, 1 },
    tipMuted     = { 0.53, 0.65, 0.71, 1 },
    inputText    = rgb("CFE3EA"),
    valueText    = rgb("9FF0EC"),
    selectedText = rgb("DCEAF4"),

    -- Shared pieces (1.27.0). Each ForeverForge value is the literal the
    -- modules wrote before, so moving them onto a role changes nothing.
    rowStripe     = { 1, 1, 1, 0.025 },   -- every other line of a list (M:RowStripe)
    countText     = rgb("8FE8C8"),        -- item counts on slots, "RING"/"BAG" tags
    tabFill       = rgb("0A1219"),        -- a tab that isn't picked (W.SetButtonActive)
    tabFillActive = rgb("16514E"),        -- the picked tab
    tabText       = rgb("9FBECB"),
    tabTextActive = rgb("A8F3F0"),
    -- More tooltip roles (M:TipLine): the soft slate notes and hints, a
    -- red for what's missing, an amber warning.
    tipNote      = { 0.42, 0.52, 0.58, 1 },
    tipHint      = { 0.42, 0.52, 0.58, 1 },
    tipBad       = { 0.9, 0.35, 0.35, 1 },
    tipWarn      = { 0.9, 0.7, 0.3, 1 },
}
for k, c in pairs(EXTRA_ROLES) do M.color[k] = c end

local function copyPalette(src)
    local out = {}
    for k, c in pairs(src) do out[k] = { c[1], c[2], c[3], c[4] or 1 } end
    return out
end

M.palettes = {
    forge = copyPalette(M.color),
    -- The game's own colours: gold (NORMAL_FONT_COLOR 1/0.82/0) for titles
    -- and accents, white for text, warm dark stone behind, bronze lines.
    blizzard = {
        backdrop     = { 0.03, 0.03, 0.03, 1 },
        panel        = { 0.10, 0.09, 0.08, 1 },
        panelTop     = { 0.12, 0.11, 0.10, 1 },
        panelBottom  = { 0.07, 0.065, 0.06, 1 },
        header       = { 0.11, 0.10, 0.09, 1 },
        inset        = { 0.045, 0.04, 0.035, 1 },
        slotEmpty    = { 0.08, 0.075, 0.07, 1 },

        border       = { 0.45, 0.37, 0.24, 1 },
        borderSubtle = { 0.30, 0.25, 0.17, 1 },
        divider      = { 0.36, 0.30, 0.20, 1 },
        rowLine      = { 0.20, 0.17, 0.12, 1 },

        accent       = { 1.00, 0.82, 0.00, 1 },
        accentDim    = { 0.72, 0.58, 0.05, 1 },
        accentSoft   = { 1.00, 0.82, 0.00, 0.14 },
        blue         = { 1.00, 0.90, 0.55, 1 },
        blueSoft     = { 1.00, 0.82, 0.00, 0.12 },
        green        = { 0.12, 1.00, 0.12, 1 },
        amber        = { 1.00, 0.60, 0.10, 1 },
        gold         = { 1.00, 0.82, 0.00, 1 },
        danger       = { 1.00, 0.20, 0.20, 1 },
        dangerEdge   = { 0.50, 0.10, 0.08, 1 },

        text         = { 1.00, 1.00, 1.00, 1 },
        textBright   = { 1.00, 0.82, 0.00, 1 },
        textMuted    = { 0.82, 0.80, 0.74, 1 },
        textFaint    = { 0.50, 0.50, 0.50, 1 },
        textDim      = { 0.68, 0.66, 0.60, 1 },

        title        = { 1.00, 0.82, 0.00, 1 },
        tipTitle     = { 1, 1, 1, 1 },
        tipBody      = { 1.00, 0.82, 0.00, 1 },
        tipAccent    = { 0.12, 1.00, 0.12, 1 },
        tipMuted     = { 0.60, 0.60, 0.60, 1 },
        inputText    = { 1, 1, 1, 1 },
        valueText    = { 1, 1, 1, 1 },
        selectedText = { 1, 1, 1, 1 },

        rowStripe     = { 1, 1, 1, 0.03 },
        countText     = { 1, 1, 1, 1 },          -- the game's white item counts
        -- Blizzard tabs are red buttons held lit (W.SetButtonActive);
        -- these only colour a tab drawn some other way.
        tabFill       = { 0.045, 0.04, 0.035, 1 },
        tabFillActive = { 1.00, 0.82, 0.00, 0.14 },
        tabText       = { 1.00, 0.82, 0.00, 1 },
        tabTextActive = { 1, 1, 1, 1 },
        tipNote      = { 0.60, 0.60, 0.60, 1 },  -- grey, as tipMuted
        tipHint      = { 0.12, 1.00, 0.12, 1 },  -- the game's green "click to..." lines
        tipBad       = { 1.00, 0.125, 0.125, 1 },
        tipWarn      = { 1.00, 0.60, 0.10, 1 },
    },
}

------------------------------------------------------------ Skin registry

--[[ Skin engine 2.0. Every skin is a definition handed to M:RegisterSkin
(ForeverForge and Blizzard further down; more in ForeverForge/Skins/*.lua).
A skin belongs to one of two drawing FAMILIES:
  forge     ForeverForge's own drawing: rounded flat panels, pills, lines.
            A skin here changes colours, fonts, corner sizes and how the
            suite's teal literals are re-coloured (its "tone").
  blizzard  the game's own window art: metal frames, red buttons, Blizzard
            checkboxes and sliders.
Drawing code asks M:IsBlizzard(look) - "is it the Blizzard FAMILY?" - so a
new skin needs no code anywhere else: one file, one M:RegisterSkin call.

A definition:
  key, name, desc     id (the saved setting), dropdown name, one-line pitch
  family              "forge" (default) or "blizzard"
  palette             colour roles over the family's base palette (M.color
                      role names: backdrop, panel, border, accent, text...)
  tone                how literal ForeverForge colours (teal accents, slate
                      panels, pale slate text) are re-coloured; nil = as is:
                        dark   = { h, sCap, sMul [, lMul] }  dark slate
                        accent = { h, sMin, lMin, lMax }      teal/blue accents
                        light  = { h, sCap, sMul }            pale slate text
                      (h = hue in degrees; see toneWith)
  fonts               { display, body, mono } font files; missing = ours
  monoBump            points added to number text (narrow fonts read small)
  sizeBump            { display, body, mono } points added per role
  radius              { window, panel, control, slot } corner sizes (forge)
  goldTitles          "display" text in the plain text colour uses the
                      palette's title role (Blizzard: gold headings)
  textShadow          drop shadow on text instead of outlines on small text
  gameQuality         the game's own item-quality colours on slot borders
  effects             forge family only, windows/dialogs/menus (all optional):
                        sheen   = { color = {r,g,b,a}, height }      light washing down from the top
                        topLine = { from = {r,g,b,a}, to = {...}, height }  a gradient rule on the top edge
                        glow    = { color = {r,g,b,a}, size }        soft light around the window
  art                 Blizzard family only: "modern" (default: the client's
                      metal frames) or "classic" (original WoW: the old
                      dialog borders, gold title banner, old checkboxes) ]]

M.skins = {}
M.SKIN_ORDER = {}
local FAMILY_BASE = { forge = M.palettes.forge, blizzard = M.palettes.blizzard }
local FORGE_RADIUS = { window = M.radius.window, panel = M.radius.panel,
    control = M.radius.control, slot = M.radius.slot }

--- Add (or replace) a skin. Safe to call from any core file after this one.
function M:RegisterSkin(def)
    assert(type(def) == "table" and type(def.key) == "string", "RegisterSkin: needs a key")
    def.family = (def.family == "blizzard") and "blizzard" or "forge"
    def.name = def.name or def.key
    local pal = copyPalette(FAMILY_BASE[def.family])
    for role, c in pairs(def.palette or {}) do pal[role] = { c[1], c[2], c[3], c[4] or 1 } end
    self.palettes[def.key] = pal
    if not self.skins[def.key] then self.SKIN_ORDER[#self.SKIN_ORDER + 1] = def.key end
    self.skins[def.key] = def
    for i = #self.LOOKS, 1, -1 do self.LOOKS[i] = nil end
    for _, k in ipairs(self.SKIN_ORDER) do self.LOOKS[#self.LOOKS + 1] = { k, self.skins[k].name } end
    return def
end

--- A skin's definition (the suite's when nil; ForeverForge for unknown keys).
function M:Skin(look)
    return self.skins[look or self.look] or self.skins.forge
end

--- "forge" or "blizzard": which drawing a skin uses.
function M:Family(look)
    return self:Skin(look).family
end

--- Does this skin (or the suite's, when nil) draw with the game's own art?
function M:IsBlizzard(look)
    return self:Family(look) == "blizzard"
end

--- The colour roles of a skin. For the suite's own skin that is M.color
--- itself; for any other an immutable copy (never write into it).
function M:Palette(look)
    look = look or self.look
    if look == self.look then return self.color end
    return self.palettes[look] or self.color
end

------------------------------------------------------------ Colour toning

-- Hues that must survive toning: item qualities and class colours that sit
-- in ForeverForge's teal-to-blue range.
local KEEP_HEX = {
    ["0070DD"] = true, ["0070DE"] = true, ["3D9BFF"] = true, ["00CCFF"] = true,
    ["4FDCFF"] = true, ["3FC7EB"] = true, ["69CCF0"] = true, ["71D5FF"] = true,
}

local function toHsl(r, g, b)
    local mx, mn = math.max(r, g, b), math.min(r, g, b)
    local l = (mx + mn) / 2
    if mx == mn then return 0, 0, l end
    local d = mx - mn
    local s = (l > 0.5) and d / (2 - mx - mn) or d / (mx + mn)
    local h
    if mx == r then
        h = (g - b) / d + ((g < b) and 6 or 0)
    elseif mx == g then
        h = (b - r) / d + 2
    else
        h = (r - g) / d + 4
    end
    return h * 60, s, l
end

local function hueToRgb(p, q, t)
    if t < 0 then t = t + 1 end
    if t > 1 then t = t - 1 end
    if t < 1 / 6 then return p + (q - p) * 6 * t end
    if t < 1 / 2 then return q end
    if t < 2 / 3 then return p + (q - p) * (2 / 3 - t) * 6 end
    return p
end

local function fromHsl(h, s, l)
    if s <= 0 then return l, l, l end
    local q = (l < 0.5) and l * (1 + s) or (l + s - l * s)
    local p = 2 * l - q
    h = h / 360
    return hueToRgb(p, q, h + 1 / 3), hueToRgb(p, q, h), hueToRgb(p, q, h - 1 / 3)
end

local function hexOf(r, g, b)
    return string.format("%02X%02X%02X",
        math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

-- ForeverForge's chrome is teal and slate blue. A skin's tone moves it:
-- dark slate (panels) to its dark, teal and blue accents to its accent,
-- pale slate text to its light. Other hues (reds, greens, ambers, violets)
-- pass through untouched, as do the KEEP_HEX quality/class blues.
-- Blizzard: gold on warm dark stone.
local function toneWith(t, r, g, b)
    if not t or KEEP_HEX[hexOf(r, g, b)] then return r, g, b end
    local h, s, l = toHsl(r, g, b)
    local chrome = (h >= 150 and h <= 250) or s < 0.1
    if not chrome then return r, g, b end
    if l < 0.3 then
        local d = t.dark
        return fromHsl(d.h, math.min(s, d.sCap) * d.sMul, l * (d.lMul or 1))
    end
    if s >= 0.45 then
        local a = t.accent
        return fromHsl(a.h, math.max(s, a.sMin), math.min(math.max(l, a.lMin), a.lMax))
    end
    local x = t.light
    return fromHsl(x.h, math.min(s, x.sCap) * x.sMul, l)
end

local function toneOf(look)
    local d = M.skins[look or M.look]
    return d and d.tone
end
M.ToneOf = function(_, look) return toneOf(look) end

--- A ForeverForge chrome colour in the given skin (default: the suite's).
--- Returns a new table; a skin without a tone returns a copy as is.
function M:Tone(c, look)
    if not c then return c end
    local t = toneOf(look)
    if not t then return { c[1], c[2], c[3], c[4] or 1 } end
    local r, g, b = toneWith(t, c[1], c[2], c[3])
    return { r, g, b, c[4] or 1 }
end

--- The same for loose numbers: M:ToneRGB(0.31, 0.84, 0.82) -> r, g, b, a.
function M:ToneRGB(r, g, b, a, look)
    local t = toneOf(look)
    if t then r, g, b = toneWith(t, r, g, b) end
    return r, g, b, a or 1
end

--- For tooltip lines: r, g, b only (see M:RGB).
function M:ToneTip(r, g, b, look)
    local t = toneOf(look)
    if t then return toneWith(t, r, g, b) end
    return r, g, b
end

--- A colour's hex digits, "RRGGBB".
function M:Hex(c)
    return hexOf(c[1], c[2], c[3])
end

--- An inline colour code for a ForeverForge hex, toned for the skin:
--- "|cff" .. M.cc("4FD6D2") is wrong - M.cc returns the whole "|cffRRGGBB".
function M.cc(hex, look)
    local c = rgb(hex)
    local t = toneOf(look)
    if t and not KEEP_HEX[string.upper(hex)] then
        c[1], c[2], c[3] = toneWith(t, c[1], c[2], c[3])
    end
    return "|cff" .. hexOf(c[1], c[2], c[3])
end

--- The same for a colour role: M.ccRole("accent") -> "|cffFFD100" etc.
function M.ccRole(role, look)
    local c = M:Palette(look)[role] or M.color.text
    return "|cff" .. hexOf(c[1], c[2], c[3])
end

--- A colour that must keep its hue in every skin (quality, class, user's).
M.rgbRaw = rgb

-- The two built-in skins: exactly what the code did before skin engine 2.0.
M:RegisterSkin({
    key = "forge", name = "ForeverForge", family = "forge",
    desc = "The suite's own look: dark slate, teal accents, rounded panels.",
})
M:RegisterSkin({
    key = "blizzard", name = "WoW Forever", family = "blizzard",
    desc = "The game's own windows: bronze frames, gold titles, red buttons.",
    tone = {
        dark   = { h = 38, sCap = 0.4, sMul = 0.35 },
        accent = { h = 46, sMin = 0.9, lMin = 0.45, lMax = 0.7 },
        light  = { h = 42, sCap = 0.25, sMul = 0.3 },
    },
    fonts = { mono = "Fonts\\ARIALN.TTF" },
    monoBump = 1,
    goldTitles = true,
    textShadow = true,
    gameQuality = true,
})

-------------------------------------------------------------- Blizzard art

local ART = {
    rock   = "Interface\\FrameGeneral\\UI-Background-Rock",
    dialog = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
    button = "Interface\\Buttons\\UI-Panel-Button-Up",
    buttonDown = "Interface\\Buttons\\UI-Panel-Button-Down",
    buttonDisabled = "Interface\\Buttons\\UI-Panel-Button-Disabled",
    buttonHighlight = "Interface\\Buttons\\UI-Panel-Button-Highlight",
    input  = "Interface\\Common\\Common-Input-Border",
    rowHighlight = "Interface\\QuestFrame\\UI-QuestTitleHighlight",
    iconBorder = "Interface\\Common\\WhiteIconFrame",
}
M.blizzardArt = ART

-- Nine-slice recipes from the client's own layouts (Blizzard_SharedXML
-- NineSliceLayouts + the Camelot offset overrides): name, atlas, point, x, y.
local SLICES = {
    metal = {   -- ButtonFrameTemplateNoPortrait: the Send Mail window
        corners = {
            { "TopLeftCorner",     "UI-Frame-Metal-CornerTopLeft",     "TOPLEFT",     -8,  16 },
            { "TopRightCorner",    "UI-Frame-Metal-CornerTopRight",    "TOPRIGHT",     2,  16 },
            { "BottomLeftCorner",  "UI-Frame-Metal-CornerBottomLeft",  "BOTTOMLEFT",  -8,  -8 },
            { "BottomRightCorner", "UI-Frame-Metal-CornerBottomRight", "BOTTOMRIGHT",  2,  -8 },
        },
        edges = { top = "_UI-Frame-Metal-EdgeTop", bottom = "_UI-Frame-Metal-EdgeBottom",
                  left = "!UI-Frame-Metal-EdgeLeft", right = "!UI-Frame-Metal-EdgeRight" },
    },
    inner = {   -- InsetFrameTemplate: the dark boxes inside Blizzard windows
        corners = {
            { "TopLeftCorner",     "UI-Frame-InnerTopLeft",       "TOPLEFT",     0,  0 },
            { "TopRightCorner",    "UI-Frame-InnerTopRight",      "TOPRIGHT",    0,  0 },
            { "BottomLeftCorner",  "UI-Frame-InnerBotLeftCorner", "BOTTOMLEFT",  0, -1 },
            { "BottomRightCorner", "UI-Frame-InnerBotRight",      "BOTTOMRIGHT", 0, -1 },
        },
        edges = { top = "_UI-Frame-InnerTopTile", bottom = "_UI-Frame-InnerBotTile",
                  left = "!UI-Frame-InnerLeftTile", right = "!UI-Frame-InnerRightTile" },
    },
    dialog = {  -- the Escape menu / dialog border
        corners = {
            { "TopLeftCorner",     "UI-Frame-DiamondMetal-CornerTopLeft",     "TOPLEFT",     0, 0 },
            { "TopRightCorner",    "UI-Frame-DiamondMetal-CornerTopRight",    "TOPRIGHT",    0, 0 },
            { "BottomLeftCorner",  "UI-Frame-DiamondMetal-CornerBottomLeft",  "BOTTOMLEFT",  0, 0 },
            { "BottomRightCorner", "UI-Frame-DiamondMetal-CornerBottomRight", "BOTTOMRIGHT", 0, 0 },
        },
        edges = { top = "_UI-Frame-DiamondMetal-EdgeTop", bottom = "_UI-Frame-DiamondMetal-EdgeBottom",
                  left = "!UI-Frame-DiamondMetal-EdgeLeft", right = "!UI-Frame-DiamondMetal-EdgeRight" },
    },
    tooltip = { -- GameTooltip's border: the slimmest Blizzard frame
        corners = {
            { "TopLeftCorner",     "Tooltip-NineSlice-CornerTopLeft",     "TOPLEFT",     0, 0 },
            { "TopRightCorner",    "Tooltip-NineSlice-CornerTopRight",    "TOPRIGHT",    0, 0 },
            { "BottomLeftCorner",  "Tooltip-NineSlice-CornerBottomLeft",  "BOTTOMLEFT",  0, 0 },
            { "BottomRightCorner", "Tooltip-NineSlice-CornerBottomRight", "BOTTOMRIGHT", 0, 0 },
        },
        edges = { top = "_Tooltip-NineSlice-EdgeTop", bottom = "_Tooltip-NineSlice-EdgeBottom",
                  left = "!Tooltip-NineSlice-EdgeLeft", right = "!Tooltip-NineSlice-EdgeRight" },
        center = "Tooltip-NineSlice-Center",
    },
}
M.SLICES = SLICES

-- Blizzard draws its metal frames big; the skin draws them at this size.
-- Anything that measures the border (M.metrics) follows it.
M.BLIZZARD_BORDER_SCALE = 0.6

local atlasCache = {}
--- Does this client have the atlas? (Unknown = yes, e.g. no C_Texture.)
function M:AtlasOK(name)
    if atlasCache[name] ~= nil then return atlasCache[name] end
    local get = C_Texture and C_Texture.GetAtlasInfo
    if not get then return true end
    local ok, info = pcall(get, name)
    atlasCache[name] = (ok and info) and true or false
    return atlasCache[name]
end

-- What M:FileOK found, per path: true, false, or UNKNOWN (no way to ask).
local UNKNOWN = {}
local fileCache = {}
M.fileCache = fileCache   -- (tests clear it)

--- Does the client ship this texture file? true or false, or nil when it
--- can't say (no GetFileIDFromPath / C_UIFileAsset.IsKnownFile). Art the
--- game's own code still references is safe on nil; art nothing
--- references is used only on a firm true.
function M:FileOK(path)
    local c = fileCache[path]
    if c ~= nil then
        if c == UNKNOWN then return nil end
        return c
    end
    local asked, found = false, false
    local byPath = GetFileIDFromPath
    if type(byPath) == "function" then
        asked = true
        local ok, id = pcall(byPath, path)
        found = ok and id ~= nil
    end
    local known = C_UIFileAsset and C_UIFileAsset.IsKnownFile
    if not found and type(known) == "function" then
        asked = true
        local ok, yes = pcall(known, path)
        found = ok and yes and true or false
    end
    if not asked then
        fileCache[path] = UNKNOWN
        return nil
    end
    fileCache[path] = found
    return found
end

local function atlasTiles(name)
    local get = C_Texture and C_Texture.GetAtlasInfo
    if not get then return false, false end
    local ok, info = pcall(get, name)
    if ok and info then return info.tilesHorizontally and true or false, info.tilesVertically and true or false end
    return false, false
end

local function noSharpen(tex)
    if tex.SetTexelSnappingBias then pcall(tex.SetTexelSnappingBias, tex, 0) end
    if tex.SetSnapToPixelGrid then pcall(tex.SetSnapToPixelGrid, tex, false) end
end

--- Lay a Blizzard nine-slice recipe (M.SLICES.*) onto a frame's own
--- textures. `inside` pulls the corners in so no art hangs outside the
--- frame (for clipped hosts). Returns the pieces keyed by Blizzard's names,
--- plus an `all` list.
function M:BlizzardSlice(host, spec, layer, sublevel, inside)
    local p, all = {}, {}
    for _, c in ipairs(spec.corners) do
        local t = host:CreateTexture(nil, layer or "BORDER", nil, sublevel)
        t:SetAtlas(c[2], true)
        local x, y = c[4], c[5]
        if inside then x, y = 0, 0 end
        t:SetPoint(c[3], host, c[3], x, y)
        noSharpen(t)
        p[c[1]] = t
        all[#all + 1] = t
    end
    local function edge(key, atlas, a1, rel1, p1, a2, rel2, p2)
        local t = host:CreateTexture(nil, layer or "BORDER", nil, sublevel)
        local ht, vt = atlasTiles(atlas)
        t:SetAtlas(atlas, true)
        t:SetHorizTile(ht)
        t:SetVertTile(vt)
        t:SetPoint(a1, rel1, p1, 0, 0)
        t:SetPoint(a2, rel2, p2, 0, 0)
        noSharpen(t)
        p[key] = t
        all[#all + 1] = t
    end
    local e = spec.edges
    edge("TopEdge", e.top, "TOPLEFT", p.TopLeftCorner, "TOPRIGHT", "TOPRIGHT", p.TopRightCorner, "TOPLEFT")
    edge("BottomEdge", e.bottom, "BOTTOMLEFT", p.BottomLeftCorner, "BOTTOMRIGHT", "BOTTOMRIGHT", p.BottomRightCorner, "BOTTOMLEFT")
    edge("LeftEdge", e.left, "TOPLEFT", p.TopLeftCorner, "BOTTOMLEFT", "BOTTOMLEFT", p.BottomLeftCorner, "TOPLEFT")
    edge("RightEdge", e.right, "TOPRIGHT", p.TopRightCorner, "BOTTOMRIGHT", "BOTTOMRIGHT", p.BottomRightCorner, "TOPRIGHT")
    if spec.center then
        local t = host:CreateTexture(nil, "BACKGROUND", nil, sublevel)
        t:SetAtlas(spec.center, false)
        t:SetPoint("TOPLEFT", p.TopLeftCorner, "BOTTOMRIGHT", -4, 4)
        t:SetPoint("BOTTOMRIGHT", p.BottomRightCorner, "TOPLEFT", 4, -4)
        p.Center = t
    end
    p.all = all
    return p
end

-- Where a skinned window's content can start without sitting under its
-- border: left, right, top (the title strip), bottom. ForeverForge's
-- panels have a 1px edge. Blizzard's numbers are its own inset positions
-- (ButtonFrameTemplate without portrait) at the skin's border size.
local function lookMetrics(look)
    if not M:IsBlizzard(look) then
        return { l = 1, r = 1, t = 1, b = 1, titleH = 0, outset = 0, borderScale = 1 }
    end
    if M:Skin(look).art == "classic" then
        -- The old dialog border (drawn compact), a title band across the
        -- top for the close button (like the modern metal strip), and the
        -- title banner that sits over the top edge.
        return { l = 7, r = 7, t = 24, b = 7, titleH = 24, outset = 10, borderScale = 1 }
    end
    local k = M.BLIZZARD_BORDER_SCALE
    return {
        l = math.ceil(9 * k), r = math.ceil(6 * k), t = math.ceil(21 * k), b = math.ceil(4 * k),
        titleH = math.ceil(21 * k),     -- the metal title strip
        outset = math.ceil(16 * k),     -- how far the metal reaches outside (top)
        borderScale = k,
    }
end
M.metrics = lookMetrics("forge")

--- Content insets for a skin (see lookMetrics).
function M:Metrics(look)
    if not look or look == self.look then return self.metrics end
    return lookMetrics(look)
end

-- Paint helpers shared by every Blizzard panel piece.
local function tintAll(list, r, g, b, a)
    for _, t in ipairs(list) do t:SetVertexColor(r, g, b, a) end
end

local function luminance(c)
    return 0.299 * c[1] + 0.587 * c[2] + 0.114 * c[3]
end

-- A border colour on Blizzard art: the ordinary (dark) border roles leave
-- the art as drawn; a bright colour lights it up in that colour, which is
-- how "focused", "open" and "active" keep showing.
local function artEdgeObject(list)
    local o = { pieces = list }
    function o:SetColor(c)
        if not c or luminance(c) < 0.45 then
            tintAll(list, 1, 1, 1, 1)
        else
            tintAll(list, c[1], c[2], c[3], 1)
        end
    end
    function o:SetShown(shown)
        for _, t in ipairs(list) do t:SetShown(shown) end
    end
    return o
end

-- A fill that takes colours as given.
local function fillObject(tex)
    local o = { pieces = { tex } }
    function o:SetColor(c) tex:SetVertexColor(unpackColor(c)) end
    function o:SetShown(shown) tex:SetShown(shown) end
    return o
end

-- A textured fill (stone, dialog): keeps its art, takes only the alpha.
local function artFillObject(tex)
    local o = { pieces = { tex } }
    function o:SetColor(c) tex:SetVertexColor(1, 1, 1, (c and c[4]) or 1) end
    function o:SetShown(shown) tex:SetShown(shown) end
    return o
end

local function stubObject()
    return { pieces = {}, SetColor = function() end, SetShown = function() end }
end

-- For widgets and modules building their own Blizzard pieces: objects
-- that fit the fgFill / fgEdge contract (SetColor, SetShown, pieces).
M.ArtEdgeObject = artEdgeObject   -- (list of textures) dark = as drawn, bright = lit
M.FillObject = fillObject         -- (texture) colour as given
M.ArtFillObject = artFillObject   -- (texture) keeps its art, takes the alpha
M.StubObject = stubObject         -- ignores colours

-- A 1px line border, for controls too small for Blizzard's inner corners.
local function thinBorder(frame, color, layer)
    local list = {}
    local function line(p1, p2, horizontal)
        local t = frame:CreateTexture(nil, layer or "BORDER")
        t:SetTexture(M.texture.blank)
        t:SetPoint(p1, frame, p1, 0, 0)
        t:SetPoint(p2, frame, p2, 0, 0)
        if horizontal then t:SetHeight(1) else t:SetWidth(1) end
        list[#list + 1] = t
    end
    line("TOPLEFT", "TOPRIGHT", true)
    line("BOTTOMLEFT", "BOTTOMRIGHT", true)
    line("TOPLEFT", "BOTTOMLEFT", false)
    line("TOPRIGHT", "BOTTOMRIGHT", false)
    local o = { pieces = list }
    function o:SetColor(c)
        if not c or luminance(c) < 0.45 then
            local b = color
            tintAll(list, b[1], b[2], b[3], b[4] or 1)
        else
            tintAll(list, c[1], c[2], c[3], c[4] or 1)
        end
    end
    function o:SetShown(shown)
        for _, t in ipairs(list) do t:SetShown(shown) end
    end
    o:SetColor(nil)
    return o
end

-------------------------------------------------------------- Classic art

-- Original WoW's window art, still shipped by the client: the dialog
-- border and dark dialog fill, the tooltip border for boxes, the gold title
-- banner. Drawn compact, like the modern frames (the skins' rule).
local CLASSIC = {
    dialogEdge = "Interface\\DialogFrame\\UI-DialogBox-Border",
    dialogBg   = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
    parchment  = "Interface\\AchievementFrame\\UI-Achievement-Parchment-Horizontal",
    tipEdge    = "Interface\\Tooltips\\UI-Tooltip-Border",
    tipBg      = "Interface\\Tooltips\\UI-Tooltip-Background",
    header     = "Interface\\DialogFrame\\UI-DialogBox-Header",
    checkUp    = "Interface\\Buttons\\UI-CheckBox-Up",
    checkDown  = "Interface\\Buttons\\UI-CheckBox-Down",
    checkHl    = "Interface\\Buttons\\UI-CheckBox-Highlight",
    check      = "Interface\\Buttons\\UI-CheckBox-Check",
    sliderBg   = "Interface\\Buttons\\UI-SliderBar-Background",
    sliderEdge = "Interface\\Buttons\\UI-SliderBar-Border",
    sliderKnob = "Interface\\Buttons\\UI-SliderBar-Button-Horizontal",
    -- The gold close X (Up / Down unproven in this client: used only when
    -- M:FileOK says so), and the group-loot pass X the game still uses.
    closeUp    = "Interface\\Buttons\\UI-Panel-MinimizeButton-Up",
    closeDown  = "Interface\\Buttons\\UI-Panel-MinimizeButton-Down",
    closeHl    = "Interface\\Buttons\\UI-Panel-MinimizeButton-Highlight",
    passUp     = "Interface\\Buttons\\UI-GroupLoot-Pass-Up",
    passDown   = "Interface\\Buttons\\UI-GroupLoot-Pass-Down",
    -- The old scrollbar: arrow buttons and the knob (UIPanelScrollBar).
    scrollUp   = "Interface\\Buttons\\UI-ScrollBar-ScrollUpButton-",     -- + Up / Down / Disabled / Highlight
    scrollDown = "Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-",
    scrollKnob = "Interface\\Buttons\\UI-ScrollBar-Knob",
    -- The old dropdown (UIDropDownMenuTemplate): its box and round arrow.
    ddBox      = "Interface\\Glues\\CharacterCreate\\CharacterCreate-LabelFrame",
    ddArrow    = "Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-",          -- + Up / Down / Disabled
    ddHl       = "Interface\\Buttons\\UI-Common-MouseHilight",
    -- The old options tabs (OptionsFrameTabButtonTemplate).
    tabActive  = "Interface\\OptionsFrame\\UI-OptionsFrame-ActiveTab",
    tabIdle    = "Interface\\OptionsFrame\\UI-OptionsFrame-InActiveTab",
    tabHl      = "Interface\\PaperDollInfoFrame\\UI-Character-Tab-Highlight",
    divider    = "Interface\\DialogFrame\\UI-DialogBox-Divider",
    emptySlot  = "Interface\\Buttons\\UI-EmptySlot",
}
M.classicArt = CLASSIC
local CLASSIC_EDGE = 22     -- the dialog border at 32 is chunky: drawn compact
local CLASSIC_TIP_EDGE = 12
local CLASSIC_SHADE = 0.45  -- the parchment darkened: light text must read on it

--- Does this skin draw original-WoW art? (Blizzard family, art = classic.)
function M:IsClassic(look)
    return self:IsBlizzard(look) and self:Skin(look).art == "classic"
end

-- A backdrop on a child frame at the host's level: under the host's own
-- children (the content), above nothing else. Returns the frame.
local function classicBackdrop(host, edgeFile, edgeSize, bgFile, inset, bgAlpha)
    local ok, b = pcall(CreateFrame, "Frame", nil, host, "BackdropTemplate")
    if not ok or not b or not b.SetBackdrop then return nil end
    b:SetAllPoints(host)
    local function relevel() b:SetFrameLevel(math.max(0, host:GetFrameLevel())) end
    relevel()
    host:HookScript("OnShow", relevel)
    b:SetBackdrop({
        bgFile = bgFile, edgeFile = edgeFile, tile = true, tileSize = 32, edgeSize = edgeSize,
        insets = { left = inset, right = inset, top = inset, bottom = inset },
    })
    b:SetBackdropColor(1, 1, 1, bgAlpha or 1)
    b:SetBackdropBorderColor(1, 1, 1, 1)
    b:EnableMouse(false)
    return b
end

local function classicFillObject(b)
    local o = { pieces = {} }
    function o:SetColor(c)
        local t = b.fgTint or { 1, 1, 1 }
        local a = (c and c[4]) or 1
        if b.fgParchment then
            b.fgParchment:SetVertexColor(t[1], t[2], t[3], a)
        else
            b:SetBackdropColor(t[1], t[2], t[3], a)
        end
    end
    function o:SetShown(shown) b:SetShown(shown) end
    return o
end

local function classicEdgeObject(b)
    local o = { pieces = {} }
    function o:SetColor(c)
        -- Dark roles leave the art as drawn; a bright colour lights it up.
        if not c or luminance(c) < 0.45 then
            b:SetBackdropBorderColor(1, 1, 1, 1)
        else
            b:SetBackdropBorderColor(c[1], c[2], c[3], 1)
        end
    end
    function o:SetShown() end
    return o
end

--- The classic version of M:BlizzardPanel (same variants).
function M:ClassicPanel(frame, variant, radius, look, opts)
    local pal = self:Palette(look)
    local v = variant or "panel"
    local b
    if v == "window" or v == "dialog" then
        -- The window background: the original game's parchment, stretched
        -- (not tiled) and shaded so gold and white text, and the item
        -- quality colours, stay readable on it. The black dialog fill only
        -- if the client lacks the parchment.
        local parchment = self:FileOK(CLASSIC.parchment) ~= false
        b = classicBackdrop(frame, CLASSIC.dialogEdge, CLASSIC_EDGE, (not parchment) and CLASSIC.dialogBg or nil, 5, 0.97)
        if b and parchment then
            local p = b:CreateTexture(nil, "BACKGROUND")
            p:SetTexture(CLASSIC.parchment)
            p:SetPoint("TOPLEFT", b, "TOPLEFT", 5, -5)
            p:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -5, 5)
            b.fgTint = { CLASSIC_SHADE, CLASSIC_SHADE, CLASSIC_SHADE }
            p:SetVertexColor(CLASSIC_SHADE, CLASSIC_SHADE, CLASSIC_SHADE, 0.97)
            b.fgParchment = p
        end
    elseif v == "menu" or v == "hud" then
        b = classicBackdrop(frame, CLASSIC.tipEdge, CLASSIC_TIP_EDGE, CLASSIC.tipBg, 3, 1)
        if b then b:SetBackdropColor(0, 0, 0, 0.9) end
    elseif v == "header" or v == "footer" then
        local bg = frame:CreateTexture(nil, "BACKGROUND")
        bg:SetTexture(self.texture.blank)
        bg:SetAllPoints(frame)
        bg:SetVertexColor(0, 0, 0, 0)
        frame.fgFill = stubObject()
        frame.fgFill.pieces = { bg }
    elseif (radius and radius <= 4) then
        -- Small controls: a dark fill and a 1px line.
        local fill = frame:CreateTexture(nil, "BACKGROUND")
        fill:SetTexture(self.texture.blank)
        fill:SetAllPoints(frame)
        fill:SetVertexColor(unpackColor(pal.inset))
        frame.fgFill = fillObject(fill)
        frame.fgEdge = thinBorder(frame, pal.borderSubtle)
    else
        -- panel / inset / flat: the tooltip border round a dark box.
        b = classicBackdrop(frame, CLASSIC.tipEdge, CLASSIC_TIP_EDGE, self.texture.blank, 3, 1)
        if b then
            local c = (v == "panel") and pal.panelBottom or pal.inset
            b:SetBackdropColor(c[1], c[2], c[3], (v == "flat") and 0.7 or 1)
            b:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
        end
    end
    if b then
        frame.fgClassicBackdrop = b
        if not frame.fgFill then frame.fgFill = classicFillObject(b) end
        frame.fgEdge = classicEdgeObject(b)
        if v ~= "window" and v ~= "dialog" and v ~= "menu" and v ~= "hud" then
            -- The boxes take colours as given (their fill is plain).
            frame.fgFill = { pieces = {}, SetShown = function(_, s) b:SetShown(s) end,
                SetColor = function(_, c) if c then b:SetBackdropColor(c[1], c[2], c[3], c[4] or 1) end end }
        end
    elseif not frame.fgFill then
        frame.fgFill = stubObject()
    end
    frame.fgEdge = frame.fgEdge or stubObject()
    frame.fgRadius = 0
    frame.fgLook = "blizzard"
    frame.fgSkin = look or self.look
    frame.fgBackground = {
        SetVertexColor = function(_, r, g, bb, a)
            if frame.fgFill then frame.fgFill:SetColor({ r, g, bb, a }) end
        end,
    }
    return frame
end

--- The Blizzard version of M:CreatePanel. Variants:
---   window  compact metal frame over dark stone (content: M.metrics insets)
---   dialog  the Escape-menu diamond frame over dark dialog fill
---   menu    the dropdown list background
---   hud     a tooltip-style frame (on-screen panels)
---   panel   an inset box (Blizzard's InsetFrameTemplate edge), dark fill
---   inset   the same for controls; radius <= 4 gets a 1px edge instead
---   flat    the same, lighter
---   header / footer   nothing: they sit on the window's stone
function M:BlizzardPanel(frame, variant, radius, look, opts)
    if self:IsClassic(look) then return self:ClassicPanel(frame, variant, radius, look, opts) end
    local pal = self:Palette(look)
    local v = variant or "panel"
    local k = self.BLIZZARD_BORDER_SCALE
    opts = opts or {}

    if v == "window" or v == "dialog" then
        local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -6)
        local m = lookMetrics("blizzard")
        if v == "window" then
            bg:SetTexture(ART.rock, "REPEAT", "REPEAT")
            bg:SetHorizTile(true)
            bg:SetVertTile(true)
            bg:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -(opts.inside and (m.titleH + m.outset) or m.titleH))
            bg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
            if self:AtlasOK("_UI-Frame-TopTileStreaks") then
                local streak = frame:CreateTexture(nil, "BACKGROUND", nil, -5)
                streak:SetAtlas("_UI-Frame-TopTileStreaks", false)
                streak:SetHorizTile(true)
                streak:SetHeight(math.floor(43 * k + 0.5))
                streak:SetPoint("TOPLEFT", bg, "TOPLEFT", 0, 0)
                streak:SetPoint("TOPRIGHT", bg, "TOPRIGHT", 0, 0)
                frame.fgStreak = streak
            end
        else
            bg:SetTexture(ART.dialog, "REPEAT", "REPEAT")
            bg:SetHorizTile(true)
            bg:SetVertTile(true)
            bg:SetPoint("TOPLEFT", frame, "TOPLEFT", 7 * k, -7 * k)
            bg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -7 * k, 7 * k)
        end

        -- The border lives on a child drawn at the skin's size: anchors are
        -- screen space, so it covers the same rectangle while its pieces
        -- and their offsets shrink. It sits above the window's content,
        -- as Blizzard's does, and takes no mouse.
        local border = CreateFrame("Frame", nil, frame)
        border:SetAllPoints(frame)
        border:SetScale(k)
        local function relevel() border:SetFrameLevel(frame:GetFrameLevel() + 20) end
        relevel()
        frame:HookScript("OnShow", relevel)
        local slice = self:BlizzardSlice(border, (v == "window") and SLICES.metal or SLICES.dialog,
            "OVERLAY", nil, opts.inside)
        frame.fgBlizzardBorder = border
        frame.fgFill = artFillObject(bg)
        frame.fgEdge = artEdgeObject(slice.all)
        frame.fgRadius = 0

    elseif v == "menu" then
        local bg = frame:CreateTexture(nil, "BACKGROUND")
        if self:AtlasOK("common-dropdown-bg") then
            bg:SetAtlas("common-dropdown-bg", false)
            bg:SetPoint("TOPLEFT", frame, "TOPLEFT", -10, 3)
            bg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 10, -3)
            bg:SetAlpha(0.925)
            frame.fgFill = artFillObject(bg)
            frame.fgEdge = stubObject()
        else
            bg:SetTexture(self.texture.blank)
            bg:SetAllPoints(frame)
            bg:SetVertexColor(0.05, 0.05, 0.05, 0.95)
            frame.fgFill = fillObject(bg)
            frame.fgEdge = thinBorder(frame, pal.border)
        end
        frame.fgRadius = 0

    elseif v == "hud" then
        local slice = self:BlizzardSlice(frame, SLICES.tooltip, "BORDER")
        local center = slice.Center
        center:SetVertexColor(0.05, 0.05, 0.06, 0.88)
        frame.fgFill = fillObject(center)
        frame.fgEdge = artEdgeObject(slice.all)
        frame.fgRadius = 0

    elseif v == "header" or v == "footer" then
        local bg = frame:CreateTexture(nil, "BACKGROUND")
        bg:SetTexture(self.texture.blank)
        bg:SetAllPoints(frame)
        bg:SetVertexColor(0, 0, 0, 0)
        frame.fgFill = stubObject()
        frame.fgFill.pieces = { bg }
        frame.fgRadius = 0

    else
        -- panel / inset / flat
        local fillColor = (v == "panel" and pal.panelBottom) or pal.inset
        local fill = frame:CreateTexture(nil, "BACKGROUND")
        fill:SetTexture(self.texture.blank)
        fill:SetAllPoints(frame)
        local c = fillColor
        if v == "flat" then c = { c[1], c[2], c[3], 0.7 } end
        fill:SetVertexColor(unpackColor(c))
        frame.fgFill = fillObject(fill)
        if (radius and radius <= 4) or not self:AtlasOK("UI-Frame-InnerTopLeft") then
            frame.fgEdge = thinBorder(frame, pal.borderSubtle)
        else
            local slice = self:BlizzardSlice(frame, SLICES.inner, "BORDER", -5)
            frame.fgEdge = artEdgeObject(slice.all)
        end
        frame.fgRadius = 0
    end

    -- fgLook marks the drawing family ("built with Blizzard art", which
    -- widgets test); fgSkin the skin itself, for colour toning.
    frame.fgLook = "blizzard"
    frame.fgSkin = look or self.look
    frame.fgBackground = {
        SetVertexColor = function(_, r, g, b, a)
            if frame.fgFill then frame.fgFill:SetColor({ r, g, b, a }) end
        end,
    }
    return frame
end

--- The window's title in Blizzard's title strip (gold, centred). Returns
--- the font string, or nil in the ForeverForge skin (its windows carry
--- their titles in their own headers).
function M:WindowTitle(frame, text, look)
    if not self:IsBlizzard(look) then return nil end
    if self:IsClassic(look) then return self:ClassicTitle(frame, text, look) end
    local fs = frame.fgTitle
    if not fs then
        -- On its own layer above the metal (the title strip is part of it),
        -- at the window's scale rather than the border's.
        local layer = CreateFrame("Frame", nil, frame)
        layer:SetAllPoints(frame)
        local border = frame.fgBlizzardBorder
        local function relevel()
            layer:SetFrameLevel((border and border:GetFrameLevel() or frame:GetFrameLevel()) + 1)
        end
        relevel()
        frame:HookScript("OnShow", relevel)
        fs = layer:CreateFontString(nil, "OVERLAY")
        self:ApplyFont(fs, "display", 12, nil, look)
        fs:SetTextColor(unpackColor(self:Palette(look).title))
        local m = lookMetrics("blizzard")
        fs:SetPoint("TOP", frame, "TOP", 0, -math.max(1, math.floor((m.titleH - 12) / 2)))
        fs:SetPoint("LEFT", frame, "LEFT", 40, 0)
        fs:SetPoint("RIGHT", frame, "RIGHT", -40, 0)
        fs:SetJustifyH("CENTER")
        fs:SetWordWrap(false)
        frame.fgTitle = fs
    end
    fs:SetText(text or "")
    return fs
end

--- Original WoW's gold title banner over the window's top edge, sized to
--- the title.
function M:ClassicTitle(frame, text, look)
    local fs = frame.fgTitle
    if not fs then
        local layer = CreateFrame("Frame", nil, frame)
        layer:SetAllPoints(frame)
        local function relevel() layer:SetFrameLevel(frame:GetFrameLevel() + 20) end
        relevel()
        frame:HookScript("OnShow", relevel)
        local banner = layer:CreateTexture(nil, "ARTWORK")
        banner:SetTexture(CLASSIC.header)
        banner:SetTexCoord(0, 1, 0, 1)
        banner:SetPoint("TOP", frame, "TOP", 0, 10)
        banner:SetHeight(46)
        frame.fgTitleBanner = banner
        fs = layer:CreateFontString(nil, "OVERLAY")
        self:ApplyFont(fs, "display", 12, nil, look)
        fs:SetTextColor(unpackColor(self:Palette(look).title))
        fs:SetPoint("TOP", banner, "TOP", 0, -10)
        fs:SetJustifyH("CENTER")
        fs:SetWordWrap(false)
        frame.fgTitle = fs
    end
    fs:SetText(text or "")
    local w = (fs.GetStringWidth and fs:GetStringWidth()) or 0
    if frame.fgTitleBanner then frame.fgTitleBanner:SetWidth(math.max(150, w + 110)) end
    return fs
end

--- An atlas's own size (width, height), or nil when the client can't say.
local function atlasSize(name)
    local get = C_Texture and C_Texture.GetAtlasInfo
    if not get then return nil end
    local ok, info = pcall(get, name)
    if ok and info and tonumber(info.width) and tonumber(info.height) then return info.width, info.height end
    return nil
end

--- A Blizzard section-header bar (the Settings / Reputation list header)
--- under a frame's content. Returns { left, middle, right } or nil in the
--- ForeverForge skin. `tint` = optional colour to wash it with.
--- `opts.plain` = a heading that doesn't fold. Blizzard's right end carries
--- the section's +/- sign, so a plain bar ends in its left end mirrored,
--- and both ends keep their shape at the frame's height (our headings are
--- slimmer than the art). Without it the right end is Blizzard's, which
--- a caller can swap for "Options_ListExpand_Right_Expanded" (folding).
function M:HeaderBar(frame, look, tint, opts)
    if not self:IsBlizzard(look) then return nil end
    -- WoW Classic: plain headings (settings sections, Tips) are original
    -- WoW's; list headings that fold (LFG board, Macros, Training, quest
    -- log) keep the game's list-header bar with its +/- end, as in WoW
    -- Forever - the user liked those better (10-02).
    if self:IsClassic(look) and opts and opts.plain then
        -- Original WoW's option headings: a dark band with the dialog
        -- box's gold divider under it (a plain gold rule if the client
        -- lacks it). The divider's line sits in the middle of its art, so
        -- the art straddles the band's bottom edge.
        local band = frame:CreateTexture(nil, "BACKGROUND")
        band:SetTexture(self.texture.blank)
        band:SetAllPoints(frame)
        band:SetVertexColor(0.12, 0.10, 0.04, 0.75)
        local rule = frame:CreateTexture(nil, "BORDER")
        if self:FileOK(CLASSIC.divider) ~= false then
            rule:SetTexture(CLASSIC.divider)
            rule:SetTexCoord(0, 0.75390625, 0, 0.5)
            rule:SetHeight(10)
            rule:SetPoint("LEFT", frame, "BOTTOMLEFT", -2, 0)
            rule:SetPoint("RIGHT", frame, "BOTTOMRIGHT", 2, 0)
            rule:SetVertexColor(1, 1, 1, 1)
        else
            rule:SetTexture(self.texture.blank)
            rule:SetHeight(1)
            rule:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
            rule:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
            rule:SetVertexColor(0.8, 0.65, 0.2, 0.9)
        end
        local all = { band, rule }
        if tint then band:SetVertexColor(tint[1] * 0.3, tint[2] * 0.3, tint[3] * 0.3, 0.75) end
        -- right == left: this bar has no +/- end piece. Callers that fold
        -- (LFG board, Macros) check exactly that before swapping the right
        -- piece's art for Blizzard's expand button - handed the gold rule,
        -- they stretched that button across the whole row (10-02).
        return { left = band, middle = band, right = band, rule = rule, all = all }
    end
    if not self:AtlasOK("Options_ListExpand_Left") then
        local t = frame:CreateTexture(nil, "BACKGROUND")
        t:SetTexture(self.texture.blank)
        t:SetAllPoints(frame)
        t:SetVertexColor(0.12, 0.10, 0.08, 0.9)
        return { left = t, middle = t, right = t, all = { t } }
    end
    local plain = opts and opts.plain
    local l = frame:CreateTexture(nil, "BACKGROUND")
    l:SetAtlas("Options_ListExpand_Left", true)
    l:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    l:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    local r = frame:CreateTexture(nil, "BACKGROUND")
    if plain then
        -- Coordinates set before the atlas apply inside it (Blizzard's
        -- NineSlice mirrors its corners this way): flipped left to right.
        r:SetTexCoord(1, 0, 0, 1)
        r:SetAtlas("Options_ListExpand_Left", true)
    else
        r:SetAtlas("Options_ListExpand_Right", true)
    end
    r:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    r:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    local mid = frame:CreateTexture(nil, "BACKGROUND")
    mid:SetAtlas("_Options_ListExpand_Middle", false)
    mid:SetPoint("TOPLEFT", l, "TOPRIGHT", 0, 0)
    mid:SetPoint("BOTTOMRIGHT", r, "BOTTOMLEFT", 0, 0)
    if plain then
        local w, h = atlasSize("Options_ListExpand_Left")
        if w and h and h > 0 then
            local function fit()
                local fh = frame:GetHeight() or 0
                if fh > 0 then
                    local cw = math.max(1, math.floor(w * fh / h + 0.5))
                    l:SetWidth(cw)
                    r:SetWidth(cw)
                end
            end
            fit()
            frame:HookScript("OnSizeChanged", fit)
        end
    end
    local all = { l, mid, r }
    -- List headings (not plain): the window's brown stone inside the bar,
    -- from just inside its left edge to the +/- end (which keeps the game's
    -- own dark button).
    if not plain then
        local stone = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
        if self:IsClassic(look) and self:FileOK(CLASSIC.parchment) ~= false then
            -- WoW Classic: its window parchment instead, shaded the same
            -- (a thin strip of it, so it isn't squashed into the bar).
            stone:SetTexture(CLASSIC.parchment)
            stone:SetTexCoord(0, 1, 0.45, 0.52)
            stone:SetVertexColor(CLASSIC_SHADE, CLASSIC_SHADE, CLASSIC_SHADE, 1)
        else
            stone:SetTexture(ART.rock, "REPEAT", "REPEAT")
            stone:SetHorizTile(true)
            stone:SetVertTile(true)
        end
        stone:SetPoint("TOPLEFT", frame, "TOPLEFT", 2, -2)
        stone:SetPoint("BOTTOMRIGHT", r, "BOTTOMLEFT", 0, 2)
        all[#all + 1] = stone
    end
    if tint then tintAll(all, tint[1], tint[2], tint[3], 1) end
    return { left = l, middle = mid, right = r, all = all }
end

--- Turn a flat highlight texture (a row's hover or selected wash) into
--- Blizzard's list highlight. Returns true when it did (Blizzard skin).
function M:RowHighlight(tex, look)
    if not self:IsBlizzard(look) then return false end
    tex:SetTexture(ART.rowHighlight)
    tex:SetTexCoord(0, 1, 0, 1)
    tex:SetBlendMode("ADD")
    tex:SetVertexColor(1, 1, 1, 0.9)
    return true
end

--- Every other line of a list: a faint band on even lines (palette role
--- rowStripe: ForeverForge's 1, 1, 1, 0.025 as the lists always had), none
--- on odd ones. `tex` is the line's own BACKGROUND texture, set to fill it.
--- Returns true when the band shows.
function M:RowStripe(tex, index, look)
    if not tex then return false end
    local on = (index or 1) % 2 == 0
    local c = self:Palette(look).rowStripe or EXTRA_ROLES.rowStripe
    tex:SetTexture(self.texture.blank)
    tex:SetVertexColor(c[1], c[2], c[3], on and (c[4] or 0.025) or 0)
    return on
end

--- r, g, b for a tooltip line. `role` is a palette role name (tipTitle,
--- tipBody, tipAccent, tipMuted, tipNote, tipHint, tipBad, tipWarn, text,
--- amber, danger, green...; default tipBody), or a ForeverForge colour
--- ({ r, g, b } or { r =, g =, b = }) - as is in ForeverForge's skin,
--- toned in the others (teal and slate to the skin's; reds keep their hue).
function M:TipRGB(role, look)
    if type(role) == "table" then
        return self:ToneTip(role[1] or role.r or 1, role[2] or role.g or 1, role[3] or role.b or 1, look)
    end
    local P = self:Palette(look)
    local c = P[role or "tipBody"] or P.tipBody
    return c[1], c[2], c[3]
end

--- One tooltip line in a colour by meaning (see M:TipRGB for `role`).
--- tooltip = GameTooltip when nil; wrap as GameTooltip:AddLine's.
---   M:TipLine(nil, "Click to buy it.", "tipHint")
function M:TipLine(tooltip, text, role, wrap)
    tooltip = tooltip or GameTooltip
    if not (tooltip and tooltip.AddLine) then return end
    local r, g, b = self:TipRGB(role)
    if wrap ~= nil then
        tooltip:AddLine(text, r, g, b, wrap)
    else
        tooltip:AddLine(text, r, g, b)
    end
end

--- An empty item slot's background: Blizzard's bag slot, or ForeverForge's
--- rounded fill. `tex` is the slot's own texture.
function M:SlotBackground(tex, look)
    if self:IsClassic(look) and self:FileOK(CLASSIC.emptySlot) ~= false then
        -- Original WoW's empty slot. Blizzard draws the 64px art at
        -- TOPLEFT -13, 13 round a 37px button: these coordinates are the
        -- part that lies under the button.
        tex:SetTexture(CLASSIC.emptySlot)
        tex:SetTexCoord(13 / 64, 50 / 64, 13 / 64, 50 / 64)
        tex:SetVertexColor(1, 1, 1, 1)
        return true
    end
    if self:IsBlizzard(look) and self:AtlasOK("bags-item-slot64") then
        tex:SetAtlas("bags-item-slot64", false)
        tex:SetVertexColor(1, 1, 1, 1)
        return true
    end
    tex:SetTexture(self.texture.slotFill)
    tex:SetVertexColor(unpackColor(self:Palette(look).slotEmpty))
    return false
end

-- Atlases the Blizzard skin can't do without; a client missing any of
-- them falls back to ForeverForge's look (with a note in chat).
local REQUIRED_ART = {
    "UI-Frame-Metal-CornerTopLeft", "_UI-Frame-Metal-EdgeTop", "!UI-Frame-Metal-EdgeLeft",
}
-- Atlases the widgets use; a missing one only loses that widget's art.
local WIDGET_ART = {
    "UI-Frame-InnerTopLeft", "common-dropdown-bg", "common-dropdown-a-button",
    "common-dropdown-textholder", "checkbox-minimal", "checkmark-minimal",
    "Minimal_SliderBar_Left", "Minimal_SliderBar_Button", "Minimal_SliderBar_Button_Left",
    "RedButton-Exit", "Options_ListExpand_Left", "Options_ListExpand_Right", "_Options_ListExpand_Middle",
    "Options_List_Hover", "Options_List_Active", "bags-item-slot64",
    "common-search-border-left", "common-search-magnifyingglass", "Tooltip-NineSlice-CornerTopLeft",
    "UI-Frame-DiamondMetal-CornerTopLeft", "_UI-Frame-TopTileStreaks",
}

--- Which Blizzard atlases this client is missing (for /forge skin).
function M:MissingArt()
    local out = {}
    for _, list in ipairs({ REQUIRED_ART, WIDGET_ART }) do
        for _, name in ipairs(list) do
            if not self:AtlasOK(name) then out[#out + 1] = name end
        end
    end
    return out
end

--- Switch the whole suite to a skin. Called once, at core ADDON_LOADED,
--- before any module loads; the skin never changes mid-session.
function M:ApplyLook(key)
    if not self.skins[key] then key = "forge" end
    if self:IsBlizzard(key) then
        for _, name in ipairs(REQUIRED_ART) do
            if not self:AtlasOK(name) then
                self.lookFailed = name
                key = "forge"
                break
            end
        end
    end
    self.look = key
    self.metrics = lookMetrics(key)
    local pal = self.palettes[key]
    for role, v in pairs(pal) do
        local c = self.color[role]
        if c then
            c[1], c[2], c[3], c[4] = v[1], v[2], v[3], v[4] or 1
        else
            self.color[role] = { v[1], v[2], v[3], v[4] or 1 }
        end
    end
    local def = self.skins[key]
    if def.gameQuality then
        -- The game's own quality colours on the borders (ours are
        -- brightened for the dark slate).
        for q, c in pairs(self.qualityBorder) do
            local src = self.quality[q]
            if src then c[1], c[2], c[3] = src[1], src[2], src[3] end
        end
        for q, c in pairs(self.qualityGlow) do
            local b = self.qualityBorder[q]
            if b then c[1], c[2], c[3] = b[1], b[2], b[3] end
        end
    end
    -- The skin's fonts (Blizzard: numbers in Arial Narrow like the game's)
    -- and corner sizes.
    for role, path in pairs(def.fonts or {}) do self.font[role] = path end
    for k, v in pairs(def.radius or {}) do self.radius[k] = v end
    return key
end

--- High contrast (Grymfyre 11-11: "gray-on-black lower contrast" is hard
--- to read): the grey and dim text roles of the skin in use move most of
--- the way to its main text colour, and the dark backgrounds a little
--- darker. Called once at load, after ApplyLook; holds until the next
--- reload. Accent, quality and warning colours are left alone.
M.CONTRAST_ROLES = {
    textMuted = 0.55, textDim = 0.6, textFaint = 0.6,
    tipMuted = 0.6, tipNote = 0.6, borderSubtle = 0.35, divider = 0.3,
}
function M:ApplyContrast()
    local text = self.color.text
    if not text then return end
    local base = (self.color.tipBody and self:IsBlizzard()) and self.color.tipTitle or text
    for role, k in pairs(self.CONTRAST_ROLES) do
        local c = self.color[role]
        if c then
            local to = (role == "tipMuted" or role == "tipNote") and base or text
            if role == "borderSubtle" or role == "divider" then to = self.color.border or text end
            for i = 1, 3 do c[i] = c[i] + ((to[i] or 1) - c[i]) * k end
        end
    end
    for _, role in ipairs({ "backdrop", "panel", "panelTop", "panelBottom", "inset" }) do
        local c = self.color[role]
        if c then for i = 1, 3 do c[i] = c[i] * 0.8 end end
    end
    self.highContrast = true
end

--- Nine-slice a rounded texture across a frame.
--- @param corners "all" | "top" | "bottom" | "none" - which corners stay round
--- @return a table of textures with :SetColor()
function M:NineSlice(frame, file, radius, color, layer, sublevel, corners)
    layer = layer or "BACKGROUND"
    corners = corners or "all"
    local r = radius

    local pieces = {}
    local function piece(l, rr, t, b)
        local tex = frame:CreateTexture(nil, layer, nil, sublevel)
        tex:SetTexture(file)
        tex:SetTexCoord(l, rr, t, b)
        pieces[#pieces + 1] = tex
        return tex
    end

    local C = CORNER
    local tl = piece(0, C, 0, C)
    tl:SetSize(r, r)
    tl:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)

    local tr = piece(1 - C, 1, 0, C)
    tr:SetSize(r, r)
    tr:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)

    local bl = piece(0, C, 1 - C, 1)
    bl:SetSize(r, r)
    bl:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)

    local br = piece(1 - C, 1, 1 - C, 1)
    br:SetSize(r, r)
    br:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)

    local top = piece(C, 1 - C, 0, C)
    top:SetPoint("TOPLEFT", tl, "TOPRIGHT", 0, 0)
    top:SetPoint("BOTTOMRIGHT", tr, "BOTTOMLEFT", 0, 0)

    local bottom = piece(C, 1 - C, 1 - C, 1)
    bottom:SetPoint("TOPLEFT", bl, "TOPRIGHT", 0, 0)
    bottom:SetPoint("BOTTOMRIGHT", br, "BOTTOMLEFT", 0, 0)

    local left = piece(0, C, C, 1 - C)
    left:SetPoint("TOPLEFT", tl, "BOTTOMLEFT", 0, 0)
    left:SetPoint("BOTTOMRIGHT", bl, "TOPRIGHT", 0, 0)

    local right = piece(1 - C, 1, C, 1 - C)
    right:SetPoint("TOPLEFT", tr, "BOTTOMLEFT", 0, 0)
    right:SetPoint("BOTTOMRIGHT", br, "TOPRIGHT", 0, 0)

    local centre = piece(C, 1 - C, C, 1 - C)
    centre:SetPoint("TOPLEFT", tl, "BOTTOMRIGHT", 0, 0)
    centre:SetPoint("BOTTOMRIGHT", br, "TOPLEFT", 0, 0)

    -- Square off the corners we do not want rounded. A header sits inside a
    -- rounded window: its top corners follow the window, its bottom two must
    -- be square or they cut notches into the body.
    local function squareOff(point)
        local patch = frame:CreateTexture(nil, layer, nil, (sublevel or 0) + 1)
        patch:SetTexture(M.texture.blank)
        patch:SetSize(r, r)
        patch:SetPoint(point, frame, point, 0, 0)
        pieces[#pieces + 1] = patch
        return patch
    end

    if corners == "top" then
        squareOff("BOTTOMLEFT"); squareOff("BOTTOMRIGHT")
    elseif corners == "bottom" then
        squareOff("TOPLEFT"); squareOff("TOPRIGHT")
    elseif corners == "none" then
        squareOff("TOPLEFT"); squareOff("TOPRIGHT")
        squareOff("BOTTOMLEFT"); squareOff("BOTTOMRIGHT")
    end

    local slice = { pieces = pieces }
    function slice:SetColor(c)
        for _, tex in ipairs(pieces) do tex:SetVertexColor(unpackColor(c)) end
    end
    function slice:SetShown(shown)
        for _, tex in ipairs(pieces) do tex:SetShown(shown) end
    end
    slice:SetColor(color)

    return slice
end

local VARIANTS = {
    window = { fill = "panel",        edge = "border",       radius = "window" },
    panel  = { fill = "panelBottom",  edge = "borderSubtle", radius = "panel" },
    inset  = { fill = "inset",        edge = "border",       radius = "control" },
    header = { fill = "header",       edge = nil,            radius = "window", corners = "top" },
    footer = { fill = "inset",        edge = nil,            radius = "window", corners = "bottom" },
    flat   = { fill = "inset",        edge = "borderSubtle", radius = "control", corners = "none" },
    -- Added with the skins, so popups can name what they are. In this skin
    -- they draw exactly what callers built by hand before: a window with
    -- an accent edge (menus), a window (dialogs), a panel (on-screen HUD).
    menu   = { fill = "panel",        edge = "accent",       radius = "window" },
    dialog = { fill = "panel",        edge = "border",       radius = "window" },
    hud    = { fill = "panelBottom",  edge = "borderSubtle", radius = "panel" },
}

-- A forge-family skin's window effects (def.effects). Nothing for skins
-- without them, so ForeverForge draws exactly as before.
local function gradient(tex, orientation, a, b)
    if not (tex.SetGradient and CreateColor) then return false end
    return pcall(tex.SetGradient, tex, orientation,
        CreateColor(a[1], a[2], a[3], a[4] or 1), CreateColor(b[1], b[2], b[3], b[4] or 1))
end

local function applyEffects(self, frame, variant, radius, look)
    local fx = self:Skin(look).effects
    if not fx or not (variant == "window" or variant == "dialog" or variant == "menu") then return end
    local inset = math.floor(radius * 0.5)
    if fx.sheen then
        local c = fx.sheen.color
        local t = frame:CreateTexture(nil, "BACKGROUND", nil, 2)
        t:SetTexture(self.texture.blank)
        t:SetPoint("TOPLEFT", frame, "TOPLEFT", inset, -1)
        t:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -inset, -1)
        t:SetHeight(fx.sheen.height or 60)
        -- Vertical: first colour at the bottom, second at the top.
        if not gradient(t, "VERTICAL", { c[1], c[2], c[3], 0 }, c) then t:Hide() end
        frame.fgSheen = t
    end
    if fx.topLine then
        local l = fx.topLine
        local t = frame:CreateTexture(nil, "BORDER", nil, 2)
        t:SetTexture(self.texture.blank)
        t:SetPoint("TOPLEFT", frame, "TOPLEFT", radius, 0)
        t:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -radius, 0)
        t:SetHeight(l.height or 2)
        if not gradient(t, "HORIZONTAL", l.from, l.to) then t:SetVertexColor(unpackColor(l.from)) end
        frame.fgTopLine = t
    end
    if fx.glow then
        local g, size = fx.glow, fx.glow.size or 16
        local host = CreateFrame("Frame", nil, frame)
        host:SetPoint("TOPLEFT", frame, "TOPLEFT", -size, size)
        host:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", size, -size)
        local function relevel() host:SetFrameLevel(math.max(0, frame:GetFrameLevel() - 1)) end
        relevel()
        frame:HookScript("OnShow", relevel)
        host:EnableMouse(false)
        local slice = self:NineSlice(host, self.texture.panelGlow, size, g.color, "BACKGROUND", -8)
        for _, t in ipairs(slice.pieces) do t:SetBlendMode("ADD") end
        frame.fgGlow = host
    end
end

--- A window's title bar covers the top of the window: in a skin with window
--- effects, keep them showing through it - the bar's fill thinned so the
--- sheen glows under it, and the top rule drawn again on the bar, above
--- its fill. Nothing in skins without effects. Returns true when it did.
function M:TitleBarEffects(window, bar, look)
    local fx = self:Skin(look).effects
    if not fx or not window or not bar then return false end
    if fx.sheen and bar.fgFill then
        local c = self:Palette(look).header or self.color.header
        bar.fgFill:SetColor({ c[1], c[2], c[3], 0.55 })
    end
    if fx.topLine and window.fgTopLine then
        local l = fx.topLine
        local r = window.fgRadius or 0
        local t = bar:CreateTexture(nil, "OVERLAY", nil, 2)
        t:SetTexture(self.texture.blank)
        t:SetPoint("TOPLEFT", window, "TOPLEFT", r, 0)
        t:SetPoint("TOPRIGHT", window, "TOPRIGHT", -r, 0)
        t:SetHeight(l.height or 2)
        if not gradient(t, "HORIZONTAL", l.from, l.to) then t:SetVertexColor(unpackColor(l.from)) end
        bar.fgTopLine = t
    end
    return true
end

--- Build the suite's panel look on a frame.
--- @param look  optional skin ("forge" / "blizzard"); default the suite's
--- @param opts  optional { inside = true }: Blizzard window art kept inside
---              the frame (for hosts that clip their children)
function M:CreatePanel(frame, variant, overrideRadius, look, opts)
    if self:IsBlizzard(look) then
        return self:BlizzardPanel(frame, variant, overrideRadius, look, opts)
    end
    local pal = self:Palette(look)
    local v = VARIANTS[variant or "panel"] or VARIANTS.panel
    -- Another skin than the suite's (the UI module's own pick): its corner
    -- sizes, or ForeverForge's.
    local other = look and look ~= self.look
    local radii = other and (self:Skin(look).radius or FORGE_RADIUS) or self.radius
    local radius = overrideRadius or radii[v.radius] or 10

    local fillColor = pal[v.fill] or pal.panelBottom
    frame.fgFill = self:NineSlice(frame, self.texture.panelFill, radius,
        fillColor, "BACKGROUND", 0, v.corners)

    if v.edge then
        frame.fgEdge = self:NineSlice(frame, self.texture.panelEdge, radius,
            pal[v.edge] or pal.border, "BORDER", 0, v.corners)
    end

    frame.fgRadius = radius
    frame.fgSkin = look or self.look
    applyEffects(self, frame, variant or "panel", radius, look)
    -- Kept for callers written against the old flat-texture panel.
    frame.fgBackground = {
        SetVertexColor = function(_, r, g, b, a)
            frame.fgFill:SetColor({ r, g, b, a })
        end,
    }

    return frame
end

--- Recolour a panel's edge. In the Blizzard skin the colour is toned
--- (ForeverForge teal -> gold) and a dark one leaves the art as drawn; pass
--- raw = true for a colour the player picked.
function M:SetPanelBorderColor(frame, color, raw)
    if not frame.fgEdge then return end
    if frame.fgSkin and toneOf(frame.fgSkin) and not raw and color then color = self:Tone(color, frame.fgSkin) end
    frame.fgEdge:SetColor(color)
end

--- Recolour a panel's fill (toned in the Blizzard skin; raw = as given).
function M:SetPanelFillColor(frame, color, raw)
    if not frame.fgFill then return end
    if frame.fgSkin and toneOf(frame.fgSkin) and not raw and color then color = self:Tone(color, frame.fgSkin) end
    frame.fgFill:SetColor(color)
end

-- The ForeverForge fonts: what a skin without its own uses for a role.
local FORGE_FONT = { display = M.font.display, body = M.font.body, mono = M.font.mono }

--- THE GLOBAL FONT (xseta 11-24, Walord OK 11-25: one readable font -
--- Lexend, say - without swapping files after every update): Settings »
--- Core » General » "Font in every window", a SharedMedia font name, or
--- nil for each skin's own fonts. Every ForeverForge window and the UI
--- module's frames use it; it takes hold after a reload.
function F.GlobalFontName()
    local C = F.Config
    local s = C and C.GetStore and C:GetStore("core")
    if not s then return nil end
    local ok, v = pcall(s.Get, s, "general.font")
    if ok and type(v) == "string" and v ~= "" and v ~= "__inherit" then return v end
    return nil
end

--- Its font file, or nil (none picked, or the font isn't installed).
function F.GlobalFontPath()
    local name = F.GlobalFontName()
    if not name then return nil end
    -- Only a font SharedMedia really has: an addon that registered it went
    -- away, so the skin's own font, never the first one in the list.
    local lsm = M.LSM
    if lsm then
        local ok, path = pcall(lsm.Fetch, lsm, "font", name, true)
        if ok and path then return path end
    end
    local aliases = F.Defaults and F.Defaults.fontAliases
    if aliases and aliases[name] then return M:Fetch("font", name) end
    return nil
end

--- A skin's font file for a role ("display", "body", "mono") - or the
--- global font when one is picked.
local function fontFor(look, role)
    local global = F.GlobalFontPath and F.GlobalFontPath()
    if global then return global end
    role = role or "body"
    local def = M.skins[look or M.look]
    return (def and def.fonts and def.fonts[role]) or FORGE_FONT[role] or M.font.fallback
end
function M:FontFor(role, look) return fontFor(look, role) end

--- Text size (Waywatcher 11-22: "I play further from the screen"): one
--- multiplier on every font size the suite sets, kept in core
--- general.textSize (percent; Core/Scale.lua F.TextSize). Window sizes
--- don't change. M.textScale is 1 (Normal) unless it was picked.
M.textScale = 1
M.TEXT_SCALE_MIN, M.TEXT_SCALE_MAX = 0.8, 1.75

-- Every font string sized here, with the size it was asked for (after the
-- skin's bumps) and the size it got: a new text size resizes them all at
-- once. Weak keys - a thrown-away font string just drops out.
local fontRecs = setmetatable({}, { __mode = "k" })
M.fontRecs = fontRecs   -- for the tests
local function remember(fs, base, got)
    local r = fontRecs[fs]
    if r then r.base, r.size = base, got else fontRecs[fs] = { base = base, size = got } end
end

--- A font size at the current text size (whole points; exactly the size
--- itself at Normal). For text the suite sizes without ApplyFont.
function M:TextSize(size)
    local k = self.textScale or 1
    if not size or k == 1 then return size end
    return math.max(1, math.floor(size * k + 0.5))
end

--- Apply a theme font to a FontString.
--- Most skins: small text (11 and under) gets an outline. Skins with
--- textShadow (Blizzard): a drop shadow like the game's. A skin's monoBump
--- adds to number sizes (Arial Narrow reads a size smaller). The size is
--- then multiplied by the text size (M:TextSize); the outline rule reads
--- the size before that, so bigger text keeps the same look.
function M:ApplyFont(fs, role, size, flags, look)
    local def = self:Skin(look)
    if def.textShadow then
        local path = fontFor(look, role)
        size = size or self.fontSize.body
        if role == "mono" and def.monoBump then size = size + def.monoBump end
        size = size + (def.sizeBump and def.sizeBump[role or "body"] or 0)
        flags = flags or ""
        local got = self:TextSize(size)
        if not fs:SetFont(path, got, flags) then
            fs:SetFont(self.font.fallback, got, flags)
        end
        if not flags:find("OUTLINE") and fs.SetShadowOffset then
            fs:SetShadowOffset(1, -1)
            fs:SetShadowColor(0, 0, 0, 1)
        end
        remember(fs, size, got)
        return fs
    end
    local path = fontFor(look, role)
    size = size or self.fontSize.body
    if role == "mono" and def.monoBump then size = size + def.monoBump end
    size = size + (def.sizeBump and def.sizeBump[role or "body"] or 0)
    if flags == nil and size <= 11 then flags = "OUTLINE" end
    local got = self:TextSize(size)
    if not fs:SetFont(path, got, flags or "") then
        fs:SetFont(self.font.fallback, got, flags or "")
    end
    remember(fs, size, got)
    return fs
end

--- Change the text size (a multiplier, 1 = Normal) and resize, in place,
--- every font string ApplyFont has sized. Only the size changes: each keeps
--- the font and outline it has now (a module may have put its own font on
--- after ApplyFont). One that's been given another size since (its own
--- code took it over) is left alone. Returns true when the size changed.
function M:SetTextScale(k)
    k = tonumber(k) or 1
    k = math.max(self.TEXT_SCALE_MIN, math.min(self.TEXT_SCALE_MAX, k))
    if math.abs(k - 1) < 0.001 then k = 1 end
    if math.abs(k - (self.textScale or 1)) < 0.001 then return false end
    self.textScale = k
    for fs, rec in pairs(fontRecs) do
        local ok, path, cur, flags = pcall(fs.GetFont, fs)
        if ok and path and cur and math.abs(cur - rec.size) < 0.6 then
            local want = self:TextSize(rec.base)
            if want ~= cur then
                pcall(fs.SetFont, fs, path, want, flags or "")
            end
            rec.size = want
        else
            fontRecs[fs] = nil
        end
    end
    return true
end

--- A font string in the skin's font and colour. In the Blizzard skin a
--- "display" label in the plain text colour is drawn gold, like the
--- game's titles and headings.
function M:Label(parent, text, role, size, color, flags, look)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    self:ApplyFont(fs, role, size, flags, look)
    fs:SetText(text or "")
    local pal = self:Palette(look)
    if self:Skin(look).goldTitles and role == "display"
        and (color == nil or color == pal.text or color == pal.textBright) then
        color = pal.title
    end
    fs:SetTextColor(unpackColor(color or pal.text))
    return fs
end

--------------------------------------------------- 7. Item quality borders

--- The minimum icon inset that keeps a square icon inside a rounded slot.
--- For a corner arc of radius r, a corner at (i,i) is inside when
--- i >= r * (1 - 1/sqrt(2)), which is about 0.293r.
--- At a 42px slot this comes to 2px, so every thickness from 2 upward is
--- genuinely visible. It used to work out at 5px, which made the thickness
--- slider do nothing at all below that.
local function minimumInset(slotSize)
    local r = slotSize * SLOT_CORNER
    return math.max(1, math.ceil(r * 0.2929))
end
M.MinimumInset = minimumInset

--- Give a slot button a thick, readable rarity border.
--- One texture per slot: a rounded fill tinted to the rarity, with the icon
--- inset on top of it. The visible border is the fill showing around the icon.
function M:ApplyQualityBorder(slot, quality, opts)
    opts = opts or {}
    if self:IsBlizzard(opts.look) then
        return self:BlizzardQualityBorder(slot, quality, opts)
    end
    local size = slot:GetWidth() or self.spacing.slotSize

    if not slot.fgQualityBorder then
        local t = slot:CreateTexture(nil, "BACKGROUND", nil, 1)
        t:SetTexture(self.texture.slotFill)
        t:SetAllPoints(slot)
        slot.fgQualityBorder = t
    end
    if not slot.fgQualityFill then
        -- OVERLAY, not BACKGROUND: this tints the icon, so it has to be drawn
        -- on top of it. Underneath it was simply invisible.
        local t = slot:CreateTexture(nil, "OVERLAY", nil, 1)
        t:SetTexture(self.texture.slotFill)
        slot.fgQualityFill = t
    end

    local icon = slot.icon or slot.Icon
    local floor = minimumInset(size)

    if quality == nil then
        slot.fgQualityBorder:Hide()
        slot.fgQualityFill:Hide()
        if slot.fgQualityGlow then slot.fgQualityGlow:Hide() end
        if icon then
            icon:ClearAllPoints()
            icon:SetPoint("TOPLEFT", slot, "TOPLEFT", floor, -floor)
            icon:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", -floor, floor)
        end
        return
    end

    local color = self.qualityBorder[quality] or self.qualityBorder[1]
    local thickness = math.max(1, opts.thickness or self.border.slotNormal)
    -- Never inset less than the rounded corner allows, or the icon's square
    -- corners poke out past the curve.
    local inset = math.max(thickness, floor)

    slot.fgQualityBorder:SetVertexColor(unpackColor(color))
    slot.fgQualityBorder:Show()

    if icon then
        icon:ClearAllPoints()
        icon:SetPoint("TOPLEFT", slot, "TOPLEFT", inset, -inset)
        icon:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", -inset, inset)
    end

    if opts.style == "fill" then
        slot.fgQualityFill:ClearAllPoints()
        slot.fgQualityFill:SetPoint("TOPLEFT", slot, "TOPLEFT", inset, -inset)
        slot.fgQualityFill:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", -inset, inset)
        slot.fgQualityFill:SetVertexColor(color[1], color[2], color[3], 0.28)
        slot.fgQualityFill:Show()
    else
        slot.fgQualityFill:Hide()
    end

    if opts.style == "glow" then
        if not slot.fgQualityGlow then
            -- Behind everything the slot draws, and spilling outside its
            -- bounds, so it reads as light around the slot rather than paint.
            local g = slot:CreateTexture(nil, "BACKGROUND", nil, -1)
            g:SetTexture(self.texture.glowSoft)
            g:SetBlendMode("ADD")
            g:SetPoint("TOPLEFT", slot, "TOPLEFT", -10, 10)
            g:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", 10, -10)
            slot.fgQualityGlow = g
        end
        slot.fgQualityGlow:SetVertexColor(unpackColor(self.qualityGlow[quality]))
        slot.fgQualityGlow:Show()
    elseif slot.fgQualityGlow then
        slot.fgQualityGlow:Hide()
    end
end

--- The Blizzard skin's slot: a square icon under Blizzard's quality frame
--- (the white icon border tinted to the rarity), as the game's bags draw it.
--- Same options as ApplyQualityBorder ("fill" tint, "glow"); thickness is
--- the art's own.
function M:BlizzardQualityBorder(slot, quality, opts)
    opts = opts or {}
    if not slot.fgQualityBorder then
        local t = slot:CreateTexture(nil, "OVERLAY", nil, 2)
        t:SetTexture(ART.iconBorder)
        t:SetAllPoints(slot)
        slot.fgQualityBorder = t
    end
    if not slot.fgQualityFill then
        local t = slot:CreateTexture(nil, "OVERLAY", nil, 1)
        t:SetTexture(self.texture.blank)
        slot.fgQualityFill = t
    end

    local icon = slot.icon or slot.Icon
    if icon then
        icon:ClearAllPoints()
        icon:SetPoint("TOPLEFT", slot, "TOPLEFT", 1, -1)
        icon:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", -1, 1)
    end

    if quality == nil then
        slot.fgQualityBorder:Hide()
        slot.fgQualityFill:Hide()
        if slot.fgQualityGlow then slot.fgQualityGlow:Hide() end
        return
    end

    local color = self.qualityBorder[quality] or self.qualityBorder[1]
    slot.fgQualityBorder:SetVertexColor(color[1], color[2], color[3], 1)
    slot.fgQualityBorder:Show()

    if opts.style == "fill" then
        slot.fgQualityFill:ClearAllPoints()
        slot.fgQualityFill:SetPoint("TOPLEFT", slot, "TOPLEFT", 1, -1)
        slot.fgQualityFill:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", -1, 1)
        slot.fgQualityFill:SetVertexColor(color[1], color[2], color[3], 0.28)
        slot.fgQualityFill:Show()
    else
        slot.fgQualityFill:Hide()
    end

    if opts.style == "glow" then
        if not slot.fgQualityGlow then
            local g = slot:CreateTexture(nil, "BACKGROUND", nil, -1)
            g:SetTexture(self.texture.glowSoft)
            g:SetBlendMode("ADD")
            g:SetPoint("TOPLEFT", slot, "TOPLEFT", -10, 10)
            g:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", 10, -10)
            slot.fgQualityGlow = g
        end
        slot.fgQualityGlow:SetVertexColor(unpackColor(self.qualityGlow[quality] or self.qualityGlow[1]))
        slot.fgQualityGlow:Show()
    elseif slot.fgQualityGlow then
        slot.fgQualityGlow:Hide()
    end
end

----------------------------------------------------------- 8. Shared media

-- LibSharedMedia is bundled in Libs/, and LibStub hands every addon the one
-- newest copy, so fonts, bar textures and sounds any other addon registers
-- (ElvUI, Details, a media pack) show up in the suite's pickers and ours show
-- up in theirs. Everything below still works without it: the lists fall back
-- to Blizzard's own fonts and textures.

local LSM = LibStub and LibStub("LibSharedMedia-3.0", true)
M.LSM = LSM

-- The fallback lists, and the defaults every picker starts on.
local BUILTIN = {
    font = {
        { "Friz Quadrata TT", "Fonts\\FRIZQT__.TTF" },
        { "Arial Narrow",     "Fonts\\ARIALN.TTF" },
        { "Morpheus",         "Fonts\\MORPHEUS.TTF" },
        { "Skurri",           "Fonts\\SKURRI.TTF" },
    },
    statusbar = {
        { "ForeverForge Flat", "Interface\\Buttons\\WHITE8X8" },
        { "Blizzard",          "Interface\\TargetingFrame\\UI-StatusBar" },
    },
    background = {
        { "Solid", "Interface\\Buttons\\WHITE8X8" },
    },
    border = {
        { "None", "Interface\\None" },
    },
    sound = {
        { "None", "" },
    },
}

-- The suite's own bar textures (Media/Textures/Bars), white so any bar
-- colour tints them. Registered with SharedMedia, so every addon that reads
-- it gets them too.
local BARS = {
    "Bevel", "Brushed", "FadeLeft", "Glass", "Gloss", "InnerGlow", "Matte", "Minimal",
    "Pixel", "Ridge", "Rounded", "Shade", "Smooth", "Soft", "Split", "Striped",
}
local BAR_NAMES = { FadeLeft = "Fade Left", InnerGlow = "Inner Glow" }
for _, file in ipairs(BARS) do
    local entry = { "ForeverForge " .. (BAR_NAMES[file] or file),
        "Interface\\AddOns\\ForeverForge\\Media\\Textures\\Bars\\" .. file }
    table.insert(BUILTIN.statusbar, entry)
end
-- Blizzard bar files the Skill Tracker and Info Panels offered (now here,
-- so every bar picker has them).
for _, pair in ipairs({
    { "Blizzard Raid",   "Interface\\RaidFrame\\Raid-Bar-Hp-Fill" },
    { "Blizzard Smooth", "Interface\\Minimap\\TooltipBackdrop-Background" },
    { "Blizzard Dialog", "Interface\\DialogFrame\\UI-DialogBox-Background" },
}) do
    table.insert(BUILTIN.statusbar, pair)
end

-- Font categories: a long font list groups itself by style in every font
-- picker (M:MediaItems). Modules and font packs add fonts with
-- M:RegisterFont(name, path, category).
M.FONT_CATEGORIES = { "Game", "Clean", "Serif", "Sci-fi", "Fantasy", "Headers", "Numbers",
    "Retro & fun", "Handwriting", "Other" }
local fontCategory = {
    ["Friz Quadrata TT"] = "Game", ["Arial Narrow"] = "Game", ["Morpheus"] = "Game", ["Skurri"] = "Game",
    ["2002"] = "Game", ["2002 Bold"] = "Game",
}

-- The skins' fonts (Media/Fonts, SIL Open Font License - see licenses/),
-- offered in every font picker.
local FONT_DIR = "Interface\\AddOns\\ForeverForge\\Media\\Fonts\\"
for _, f in ipairs({
    { "Antonio",              "Antonio-400.ttf", "Sci-fi" },
    { "Antonio Bold",         "Antonio-700.ttf", "Sci-fi" },
    { "Exo 2 Bold",           "Exo2-700.ttf", "Sci-fi" },
    { "Titillium Web",        "TitilliumWeb-400.ttf", "Clean" },
    { "Titillium Web SemiBold", "TitilliumWeb-600.ttf", "Clean" },
    { "JetBrains Mono",       "JetBrainsMono-400.ttf", "Numbers" },
    { "Share Tech Mono",      "ShareTechMono-400.ttf", "Numbers" },
}) do
    table.insert(BUILTIN.font, { f[1], FONT_DIR .. f[2] })
    fontCategory[f[1]] = f[3]
end

--- Add a font to every font picker, under a category (M.FONT_CATEGORIES;
--- anything else shows under Other).
function M:RegisterFont(name, path, category)
    if type(name) ~= "string" or type(path) ~= "string" then return end
    fontCategory[name] = category or fontCategory[name] or "Other"
    if LSM then
        pcall(LSM.Register, LSM, "font", name, path)
    else
        table.insert(BUILTIN.font, { name, path })
    end
end

--- A font's category ("Other" for fonts registered by other addons).
function M:FontCategory(name)
    return fontCategory[name] or "Other"
end

if LSM then
    for _, pair in ipairs(BUILTIN.statusbar) do
        if pair[1]:find("^ForeverForge ") or pair[1]:find("^Blizzard ") then
            LSM:Register("statusbar", pair[1], pair[2])
        end
    end
    for _, pair in ipairs(BUILTIN.font) do
        if pair[2]:find("ForeverForge", 1, true) then LSM:Register("font", pair[1], pair[2]) end
    end
    LSM:Register("statusbar", "ForeverForge Flat", "Interface\\Buttons\\WHITE8X8")
    LSM:Register("sound", "ForeverForge Cash Register",
        "Interface\\AddOns\\ForeverForge\\Media\\Sounds\\CashRegister.ogg")
end

--- Every name registered for a media kind ("font", "statusbar",
--- "background", "border", "sound"), sorted. Always non-empty.
-- Blizzard's own bar art (atlases), as the Skill Tracker offered: listed
-- with the textures but not given to SharedMedia (other addons expect a
-- file there). Already coloured - Mana is blue - so a bar using one keeps
-- Blizzard's colour rather than a class or power colour. Only the ones
-- this client has are listed.
local BAR_ATLASES = {
    { "Blizzard Art: Health",        "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Health" },
    { "Blizzard Art: Health (Gray)", "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Health-Status" },
    { "Blizzard Art: Mana",          "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Mana" },
    { "Blizzard Art: Mana (Gray)",   "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Mana-Status" },
    { "Blizzard Art: Rage",          "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Rage" },
    { "Blizzard Art: Energy",        "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Energy" },
    { "Blizzard Art: Focus",         "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Focus" },
    { "Blizzard Art: Runic Power",   "UI-HUD-UnitFrame-Player-PortraitOn-Bar-RunicPower" },
    { "Blizzard Art: Party Health",  "UI-HUD-UnitFrame-Party-PortraitOn-Bar-Health" },
    { "Blizzard Art: Target Health", "UI-HUD-UnitFrame-Target-PortraitOn-Bar-Health" },
    { "Blizzard Art: Cast",          "UI-CastingBar-Filled-Standard" },
    { "Blizzard Art: Cast (Channel)", "UI-CastingBar-Filled-Channel" },
    { "Blizzard Art: Cast (Interrupted)", "UI-CastingBar-Filled-Interrupted" },
    { "Blizzard Art: Breath",        "UI-HUD-MirrorTimer-Fill" },
    { "Blizzard Art: Breath (Alt)",  "UI-HUD-MirrorTimer-Fill-Breath" },
    { "Blizzard Art: Experience",    "UI-HUD-ExperienceBar-Fill-Normal" },
    { "Blizzard Art: Rested",        "UI-HUD-ExperienceBar-Fill-Rested" },
    { "Blizzard Art: Honor",         "honorsystem-bar-fill" },
    { "Blizzard Art: Objective",     "Objective-Bar-Fill" },
    { "Blizzard Art: Talents",       "talents-bar-fill" },
}
local atlasByName = {}

-- Bar names that were renamed. Pickers save the name, so a saved old name
-- still has to find its art: old -> new.
local BAR_ALIASES = {
    ["Blizzard Art: Health (Grey)"] = "Blizzard Art: Health (Gray)",
    ["Blizzard Art: Mana (Grey)"]   = "Blizzard Art: Mana (Gray)",
}

--- A saved bar name as it is listed now (a renamed bar's new name).
function M:BarName(name)
    return BAR_ALIASES[name] or name
end

local function atlasExists(atlas)
    local getter = (C_Texture and C_Texture.GetAtlasInfo) or _G.GetAtlasInfo
    if not getter then return false end
    local ok, info = pcall(getter, atlas)
    return (ok and info) and true or false
end

--- The atlas behind a "Blizzard Art" bar name, or nil for a file texture.
function M:BarAtlas(name)
    if not name then return nil end
    name = BAR_ALIASES[name] or name
    -- Only hits are remembered: asked too early, a miss could be wrong.
    if atlasByName[name] then return atlasByName[name] end
    for _, pair in ipairs(BAR_ATLASES) do
        if pair[1] == name and atlasExists(pair[2]) then
            atlasByName[name] = pair[2]
            return pair[2]
        end
    end
    return nil
end

function M:MediaList(kind)
    local out = {}
    if LSM then
        local ok, list = pcall(LSM.List, LSM, kind)
        if ok and type(list) == "table" then
            for _, name in ipairs(list) do out[#out + 1] = name end
        end
    end
    if #out == 0 then
        for _, pair in ipairs(BUILTIN[kind] or {}) do out[#out + 1] = pair[1] end
    end
    if kind == "statusbar" then
        for _, pair in ipairs(BAR_ATLASES) do
            if self:BarAtlas(pair[1]) then out[#out + 1] = pair[1] end
        end
    end
    return out
end

--- Dropdown items for a media kind, each with a preview: bar textures
--- drawn as a bar, fonts written in themselves. `current` is marked.
function M:MediaItems(kind, current)
    local items = {}
    if kind == "statusbar" then current = self:BarName(current) end
    for _, name in ipairs(self:MediaList(kind)) do
        local item = { key = name, name = name, selected = name == current }
        if kind == "statusbar" then
            item.atlas = self:BarAtlas(name)
            if not item.atlas then item.texture = self:Fetch("statusbar", name) end
        end
        if kind == "font" then item.font = self:Fetch("font", name) end
        items[#items + 1] = item
    end
    -- A long font list: grouped by style, each category's fonts in a list
    -- beside it (the dropdown opens item.children), every name in its font.
    if kind == "font" and #items > 14 then
        local groups = {}
        for _, item in ipairs(items) do
            local cat = self:FontCategory(item.name)
            groups[cat] = groups[cat] or {}
            table.insert(groups[cat], item)
        end
        local out = {}
        for _, cat in ipairs(self.FONT_CATEGORIES) do
            local list = groups[cat]
            if list then
                table.sort(list, function(a, b) return a.name < b.name end)
                local holds = false
                for _, it in ipairs(list) do if it.selected then holds = true end end
                out[#out + 1] = { key = "__fonts:" .. cat, name = cat, children = list,
                    meta = tostring(#list), selected = holds }
                groups[cat] = nil
            end
        end
        -- Categories nobody listed (a font pack's own): at the end.
        local rest = {}
        for cat in pairs(groups) do rest[#rest + 1] = cat end
        table.sort(rest)
        for _, cat in ipairs(rest) do
            local list = groups[cat]
            table.sort(list, function(a, b) return a.name < b.name end)
            out[#out + 1] = { key = "__fonts:" .. cat, name = cat, children = list, meta = tostring(#list) }
        end
        return out
    end
    return items
end

------------------------------------------------------------ Bar registry

-- Every bar the suite offers, in one place: our own and SharedMedia's
-- textures, Blizzard's bar art (atlases) and "live" bars read off the
-- game's own frames this session (whatever this client really draws). Add
-- a bar with M:RegisterBar and it shows in every bar picker.

-- Art read off Blizzard's bars at run time.
local LIVE_BARS = {
    { "Live: Breath Bar",    { "MirrorTimer1StatusBar", "MirrorTimer1", "MirrorTimerContainerTimer1StatusBar" } },
    { "Live: Cast Bar",      { "PlayerCastingBarFrame", "CastingBarFrame" } },
    { "Live: Player Health", { "PlayerFrameHealthBar" } },
    { "Live: Player Mana",   { "PlayerFrameManaBar" } },
    { "Live: Target Health", { "TargetFrameHealthBar" } },
    { "Live: Experience",    { "MainMenuExpBar", "MainStatusTrackingBarContainerBar1" } },
}

local function harvest(frameName)
    local f = rawget(_G, frameName)
    if type(f) ~= "table" then return nil end
    local tex
    if f.GetStatusBarTexture then
        local ok, result = pcall(f.GetStatusBarTexture, f)
        if ok then tex = result end
    end
    if not tex and f.GetTexture then tex = f end
    if not tex then return nil end
    if tex.GetAtlas then
        local ok, atlas = pcall(tex.GetAtlas, tex)
        if ok and type(atlas) == "string" and atlas ~= "" then return { kind = "atlas", value = atlas } end
    end
    if tex.GetTexture then
        local ok, file = pcall(tex.GetTexture, tex)
        if ok and file and file ~= "" then return { kind = "file", value = file } end
    end
end

--- Add a bar to every picker: M:RegisterBar("My Bar", "Interface\\...\\MyBar")
--- for a texture file, or M:RegisterBar("My Bar", { atlas = "name" }).
function M:RegisterBar(name, source)
    if type(source) == "table" and source.atlas then
        table.insert(BAR_ATLASES, { name, source.atlas })
    elseif type(source) == "string" then
        table.insert(BUILTIN.statusbar, { name, source })
        if LSM then pcall(LSM.Register, LSM, "statusbar", name, source) end
    end
end

--- Every bar as { name, kind = "file"|"atlas", value }, in picker order.
function M:BarEntries()
    local out, seen = {}, {}
    for _, name in ipairs(self:MediaList("statusbar")) do
        if not seen[name] then
            seen[name] = true
            local atlas = self:BarAtlas(name)
            if atlas then
                out[#out + 1] = { name = name, kind = "atlas", value = atlas }
            else
                local file = self:Fetch("statusbar", name)
                if file then out[#out + 1] = { name = name, kind = "file", value = file } end
            end
        end
    end
    -- Built-in files SharedMedia doesn't list (when it's loaded).
    for _, pair in ipairs(BUILTIN.statusbar) do
        if not seen[pair[1]] then
            seen[pair[1]] = true
            out[#out + 1] = { name = pair[1], kind = "file", value = pair[2] }
        end
    end
    for _, live in ipairs(LIVE_BARS) do
        for _, frameName in ipairs(live[2]) do
            local found = harvest(frameName)
            if found then
                out[#out + 1] = { name = live[1], kind = found.kind, value = found.value }
                break
            end
        end
    end
    return out
end

--- The registry entry whose art matches a stored { kind, value }, or nil.
function M:BarEntryFor(stored)
    if type(stored) ~= "table" or not stored.value then return nil end
    for _, e in ipairs(self:BarEntries()) do
        if e.kind == stored.kind and e.value == stored.value then return e end
    end
    return nil
end

--- A bar name as a stored entry: { kind = "atlas"|"file", value }, or nil.
function M:BarEntryByName(name)
    if type(name) ~= "string" or name == "" then return nil end
    local atlas = self:BarAtlas(name)
    if atlas then return { kind = "atlas", value = atlas } end
    for _, live in ipairs(LIVE_BARS) do
        if live[1] == name then
            for _, frameName in ipairs(live[2]) do
                local found = harvest(frameName)
                if found then return found end
            end
        end
    end
    local file = self:Fetch("statusbar", name)
    if file then return { kind = "file", value = file } end
    return nil
end

local WHITE = "Interface\\Buttons\\WHITE8X8"

--- r, g, b, a of a tint: { r, g, b [, a] } or { r =, g =, b = [, a =] }.
local function tintOf(tint)
    if type(tint) ~= "table" then return 1, 1, 1, 1 end
    return tint[1] or tint.r or 1, tint[2] or tint.g or 1, tint[3] or tint.b or 1, tint[4] or tint.a or 1
end

--- Draw a bar on a StatusBar or a Texture - the one way every bar in the
--- suite is painted (it was copied in the Skill Tracker, Info Panels and
--- the UI module).
---   target  a StatusBar (its fill is set) or a Texture
---   entry   a stored bar { kind = "file"|"atlas"|"solid", value }, or a
---           bar name (M:BarEntries' names, SharedMedia's); nil = solid
---   tint    { r, g, b [, a] } or { r =, g =, b = [, a =] }: colours file
---           and solid bars. Blizzard's atlas art keeps its own colours
---           (white), taking only the tint's alpha. Alpha goes in the
---           vertex / bar colour; the texture's own SetAlpha is left alone.
---   opts.tintAtlas  tint atlas art too (a darkened bar background, as the
---           Skill Tracker draws one)
--- Returns the kind drawn: "atlas", "file" or "solid" (an atlas or file the
--- client can't draw falls back to solid).
function M:ApplyBar(target, entry, tint, opts)
    if not target then return nil end
    if type(entry) == "string" then entry = self:BarEntryByName(entry) end
    local kind = type(entry) == "table" and entry.kind or "solid"
    local value = type(entry) == "table" and entry.value or nil
    if (kind == "file" or kind == "atlas") and (value == nil or value == "") then kind = "solid" end
    local r, g, b, a = tintOf(tint)
    local tintAtlas = opts and opts.tintAtlas

    if target.SetStatusBarTexture then
        local drawn = "solid"
        if kind == "atlas" then
            if target.SetStatusBarAtlas and pcall(target.SetStatusBarAtlas, target, value) then
                drawn = "atlas"
            else
                -- Older clients: a white fill with the atlas set on it.
                pcall(target.SetStatusBarTexture, target, WHITE)
                local fill = target.GetStatusBarTexture and target:GetStatusBarTexture()
                if fill and fill.SetAtlas and pcall(fill.SetAtlas, fill, value, true) then drawn = "atlas" end
            end
        elseif kind == "file" then
            if pcall(target.SetStatusBarTexture, target, value) then drawn = "file" end
        end
        if drawn == "solid" then pcall(target.SetStatusBarTexture, target, WHITE) end
        if drawn == "atlas" and not tintAtlas then
            target:SetStatusBarColor(1, 1, 1, a)
        elseif tint then
            target:SetStatusBarColor(r, g, b, a)
        end
        return drawn
    end

    -- A texture.
    if kind == "atlas" and target.SetAtlas and pcall(target.SetAtlas, target, value, true) then
        if tintAtlas then target:SetVertexColor(r, g, b, a) else target:SetVertexColor(1, 1, 1, a) end
        return "atlas"
    end
    if kind == "file" and pcall(target.SetTexture, target, value) then
        target:SetVertexColor(r, g, b, a)
        return "file"
    end
    pcall(target.SetColorTexture, target, 1, 1, 1, 1)
    target:SetVertexColor(r, g, b, a)
    return "solid"
end

--- The media name for a file path (a setting that stored the path), or nil.
function M:MediaName(kind, path)
    if type(path) ~= "string" then return nil end
    local want = string.lower((path:gsub("/", "\\")))
    for _, name in ipairs(self:MediaList(kind)) do
        local p = self:Fetch(kind, name)
        if type(p) == "string" and string.lower((p:gsub("/", "\\"))) == want then return name end
    end
    return nil
end

--- The file behind a media name, or the kind's first built-in entry when the
--- name is unknown (an addon that registered it was removed).
function M:Fetch(kind, name)
    -- Names other modules saved for the same file ("Standard (Friz)", "Arial").
    local aliases = kind == "font" and F.Defaults and F.Defaults.fontAliases
    if aliases and name and aliases[name] then name = aliases[name] end
    if LSM and name then
        local ok, path = pcall(LSM.Fetch, LSM, kind, name, true)
        if ok and path then return path end
    end
    for _, pair in ipairs(BUILTIN[kind] or {}) do
        if pair[1] == name then return pair[2] end
    end
    local first = BUILTIN[kind] and BUILTIN[kind][1]
    return first and first[2] or nil
end

---------------------------------------------------------- Sound registry

-- Every sound the suite offers, in one place, like the bars: our own files,
-- a few of the game's own sounds by name, and whatever SharedMedia holds
-- (other addons' sounds). Add one with M:RegisterSound and it shows in
-- every sound picker (W:SoundPicker, settings type "sound").
--
-- A game sound is a SOUNDKIT name (or a list of names, first one the
-- client has wins) with the numeric ID the suite used before as the
-- fallback. A game sound this client has neither for is left out.
-- What the suite played before the registry (so modules keep it as their
-- default): the Sniper's "found" ping Ready Check, its whisper-style alert
-- Whisper, its bought jingle Coins; the UI's Shoot alert Raid Warning (on
-- the SFX channel); core's auction sale Cash Register (Coins as fallback).
local SOUNDS = {
    { name = "ForeverForge Cash Register", file = F.MEDIA_PATH .. "Sounds\\CashRegister.ogg" },
    { name = "Game: Coins",          kit = { "LOOT_WINDOW_COIN_SOUND" }, id = 120 },
    { name = "Game: Ready Check",    kit = { "READY_CHECK", "IG_QUEST_LIST_COMPLETE" }, id = 8960 },
    { name = "Game: Raid Warning",   kit = { "RAID_WARNING" }, id = 8959 },
    { name = "Game: Whisper",        kit = { "TELL_MESSAGE" }, id = 3081 },
    { name = "Game: Quest Complete", kit = { "IG_QUEST_LIST_COMPLETE" } },
    { name = "Game: Map Ping",       kit = { "MAP_PING" } },
    { name = "Game: Auction Open",   kit = { "AUCTION_WINDOW_OPEN" } },
    { name = "Game: Alarm",          kit = { "ALARM_CLOCK_WARNING_3" } },
    { name = "Game: Level Up",       kit = { "LEVEL_UP" } },
    -- More of the game's own (any this client lacks are left out).
    { name = "Game: Alarm 2",            kit = { "ALARM_CLOCK_WARNING_2" } },
    { name = "Game: Alarm 1",            kit = { "ALARM_CLOCK_WARNING_1" } },
    { name = "Game: Auction Close",      kit = { "AUCTION_WINDOW_CLOSE" } },
    { name = "Game: Menu Open",          kit = { "IG_MAINMENU_OPEN" } },
    { name = "Game: Menu Close",         kit = { "IG_MAINMENU_CLOSE" } },
    { name = "Game: Backpack Open",      kit = { "IG_BACKPACK_OPEN" } },
    { name = "Game: Spellbook Open",     kit = { "IG_SPELLBOOK_OPEN" } },
    { name = "Game: Page Turn",          kit = { "IG_ABILITY_PAGE_TURN" } },
    { name = "Game: Quest Log Open",     kit = { "IG_QUEST_LOG_OPEN" } },
    { name = "Game: Group Invite",       kit = { "IG_PLAYER_INVITE" } },
    { name = "Game: Role Check",         kit = { "LFG_ROLE_CHECK" } },
    { name = "Game: Queue Pop",          kit = { "PVP_THROUGH_QUEUE", "UI_GROUP_FINDER_RECEIVE_APPLICATION" } },
    { name = "Game: Epic Loot",          kit = { "UI_EPICLOOT_TOAST" } },
    { name = "Game: Legendary Loot",     kit = { "UI_LEGENDARY_LOOT_TOAST" } },
    { name = "Game: Friend Online",      kit = { "UI_BNET_TOAST" } },
    { name = "Game: Boss Emote",         kit = { "RAID_BOSS_EMOTE_WARNING" } },
    { name = "Game: Boss Whisper",       kit = { "UI_RAID_BOSS_WHISPER_WARNING" } },
    { name = "Game: World Quest Done",   kit = { "UI_WORLDQUEST_COMPLETE" } },
    { name = "Game: Money Open",         kit = { "MONEY_FRAME_OPEN" } },
    { name = "Game: Money Close",        kit = { "MONEY_FRAME_CLOSE" } },
    { name = "Game: Achievement",        kit = { "ACHIEVEMENT_MENU_OPEN" } },
    { name = "Game: Emote",              kit = { "IG_CHAT_EMOTE_BUTTON" } },
}
local soundByName = {}
for _, s in ipairs(SOUNDS) do soundByName[s.name] = s end

-- Sound categories: a long sound list groups itself in every sound picker
-- (M:SoundItems), like the fonts. Sound packs (ForeverForge Sounds) add
-- theirs with M:RegisterSound(name, source, category).
M.SOUND_CATEGORIES = { "Game", "Alerts", "Coins & cards", "Jingles", "Voice", "Clicks", "Retro",
    "Sci-fi", "Impacts", "Fantasy", "Other" }
local soundCategory = { ["ForeverForge Cash Register"] = "Coins & cards" }
for _, s in ipairs(SOUNDS) do
    if s.name:find("^Game: ") then soundCategory[s.name] = "Game" end
end

--- A sound's category ("Other" for sounds other addons registered).
function M:SoundCategory(name)
    return soundCategory[name] or "Other"
end

--- What plays for a registry entry: a sound kit ID (number) or a file.
local function soundSource(s)
    if s.file then return s.file end
    local kits = rawget(_G, "SOUNDKIT")
    if type(kits) == "table" then
        for _, key in ipairs(s.kit or {}) do
            local id = rawget(kits, key)
            if type(id) == "number" then return id end
        end
    end
    return s.id
end

--- Add a sound to every picker: M:RegisterSound("My Ping", "Interface\\...\\Ping.ogg")
--- for a file, or M:RegisterSound("My Ping", 8960) for a game sound kit ID.
--- category: one of M.SOUND_CATEGORIES (anything else shows under its own
--- name at the end; none = Other).
function M:RegisterSound(name, source, category)
    if type(name) ~= "string" or name == "" then return end
    if category then soundCategory[name] = category end
    local s = soundByName[name]
    if not s then
        s = { name = name }
        SOUNDS[#SOUNDS + 1] = s
        soundByName[name] = s
    end
    s.file, s.kit, s.id = nil, nil, nil
    if type(source) == "number" then
        s.id = source
    elseif type(source) == "string" then
        s.file = source
        if LSM then pcall(LSM.Register, LSM, "sound", name, source) end
    end
end

if LSM then
    for _, s in ipairs(SOUNDS) do
        if s.file then pcall(LSM.Register, LSM, "sound", s.name, s.file) end
    end
end

--- Every sound name, the suite's first (in registry order), then
--- SharedMedia's others sorted. "None" is never listed (pickers add it).
function M:SoundList()
    local out, seen = {}, { None = true }
    for _, s in ipairs(SOUNDS) do
        if not seen[s.name] and soundSource(s) then
            seen[s.name] = true
            out[#out + 1] = s.name
        end
    end
    local rest = {}
    if LSM then
        local ok, list = pcall(LSM.List, LSM, "sound")
        if ok and type(list) == "table" then
            for _, name in ipairs(list) do
                if not seen[name] then
                    seen[name] = true
                    rest[#rest + 1] = name
                end
            end
        end
    end
    table.sort(rest)
    for _, name in ipairs(rest) do out[#out + 1] = name end
    return out
end

--- Dropdown items for the sound list, `current` marked. none = true puts
--- "None" (no sound) first. A long list (a sound pack installed) is
--- grouped by category, each category's sounds in a list beside it.
--- `channel`: resting the mouse on a sound plays it there (M:PreviewSound).
function M:SoundItems(current, none, channel)
    local items = {}
    local function hover(item) M:PreviewSound(item.key, channel) end
    for _, name in ipairs(self:SoundList()) do
        items[#items + 1] = { key = name, name = name, selected = name == current, onHover = hover }
    end
    local out = {}
    if none then out[1] = { key = "None", name = "None", selected = current == nil or current == "None" } end
    if #items <= 14 then
        for _, it in ipairs(items) do out[#out + 1] = it end
        return out
    end
    local groups = {}
    for _, it in ipairs(items) do
        local cat = self:SoundCategory(it.name)
        groups[cat] = groups[cat] or {}
        table.insert(groups[cat], it)
    end
    local function add(cat)
        local list = groups[cat]
        if not list then return end
        local holds = false
        for _, it in ipairs(list) do if it.selected then holds = true end end
        out[#out + 1] = { key = "__sounds:" .. cat, name = cat, children = list,
            meta = tostring(#list), selected = holds }
        groups[cat] = nil
    end
    for _, cat in ipairs(self.SOUND_CATEGORIES) do add(cat) end
    local rest = {}
    for cat in pairs(groups) do rest[#rest + 1] = cat end
    table.sort(rest)
    for _, cat in ipairs(rest) do add(cat) end
    return out
end

-- The sound a picker's list is previewing: stopped when the next one
-- starts, and only played once the mouse rests on a row a moment, so
-- running the pointer down the list doesn't fire them all.
local preview = { handle = nil, token = 0 }

--- Play a sound as a preview: the last preview stops first.
function M:PreviewSound(name, channel)
    preview.token = preview.token + 1
    local token = preview.token
    local function go()
        if token ~= preview.token then return end
        local stop = rawget(_G, "StopSound")
        if preview.handle and stop then pcall(stop, preview.handle, 0) end
        local _, handle = self:PlaySound(name, channel)
        preview.handle = handle
    end
    if C_Timer and C_Timer.After then C_Timer.After(0.2, go) else go() end
end

--- Play a sound by name on a channel ("Master" unless given; "SFX",
--- "Music", "Ambience", "Dialog"). Returns true when the game took it,
--- and the game's handle for it (StopSound).
--- "None", nil and unknown names play nothing.
function M:PlaySound(name, channel)
    if type(name) ~= "string" or name == "" or name == "None" then return false end
    channel = channel or "Master"
    local s = soundByName[name]
    local src = s and soundSource(s)
    local asFile = type(src) == "string"
    if not src and LSM then
        -- SharedMedia holds files (a path or a file ID), never sound kits.
        local ok, path = pcall(LSM.Fetch, LSM, "sound", name, true)
        if ok and path and path ~= 1 then src, asFile = path, true end
    end
    if src and not asFile then
        local play = rawget(_G, "PlaySound")
        if not play then return false end
        local ok, willPlay, handle = pcall(play, src, channel)
        return ok and willPlay ~= false, handle
    elseif src then
        local play = rawget(_G, "PlaySoundFile")
        if not play then return false end
        local ok, willPlay, handle = pcall(play, src, channel)
        return (ok and willPlay) and true or false, handle
    end
    return false
end

-------------------------------------------------------- Cooldown display

--- How a cooldown frame shows: "both" (the clock sweep and the countdown
--- numbers), "swipe" (the sweep only) or "numbers" (the numbers only).
function M:ApplyCooldownStyle(cd, style)
    if not cd then return end
    style = style or "both"
    if cd.SetDrawSwipe then pcall(cd.SetDrawSwipe, cd, style ~= "numbers") end
    if cd.SetHideCountdownNumbers then pcall(cd.SetHideCountdownNumbers, cd, style == "swipe") end
end

-- One font object per styled cooldown frame: SetCountdownFont takes a
-- font object's name, and works before the countdown text exists.
local countdownFonts = 0

--- The game's countdown numbers on a cooldown frame in our font, size,
--- colour and spot. s = O.ReadTextStyle's table (font nil = the game's,
--- color nil = the game's), or nil to leave the game's own look. Call
--- again after each cooldown starts (M:RefreshCountdown does it cheaply):
--- the text only exists once a countdown has shown.
function M:StyleCountdown(cd, s)
    if not cd then return end
    cd.fgCountdownStyle = s
    cd.fgCountdownFS = nil
    self:RefreshCountdown(cd)
end

function M:RefreshCountdown(cd)
    local s = cd and cd.fgCountdownStyle
    if not s then return end
    local fs = cd.GetCountdownFontString and select(2, pcall(cd.GetCountdownFontString, cd)) or nil
    if type(fs) ~= "table" then fs = nil end
    if fs and fs == cd.fgCountdownFS then return end
    local orig = cd.fgCountdownOrig
    if not orig and fs then
        local f, size = fs:GetFont()
        orig = { font = f, size = size }
        cd.fgCountdownOrig = orig
    end
    local font = s.font or (orig and orig.font) or STANDARD_TEXT_FONT
    local size = s.size or (orig and orig.size) or 14
    local flags = s.outline or "OUTLINE"
    if not cd.fgCountdownFont and CreateFont then
        countdownFonts = countdownFonts + 1
        cd.fgCountdownFont = CreateFont("ForeverForgeCountdownFont" .. countdownFonts)
    end
    local fo = cd.fgCountdownFont
    if fo then
        pcall(fo.SetFont, fo, font, size, flags)
        if s.color then fo:SetTextColor(s.color[1], s.color[2], s.color[3], s.color[4] or 1) end
        if cd.SetCountdownFont then pcall(cd.SetCountdownFont, cd, fo:GetName()) end
    end
    if fs then
        pcall(fs.SetFont, fs, font, size, flags)
        if s.color then fs:SetTextColor(s.color[1], s.color[2], s.color[3], s.color[4] or 1) end
        if s.point then
            fs:ClearAllPoints()
            fs:SetPoint(s.point, cd, s.point, s.x or 0, s.y or 0)
        end
        cd.fgCountdownFS = fs
    end
end

--------------------------------------------------------------------- 9. Money

function M:FormatMoney(copper)
    copper = copper or 0
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    return string.format("%dg %02ds %02dc", g, s, c)
end

------------------------------------------------------------ 10. Skin-aware rgb

-- From here on M.rgb follows the skin: in the Blizzard skin a ForeverForge
-- chrome colour comes back toned (teal -> gold, slate -> warm stone). The
-- palette above was built with the plain version. Nothing changes in the
-- ForeverForge skin. M.rgbRaw keeps a colour's hue in every skin.
function M.rgb(hex, a)
    local c = rgb(hex, a)
    if toneOf() then return M:Tone(c) end
    return c
end
