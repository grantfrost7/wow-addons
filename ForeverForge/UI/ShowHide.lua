--[[---------------------------------------------------------------------------
    ForeverForge - UI/ShowHide.lua

    One click to clear the screen (linda535 on CurseForge, 11-10: "I don't
    want it on my screen all the time"; Walord: one button for everything
    you pick). Core » General » SHOW/HIDE BUTTON:

      - "Show/hide button on the minimap" puts a second minimap button up
        (off by default). Click it: everything ticked below hides; click
        again: it all comes back. Right-click: these settings.
      - A key for it, picked right there (none by default).
      - The list of what it shows and hides. Each thing belongs to a module;
        one you don't have is greyed out, its tooltip saying which module
        it's in (or that the module is turned off, or needs updating).

    Modules hand their things in with
        F.ShowHide:Register(id, { get = function() return shown end,
                                  set = function(on) ... end })
    for an id from SH.CATALOG. Only what was showing gets hidden, and only
    that comes back: something you'd closed yourself stays closed.

    Hidden stays hidden across a reload or logout (per character): what the
    module doesn't remember itself is hidden again after login.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local M = F.Media

local SH = { handlers = {} }
F.ShowHide = SH

-- What can be shown and hidden, in the settings list's order. `addon` is
-- the module's folder (nil: core itself), `module` its name for people.
-- `default`: ticked until you change it.
SH.CATALOG = {
    { id = "skills.bars", name = "Skill bars", addon = "ForeverForge_SkillTracker", module = "ForeverForge Skill Tracker",
      default = true, tip = "Skill Tracker's bars (or text) with your skills and reputations." },
    { id = "cip.panels", name = "Info panels", addon = "ForeverForge_CustomInfoPanels", module = "ForeverForge Custom Info Panels",
      default = true, tip = "Every info panel (gold, durability, stats and the rest)." },
    { id = "ui.meters", name = "Damage meters", addon = "ForeverForge_UI", module = "ForeverForge UI",
      default = true, tip = "The UI module's meter windows." },
    { id = "ui.questtracker", name = "Quest tracker", addon = "ForeverForge_UI", module = "ForeverForge UI",
      default = false, tip = "The UI module's quest tracker." },
    { id = "ui.xp", name = "XP and reputation bars", addon = "ForeverForge_UI", module = "ForeverForge UI",
      default = false, tip = "The UI module's XP bar, XP text, kills to level and reputation bars." },
    { id = "core.launcher", name = "ForeverForge minimap button", module = "ForeverForge",
      default = false, tip = "The minimap button that opens the settings (this show/hide button stays)." },
    -- UI/LibraryBooks.lua (2.9.0) registers it.
    { id = "core.books", name = "Library books window", module = "ForeverForge",
      default = true, tip = "The Library books window, when it's open." },
    -- ForeverForge_Raid (0.1.0) registers it.
    { id = "raid.window", name = "Raid window", addon = "ForeverForge_Raid", module = "ForeverForge Raid",
      default = true, tip = "The Raid module's ready check / raid week window, when it's open." },
}
local BY_ID = {}
for _, e in ipairs(SH.CATALOG) do BY_ID[e.id] = e end

local function store() return F.Config:GetStore("core") end

--- A module's things: `id` from SH.CATALOG, `h` = { get, set }.
function SH:Register(id, h)
    if type(id) ~= "string" or type(h) ~= "table" or type(h.get) ~= "function" or type(h.set) ~= "function" then return false end
    self.handlers[id] = h
    return true
end

------------------------------------------------------------- Status

local function addonState(name)
    local A = C_AddOns or {}
    local loaded = (A.IsAddOnLoaded or IsAddOnLoaded)
    if loaded then
        local ok, yes = pcall(loaded, name)
        if ok and yes then return "loaded" end
    end
    local info = A.GetAddOnInfo or GetAddOnInfo
    if info then
        local ok, _, _, _, _, reason = pcall(info, name)
        if ok and reason == "MISSING" then return "missing" end
        if ok then return "off" end
    end
    return "missing"
end

--- Can this one be shown and hidden here? true, or false and why (for
--- its tooltip).
function SH.Status(id)
    local e = BY_ID[id]
    if not e then return false, "Unknown." end
    if SH.handlers[id] then return true end
    if not e.addon then return false, "Not available." end
    local st = addonState(e.addon)
    if st == "missing" then return false, "This is in " .. e.module .. ", which isn't installed." end
    if st == "off" then return false, "This is in " .. e.module .. ", which is turned off in your AddOns list." end
    return false, "This needs a newer " .. e.module .. " - update it to use this."
end

--- Is it ticked (to be shown and hidden by the button)?
function SH.Picked(id)
    local e = BY_ID[id]
    if not e then return false end
    local v = store():Get("showHide.items." .. id, nil)
    if v == nil then return e.default and true or false end
    return v and true or false
end

function SH.SetPicked(id, on)
    store():Set("showHide.items." .. id, on and true or false)
    SH:Refresh()
end

------------------------------------------------------------ The state

-- Per character: hidden or not, and what was hidden (only that comes back).
local function state()
    local db = type(ForeverForgeCharDB) == "table" and ForeverForgeCharDB or nil
    if not db then SH.mem = SH.mem or { was = {} } return SH.mem end
    db.showHide = type(db.showHide) == "table" and db.showHide or {}
    db.showHide.was = type(db.showHide.was) == "table" and db.showHide.was or {}
    return db.showHide
end
SH.State = state

function SH.IsHidden() return state().hidden and true or false end

local function call(id, fn, ...)
    local h = SH.handlers[id]
    if not h then return false end
    local ok, r = pcall(h[fn], ...)
    return ok and r
end

--- Hide everything ticked that's showing. Returns how many went.
function SH:Hide()
    local s = state()
    local n = 0
    for _, e in ipairs(self.CATALOG) do
        if self.Picked(e.id) and self.handlers[e.id] and call(e.id, "get") then
            call(e.id, "set", false)
            s.was[e.id] = true
            n = n + 1
        end
    end
    if n == 0 then
        F.Print("Show/hide: nothing showing to hide. Pick what it hides in ForeverForge settings \194\187 General \194\187 SHOW/HIDE BUTTON.")
        return 0
    end
    s.hidden = true
    self:Refresh()
    return n
end

--- Bring back what was hidden.
function SH:Show()
    local s = state()
    for id in pairs(s.was) do
        if self.handlers[id] then call(id, "set", true) end
    end
    s.was = {}
    s.hidden = false
    self:Refresh()
end

function SH:Toggle()
    if self.IsHidden() then self:Show() else self:Hide() end
end

-- After login: what a module doesn't remember itself is hidden again.
local function reapply()
    local s = state()
    if not s.hidden then return end
    local any = false
    for id in pairs(s.was) do
        if SH.handlers[id] then
            any = true
            if call(id, "get") then call(id, "set", false) end
        end
    end
    if not any and next(s.was) == nil then s.hidden = false end
    SH:Refresh()
end
SH.Reapply = reapply

--------------------------------------------------------- Minimap button

local SIZE = 31
local RIM_OFFSET = 6
local DEFAULT_ANGLE = 200
local ICON = "Interface\\Icons\\Spell_Shadow_EvilEye"
local button

local function getAngle()
    local db = type(ForeverForgeCharDB) == "table" and ForeverForgeCharDB
    return (db and tonumber(db.showHideAngle)) or DEFAULT_ANGLE
end

local function place(angle)
    if not (button and Minimap) then return end
    local r = (Minimap:GetWidth() / 2) + RIM_OFFSET
    local rad = math.rad(angle)
    local x, y = math.cos(rad), math.sin(rad)
    local shape = type(_G.GetMinimapShape) == "function" and _G.GetMinimapShape()
    if shape == "SQUARE" then
        local k = 1 / math.max(math.abs(x), math.abs(y))
        x, y = x * k, y * k
    end
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", x * r, y * r)
end

local function cursorAngle()
    local mx, my = Minimap:GetCenter()
    local px, py = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    px, py = px / scale, py / scale
    return math.deg(math.atan2(py - my, px - mx)) % 360
end

--- The names of what a click would hide (ticked and available), for the
--- tooltip.
function SH.PickedNames()
    local out = {}
    for _, e in ipairs(SH.CATALOG) do
        if SH.Picked(e.id) and SH.handlers[e.id] then out[#out + 1] = e.name end
    end
    return out
end

local function openSettings()
    local S = F.Settings
    if S and S.Show then
        pcall(S.Create, S)
        pcall(S.Show, S, "core", "general")
        if S.Search then pcall(S.Search, S, "show/hide") end
    elseif F.ToggleSettings then
        F.ToggleSettings()
    end
end
SH.OpenSettings = openSettings

local function fillTip(b)
    GameTooltip:SetOwner(b, "ANCHOR_LEFT")
    GameTooltip:ClearLines()
    local hr, hg, hb = M:ToneTip(0.31, 0.84, 0.82)
    local mr, mg, mb = M:RGB(M.color.tipMuted)
    GameTooltip:AddLine("ForeverForge show/hide", hr, hg, hb)
    if SH.IsHidden() then
        GameTooltip:AddLine("Click to show them again.", M:ToneTip(0.89, 0.93, 0.95))
    else
        local names = SH.PickedNames()
        if #names == 0 then
            GameTooltip:AddLine("Nothing picked to hide yet.", M:ToneTip(0.89, 0.93, 0.95))
        else
            GameTooltip:AddLine("Click to hide: " .. table.concat(names, ", ") .. ".", M:ToneTip(0.89, 0.93, 0.95), true)
        end
    end
    local key = SH.Key()
    if key then GameTooltip:AddLine("Key: " .. SH.KeyText(key), mr, mg, mb) end
    GameTooltip:AddLine("Right-click to pick what it hides.", mr, mg, mb)
    GameTooltip:AddLine("Drag to move around the minimap.", mr, mg, mb)
    GameTooltip:Show()
end

local function create()
    if button or not Minimap then return button end
    local b = F.NewFrame("Button", "ForeverForgeShowHideButton", Minimap)
    b:SetSize(SIZE, SIZE)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(Minimap:GetFrameLevel() + 8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetMovable(true)
    -- The game's minimap-button look (as LibDBIcon draws it), in every skin.
    local ring = b:CreateTexture(nil, "OVERLAY")
    ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    ring:SetSize(50, 50)
    ring:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(24, 24)
    bg:SetPoint("CENTER", b, "CENTER", 0, 0)
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(ICON)
    icon:SetSize(18, 18)
    icon:SetPoint("CENTER", b, "CENTER", 0, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.icon = icon
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")
    b:SetScript("OnMouseDown", function() icon:SetPoint("CENTER", b, "CENTER", 1, -1) end)
    b:SetScript("OnMouseUp", function() icon:SetPoint("CENTER", b, "CENTER", 0, 0) end)
    b:SetScript("OnClick", function(self, mouse)
        GameTooltip:Hide()
        if mouse == "RightButton" then openSettings() return end
        SH:Toggle()
        if self:IsMouseOver() then fillTip(self) end
    end)
    b:SetScript("OnDragStart", function(self)
        GameTooltip:Hide()
        self:SetScript("OnUpdate", function() place(cursorAngle()) end)
    end)
    b:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
        icon:SetPoint("CENTER", b, "CENTER", 0, 0)
        local angle = cursorAngle()
        if type(ForeverForgeCharDB) == "table" then ForeverForgeCharDB.showHideAngle = angle end
        place(angle)
    end)
    b:SetScript("OnEnter", fillTip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button = b
    return b
end

--- The button to match the setting, and its icon to the state (dimmed
--- while things are hidden).
function SH:Refresh()
    local on = store():Get("showHide.button", false)
    if on then
        create()
        if button then
            place(getAngle())
            button:Show()
            local hidden = SH.IsHidden()
            if button.icon.SetDesaturated then button.icon:SetDesaturated(hidden) end
            button.icon:SetAlpha(hidden and 0.6 or 1)
        end
    elseif button then
        button:Hide()
    end
end
SH.Button = function() return button end   -- (tests)

------------------------------------------------------------------ Key

-- A key for it, picked in the settings (none by default). An override
-- binding: Blizzard's own use of that key comes back the moment ours is
-- cleared or changed. Saved account-wide (ForeverForgeDB.showHideKey).
local KEY_BUTTON = "ForeverForgeShowHideKey"
local keyOwner = CreateFrame("Frame")
local keyButton = CreateFrame("Button", KEY_BUTTON, UIParent)
keyButton:SetScript("OnClick", function() SH:Toggle() end)
local OURS = "CLICK " .. KEY_BUTTON .. ":LeftButton"
local appliedKey, keyPending = false, false

function SH.Key()
    local db = type(ForeverForgeDB) == "table" and ForeverForgeDB
    local k = db and db.showHideKey
    if type(k) ~= "string" or k == "" then return nil end
    return k
end

function SH.KeyText(combo)
    if not combo or combo == "" then return "Not set" end
    return (GetBindingText and GetBindingText(combo)) or combo
end

function SH.ApplyKey()
    if InCombatLockdown and InCombatLockdown() then keyPending = true return end
    keyPending = false
    local want = SH.Key()
    if want == appliedKey then return end
    if ClearOverrideBindings then ClearOverrideBindings(keyOwner) end
    if want and SetOverrideBindingClick then SetOverrideBindingClick(keyOwner, false, want, KEY_BUTTON) end
    appliedKey = want
end

local function bindingName(action)
    if F.AltsFind and F.AltsFind.BindingName then return F.AltsFind.BindingName(action) end
    return _G["BINDING_NAME_" .. tostring(action)] or tostring(action)
end

--- Pick a key: combo, or "" for none. A key the game uses for something
--- else asks first; onDone(true) once it's set.
function SH.SetKey(combo, onDone)
    local db = type(ForeverForgeDB) == "table" and ForeverForgeDB
    if not db then return end
    local function set()
        db.showHideKey = combo
        SH.ApplyKey()
        if onDone then onDone(true) end
    end
    if combo == "" or combo == SH.Key() then set() return end
    local was = GetBindingAction and GetBindingAction(combo, true)
    local W = F.Widgets
    if was and was ~= "" and was ~= OURS and W and W.Confirm then
        local text = SH.KeyText(combo)
        local q = string.format("%s is already used for:\n%s\n\nUse %s for show/hide instead?", text, bindingName(was), text)
            .. "\n\n" .. M.ccRole("textDim") .. "While it's set here, " .. text .. " won't do that. Pick another key or clear this one and it works again.|r"
        W:Confirm(q, set, function() if onDone then onDone(false) end end, { title = "Key already in use", yesText = "OK" })
        return
    end
    set()
end

local capture
function SH.CaptureKey(onDone)
    if not capture then
        capture = CreateFrame("Frame", nil, UIParent)
        capture:SetAllPoints(UIParent)
        capture:SetFrameStrata("FULLSCREEN_DIALOG")
        capture:EnableMouse(true)
        capture:EnableKeyboard(true)
        capture.bg = capture:CreateTexture(nil, "BACKGROUND")
        capture.bg:SetAllPoints()
        capture.bg:SetColorTexture(0, 0, 0, 0.45)
        capture.text = capture:CreateFontString(nil, "OVERLAY")
        if M.ApplyFont then M:ApplyFont(capture.text, "display", 20, "OUTLINE") else capture.text:SetFontObject("GameFontNormalLarge") end
        capture.text:SetPoint("CENTER")
        capture.text:SetText("Press the key for show/hide\n(Shift, Ctrl or Alt with it is fine. Escape cancels)")
        local MODS = { LSHIFT = 1, RSHIFT = 1, LCTRL = 1, RCTRL = 1, LALT = 1, RALT = 1, LMETA = 1, RMETA = 1 }
        capture:SetScript("OnKeyDown", function(self, key)
            if MODS[key] then return end
            self:Hide()
            if key == "ESCAPE" then return end
            local combo = (IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "")
                .. (IsShiftKeyDown() and "SHIFT-" or "") .. key
            SH.SetKey(combo, self.onDone)
        end)
        capture:SetScript("OnMouseDown", function(self, mouse)
            local map = { MiddleButton = "BUTTON3", Button4 = "BUTTON4", Button5 = "BUTTON5" }
            self:Hide()
            if map[mouse] then SH.SetKey(map[mouse], self.onDone) end
        end)
    end
    capture.onDone = onDone
    capture:Show()
end

-------------------------------------------------------------- Settings

local LIST_ROW = 28

--- The settings list's height.
function SH.ListHeight() return #SH.CATALOG * LIST_ROW + 8 end

--- The list in the settings: a tick per thing; one this character can't
--- use greyed out, its tooltip saying why.
function SH.BuildList(parent)
    local W = F.Widgets
    local holder = F.NewFrame("Frame", nil, parent)
    holder:SetHeight(SH.ListHeight())
    holder:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    holder:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
    holder.rows = {}
    for i, e in ipairs(SH.CATALOG) do
        local row = F.NewFrame("Frame", nil, holder)
        row:SetHeight(LIST_ROW)
        row:SetPoint("TOPLEFT", holder, "TOPLEFT", 26, -((i - 1) * LIST_ROW) - 4)
        row:SetPoint("RIGHT", holder, "RIGHT", -10, 0)
        local ok, why = SH.Status(e.id)
        local t = W:Toggle(row, function(on) SH.SetPicked(e.id, on) end)
        t:SetPoint("LEFT", row, "LEFT", 0, 0)
        t:SetChecked(ok and SH.Picked(e.id), true)
        local label = M:Label(row, e.name, "body", 12, ok and M.color.text or M.color.textFaint)
        label:SetPoint("LEFT", t, "RIGHT", 10, 0)
        local sub = M:Label(row, ok and "" or e.module, "body", 10, M.color.textFaint)
        sub:SetPoint("LEFT", label, "RIGHT", 10, 0)
        if not ok then
            t:Disable()
            t:SetAlpha((F.Defaults and F.Defaults.disabledAlpha) or 0.4)
        end
        -- The whole line explains itself on hover.
        if row.SetMouseMotionEnabled then row:SetMouseMotionEnabled(true) else row:EnableMouse(true) end
        W.AttachTooltip(row, e.name, ok and e.tip or why)
        if not ok then W.AttachTooltip(t, e.name, why) end
        row.toggle, row.label, row.why = t, label, why
        holder.rows[i] = row
    end
    return holder
end

--- The key row in the settings.
function SH.BuildKeyRow(row)
    local W = F.Widgets
    local box = F.NewFrame("Frame", nil, row)
    box:SetSize(250, 28)
    local refresh = function()
        if F.Settings and F.Settings.BuildPane then F.Settings:BuildPane(true) end
    end
    local pick = W:Button(box, SH.KeyText(SH.Key()), "ghost", 150, 28)
    pick:SetPoint("LEFT", box, "LEFT", 0, 0)
    pick:SetScript("OnClick", function() SH.CaptureKey(refresh) end)
    W.AttachTooltip(pick, "Pick a key", "Click, then press the key you want (Shift, Ctrl or Alt with it is fine).")
    local clear = W:Button(box, "CLEAR", "ghost", 90, 28)
    clear:SetPoint("LEFT", pick, "RIGHT", 8, 0)
    clear:SetScript("OnClick", function() SH.SetKey("", refresh) end)
    W.AttachTooltip(clear, "No key", "Show/hide from the minimap button only.")
    return box
end

--- The settings rows (Core » General), for Core/Init.lua.
function SH.Options()
    local O = F.Options
    return {
        O.Header("SHOW/HIDE BUTTON", { key = "showHide.head", keywords = "show hide toggle clear screen minimap button key" }),
        {
            key = "showHide.button", type = "toggle", default = false,
            name = "Show/hide button on the minimap",
            desc = "A second minimap button: click it and everything ticked below hides; click again and it all comes back. Right-click it for these settings. Only what was showing hides, so something you'd closed yourself stays closed.",
            keywords = "show hide toggle minimap button icon clear screen hide all declutter",
        },
        {
            key = "showHide.key", type = "custom",
            name = "Key for show/hide",
            desc = "The same as clicking the button, from the keyboard. Works with the button turned off too. A key already in use asks first, and gets its old job back when you clear or change this one.",
            keywords = "show hide toggle key keybind binding hotkey shortcut",
            build = function(row) return SH.BuildKeyRow(row) end,
        },
        {
            key = "showHide.items", type = "custom", bare = true, fullWidth = true,
            name = "What it shows and hides",
            keywords = "show hide toggle skill tracker bars info panels damage meters quest tracker xp reputation bars minimap",
            height = function() return SH.ListHeight() end,
            build = function(row) return SH.BuildList(row) end,
        },
    }
end

-------------------------------------------------------------- Core's own

-- The ForeverForge minimap button (UI/MinimapButton.lua reads SH.launcherHidden).
SH:Register("core.launcher", {
    get = function()
        local b = _G.ForeverForgeMinimapButton
        return b ~= nil and b:IsShown()
    end,
    set = function(on)
        SH.launcherHidden = not on
        if F.MinimapButton and F.MinimapButton.Apply then F.MinimapButton:Apply() end
    end,
})

-------------------------------------------------------------- Startup

local ev = CreateFrame("Frame")
F.RegisterEvents(ev, "PLAYER_LOGIN", "PLAYER_REGEN_ENABLED", "UPDATE_BINDINGS")
ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        SH:Refresh()
        pcall(SH.ApplyKey)
        -- Once every module has drawn itself.
        if C_Timer and C_Timer.After then C_Timer.After(2, function() pcall(reapply) end) else pcall(reapply) end
        if F.Registry and F.Registry.On then
            F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
                if moduleKey ~= "core" and moduleKey ~= nil then return end
                if path == nil or path == "showHide.button" then SH:Refresh() end
            end)
        end
        return
    end
    if event == "PLAYER_REGEN_ENABLED" and not keyPending then return end
    pcall(SH.ApplyKey)
end)
