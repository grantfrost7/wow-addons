--[[---------------------------------------------------------------------------
    ForeverForge Auction - CoreCheck.lua

    This addon is part of the ForeverForge suite and needs ForeverForge, the
    core addon (2.0.0 or newer). CurseForge installs it alongside; Wago
    can't. Without it every other file of this addon stops at its first line,
    and this one says what's missing: one box at login, naming every
    ForeverForge addon that needs the core. With a core that's too old, the
    same box asks to update it (the addon still loads and does what it can).

    The box is built by whichever ForeverForge addon gets here first; the
    others just add their name to its list.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local NAME, MIN = "ForeverForge Auction", "2.0.0"

--- "1.27.1" < "1.28.0"? Compared number by number.
local function older(v1, v2)
    local a, b = {}, {}
    for n in tostring(v1):gmatch("%d+") do a[#a + 1] = tonumber(n) end
    for n in tostring(v2):gmatch("%d+") do b[#b + 1] = tonumber(n) end
    for i = 1, math.max(#a, #b) do
        local x, y = a[i] or 0, b[i] or 0
        if x ~= y then return x < y end
    end
    return false
end

local F = _G.ForeverForge
local have = F and F.VERSION
if F and (not have or not older(have, MIN)) then return end

local note = _G.ForeverForgeCoreNote or { missing = {}, old = {} }
_G.ForeverForgeCoreNote = note
if F then
    note.old[#note.old + 1] = NAME
    note.have = have
    -- The newest core any of them needs.
    if not note.need or older(note.need, MIN) then note.need = MIN end
else
    note.missing[#note.missing + 1] = NAME
end
if note.watching then return end
note.watching = true

local WAGO = "https://addons.wago.io/addons/foreverforge-cNaNCo0W"

local function names(list)
    if #list <= 1 then return list[1] or "" end
    return table.concat(list, ", ", 1, #list - 1) .. " and " .. list[#list]
end

local function show()
    local missing = #note.missing > 0
    local who = missing and note.missing or note.old
    local text
    if missing then
        text = names(who) .. (#who == 1 and " needs" or " need")
            .. " ForeverForge, the core addon, to work - it isn't installed (or is switched off in the AddOns list)."
            .. "\n\nDownload ForeverForge (Wago or CurseForge: search \"ForeverForge\"), then type /reload."
    else
        text = names(who) .. (#who == 1 and " needs" or " need") .. " ForeverForge " .. note.need
            .. " or newer; you have " .. tostring(note.have) .. "."
            .. "\n\nUpdate ForeverForge (Wago or CurseForge), then type /reload."
    end
    DEFAULT_CHAT_FRAME:AddMessage("|cffE06A7AForeverForge:|r " .. (text:gsub("\n\n", " ")))

    local box = CreateFrame("Frame", "ForeverForgeCoreNoteBox", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    box:SetSize(440, 210)
    box:SetPoint("CENTER", 0, 120)
    box:SetFrameStrata("DIALOG")
    box:EnableMouse(true)
    box:SetMovable(true)
    box:RegisterForDrag("LeftButton")
    box:SetScript("OnDragStart", box.StartMoving)
    box:SetScript("OnDragStop", box.StopMovingOrSizing)
    if box.SetBackdrop then
        box:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true, tileSize = 32, edgeSize = 32,
            insets = { left = 11, right = 12, top = 12, bottom = 11 },
        })
    end

    local title = box:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -20)
    title:SetText(missing and "ForeverForge is needed" or "Please update ForeverForge")

    local body = box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    body:SetPoint("TOPLEFT", 24, -48)
    body:SetPoint("TOPRIGHT", -24, -48)
    body:SetJustifyH("LEFT")
    body:SetText(text)

    -- The link, ready to copy (Ctrl+C).
    local link = CreateFrame("EditBox", nil, box, "InputBoxTemplate")
    link:SetSize(330, 22)
    link:SetPoint("BOTTOMLEFT", 30, 52)
    link:SetAutoFocus(false)
    link:SetText(WAGO)
    link:SetCursorPosition(0)
    link:SetScript("OnTextChanged", function(self, user) if user then self:SetText(WAGO) self:HighlightText() end end)
    link:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    link:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

    local ok = CreateFrame("Button", nil, box, "UIPanelButtonTemplate")
    ok:SetSize(110, 24)
    ok:SetPoint("BOTTOM", 0, 18)
    ok:SetText(OKAY or "OK")
    ok:SetScript("OnClick", function() box:Hide() end)
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
    -- A moment after login, once every ForeverForge addon has added its name.
    C_Timer.After(3, function() pcall(show) end)
end)
