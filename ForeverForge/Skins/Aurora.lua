--[[---------------------------------------------------------------------------
    ForeverForge - Skins/Aurora.lua

    Aurora: the northern lights over a midnight sky. Deep indigo glass
    panels with light washing down from their tops, an aurora rule along
    every window's top edge (mint into violet), a soft violet glow around
    windows, cool white text, mint accents and violet headings. Exo 2 for
    headings, Titillium Web for text, JetBrains Mono for numbers.

    Designed by Claude for ForeverForge (forge family + window effects).

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local M = ForeverForge.Media
local rgb = M.rgbRaw
local FONTS = "Interface\\AddOns\\ForeverForge\\Media\\Fonts\\"

M:RegisterSkin({
    key = "aurora",
    name = "Aurora",
    family = "forge",
    desc = "Northern lights: indigo glass, a mint-to-violet aurora on every window, a soft violet glow.",

    palette = {
        backdrop     = rgb("05060F"),
        panel        = rgb("0B0E1E"),
        panelTop     = rgb("10142A"),
        panelBottom  = rgb("080A16"),
        header       = rgb("0E1226"),
        inset        = rgb("05070F"),
        slotEmpty    = rgb("0C1022"),

        border       = rgb("3D4C8A"),     -- indigo
        borderSubtle = rgb("26305C"),
        divider      = rgb("1E2648"),
        rowLine      = rgb("141A33"),

        accent       = rgb("5CF2C8"),     -- aurora mint
        accentDim    = rgb("33B28F"),
        accentSoft   = rgb("5CF2C8", 0.16),
        blue         = rgb("8EA8FF"),
        blueSoft     = rgb("8EA8FF", 0.16),
        green        = rgb("6BF0A0"),
        amber        = rgb("FFC46B"),
        gold         = rgb("FFD27A"),
        danger       = rgb("FF5C8A"),
        dangerEdge   = rgb("4A1830"),

        text         = rgb("E9EEFF"),
        textBright   = rgb("9DFFE6"),
        textMuted    = rgb("A7B2D9"),
        textFaint    = rgb("56608C"),
        textDim      = rgb("7F8AB8"),

        title        = rgb("C3A6FF"),     -- violet headings
        tipTitle     = { 1, 1, 1, 1 },
        tipBody      = rgb("A7B2D9"),
        tipAccent    = rgb("5CF2C8"),
        tipMuted     = rgb("7F8AB8"),
        inputText    = rgb("E9EEFF"),
        valueText    = rgb("9DFFE6"),
        selectedText = { 1, 1, 1, 1 },

        rowStripe     = rgb("8EA8FF", 0.035),  -- a faint blue band
        countText     = rgb("75F0CB"),
        -- Tabs: the suite's tab literals as this skin's tone draws them.
        tabFill       = rgb("090A13"),
        tabFillActive = rgb("191D3A"),
        tabText       = rgb("9FA8CB"),
        tabTextActive = rgb("75F0CB"),
        tipNote       = rgb("7F8AB8"),
        tipHint       = rgb("7F8AB8"),
        tipBad        = rgb("FF5C8A"),
        tipWarn       = rgb("FFC46B"),
    },

    -- ForeverForge's teal and slate written in code: slate to indigo, teal
    -- to aurora mint, pale slate text to cool lavender-white.
    tone = {
        dark   = { h = 232, sCap = 0.5, sMul = 0.8, lMul = 0.8 },
        accent = { h = 162, sMin = 0.8, lMin = 0.6, lMax = 0.7 },
        light  = { h = 228, sCap = 0.35, sMul = 1.0 },
    },

    fonts = {
        display = FONTS .. "Exo2-700.ttf",
        body    = FONTS .. "TitilliumWeb-400.ttf",
        mono    = FONTS .. "JetBrainsMono-400.ttf",
    },
    sizeBump = { body = 1 },

    radius = { window = 14, panel = 10, control = 8, slot = 8 },

    effects = {
        sheen   = { color = { 0.55, 0.70, 1.0, 0.10 }, height = 70 },
        topLine = { from = { 0.36, 0.95, 0.78, 0.95 }, to = { 0.76, 0.60, 1.0, 0.95 }, height = 2 },
        glow    = { color = { 0.47, 0.36, 1.0, 0.30 }, size = 18 },
    },

    goldTitles = true,    -- headings in the title colour (violet)
})
