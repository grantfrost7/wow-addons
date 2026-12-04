--[[---------------------------------------------------------------------------
    ForeverForge - UI/Community.lua

    The community window: the Discord link and the thank-you list. An addon
    cannot open a browser, so the best it can do is hand the player a link
    already selected: one Ctrl+C and it is on their clipboard, ready for a
    browser or Discord's "Join a Server" box.

    No donation links or requests in here, ever: Blizzard's UI Add-On
    Development Policy keeps those to the addon's website and download pages
    ("should not appear in the game"). Ko-fi lives on CurseForge / Wago /
    Discord only.

    The full https:// form is used on purpose. Browsers and Discord both
    accept it, and some chat clients only turn a pasted link into something
    clickable when the scheme is there.

    THANKS: people who helped shape ForeverForge - ideas, bug reports,
    testing, support - who asked to be named, in the form they gave. One list,
    no labels for who gave what (nothing here may read as a reward for
    paying).

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local M = F.Media
local W = F.Widgets

local Community = {}
F.Community = Community

Community.DISCORD_URL = "https://discord.gg/W25QqpFcXM"

-- Thank you! (Opt-in only - see the top of this file.)
Community.THANKS = {
}

local unpackColor = M.unpackColor

local HINT = "Click the link, press Ctrl+C to copy, then paste it into your browser or Discord."

-- Where it was dragged to this session (it opens centered, a little high).
local pos

--- A read-only link box: click it and the whole link is selected, ready
--- for Ctrl+C. `onCopy` runs after a copy.
local function linkBox(f, y, url, onCopy)
    local holder = F.NewFrame("Frame", nil, f)
    holder:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -y)
    holder:SetPoint("TOPRIGHT", f, "TOPRIGHT", -18, -y)
    holder:SetHeight(34)
    -- Blizzard: the game's input box, a little slimmer.
    if W.InputArt(holder) then
        holder:SetHeight(28)
    else
        M:CreatePanel(holder, "inset")
        M:SetPanelBorderColor(holder, M.color.accent)
    end

    local box = F.NewFrame("EditBox", nil, holder)
    box:SetPoint("LEFT", holder, "LEFT", 12, 0)
    box:SetPoint("RIGHT", holder, "RIGHT", -12, 0)
    box:SetHeight(22)
    box:SetAutoFocus(false)
    M:ApplyFont(box, "mono", 14)
    box:SetTextColor(unpackColor(M:IsBlizzard() and M.color.inputText or M.rgb("A8F3F0")))
    box:SetText(url)
    box:SetCursorPosition(0)

    function box:SelectAll()
        self:SetText(url)
        self:SetFocus()
        self:HighlightText()
        self:SetCursorPosition(#url)
    end

    -- Read-only in practice: anything typed puts the link straight back.
    box:SetScript("OnTextChanged", function(self, userInput)
        if userInput and self:GetText() ~= url then self:SelectAll() end
    end)
    box:SetScript("OnMouseUp", function(self) self:SelectAll() end)
    box:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    box:SetScript("OnEscapePressed", function() f:Hide() end)
    box:SetScript("OnEnterPressed", function() f:Hide() end)
    -- The copy itself is the game's; this only confirms it.
    box:SetScript("OnKeyDown", function(_, key)
        if key == "C" and IsControlKeyDown() then onCopy() end
    end)
    return holder, box
end

--- A small section heading.
local function heading(f, text, y)
    local h = M:Label(f, text, "display", 11, M.color.accent)
    h:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -y)
    return h
end

local function build()
    -- The suite's window shell (W:Window): the title and the close X in its
    -- title bar; Escape closes it like any Blizzard panel. It was opened
    -- from the settings window, so it takes that window's scale - now and
    -- live (core general.scale).
    local hold = {}
    local f = W:Window({
        name = "ForeverForgeDiscord",
        title = "ForeverForge community",
        width = 430, height = 196,
        strata = "DIALOG",
        dragBody = true,
        posFormat = "point",
        defaultPos = { "CENTER", "CENTER", 0, 120 },
        getPos = function() return pos end,
        setPos = function(p) pos = p end,
        scale = { module = "core", path = "general.scale", preset = "settings" },
        onHide = function()
            if hold.discord then hold.discord:ClearFocus() end
        end,
    })
    -- Everything below starts under the title bar.
    local top = f:ContentTop()
    local dim = M:IsBlizzard() and M.color.textMuted or M.color.textDim

    local logo = f:CreateTexture(nil, "ARTWORK")
    logo:SetTexture(M.texture.logo)
    logo:SetSize(56, 56)
    logo:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -(top + 10))

    local body = M:Label(f,
        "Report issues and share suggestions for each addon on our Discord. Every addon has its own channels - "
        .. "and #share-your-setup has players' whole UI setups, ready to copy.",
        "body", 12, dim)
    body:SetPoint("TOPLEFT", logo, "TOPRIGHT", 14, -6)
    body:SetWidth(310)
    body:SetJustifyH("LEFT")

    local hint
    local function copied(what)
        hint:SetText("Copied. Paste it into your " .. what .. ".")
        hint:SetTextColor(unpackColor(M.color.accent))
        if C_Timer and C_Timer.After then
            C_Timer.After(0.8, function() f:Hide() end)
        end
    end

    local y = top + 10 + 56 + 12
    heading(f, "DISCORD", y)
    y = y + 18
    local _, discord = linkBox(f, y, Community.DISCORD_URL, function() copied("browser or Discord") end)
    hold.discord = discord
    y = y + 34 + 16

    heading(f, "THANK YOU", y)
    y = y + 18
    local names = M:Label(f, "", "body", 12, M.color.textBright)
    names:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -y)
    names:SetWidth(390)
    names:SetJustifyH("LEFT")
    names:SetSpacing(3)
    if #Community.THANKS > 0 then
        names:SetText("Everyone who helped shape ForeverForge with ideas, bug reports, testing and more - including:\n"
            .. table.concat(Community.THANKS, "   \194\183   "))
    else
        names:SetText("Everyone who helps shape ForeverForge with ideas, bug reports and testing on our Discord.")
        names:SetTextColor(unpackColor(M.color.textMuted))
    end
    y = y + math.ceil(names:GetStringHeight() or 16) + 14

    hint = M:Label(f, HINT, "body", 12, M.color.textMuted)
    hint:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -y)
    hint:SetWidth(390)
    hint:SetJustifyH("LEFT")
    y = y + math.ceil(hint:GetStringHeight() or 16) + 16
    f:SetHeight(y)

    -- Hooked, not set: the Blizzard frame, title and close button keep
    -- their own OnShow (they re-level above the window's content).
    f:HookScript("OnShow", function()
        hint:SetText(HINT)
        hint:SetTextColor(unpackColor(M.color.textMuted))
        discord:SelectAll()
    end)

    return f
end

--- Open the window (the settings' DISCORD button, /forge discord, /forge thanks).
function Community:ShowDiscord()
    self.frame = self.frame or build()
    self.frame:Hide()
    self.frame:Show()
    self.frame:Raise()
end

-- Once, at a login a little after the dust settles: where shared setups
-- live. New players also see it in the copy window and UI's first dialog;
-- this reaches everyone who set up before #share-your-setup existed.
local SETUPS_NOTE = "players share their whole UI setups (screenshot + string) in #share-your-setup on our Discord - "
    .. "/forge discord for the link. Use one in Core \194\187 Import & export \194\187 COPY TO THIS CHARACTER."
-- Kept in the account's own notes (ForeverForgeDB.notices), not as a
-- setting: it isn't one, mustn't travel in exported setups, and is once per
-- account, not per character. Printed well after login (the login lines
-- buried it at 12 s - user, 10-03) and never mid-fight.
local function notes()
    if type(ForeverForgeDB) ~= "table" then return nil end
    ForeverForgeDB.notices = ForeverForgeDB.notices or {}
    return ForeverForgeDB.notices
end

local function sayOnce()
    local n = notes()
    if not n or n.sharedSetups then return end
    if InCombatLockdown() then
        C_Timer.After(10, sayOnce)
        return
    end
    n.sharedSetups = true
    F.Print(SETUPS_NOTE)
end

-- 1.29.0 kept the flag as a core setting ("seen.sharedSetups", every
-- character): take it back out so it doesn't ride along in exports.
local function dropOldFlag(t)
    local seen = type(t) == "table" and type(t.core) == "table" and t.core.seen
    if type(seen) ~= "table" then return end
    seen.sharedSetups = nil
    if next(seen) == nil then t.core.seen = nil end
end

local noteFrame = CreateFrame("Frame")
noteFrame:RegisterEvent("PLAYER_LOGIN")
noteFrame:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    local d = ForeverForgeDB
    if type(d) == "table" then
        pcall(dropOldFlag, d.defaults)
        for _, c in pairs(type(d.chars) == "table" and d.chars or {}) do pcall(dropOldFlag, c) end
    end
    local n = notes()
    if not n or n.sharedSetups then return end
    if C_Timer and C_Timer.After then C_Timer.After(25, sayOnce) end
end)
