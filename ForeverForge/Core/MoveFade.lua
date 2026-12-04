--[[---------------------------------------------------------------------------
    ForeverForge - Core/MoveFade.lua

    Windows fade while you move (Core » Windows, off by default).

    Running round with your bags or the LFG board open, they fade to the
    "Fade to" level so you can see where you're going, and come back the
    moment you stop. Each window has its own box (bags open, the money bar
    with bags shut, the world map, the LFG board, the Skill Tracker), all
    greyed out while the feature itself is off. With the mouse over a
    window it stays solid (a setting).

    Each addon registers its own windows: F.MoveFade:Register(key, fn),
    where fn returns the frames (any of them nil when not built yet) and the
    setting is "fade.<key>" in the core's settings.

    The world map: Blizzard fades it by itself too (its Map Fade option).
    While ours does the map, Blizzard's is switched off so the two don't
    fight, and switched back the way it was when ours is. Switched off,
    Blizzard's fader still runs and eases the map back toward solid every
    frame, so while ours holds the map down it puts the map's alpha back
    after anyone else sets it (holdAlpha below).

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge

local MF = { targets = {}, order = {} }
F.MoveFade = MF

-- Each box's default: open bags yes, the closed money bar no (most people
-- who use it want it steady), the map and LFG board yes.
local DEFAULTS = { bags = true, moneyBar = false, worldmap = true, lfg = true, skills = false }

local function store() return F.Config:GetStore("core") end
local function get(path, fallback)
    local s = store()
    if not s then return fallback end
    local v = s:Get(path, fallback)
    if v == nil then return fallback end
    return v
end

--- @param key  the setting is "fade.<key>"
--- @param fn   returns the frames to fade (nils are skipped)
function MF:Register(key, fn)
    if not self.targets[key] then self.order[#self.order + 1] = key end
    self.targets[key] = fn
end

-- The other addons' windows have names of their own, so they're found
-- here and nothing has to be added to those addons.
MF:Register("bags", function() return _G.ForeverForgeBagsFrame end)
MF:Register("moneyBar", function() return _G.ForeverForgeBagsMoneyBar end)
MF:Register("worldmap", function() return _G.WorldMapFrame end)
MF:Register("lfg", function() return _G.ForeverForgeLFGBoard end)
MF:Register("skills", function() return _G.ForeverForgeSkillTrackerFrame end)

local function moving()
    if IsPlayerMoving then return IsPlayerMoving() and true or false end
    return (GetUnitSpeed and GetUnitSpeed("player") or 0) > 0
end

local FADE_TIME = 0.25        -- seconds for a full fade either way
local touched = {}            -- frame -> true while we hold its alpha down

------------------------------------------------------------ Holding the alpha

-- Blizzard's world map adds itself to its movement fader on every opening
-- (PlayerMovementFrameFader). With Map Fade off that fader doesn't stop:
-- every frame it eases the map's alpha a step back toward solid. Ours
-- ticks about 33 times a second, so in between the map crept up a little
-- and was pulled down again - a faint flicker. So for the frames listed
-- here, while ours holds them down, any other SetAlpha is put straight
-- back to ours. A hidden frame is let go (Blizzard sets the map solid as
-- it closes, which is right).
local HOLD = { worldmap = true }
local held = {}               -- frame -> the alpha ours last set
local hooked = {}
local setting = false         -- true while ours is the one calling SetAlpha

local function setAlpha(f, a)
    setting = true
    f:SetAlpha(a)
    setting = false
end

local function holdAlpha(f)
    if hooked[f] or not hooksecurefunc then return end
    hooked[f] = true
    pcall(hooksecurefunc, f, "SetAlpha", function(self)
        if setting then return end
        local a = held[self]
        if a and touched[self] and self:IsShown() then setAlpha(self, a) end
    end)
end

--- Ease one frame's alpha toward `want`.
local function step(f, want, dt)
    local cur = f:GetAlpha() or 1
    if math.abs(cur - want) < 0.01 then
        if want >= 0.99 then
            if touched[f] then setAlpha(f, 1) end
            touched[f] = nil
            held[f] = nil
        end
        return
    end
    local d = dt / FADE_TIME
    local new = cur < want and math.min(want, cur + d) or math.max(want, cur - d)
    setAlpha(f, new)
    touched[f] = new < 0.99 or nil
    held[f] = touched[f] and new or nil
end

------------------------------------------------------------ Blizzard's map fade

-- What Blizzard's Map Fade was before ours took over, kept in the saved
-- variables so it comes back right even after a restart in between.
local mapCvarSaved
local function savedSlot()
    return type(ForeverForgeDB) == "table" and ForeverForgeDB or nil
end
local function syncMapCvar(ours)
    if not (GetCVar and SetCVar) then return end
    local db = savedSlot()
    if mapCvarSaved == nil and db then mapCvarSaved = db.fgMapFadeSaved end
    if ours then
        if mapCvarSaved == nil then
            mapCvarSaved = GetCVar("mapFade") or "0"
            if db then db.fgMapFadeSaved = mapCvarSaved end
        end
        if GetCVar("mapFade") ~= "0" then pcall(SetCVar, "mapFade", "0") end
    elseif mapCvarSaved ~= nil then
        if mapCvarSaved ~= "0" then pcall(SetCVar, "mapFade", mapCvarSaved) end
        mapCvarSaved = nil
        if db then db.fgMapFadeSaved = nil end
    end
end

------------------------------------------------------------------- Driver

-- Frames handled this tick. Kept and emptied each tick rather than made
-- new 33 times a second.
local seen = {}

local function fadeOne(f, low, mv, hoverStops, dt)
    if f and f.IsShown and f:IsShown() then
        seen[f] = true
        local want = (mv and not (hoverStops and f:IsMouseOver())) and low or 1
        -- Only touch a frame we're fading (or brought down): its
        -- own alpha tricks are left alone otherwise.
        if want < 1 or touched[f] then step(f, want, dt) end
    end
end

-- "fade.enabled", read once after each settings change (nil = read it
-- again) instead of on every tick.
local fadeOn

local acc = 0
local driver = CreateFrame("Frame")
driver:SetScript("OnUpdate", function(self, elapsed)
    acc = acc + elapsed
    if acc < 0.03 then return end
    local dt = acc
    acc = 0
    if fadeOn == nil then fadeOn = get("fade.enabled", false) and true or false end
    local on = fadeOn
    if not on and next(touched) == nil then
        if mapCvarSaved ~= nil or (savedSlot() and savedSlot().fgMapFadeSaved) then syncMapCvar(false) end
        -- Off and nothing faded: sleep until a setting changes.
        self:Hide()
        return
    end
    syncMapCvar(on and get("fade.worldmap", DEFAULTS.worldmap) and true or false)
    local low = math.max(0.05, math.min(1, (tonumber(get("fade.alpha", 35)) or 35) / 100))
    local hoverStops = get("fade.mouseover", true)
    local mv = on and moving()
    wipe(seen)
    if on then
        for _, key in ipairs(MF.order) do
            if get("fade." .. key, DEFAULTS[key]) then
                local ok, a, b, c = pcall(MF.targets[key])
                if ok then
                    if HOLD[key] and a then holdAlpha(a) end
                    fadeOne(a, low, mv, hoverStops, dt)
                    fadeOne(b, low, mv, hoverStops, dt)
                    fadeOne(c, low, mv, hoverStops, dt)
                end
            end
        end
    end
    -- Off, unticked or hidden: back to solid.
    for f in pairs(touched) do
        if not seen[f] then step(f, 1, dt) end
    end
end)

-- Any settings change (a profile switch or reset too) wakes the driver and
-- has it read the switch again. So does login, when settings that arrived
-- late have been put back.
F.Registry:On("FG_SETTING_CHANGED", function()
    fadeOn = nil
    driver:Show()
end)
local waker = CreateFrame("Frame")
F.RegisterEvents(waker, "PLAYER_LOGIN")
waker:SetScript("OnEvent", function()
    fadeOn = nil
    driver:Show()
end)

----------------------------------------------------------------- Settings

--- The rows for Core » Windows.
function MF.SchemaOptions()
    local function box(key, name, desc, keywords)
        return {
            key = "fade." .. key, type = "toggle", default = DEFAULTS[key], requires = "fade.enabled",
            name = name, desc = desc, keywords = "fade transparent moving " .. keywords,
        }
    end
    return {
        {
            key = "fade.enabled", type = "toggle", default = false,
            name = "Fade windows while you move",
            desc = "Running round with your bags or the LFG board open, they fade so you can see where you're going - and come back the moment you stop. Pick which windows below.",
            keywords = "fade transparent transparency opacity moving running walking see through windows alpha",
        },
        {
            key = "fade.alpha", type = "slider", default = 35, requires = "fade.enabled",
            min = F.Defaults.fade.min, max = F.Defaults.fade.max, step = F.Defaults.fade.step, unit = F.Defaults.fade.unit,
            name = "Fade to",
            desc = "How see-through they get while you move: 10% is nearly invisible, 90% barely fades.",
            keywords = "fade transparent opacity alpha amount percent",
        },
        {
            key = "fade.mouseover", type = "toggle", default = true, requires = "fade.enabled",
            name = "Stay solid under the mouse",
            desc = "A window your mouse is over doesn't fade.",
            keywords = "fade mouse over hover solid",
        },
        box("bags", "Bags (open)", "Your bag window while it's open. (ForeverForge Bags)", "bags bag window open"),
        box("moneyBar", "Money bar (bags closed)", "The money bar that stays on screen while your bags are shut. (ForeverForge Bags)", "money bar dock closed bags"),
        box("worldmap", "World map", "The world map. While this is on, Blizzard's own Map Fade is switched off so the two don't fight; it comes back as it was when you turn this off.", "world map"),
        box("lfg", "LFG Bulletin Board", "The group board. (ForeverForge LFG Bulletin Board)", "lfg group board bulletin"),
        box("skills", "Skill Tracker", "The skill tracker. (ForeverForge Skill Tracker)", "skill tracker"),
    }
end
