--[[---------------------------------------------------------------------------
    ForeverForge - Core/QuickSettings.lua

    Alt + right-click anything of ours to open its settings - right where
    that thing's settings are. Hold Alt and whatever the mouse is over gets a
    teal outline and its name ("Pet frame > Power bar"), so you can see what
    you'll open before you click. The outline waits until Alt has been
    held a quarter second, and the outline never shows in combat (the
    right-click still opens settings there).

    Why Alt + RIGHT-click: plain Alt + left-click is taken - it's the game's
    self-cast key on action buttons. On
    our own unit frames and action buttons, Alt + right-click is made to do
    nothing else (no unit menu, no self-cast) so it only opens settings.

    Modules add what they know through Q.Register(name, finder): a finder
    returns the most specific thing under the mouse, or nil -
        { rect = { left, bottom, right, top } (UIParent units),
          label = "Pet frame > Power bar", open = function() ... end }
    The smallest box wins, so a power bar beats the frame it sits on, and a
    health text beats the health bar. Windows of the suite's modules are
    known here by name (WINDOWS), so those modules need nothing of their own.

    Setting: Core > General > "Alt + right-click opens settings".

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local M = F.Media

local Q = { finders = {} }
F.QuickSettings = Q

function Q.Enabled()
    return F.Config:GetStore("core"):Get("general.quickSettings", true) and true or false
end

--- Add a finder. `fn()` returns a target (see above) or nil.
function Q.Register(name, fn)
    for _, f in ipairs(Q.finders) do
        if f.name == name then f.fn = fn return end
    end
    table.insert(Q.finders, { name = name, fn = fn })
end

----------------------------------------------------------------- Helpers

local function isSecret(v) return issecretvalue and issecretvalue(v) or false end

--- A frame's box in UIParent units, or nil (hidden, unsized, secret).
function Q.Rect(region)
    if not (region and region.IsVisible) then return nil end
    local ok, vis = pcall(region.IsVisible, region)
    if not ok or isSecret(vis) or not vis then return nil end
    local l, b, w, h = region:GetLeft(), region:GetBottom(), region:GetWidth(), region:GetHeight()
    if isSecret(l) or isSecret(b) or isSecret(w) or isSecret(h) then return nil end
    if not (l and b and w and h) or w <= 1 or h <= 1 then return nil end
    if region.GetEffectiveAlpha and region:GetEffectiveAlpha() < 0.05 then return nil end
    local s = region:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return { l * s, b * s, (l + w) * s, (b + h) * s }
end

function Q.Cursor()
    local x, y = GetCursorPosition()
    local s = UIParent:GetEffectiveScale()
    return x / s, y / s
end

function Q.Inside(rect, x, y)
    return rect and x >= rect[1] and x <= rect[3] and y >= rect[2] and y <= rect[4]
end

local function area(r) return (r[3] - r[1]) * (r[4] - r[2]) end

--- Open a module's settings on a page.
function Q.OpenSettings(moduleKey, categoryKey)
    if F.Settings and F.Settings.Show then F.Settings:Show(moduleKey, categoryKey) end
end

------------------------------------------------------ The suite's windows

-- { global frame name, module key, settings page, label }. A module that
-- isn't loaded simply has no frame.
local WINDOWS = {
    { "ForeverForgeBagsMoneyBar", "bags", "anim", "Bags \194\187 Money bar" },
    { "ForeverForgeBagsFrame", "bags", "layout", "Bags" },
    { "ForeverForgeBankFrame", "bags", "bank", "Bank window" },
    { "ForeverForgeTalentPanel", "training", "talents", "Talents" },
    { "ForeverForgeTrainerFrame", "training", "trainers", "Trainer window" },
    { "ForeverForgeUpcomingFrame", "training", "trainers", "Upcoming spells" },
    { "ForeverForgeProfessionFrame", "training", "professions", "Profession window" },
    { "ForeverForgeDisenchantFrame", "training", "disenchant", "Disenchant" },
    { "ForeverForgeAuctionFrame", "auction", "window", "Auction house" },
    { "ForeverForgeMailPanel", "auction", "mail", "Mail gold" },
    { "ForeverForgeLFGBoard", "lfg", "general", "LFG bulletin board" },
    { "ForeverForgeSkillTrackerFrame", "skills", "display", "Skill tracker" },
    { "ForeverForgeMacrosFrame", "macros", "window", "Macro window" },
    { "ForeverForgeVendorFrame", "core", "autoQuest", "Shop window" },
}

Q.Register("windows", function(x, y)
    local best
    for _, w in ipairs(WINDOWS) do
        local f = _G[w[1]]
        if f and F.Registry:Get(w[2]) then
            local r = Q.Rect(f)
            if r and Q.Inside(r, x, y) and (not best or area(r) < area(best.rect)) then
                best = { rect = r, label = w[4], open = function() Q.OpenSettings(w[2], w[3]) end }
            end
        end
    end
    return best
end)

----------------------------------------------------------------- Finding

--- The most specific thing under the mouse, across every module.
function Q.Find()
    local x, y = Q.Cursor()
    local best
    for _, f in ipairs(Q.finders) do
        local ok, t = pcall(f.fn, x, y)
        if ok and t and t.rect and t.open then
            if not best or area(t.rect) < area(best.rect) then best = t end
        end
    end
    return best
end

----------------------------------------------------------------- Outline

local outline
local function buildOutline()
    if outline then return outline end
    local o = CreateFrame("Frame", "ForeverForgeQuickSettingsOutline", UIParent)
    o:SetFrameStrata("TOOLTIP")
    o:EnableMouse(false)
    o:Hide()
    local c = M.color.accent
    o.edges = {}
    for i = 1, 4 do
        local t = o:CreateTexture(nil, "OVERLAY")
        t:SetTexture(M.texture.blank)
        t:SetVertexColor(c[1], c[2], c[3], 0.95)
        o.edges[i] = t
    end
    local e = o.edges
    e[1]:SetPoint("TOPLEFT") e[1]:SetPoint("TOPRIGHT") e[1]:SetHeight(2)
    e[2]:SetPoint("BOTTOMLEFT") e[2]:SetPoint("BOTTOMRIGHT") e[2]:SetHeight(2)
    e[3]:SetPoint("TOPLEFT") e[3]:SetPoint("BOTTOMLEFT") e[3]:SetWidth(2)
    e[4]:SetPoint("TOPRIGHT") e[4]:SetPoint("BOTTOMRIGHT") e[4]:SetWidth(2)
    o.fill = o:CreateTexture(nil, "ARTWORK")
    o.fill:SetAllPoints(o)
    o.fill:SetTexture(M.texture.blank)
    o.fill:SetVertexColor(c[1], c[2], c[3], 0.10)

    -- The name tag. Blizzard: a dark box with a thin gold edge, white name.
    local blizz = M:IsBlizzard()
    local tag = CreateFrame("Frame", nil, o)
    tag:SetHeight(20)
    M:CreatePanel(tag, "inset", blizz and 4 or 6)
    M:SetPanelBorderColor(tag, M.color.accent)
    tag.text = M:Label(tag, "", "body", 11, blizz and M.color.text or M.color.textBright)
    tag.text:SetPoint("LEFT", tag, "LEFT", 8, 0)
    tag.hint = M:Label(tag, "alt + right-click: settings", "body", 10, M.color.accent)
    tag.hint:SetPoint("LEFT", tag.text, "RIGHT", 10, 0)
    o.tag = tag
    -- The tag reads at the settings scale (the outline itself hugs its frame).
    F.Scale.FollowSettings(tag, { inPlace = false })
    outline = o
    return o
end

local function showOutline(t)
    local o = buildOutline()
    local r = t.rect
    o:ClearAllPoints()
    o:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", r[1] - 1, r[2] - 1)
    o:SetSize(math.max(4, r[3] - r[1] + 2), math.max(4, r[4] - r[2] + 2))
    o.tag.text:SetText(t.label or "")
    o.tag:SetWidth(o.tag.text:GetStringWidth() + o.tag.hint:GetStringWidth() + 28)
    o.tag:ClearAllPoints()
    -- Above the box, or below it near the top of the screen.
    if r[4] + 24 > UIParent:GetHeight() then
        o.tag:SetPoint("TOPLEFT", o, "BOTTOMLEFT", 0, -3)
    else
        o.tag:SetPoint("BOTTOMLEFT", o, "TOPLEFT", 0, 3)
    end
    o:Show()
end

local function hideOutline()
    if outline then outline:Hide() end
end

----------------------------------------------------------------- Watching

local current
local watcher = CreateFrame("Frame")
watcher:Hide()
local since = 0
-- How long Alt has been held on its own. The outline waits for HOLD, so a
-- quick Alt + key press or an Alt macro never starts the search.
local held = 0
local HOLD = 0.25

-- Alt on its own (Ctrl+Alt and Shift+Alt belong to other features).
local function altOnly()
    return IsAltKeyDown() and not IsControlKeyDown() and not IsShiftKeyDown()
end

-- The outline doesn't run in a fight: Alt there is for keybinds and macros.
local function inCombat()
    return InCombatLockdown and InCombatLockdown() and true or false
end

local function stopWatching()
    current = nil
    hideOutline()
    watcher:Hide()
end

watcher:SetScript("OnUpdate", function(self, elapsed)
    if not altOnly() or not Q.Enabled() or inCombat() then
        stopWatching()
        return
    end
    if held < HOLD then
        held = held + elapsed
        if held < HOLD then return end
        since = 1   -- search at once when the hold is reached
    end
    since = since + elapsed
    if since < 0.05 then return end
    since = 0
    current = Q.Find()
    if current then showOutline(current) else hideOutline() end
end)

local ev = CreateFrame("Frame")
F.RegisterEvents(ev, "MODIFIER_STATE_CHANGED", "GLOBAL_MOUSE_DOWN", "PLAYER_REGEN_DISABLED")
ev:SetScript("OnEvent", function(_, event, arg1)
    if event == "PLAYER_REGEN_DISABLED" then
        -- A fight started while Alt was held: the outline goes.
        stopWatching()
        return
    end
    if event == "MODIFIER_STATE_CHANGED" then
        if altOnly() and Q.Enabled() and not inCombat() then
            -- Alt pressed (or Ctrl/Shift let go, leaving Alt alone): the
            -- hold starts over.
            held = 0
            since = 0
            current = nil
            hideOutline()
            watcher:Show()
        end
        return
    end
    -- GLOBAL_MOUSE_DOWN. Alt + right-click still opens settings in a fight:
    -- one search for the click, not the running outline.
    if arg1 ~= "RightButton" or not altOnly() or not Q.Enabled() then return end
    local t = current or Q.Find()
    if not t then return end
    hideOutline()
    -- After this click has finished with whatever is under it.
    C_Timer.After(0, function()
        local ok, err = pcall(t.open)
        if not ok then
            F.Print("couldn't open those settings.")
            F.Errors.Caught("Alt + right-click settings", err)
        end
    end)
end)
