--[[---------------------------------------------------------------------------
    ForeverForge - UI/AltsWelcome.lua

    "Calling all alt lovers!" - the 2.0 welcome box (Walord, 10-14).

    Shows once per account, at the first login with 2.0 (not on a /reload):
    after the loading screen, out of combat, and not on top of the
    new-character setup window or the skins box. It says what 2.0 does for
    your alts and how to get their info in, with OPEN CHARACTERS (the
    Characters window), SETTINGS (Core » Your characters) and GOT IT. Any
    choice, the X or Escape marks it seen for the whole account
    (ForeverForgeDB.altsWelcome). /forge welcome shows it again.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local M = F.Media
local W = F.Widgets

local N = {}
F.AltsWelcome = N

local WIDTH, PAD = 480, 18
local pos

local BULLET = "  \226\128\162  "

local function bodyText()
    local t = M.ccRole and M.ccRole("title") or "|cffffd27a"
    return table.concat({
        "ForeverForge 2.0 knows your other characters.",
        "",
        "Log in to each of your alts once and visit their bank and mailbox. From then on, every ForeverForge addon can tell you:",
        BULLET .. "which of your characters already has an item, and where",
        BULLET .. "which alt an item is an upgrade for",
        BULLET .. "which alt can make something, or uses these materials",
        BULLET .. "what to mail to whom, filled in for you",
        "",
        "Only your own characters of the faction you're playing count, and their info never goes to other players. Every alt line shows how old its info is.",
        "",
        t .. "Pick which characters count, or turn it all off:|r  Core \194\187 Your characters  (type /forge alts).",
    }, "\n")
end

local function markSeen()
    if type(ForeverForgeDB) == "table" then ForeverForgeDB.altsWelcome = true end
end

function N:Build()
    if self.frame then return self.frame end
    local f = W:Window({
        name = "ForeverForgeAltsWelcome",
        title = "Calling all alt lovers!",
        width = WIDTH, height = 360,
        strata = "DIALOG",
        dragBody = true,
        posFormat = "point",
        defaultPos = { "CENTER", "CENTER", 0, 120 },
        getPos = function() return pos end,
        setPos = function(p) pos = p end,
        scale = { module = "core", path = "general.scale", preset = "settings", inPlace = false },
        onClose = function() N:Choose("done") end,
        onHide = function() if N.pending then N:Choose("done") end end,
    })
    self.frame = f

    local top = f:ContentTop() + 12
    local body = M:Label(f, "", "body", 13, M.color.text, "")
    body:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -top)
    body:SetWidth(WIDTH - PAD * 2)
    body:SetJustifyH("LEFT")
    body:SetJustifyV("TOP")
    body:SetSpacing(2)
    self.body = body

    local open = W:Button(f, "OPEN CHARACTERS", "primary", 170, 28)
    open:SetScript("OnClick", function() N:Choose("characters") end)
    W.AttachTooltip(open, "The Characters window",
        "Every character on this faction: gold, bags, bank, mail and what each one is waiting for. Also /forge alts, or right-click the minimap button.")
    self.openButton = open

    local settings = W:Button(f, "SETTINGS", "ghost", 110, 28)
    settings:SetScript("OnClick", function() N:Choose("settings") end)
    W.AttachTooltip(settings, "Core \194\187 Your characters",
        "Which characters count, your bank character, colors, and the one switch that turns alt info off.")
    self.settingsButton = settings

    local done = W:Button(f, "GOT IT", "ghost", 96, 28)
    done:SetScript("OnClick", function() N:Choose("done") end)
    self.doneButton = done

    local bottom = M.metrics.b + 14
    open:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, bottom)
    settings:SetPoint("RIGHT", open, "LEFT", -8, 0)
    done:SetPoint("RIGHT", settings, "LEFT", -8, 0)
    return f
end

--- @param force  show it even when it was seen already (/forge welcome)
function N:Show(force)
    if not force and type(ForeverForgeDB) == "table" and ForeverForgeDB.altsWelcome then return end
    local f = self:Build()
    self.body:SetText(bodyText())
    local textH = self.body:GetStringHeight() or 220
    f:SetHeight(math.max(300, math.floor(f:ContentTop() + 12 + textH + 24 + 28 + M.metrics.b + 14)))
    self.pending = true
    f:Show()
end

function N:Choose(action)
    if not self.pending then return end
    self.pending = false
    markSeen()
    if self.frame and self.frame:IsShown() then self.frame:Hide() end
    if action == "characters" then
        local AC = F.AltCheck
        if AC and AC.Open then
            pcall(AC.Open, AC)
        elseif F.AltsPage then
            F.AltsPage:Open()
        end
    elseif action == "settings" then
        if F.Settings and F.Settings.Create then F.Settings:Create() end
        if F.AltsPage then F.AltsPage:Open() elseif F.Settings then F.Settings:Show("core", "alts") end
    end
end

------------------------------------------------------------------- When to show

-- After the loading screen, out of combat, not on top of the new-character
-- setup window (also the export window), the skins box or the beta-end
-- "save your setup" box (UI/BetaEnd.lua, every login in the beta's last
-- week): that one goes first, and this box waits until it is closed.
local BE = F.BetaEnd
local betaShown = false
if BE and BE.Show and hooksecurefunc then
    hooksecurefunc(BE, "Show", function() betaShown = true end)
end

local function busy()
    if InCombatLockdown() then return true end
    local setup = _G.ForeverForgeSetup
    if setup and setup:IsShown() then return true end
    local SN = F.SkinNotice
    if SN and SN.frame and SN.frame:IsShown() then return true end
    if BE and BE.frame and BE.frame:IsShown() then return "waiting" end
    -- In the beta's last week the save box comes first: give it time.
    if BE and BE.InWindow and BE.InWindow() and not betaShown then return true end
    return false
end

-- Tries for two minutes (or as long as the save box is open), then waits
-- for the next login.
local tries = 0
local function tryShow()
    if type(ForeverForgeDB) == "table" and ForeverForgeDB.altsWelcome then return end
    local why = busy()
    if why ~= "waiting" then tries = tries + 1 end
    if tries > 24 then return end
    if why then
        C_Timer.After(5, tryShow)
        return
    end
    N:Show(false)
end

-- Logins only: a /reload (isReloadingUi) doesn't bring the box back.
local watcher = CreateFrame("Frame")
watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
watcher:SetScript("OnEvent", function(self, _, isInitialLogin, isReloadingUi)
    self:UnregisterEvent("PLAYER_ENTERING_WORLD")
    if isReloadingUi and not isInitialLogin then return end
    C_Timer.After(7, tryShow)
end)
