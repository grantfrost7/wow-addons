--[[---------------------------------------------------------------------------
    ForeverForge - Skins/Classic.lua

    Original World of Warcraft: black dialog boxes in the old grey-and-gold
    border, the gold title banner over the top edge, tooltip-bordered boxes,
    the old checkboxes and slider, Friz Quadrata throughout, gold labels and
    white text. Drawn compact, like every ForeverForge skin.

    Blizzard family with art = "classic" (Core/Media.lua "Classic art").

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local M = ForeverForge.Media

M:RegisterSkin({
    key = "classic",
    name = "WoW Classic",
    family = "blizzard",
    art = "classic",
    desc = "Original WoW: black dialog boxes, the gray-gold border, gold title banners, the old checkboxes.",

    palette = {
        backdrop     = { 0, 0, 0, 1 },
        panel        = { 0.04, 0.04, 0.04, 1 },
        panelTop     = { 0.06, 0.06, 0.06, 1 },
        panelBottom  = { 0.03, 0.03, 0.03, 1 },
        header       = { 0.06, 0.05, 0.03, 1 },
        inset        = { 0, 0, 0, 1 },
        slotEmpty    = { 0.06, 0.06, 0.06, 1 },

        border       = { 0.60, 0.60, 0.60, 1 },   -- the old silver-grey
        borderSubtle = { 0.38, 0.38, 0.38, 1 },
        divider      = { 0.45, 0.40, 0.25, 1 },
        rowLine      = { 0.18, 0.16, 0.10, 1 },

        accent       = { 1.00, 0.82, 0.00, 1 },   -- NORMAL_FONT_COLOR
        accentDim    = { 0.75, 0.60, 0.00, 1 },
        accentSoft   = { 1.00, 0.82, 0.00, 0.14 },

        text         = { 1.00, 0.82, 0.00, 1 },   -- labels in gold, as the old options
        textBright   = { 1.00, 1.00, 1.00, 1 },   -- HIGHLIGHT_FONT_COLOR
        textMuted    = { 0.90, 0.90, 0.90, 1 },   -- descriptions in white
        textFaint    = { 0.50, 0.50, 0.50, 1 },
        textDim      = { 0.75, 0.75, 0.75, 1 },

        title        = { 1.00, 0.82, 0.00, 1 },
        tipBody      = { 1.00, 0.82, 0.00, 1 },
        inputText    = { 1, 1, 1, 1 },
        valueText    = { 1, 1, 1, 1 },
        selectedText = { 1, 1, 1, 1 },
        rowStripe    = { 1, 1, 1, 0.035 },        -- a touch more on pure black
    },

    -- The suite's teal written in code turns gold, slate turns black-grey.
    tone = {
        dark   = { h = 40, sCap = 0.2, sMul = 0.2, lMul = 0.5 },
        accent = { h = 48, sMin = 1.0, lMin = 0.5, lMax = 0.6 },
        light  = { h = 45, sCap = 0.1, sMul = 0.1 },
    },

    -- Friz Quadrata for everything, numbers too (the game's default).
    goldTitles = true,
    textShadow = true,
    gameQuality = true,
})
