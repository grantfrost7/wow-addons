--[[---------------------------------------------------------------------------
    ForeverForge - UI/BetaEnd.lua

    "The beta ends - save your setup." WoW Forever's beta closes on
    BETA_END and Blizzard wipes it; launch is LAUNCH. The export string
    (Core » Import & export » EXPORT MY SETUP) already carries a whole
    setup across, but not everyone makes that connection, so for the last
    week of the beta this box says so - on every login (never on a
    /reload), with no "don't show again" (the user, 10-04: it matters too
    much to be switched off).

    Every character, from one login: core keeps each character's setup as
    it was last played (Core/Setup.lua Snapshot - the copy window's FROM A
    CHARACTER list), so the box lists them all, each with its own EXPORT.
    The suggested way (the user's): a Notepad tab per character, named
    after it, a string in each - or just one setup to start everyone with.
    Closing an export comes back here for the next one.

    /forge save opens it any time (and after the beta: launch-day steps).
    It waits its turn: not in a fight, not over the first-login copy
    window or the skins notice.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local M = F.Media
local W = F.Widgets

local B = {}
F.BetaEnd = B

-- Blizzard's dates (local calendar days). Move them here if Blizzard does.
B.BETA_END = "2026-10-21"
B.SHOW_FROM = "2026-10-14"      -- the last week
B.LAUNCH = "2026-11-04"

local WIDTH, PAD, ROW, MAX_ROWS = 540, 20, 32, 10
local pos

local unpackColor = M.unpackColor

local function today() return date("%Y-%m-%d") end

local function daysUntil(day)
    local y, m, d = day:match("^(%d+)-(%d+)-(%d+)$")
    local t = time({ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 })
    local now = date("*t")
    local n = time({ year = now.year, month = now.month, day = now.day, hour = 12 })
    return math.floor((t - n) / 86400 + 0.5)
end

--- In the last week of the beta (on or before its last day)?
function B.InWindow()
    local d = today()
    return d >= B.SHOW_FROM and d <= B.BETA_END
end

local function titleText()
    local left = daysUntil(B.BETA_END)
    if left > 1 then return "The beta ends in " .. left .. " days - save your setup" end
    if left == 1 then return "The beta ends tomorrow - save your setup" end
    if left == 0 then return "The beta ends today - save your setup" end
    return "Bring your setup to launch"
end
B.TitleText = function() return titleText() end   -- (tests)

local function acc() return (M.ccRole and M.ccRole("accent")) or "|cff4FD6D2" end

-- "October 21" from "2026-10-21" (spelled out here, not the client's
-- locale), so moving B.BETA_END / B.LAUNCH moves the text too.
local MONTHS = { "January", "February", "March", "April", "May", "June", "July",
    "August", "September", "October", "November", "December" }
local function dayName(day)
    local _, m, d = day:match("^(%d+)-(%d+)-(%d+)$")
    return (MONTHS[tonumber(m)] or "?") .. " " .. tonumber(d)
end

local function introText()
    local a = acc()
    local L = {}
    if daysUntil(B.BETA_END) >= 0 then
        L[#L + 1] = "WoW Forever's beta ends on " .. a .. dayName(B.BETA_END) .. "|r and Blizzard wipes everything from it. Launch is "
            .. a .. dayName(B.LAUNCH) .. "|r. Save each character's setup now and have it back in seconds at launch:"
    else
        L[#L + 1] = "Saved your setups during the beta? Here's how to bring them back - or save them now."
    end
    L[#L + 1] = ""
    L[#L + 1] = a .. "1.|r  Open " .. a .. "Notepad|r. Give each character its own tab (" .. a .. "Ctrl+N|r) and name it after the"
        .. " character when you save it (" .. a .. "Ctrl+S|r) - or any name you like, it's just for you."
    L[#L + 1] = a .. "2.|r  Click " .. a .. "EXPORT|r next to a character below, press " .. a .. "Ctrl+C|r, and paste it into"
        .. " that character's tab. Close the export to come back here for the next one."
    L[#L + 1] = a .. "3.|r  Keep the file somewhere safe - or send the strings to yourself in a Discord message."
    L[#L + 1] = ""
    L[#L + 1] = "Just want one look for everyone? Export one character and apply it to each new character at launch."
    return table.concat(L, "\n")
end

local function launchText()
    return acc() .. "At launch:|r type /forge, then Core \194\187 Import & export \194\187 COPY TO THIS CHARACTER \194\187 "
        .. "PASTE A STRING. Paste that character's string and click APPLY."
end

local function classColor(class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return c.r, c.g, c.b end
    return unpackColor(M.color.textBright)
end

--- Everyone to list: this character (its setup as it is right now), then
--- the others core has a saved setup for, newest first.
local function roster()
    local out = {}
    local _, class = UnitClass("player")
    out[1] = { key = nil, name = F.CharacterName() or "This character", class = class, level = UnitLevel("player"), me = true }
    if F.Setup and F.Setup.Characters then
        for _, c in ipairs(F.Setup:Characters()) do out[#out + 1] = c end
    end
    return out
end
B.Roster = roster   -- (tests)

local function rowFor(f, i)
    f.rows = f.rows or {}
    if f.rows[i] then return f.rows[i] end
    local r = F.NewFrame("Frame", nil, f)
    r:SetHeight(ROW - 4)
    M:CreatePanel(r, "inset")
    r.name = M:Label(r, "", "display", 13, M.color.textBright)
    r.name:SetPoint("LEFT", r, "LEFT", 10, 0)
    r.export = W:Button(r, "EXPORT", "primary", 90, 22)
    r.export:SetPoint("RIGHT", r, "RIGHT", -5, 0)
    -- One line between the name and EXPORT (a long name plus "older
    -- save" ran under the button): cut short with "..." if it must.
    r.info = M:Label(r, "", "body", 12, M.color.textMuted)
    r.info:SetPoint("LEFT", r.name, "RIGHT", 10, 0)
    r.info:SetPoint("RIGHT", r.export, "LEFT", -8, 0)
    r.info:SetJustifyH("LEFT")
    r.info:SetWordWrap(false)
    f.rows[i] = r
    return r
end

function B:Build()
    if self.frame then return self.frame end
    local f = W:Window({
        name = "ForeverForgeBetaEnd",
        title = titleText(),
        width = WIDTH, height = 520,
        strata = "DIALOG",
        dragBody = true,
        posFormat = "point",
        defaultPos = { "CENTER", "CENTER", 0, 100 },
        getPos = function() return pos end,
        setPos = function(p) pos = p end,
        scale = { module = "core", path = "general.scale", preset = "settings", inPlace = false },
    })
    self.frame = f

    local intro = M:Label(f, "", "body", 13, M.color.text, "")
    intro:SetWidth(WIDTH - PAD * 2)
    intro:SetJustifyH("LEFT")
    intro:SetJustifyV("TOP")
    intro:SetSpacing(3)
    self.intro = intro

    self.listTitle = M:Label(f, "YOUR CHARACTERS", "display", 11, M.color.textMuted)
    self.more = M:Label(f, "", "body", 12, M.color.textFaint)
    self.more:SetWidth(WIDTH - PAD * 2)
    self.more:SetJustifyH("LEFT")

    local launch = M:Label(f, "", "body", 12.5, M.color.textBright, "")
    launch:SetWidth(WIDTH - PAD * 2)
    launch:SetJustifyH("LEFT")
    launch:SetSpacing(2)
    self.launch = launch

    local close = W:Button(f, "CLOSE", "ghost", 100, 30)
    close:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, 16)
    close:SetScript("OnClick", function() f:Hide() end)
    self.close = close
    return f
end

--- Show the box (`any` = even outside the last week: /forge save).
function B:Show(any)
    if not any and not B.InWindow() then return end
    local f = self:Build()
    f:SetTitle(titleText())
    local y = f:ContentTop() + 12

    self.intro:ClearAllPoints()
    self.intro:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -y)
    self.intro:SetText(introText())
    y = y + math.ceil(self.intro:GetStringHeight() or 120) + 16

    self.listTitle:ClearAllPoints()
    self.listTitle:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -y)
    y = y + 18

    local list = roster()
    for _, r in ipairs(f.rows or {}) do r:Hide() end
    for i, c in ipairs(list) do
        if i > MAX_ROWS then break end
        local r = rowFor(f, i)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -y)
        r:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
        r.name:SetText(c.name)
        r.name:SetTextColor(classColor(c.class))
        local bits = {}
        if c.level then bits[#bits + 1] = "level " .. c.level end
        if c.me then bits[#bits + 1] = "this character, as it is now"
        elseif c.stamp and c.stamp > 0 then bits[#bits + 1] = "saved " .. date("%b %d", c.stamp) end
        if c.outdated then bits[#bits + 1] = "|cffE8C46Aolder save - log in once to refresh|r" end
        r.info:SetText(table.concat(bits, " \194\183 "))
        r.export:SetScript("OnClick", function()
            f:Hide()
            if F.SetupWindow and F.SetupWindow.ShowExport then
                F.SetupWindow:ShowExport(c.key, function() B:Show(true) end)
            end
        end)
        r:Show()
        y = y + ROW
    end
    self.more:Hide()
    local moreText
    if #list > MAX_ROWS then
        moreText = "+" .. (#list - MAX_ROWS) .. " more - log in on them, or use Core \194\187 Import & export there."
    elseif #list == 1 then
        moreText = "Only this character so far - log in on your others once and they show up here too."
    end
    if moreText then
        self.more:SetText(moreText)
        self.more:ClearAllPoints()
        self.more:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -y)
        self.more:Show()
        y = y + 18
    end

    y = y + 10
    self.launch:ClearAllPoints()
    self.launch:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -y)
    self.launch:SetText(launchText())
    y = y + math.ceil(self.launch:GetStringHeight() or 32) + 14

    f:SetHeight(y + 30 + 18)
    f:Show()
    f:Raise()
end

-- On a login in the last week - after the first-login copy window and the
-- skins notice, never in a fight.
local tries = 0
local function tryShow()
    tries = tries + 1
    if tries > 40 then return end
    local setup = _G.ForeverForgeSetup
    local skins = _G.ForeverForgeSkinNotice
    if InCombatLockdown() or (setup and setup:IsShown()) or (skins and skins:IsShown()) then
        C_Timer.After(5, tryShow)
        return
    end
    B:Show(false)
end

-- Logins only: a /reload (isReloadingUi) doesn't bring the box back.
local watcher = CreateFrame("Frame")
watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
watcher:SetScript("OnEvent", function(self, _, isInitialLogin, isReloadingUi)
    self:UnregisterEvent("PLAYER_ENTERING_WORLD")
    if isReloadingUi and not isInitialLogin then return end
    if not B.InWindow() then return end
    C_Timer.After(7, tryShow)
end)
