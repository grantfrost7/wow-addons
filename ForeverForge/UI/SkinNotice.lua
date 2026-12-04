--[[---------------------------------------------------------------------------
    ForeverForge - UI/SkinNotice.lua

    Skins: the "Skins are now available" box and the reload prompt.

    The box shows once at login (after the loading screen, out of combat,
    after the new-character setup window if that is up) while the core
    setting general.skinNotice is on - which it is for everyone the first
    time. It offers to keep the current skin or switch (switching asks to reload),
    says where the skin lives in the settings (Core » General » Skin), and
    has a Show on login / Don't show again choice. "Don't show again" is
    written for every character (scope "all"); the setting of the same name
    on Core » General brings it back.

    Changing the skin in the settings asks to reload, because a skin is put
    on at load (Core/Init.lua, Media:ApplyLook) and holds until the next one.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local M = F.Media
local W = F.Widgets

local N = {}
F.SkinNotice = N

local unpackColor = M.unpackColor

local function store() return F.Config:GetStore("core") end

local function skinName(key)
    return F.Media:Skin(key).name
end

local function otherSkin()
    return M:IsBlizzard() and "forge" or "blizzard"
end

---------------------------------------------------------------- Reload prompt

-- In core's own dialog, never Blizzard's shared yes/no boxes (Rick 11-26:
-- "PurchaseBankTab() was forbidden"). Showing or hiding a StaticPopup from
-- addon code leaves Blizzard's popups marked as ours, and the next one
-- Blizzard shows for something protected - buying a bank slot - was
-- refused by the game.
local function reloadNow()
    -- From the settings window: reopen it right where you were.
    if F.Settings and F.Settings.frame and F.Settings.frame:IsShown() then
        F.Settings:ReloadKeepingPlace()
    else
        ReloadUI()
    end
end

local asking   -- the question we have up (its dialog and buttons), or nil

--- Ask to reload, in core's dialog. A newer question replaces ours.
function N.AskReload(text)
    if not (W and W.Dialog) then return end
    local f = W:Dialog({
        title = "Reload",
        text = text,
        buttons = { { "RELOAD", "primary", reloadNow } },
        cancelText = "LATER",
        replace = true,
    })
    asking = f and { frame = f, fns = f.fns } or nil
end

--- Take our question down again (the setting went back): only ours.
function N.CancelReload()
    local a = asking
    asking = nil
    if a and a.frame and a.frame:IsShown() and a.frame.fns == a.fns and W.HideDialog then W:HideDialog() end
end

F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
    -- The global font (xseta 11-24): every window takes it after a reload.
    if moduleKey == "core" and path == "general.font" then
        N.AskReload("Reload now to use the new font everywhere?")
        return
    end
    if moduleKey == "core" and path == "general.highContrast" then
        local want = store():Get("general.highContrast", false) and true or false
        if want ~= (M.highContrast and true or false) then
            N.AskReload(string.format("Reload now to %s high contrast text?", want and "turn on" or "turn off"))
        else
            N.CancelReload()
        end
        return
    end
    if moduleKey ~= "core" or path ~= "general.skin" then return end
    if N.switching then return end
    local want = store():Get("general.skin", "blizzard")
    if want ~= M.look then
        N.AskReload(string.format("Reload now to put on the %s skin?", skinName(want)))
    else
        N.CancelReload()
    end
end)

----------------------------------------------------------------------- The box

local WIDTH, PAD = 460, 18

-- Where it was dragged to this session (it opens centred, a little high).
local pos

local function bodyText()
    local lines = {}
    lines[#lines + 1] = "ForeverForge comes in " .. #M.SKIN_ORDER .. " skins - you're wearing " .. M:Skin().name .. "."
    lines[#lines + 1] = ""
    -- Every skin, with its one-line pitch (Core/Media.lua, Skins/).
    for _, key in ipairs(M.SKIN_ORDER) do
        local def = M.skins[key]
        lines[#lines + 1] = M.ccRole("title") .. def.name .. "|r - " .. (def.desc or "")
            .. ((key == M.look) and " (what you have now)" or "")
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "Pick one in Core \194\187 General \194\187 Skin. Switching asks to reload your interface."
    return table.concat(lines, "\n")
end

function N:Build()
    if self.frame then return self.frame end
    -- The suite's window shell (W:Window): the title and the close X in its
    -- title bar, dragged anywhere, Escape closes it. It follows the
    -- settings window's scale, now and live (core general.scale).
    local f = W:Window({
        name = "ForeverForgeSkinNotice",
        title = "Skins are now available",
        width = WIDTH, height = 326,
        strata = "DIALOG",
        dragBody = true,
        posFormat = "point",
        defaultPos = { "CENTER", "CENTER", 0, 120 },
        getPos = function() return pos end,
        setPos = function(p) pos = p end,
        scale = { module = "core", path = "general.scale", preset = "settings", inPlace = false },
        -- The X: same as keeping the skin, with the login choice as set.
        onClose = function() N:Choose("stay") end,
        -- Escape: the same.
        onHide = function() if N.pending then N:Choose("stay") end end,
    })
    self.frame = f

    local m = M.metrics
    local top = f:ContentTop() + 12

    local body = M:Label(f, "", "body", 13, M.color.text, "")
    body:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -top)
    body:SetWidth(WIDTH - PAD * 2)
    body:SetJustifyH("LEFT")
    body:SetJustifyV("TOP")
    body:SetSpacing(2)
    self.body = body

    -- Where it lives, so nobody has to hunt for it later.
    local where = M:Label(f, "", "body", 12, M.color.textBright, "")
    where:SetPoint("TOPLEFT", body, "BOTTOMLEFT", 0, -10)
    where:SetWidth(WIDTH - PAD * 2)
    where:SetJustifyH("LEFT")
    where:SetText("Change it any time in  Core \194\187 General \194\187 Skin  (type /forge).")
    self.where = where

    -- Show on login / Don't show again.
    local whenLabel = M:Label(f, "THIS BOX", "display", 10, M.color.textFaint)
    self.whenLabel = whenLabel
    local when = W:Segmented(f, {
        { "never", "Don't show again" },
        { "login", "Show on login" },
    })
    when:SetValue("never", true)
    self.when = when

    local switch = W:Button(f, "", "primary", 196, 28)
    switch:SetScript("OnClick", function() N:Choose("switch") end)
    self.switchButton = switch

    -- Which skin to switch to: every skin there is (Core/Media.lua, Skins/),
    -- each with its one-line pitch on hover.
    local pick = W:Dropdown(f, {
        width = 170, height = 28, compact = true,
        items = function()
            local items = {}
            for _, key in ipairs(M.SKIN_ORDER) do
                if key ~= M.look then
                    local def = M.skins[key]
                    items[#items + 1] = { key = key, name = def.name, selected = key == N.pick, meta = nil }
                end
            end
            return items
        end,
        onSelect = function(item) N:SetPick(item.key) end,
        tooltipTitle = "Pick a skin",
        tooltipBody = "Every ForeverForge skin. Pick one, then switch - your interface reloads to put it on.",
    })
    self.pickDropdown = pick

    local stay = W:Button(f, "", "ghost", 170, 28)
    stay:SetScript("OnClick", function() N:Choose("stay") end)
    self.stayButton = stay

    local open = W:Button(f, "OPEN SETTINGS", "ghost", 120, 24)
    open:SetScript("OnClick", function() N:Choose("settings") end)
    W.AttachTooltip(open, "Open the settings",
        "Core \194\187 General, where Skin is the first setting.")
    self.openButton = open

    -- Bottom row: the skin to switch to and the switch; above it keeping
    -- this skin and the settings; above that, on a row of its own, the
    -- login choice. (Sharing a row with the two buttons, the Blizzard skins'
    -- wider text ran them into each other - Krowe, 1.28.1.)
    local bottom = m.b + 14
    switch:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, bottom)
    pick:SetPoint("RIGHT", switch, "LEFT", -8, 0)
    open:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, bottom + 40)
    stay:SetPoint("RIGHT", open, "LEFT", -8, 0)
    stay:SetHeight(24)
    when:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", PAD, bottom + 76)
    whenLabel:SetPoint("BOTTOMLEFT", when, "TOPLEFT", 2, 4)

    return f
end

--- Fill the box for the skin that's on and show it.
--- @param force  show it even when the setting is off (/forge skin notice)
function N:Show(force)
    if not force and not store():Get("general.skinNotice", true) then return end
    local f = self:Build()
    self.body:SetText(bodyText())
    self:SetPick(N.pick ~= M.look and M.skins[N.pick or ""] and N.pick or otherSkin())
    self.stayButton:SetText(string.upper("Keep " .. skinName(M.look)))
    -- The login choice: what they picked last time, else "don't show".
    local picked = type(ForeverForgeDB) == "table" and ForeverForgeDB.skinNoticeLogin
    self.when:SetValue(picked and "login" or "never", true)

    -- Tall enough for the text, whatever the font.
    local textH = (self.body:GetStringHeight() or 90) + (self.where:GetStringHeight() or 14)
    local m = M.metrics
    -- (+ the three rows of choices and buttons at the bottom.)
    f:SetHeight(math.max(280, math.floor(f:ContentTop() + 12 + textH + 10 + 156 + m.b)))

    self.pending = true
    f:Show()
end

--- The skin picked in the dropdown; the switch button names it.
function N:SetPick(key)
    self.pick = key
    if self.pickDropdown then self.pickDropdown:SetSelected(skinName(key)) end
    if self.switchButton then self.switchButton:SetText(string.upper("Switch to " .. skinName(key))) end
end

--- stay / switch / settings: save the login choice, then act.
function N:Choose(action)
    if not self.pending then return end
    self.pending = false
    local showAgain = self.when and self.when.value == "login"
    F.Config:Write("core", "general.skinNotice", showAgain and true or false, "all")
    if type(ForeverForgeDB) == "table" then ForeverForgeDB.skinNoticeLogin = showAgain or nil end
    if self.frame and self.frame:IsShown() then self.frame:Hide() end

    if action == "switch" then
        -- Written for every character; the change listener above then asks
        -- to reload (Reload / Later), the same box the settings page shows.
        -- Calling ReloadUI straight from here didn't reload (1.26.1).
        F.Config:Write("core", "general.skin", self.pick or otherSkin(), "all")
    elseif action == "settings" then
        F.Settings:Show("core", "general")
    end
end

------------------------------------------------------------------- When to show

-- After the loading screen, out of combat, not on top of the new-character
-- setup window. Tries for two minutes, then waits for the next login.
local tries = 0
local function tryShow()
    tries = tries + 1
    if tries > 24 then return end
    if not store():Get("general.skinNotice", true) then return end
    local setup = _G.ForeverForgeSetup
    if InCombatLockdown() or (setup and setup:IsShown()) then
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
    C_Timer.After(4, tryShow)
end)
