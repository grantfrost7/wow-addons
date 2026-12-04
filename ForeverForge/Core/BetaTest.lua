--[[---------------------------------------------------------------------------
    ForeverForge - Core/BetaTest.lua

    Things for the Forever beta only. When the beta is over, delete this file,
    its line in ForeverForge.toc and the "betaTest" page in Core/Init.lua.

      Small bug reporter   Blizzard's test-realm "Issue Reporter" box (a big
                           title plate and a bug button) folded down to one
                           small "i" button. Click it for the same bug report
                           window; drag it anywhere.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local BT = {}
F.BetaTest = BT

local function store() return F.Config:GetStore("core") end

local parked = CreateFrame("Frame")
parked:Hide()

local button
local original          -- where Blizzard's box sat, to put it back

local function reporter()
    local R = _G.PTR_IssueReporter
    if type(R) == "table" and R.ReportBug then return R end
end

local function build()
    if button then return button end
    local b = CreateFrame("Button", "ForeverForgeBugButton", UIParent)
    b:SetSize(22, 22)
    b:SetFrameStrata("HIGH")
    b:SetMovable(true)
    b:SetClampedToScreen(true)
    b:RegisterForDrag("LeftButton")
    b:SetNormalTexture("Interface\\FriendsFrame\\InformationIcon")
    b:SetHighlightTexture("Interface\\FriendsFrame\\InformationIcon-Highlight", "ADD")
    b:SetScript("OnClick", function()
        local R = reporter()
        if R then R.ReportBug:Click() end
    end)
    b:SetScript("OnDragStart", function(self) self:StartMoving() end)
    b:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, rel, x, y = self:GetPoint()
        store():Set("betaTest.bugPos", { point = point, rel = rel, x = x, y = y })
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Report a bug", 1, 1, 1)
        local r, g, b = F.Media:RGB(F.Media.color.tipBody)
        GameTooltip:AddLine("Opens Blizzard's issue reporter. Drag to move.", r, g, b, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button = b
    return b
end

function BT.Apply()
    local R = reporter()
    if not R then return end
    local small = store():Get("betaTest.smallReporter", true)
    if small then
        if not original then original = R:GetParent() end
        R:SetParent(parked)
        local b = build()
        b:ClearAllPoints()
        local pos = store():Get("betaTest.bugPos")
        if type(pos) == "table" and pos.point then
            b:SetPoint(pos.point, UIParent, pos.rel or pos.point, pos.x or 0, pos.y or 0)
        else
            -- Where Blizzard's box started.
            local l, t = R:GetLeft(), R:GetTop()
            if l and t then b:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l, t)
            else b:SetPoint("TOP", UIParent, "TOP", -200, -10) end
        end
        b:Show()
    else
        if original then R:SetParent(original) end
        if button then button:Hide() end
    end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", function(_, event, name)
    if event == "ADDON_LOADED" and name ~= "Blizzard_PTRFeedback" then return end
    -- The reporter builds its buttons after login: a moment later.
    C_Timer.After(2, function() pcall(BT.Apply) end)
end)

F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
    if moduleKey == "core" and path == "betaTest.smallReporter" then pcall(BT.Apply) end
end)
