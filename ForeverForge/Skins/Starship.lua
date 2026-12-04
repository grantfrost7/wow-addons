--[[---------------------------------------------------------------------------
    ForeverForge - Skins/Starship.lua

    A starship console: black panels, orange and lavender accents, pill
    buttons, the tall narrow Antonio font. Drawn with ForeverForge's own
    shapes (the "forge" family) - only colours, fonts and corners change.

    A skin is just this: one M:RegisterSkin call. See "Skin registry" in
    Core/Media.lua for every field. Fonts ship in Media/Fonts (licences in
    Media/Fonts/licenses); the full library is in D:\AddonVersions\FontLibrary.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local M = ForeverForge.Media
local rgb = M.rgbRaw
local FONTS = "Interface\\AddOns\\ForeverForge\\Media\\Fonts\\"

M:RegisterSkin({
    key = "starship",
    name = "Starship",
    family = "forge",
    desc = "A starship console: black panels, orange and lavender accents, rounded controls.",

    palette = {
        backdrop     = rgb("000000"),
        panel        = rgb("07060B"),
        panelTop     = rgb("0C0A12"),
        panelBottom  = rgb("040307"),
        header       = rgb("0D0B14"),
        inset        = rgb("000000"),
        slotEmpty    = rgb("0E0B16"),

        border       = rgb("FF9900"),     -- orange frame lines
        borderSubtle = rgb("6E5A8C"),     -- dim lavender
        divider      = rgb("3A2E52"),
        rowLine      = rgb("19132A"),

        accent       = rgb("FF9900"),
        accentDim    = rgb("CC7A00"),
        accentSoft   = rgb("FF9900", 0.16),
        blue         = rgb("99CCFF"),
        blueSoft     = rgb("99CCFF", 0.16),
        green        = rgb("66CC99"),
        amber        = rgb("FFCC66"),
        gold         = rgb("FFCC66"),
        danger       = rgb("CC6666"),
        dangerEdge   = rgb("4A1F1F"),

        text         = rgb("FFE0C2"),     -- pale peach
        textBright   = rgb("FF9900"),
        textMuted    = rgb("CC99CC"),     -- lavender
        textFaint    = rgb("6E5F80"),
        textDim      = rgb("A08CB4"),

        title        = rgb("FF9900"),
        tipTitle     = { 1, 1, 1, 1 },
        tipBody      = rgb("FFCC99"),
        tipAccent    = rgb("FF9900"),
        tipMuted     = rgb("A08CB4"),
        inputText    = rgb("FFE0C2"),
        valueText    = rgb("FFCC66"),
        selectedText = { 1, 1, 1, 1 },

        rowStripe     = rgb("CC99CC", 0.04),   -- a faint lavender band
        countText     = rgb("FFB13D"),
        -- Tabs: the suite's tab literals as this skin's tone draws them.
        tabFill       = rgb("0A090C"),
        tabFillActive = rgb("1F1B23"),
        tabText       = rgb("D6B394"),
        tabTextActive = rgb("FFB13D"),
        tipNote       = rgb("A08CB4"),
        tipHint       = rgb("A08CB4"),
        tipBad        = rgb("E65C5C"),
        tipWarn       = rgb("FFCC66"),
    },

    -- ForeverForge's own teal and slate written in the code: slate panels
    -- to violet-black, teal accents to orange, pale slate text to peach.
    tone = {
        dark   = { h = 270, sCap = 0.3, sMul = 0.4, lMul = 0.6 },
        accent = { h = 36, sMin = 1.0, lMin = 0.5, lMax = 0.62 },
        light  = { h = 28, sCap = 0.6, sMul = 1.5 },
    },

    fonts = {
        display = FONTS .. "Antonio-700.ttf",
        body    = FONTS .. "Antonio-400.ttf",
        mono    = FONTS .. "ShareTechMono-400.ttf",
    },
    -- Antonio is narrow: a point larger reads like our default at its size.
    sizeBump = { display = 2, body = 1 },

    -- Rounder corners (controls stay at most half the smallest control's height).
    radius = { window = 16, panel = 12, control = 10, slot = 8 },

    goldTitles = true,    -- headings in the title colour (orange)
})
