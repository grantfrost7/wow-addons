--[[---------------------------------------------------------------------------
    ForeverForge - Core/UIScale.lua

    The whole game's interface scale, with a wider range than Blizzard's
    options panel. Moved here from CustomUI's on-screen slider.

    Blizzard's slider stops at 0.64. Nothing in the engine needs it to: the
    floor lives in the options panel, and UIParent:SetScale goes lower quite
    happily, which is how ElvUI and friends offer more range. 0.32 is the floor
    here because pixel-perfect on a 4K display is 768 / 2160 = 0.356, and a
    floor above that would put it out of reach.

    The value is the game's own uiScale setting, not a ForeverForge setting,
    so it needs no storage of its own and "Carry my setup" copies it with the
    rest of the game options.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge

local US = {}
F.UIScale = US

US.MIN, US.MAX, US.STEP = 0.32, 1.00, 0.01

local function round(v) return math.floor(v * 100 + 0.5) / 100 end

local function clamp(v)
    return round(math.max(US.MIN, math.min(US.MAX, v)))
end

local function getCVar(name)
    if C_CVar and C_CVar.GetCVar then
        local ok, v = pcall(C_CVar.GetCVar, name)
        if ok and v ~= nil then return v end
    end
    if GetCVar then
        local ok, v = pcall(GetCVar, name)
        if ok then return v end
    end
end

local function setCVar(name, value)
    if C_CVar and C_CVar.SetCVar then
        if pcall(C_CVar.SetCVar, name, value) then return true end
    end
    if SetCVar then return pcall(SetCVar, name, value) end
    return false
end

--- The scale in use: the pending value while one waits for combat to end.
function US:Get()
    if self.pending then return self.pending end
    local ok, w = pcall(function()
        local v = tonumber(F.Config:GetStore("core"):Get("general.uiScaleValue"))
        return v and clamp(v)
    end)
    if ok and w then return w end
    if getCVar("useUiScale") == "1" then
        local v = tonumber(getCVar("uiScale"))
        if v then return round(v) end
    end
    return round(UIParent:GetScale() or 1)
end

--- The scale you chose, kept in the core settings ("general.uiScaleValue")
--- so it survives a reload: the game's own setting can't hold anything
--- under its 0.64 floor, and Blizzard puts its value back at every load.
local function wanted()
    local v = tonumber(F.Config:GetStore("core"):Get("general.uiScaleValue"))
    return v and clamp(v) or nil
end

-- Guards the event handler against the scale change it caused itself.
local applying = false

--- Apply a scale. UIParent is protected, so in combat the change waits for
--- the fight to end. `keep` = false: don't record it as your choice (a
--- re-apply of the one already recorded).
function US:Apply(v, keep)
    v = clamp(v)
    if keep ~= false then F.Config:GetStore("core"):Set("general.uiScaleValue", v) end
    if InCombatLockdown() then
        self.pending = v
        self.waiter = self.waiter or CreateFrame("Frame")
        self.waiter:RegisterEvent("PLAYER_REGEN_ENABLED")
        self.waiter:SetScript("OnEvent", function(frame)
            frame:UnregisterEvent("PLAYER_REGEN_ENABLED")
            local want = US.pending
            US.pending = nil
            if want then US:Apply(want) end
        end)
        F.Print("UI scale changes when this fight ends.")
        return false
    end
    self.pending = nil
    applying = true
    setCVar("useUiScale", "1")
    setCVar("uiScale", tostring(v))
    pcall(UIParent.SetScale, UIParent, v)
    applying = false
    F.Registry:Broadcast("FG_UI_SCALE_CHANGED", v)
    return true
end

------------------------------------------------------------ Keeping it

-- Blizzard applies its own scale as the game loads, after a resolution
-- change and after an options visit - which put a 0.60 back up to its
-- 0.64 floor at every login (CustomUI used to put it back; with CustomUI
-- gone, nothing did). The chosen scale is put back whenever the live one
-- differs. Two things are yours, not ours to undo: "Use UI Scale" switched
-- off in Blizzard's options (the game picks the scale itself then), and a
-- new value in the game's own setting (Blizzard's slider, or one set while
-- ForeverForge was off), which becomes your choice.
local BLIZZARD_FLOOR = 0.64

local function onScaleEvent(event)
    if applying or InCombatLockdown() then return end
    if getCVar("useUiScale") ~= "1" then return end
    local want = wanted()
    if not want then return end
    local cv = tonumber(getCVar("uiScale") or "")
    local blizzardPutBack = cv and (math.abs(cv - want) <= 0.005
        or (want < BLIZZARD_FLOOR and math.abs(cv - BLIZZARD_FLOOR) <= 0.005))
    if cv and not blizzardPutBack then
        F.Config:GetStore("core"):Set("general.uiScaleValue", clamp(cv))
        return
    end
    local live = round(UIParent:GetScale() or 1)
    if math.abs(live - want) <= 0.005 then return end
    US:Apply(want, false)
end

local ev = CreateFrame("Frame")
F.RegisterEvents(ev, "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED", "CVAR_UPDATE")
ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        -- First time: start from what the game has, so nothing jumps.
        if not wanted() then
            local cv = tonumber(getCVar("uiScale") or "")
            if cv and getCVar("useUiScale") == "1" then
                F.Config:GetStore("core"):Set("general.uiScaleValue", clamp(cv))
            end
        end
    end
    onScaleEvent(event)
    -- The game can place its own value a moment after loading.
    if event == "PLAYER_ENTERING_WORLD" then
        C_Timer.After(1, function() onScaleEvent("later") end)
    end
end)

--- The scale at which one interface pixel is one screen pixel, or nil.
function US:PixelPerfect()
    local h
    if GetPhysicalScreenSize then
        local ok, _, ph = pcall(GetPhysicalScreenSize)
        if ok and type(ph) == "number" and ph > 0 then h = ph end
    end
    if not h then return nil end
    return round(768 / h)
end

--- The settings row: a slider, and a button that picks pixel perfect.
function US:BuildRow(row)
    local W = F.Widgets
    local holder = F.NewFrame("Frame", nil, row)
    holder:SetSize(330, 26)

    local slider = W:Slider(holder, {
        min = US.MIN, max = US.MAX, step = US.STEP, width = 220,
        value = US:Get(),
        -- Dragging would rescale the whole screen under the cursor every
        -- frame, which throws the drag itself; apply when it settles.
        onChange = function(v)
            holder.want = v
            if holder.timer then holder.timer:Cancel() end
            local function try()
                holder.timer = nil
                if IsMouseButtonDown("LeftButton") then
                    holder.timer = C_Timer.NewTimer(0.25, try)   -- still dragging
                else
                    US:Apply(holder.want)
                end
            end
            holder.timer = C_Timer.NewTimer(0.35, try)
        end,
    })
    slider:SetPoint("LEFT", holder, "LEFT", 0, 0)
    holder.slider = slider

    local pp = W:Button(holder, "PIXEL", "ghost", 96, 24)
    pp:SetPoint("LEFT", slider, "RIGHT", 12, 0)
    W.AttachTooltip(pp, "Pixel perfect",
        "Pick the scale at which one interface pixel is one screen pixel, so thin lines and borders stay sharp.")
    pp:SetScript("OnClick", function()
        local v = US:PixelPerfect()
        if v then
            slider:SetValue(v, true)
            US:Apply(v)
        end
    end)

    function holder.fgUpdate()
        slider:SetValue(US:Get(), true)
    end
    return holder
end
