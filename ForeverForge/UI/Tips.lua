--[[---------------------------------------------------------------------------
    ForeverForge - UI/Tips.lua

    Core » Tips & shortcuts: the suite's best features and how to reach them,
    one short line each. Two tabs, level with the page title:

      ALL      "Start here" first, then a block per addon. An addon that
               isn't installed is still listed, dimmed, so players find out
               it exists.
      PINNED   only the tips the player pinned (PIN on any tip), to get back
               to them without reading or searching.

    The tips themselves are in Core/TipsData.lua, generated from the same
    source as the Discord #feature-guide posts and the CurseForge
    descriptions (D:\AddonVersions\FeatureGuide\tips.py).

    The page's rows never change: a row that isn't part of the open tab is
    zero height, so the settings search still finds every tip. Every block is
    a fixed height (text is capped at two lines), because the settings window
    asks a custom row for its height before it is laid out.

    Pins are kept as one text setting ("tips.pins", one id per line) rather
    than a table, so save scopes never merge two characters' lists.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local M = F.Media
local W = F.Widgets

local Tips = {}
F.Tips = Tips

local HEAD_H, TIP_H, GAP = 30, 46, 10
local PIN_W = 76

local ADDON_OF = {
    core = "ForeverForge", bags = "ForeverForge_Bags", macros = "ForeverForge_Macros", ui = "ForeverForge_UI",
    training = "ForeverForge_Training", auction = "ForeverForge_Auction", lfg = "ForeverForge_LFGBulletinBoard",
    infopanels = "ForeverForge_CustomInfoPanels", skills = "ForeverForge_SkillTracker",
}

local function installed(key)
    local name = ADDON_OF[key]
    if not name or name == "ForeverForge" then return true end
    return F.API.IsAddOnLoaded and F.API.IsAddOnLoaded(name) and true or false
end

local function hex(c)
    return string.format("%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
end

local function store() return F.Config and F.Config:GetStore("core") end

local function tipId(m, t) return m.key .. ":" .. t.keys end

------------------------------------------------------------------- Pins

local function readPins()
    local set, s = {}, store()
    local text = s and s:Get("tips.pins", "") or ""
    if type(text) ~= "string" then text = "" end
    for id in text:gmatch("[^\n]+") do set[id] = true end
    return set
end

function Tips:IsPinned(id) return readPins()[id] == true end

--- Every pinned tip that still exists, in the order the guide lists them.
function Tips:Pinned()
    local pins, out = readPins(), {}
    for _, m in ipairs(F.TipsData or {}) do
        for _, t in ipairs(m.tips) do
            if pins[tipId(m, t)] then out[#out + 1] = { tip = t, module = m, showModule = true } end
        end
    end
    return out
end

--- Redraw the page where it is (keeping the scroll).
local function redraw()
    local S = F.Settings
    if S and S.frame and S.frame:IsShown() and S.currentModule == "core" and S.currentCategory == "tips" then
        S:BuildPane(true)
    end
end

function Tips:TogglePin(id)
    local pins = readPins()
    pins[id] = not pins[id] or nil
    local list = {}
    -- Only ids that still exist are kept, so renamed tips don't pile up.
    for _, m in ipairs(F.TipsData or {}) do
        for _, t in ipairs(m.tips) do
            local tid = tipId(m, t)
            if pins[tid] then list[#list + 1] = tid end
        end
    end
    local s = store()
    if s then s:Set("tips.pins", table.concat(list, "\n")) end
    redraw()
end

------------------------------------------------------------------- Tabs

function Tips:View()
    local s = store()
    local v = s and s:Get("tips.view", "all") or "all"
    return v == "pinned" and "pinned" or "all"
end

function Tips:SetView(v)
    local s = store()
    if s then s:Set("tips.view", v) end
    local S = F.Settings
    if S and S.frame and S.frame:IsShown() then S:BuildPane() end
end

--- ALL | PINNED (n), level with the page title: the suite's tab bar
--- (W:Tabs). Picking one redraws the page, which makes a new bar.
function Tips:HeaderControl(parent)
    local n = #self:Pinned()
    local tabs = W:Tabs(parent, {
        { "all", "ALL" },
        { "pinned", n > 0 and ("PINNED  " .. n) or "PINNED" },
    }, function(key) Tips:SetView(key) end)
    tabs:Select(self:View())
    return tabs
end

--- Open the settings window right on this page (the header's "i" button).
function Tips:Open()
    local S = F.Settings
    if not S then return end
    if F.Search and F.Search.Close then pcall(F.Search.Close, F.Search) end
    S:Show("core", "tips")
end

------------------------------------------------------------------- Drawing

--- "Start here": every top tip, with its addon's name.
local function startTips()
    local out = {}
    for _, m in ipairs(F.TipsData or {}) do
        for _, t in ipairs(m.tips) do
            if t.top then out[#out + 1] = { tip = t, module = m, showModule = true } end
        end
    end
    return out
end

local function blockHeight(n) return HEAD_H + n * TIP_H + GAP end

local function pinButton(holder, id, y)
    local pinned = Tips:IsPinned(id)
    local b = W:Button(holder, pinned and "PINNED" or "PIN", pinned and "primary" or "ghost", PIN_W, 22)
    b:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, y + 2)
    -- Blizzard's buttons are all red: a pinned one is held lit instead.
    if b.fgLook == "blizzard" then W.SetButtonActive(b, pinned) end
    b:HookScript("OnClick", function() Tips:TogglePin(id) end)
    b:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        M:TipLine(GameTooltip, pinned and "Unpin" or "Pin this tip", "tipTitle")
        M:TipLine(GameTooltip, pinned and "Take it off your PINNED tab."
            or "Keep it on the PINNED tab at the top of this page, to find it again quickly.", "tipBody", true)
        GameTooltip:Show()
    end)
    b:HookScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

--- One block: a heading, then a line per tip. `entries` = { {tip, module} }.
local function buildBlock(parent, title, sub, entries, dim)
    local holder = F.NewFrame("Frame", nil, parent)
    holder:SetHeight(blockHeight(#entries) - GAP)
    local alpha = dim and 0.45 or 1

    -- Blizzard: the heading on the game's list-header bar.
    local headHost, headX = holder, 0
    if M:IsBlizzard() then
        headHost = F.NewFrame("Frame", nil, holder)
        headHost:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -1)
        headHost:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, -1)
        headHost:SetHeight(24)
        local bar = M:HeaderBar(headHost, nil, nil, { plain = true })
        if bar and dim then
            for _, t in ipairs(bar.all) do t:SetAlpha(alpha) end
        end
        headX = 10
    end
    local head = M:Label(headHost, title, "display", 13, M.color.textBright)
    head:SetPoint("TOPLEFT", holder, "TOPLEFT", headX, -6)
    local s = M:Label(headHost, sub or "", "mono", 11, M.color.textDim)
    s:SetPoint("LEFT", head, "RIGHT", 10, 0)
    head:SetAlpha(alpha)
    s:SetAlpha(alpha)

    local y = -HEAD_H
    for _, e in ipairs(entries) do
        local t = e.tip
        local badges = ""
        if t.only then badges = badges .. "   |cff" .. hex(M.color.amber) .. "ONLY IN FOREVERFORGE|r" end
        if t.new then badges = badges .. "   |cff" .. hex(M.color.green) .. "NEW|r" end
        local suffix = e.showModule and ("  |cff" .. hex(M.color.textDim) .. "(" .. e.module.name .. ")|r") or ""
        local keys = M:Label(holder, t.keys .. suffix .. badges, "body", 12, M.color.accent)
        keys:SetPoint("TOPLEFT", holder, "TOPLEFT", 12, y)
        keys:SetPoint("RIGHT", holder, "RIGHT", -(PIN_W + 12), 0)
        keys:SetJustifyH("LEFT")
        keys:SetWordWrap(false)
        local text = M:Label(holder, t.text, "body", 12, M.color.textMuted)
        text:SetPoint("TOPLEFT", keys, "BOTTOMLEFT", 0, -3)
        text:SetPoint("RIGHT", holder, "RIGHT", -(PIN_W + 12), 0)
        text:SetJustifyH("LEFT")
        text:SetWordWrap(true)
        if text.SetMaxLines then text:SetMaxLines(2) end
        keys:SetAlpha(alpha)
        text:SetAlpha(alpha)
        pinButton(holder, tipId(e.module, t), y)
        y = y - TIP_H
    end
    return holder
end

local EMPTY_H = 70

local function buildEmpty(parent)
    local holder = F.NewFrame("Frame", nil, parent)
    holder:SetHeight(EMPTY_H - GAP)
    -- Blizzard: on the list-header bar, like the tip blocks' headings.
    local headHost, headX = holder, 0
    if M:IsBlizzard() then
        headHost = F.NewFrame("Frame", nil, holder)
        headHost:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -1)
        headHost:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, -1)
        headHost:SetHeight(24)
        M:HeaderBar(headHost, nil, nil, { plain = true })
        headX = 10
    end
    local head = M:Label(headHost, "NOTHING PINNED YET", "display", 13, M.color.textBright)
    head:SetPoint("TOPLEFT", holder, "TOPLEFT", headX, -6)
    local text = M:Label(holder, "Open ALL and click PIN on any tip you want to keep handy - it shows up here.",
        "body", 12, M.color.textMuted)
    -- The line stays 12 in from the block's edge, as the tip lines do.
    text:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 12 - headX, -8)
    return holder
end

--- Words for the settings search: every tip of a module.
local function keywordsFor(m)
    local parts = { "tips shortcuts tricks hidden features how", m.name, m.cmd }
    for _, t in ipairs(m.tips) do parts[#parts + 1] = t.keys .. " " .. t.text end
    return table.concat(parts, " "):lower()
end

--- The schema options for the page. Every row always exists; the ones that
--- don't belong to the open tab are zero height.
function Tips:Options()
    local opts = {
        {
            key = "tips.pinned", type = "custom", bare = true, fullWidth = true,
            name = "Pinned tips",
            keywords = "tips pinned pin favourite favorite saved",
            height = function()
                if Tips:View() ~= "pinned" then return 0 end
                local n = #Tips:Pinned()
                return n > 0 and blockHeight(n) or EMPTY_H
            end,
            build = function(row)
                if Tips:View() ~= "pinned" then return nil end
                local entries = Tips:Pinned()
                if #entries == 0 then return buildEmpty(row) end
                return buildBlock(row, "PINNED", "your tips - click PINNED to take one off", entries)
            end,
        },
        {
            key = "tips.start", type = "custom", bare = true, fullWidth = true,
            name = "Start here",
            keywords = "tips shortcuts tricks start best hidden features",
            height = function() return Tips:View() == "all" and blockHeight(#startTips()) or 0 end,
            build = function(row)
                if Tips:View() ~= "all" then return nil end
                return buildBlock(row, "START HERE",
                    "the best tricks in the suite  -  hold Alt over anything of ours to find its settings", startTips())
            end,
        },
    }
    for _, m in ipairs(F.TipsData or {}) do
        local mod = m
        opts[#opts + 1] = {
            key = "tips." .. mod.key, type = "custom", bare = true, fullWidth = true,
            name = mod.name .. " tips",
            keywords = keywordsFor(mod),
            height = function() return Tips:View() == "all" and blockHeight(#mod.tips) or 0 end,
            build = function(row)
                if Tips:View() ~= "all" then return nil end
                local have = installed(mod.key)
                local entries = {}
                for _, t in ipairs(mod.tips) do entries[#entries + 1] = { tip = t, module = mod } end
                return buildBlock(row, mod.name:upper(),
                    have and mod.cmd or (mod.cmd .. "  -  not installed (on CurseForge)"), entries, not have)
            end,
        }
    end
    return opts
end
