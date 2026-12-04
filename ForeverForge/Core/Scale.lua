--[[---------------------------------------------------------------------------
    ForeverForge - Core/Scale.lua

    One scale helper for the whole suite.

      F.Scale.Read(module, path, preset)   a saved percent -> a clamped scale
      F.Scale.FromPercent(pct, preset)     the same for a value you hold
      F.Scale.Product(a, b)                master x own, clamped
      F.Scale.Apply(frame, scale)          rescale without moving on screen
      F.Scale.Settings()                   the settings scale (core general.scale)
      F.Scale.Follow(frame, spec)          keep a frame at a setting's scale, live
      F.Scale.FollowSettings(frame, opts)  ...at the settings scale
      F.Scale.Target(spec)                 the scale a Follow spec gives now

    Settings-like windows (opened from the settings, or the suite's tool and
    dialog windows) follow the settings scale; main windows and on-screen
    panels keep their own sliders; popups follow their window.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge

local S = {}
F.Scale = S

local CLAMP = {
    window = { 0.5, 1.5 },
    settings = { 0.5, 1.3 },
    content = { 0.5, 1.2 },
}

local function clampFor(preset)
    local c = CLAMP[preset or "window"] or CLAMP.window
    if preset == nil or preset == "window" then
        local d = F.Defaults and F.Defaults.scale and F.Defaults.scale.clamp
        if d then c = d end
    end
    return c[1], c[2]
end

local function defaultPct(preset)
    local d = F.Defaults and F.Defaults.scale and F.Defaults.scale[preset or "window"]
    return d and d.default or 100
end

--- A percent (50..150) as a clamped scale; nil or junk -> the preset's default.
function S.FromPercent(pct, preset)
    pct = tonumber(pct) or defaultPct(preset)
    local lo, hi = clampFor(preset)
    return math.max(lo, math.min(hi, pct / 100))
end

--- A module's saved percent as a clamped scale.
function S.Read(moduleKey, path, preset)
    local store = F.Config and F.Config:GetStore(moduleKey)
    local pct = store and store:Get(path, defaultPct(preset)) or defaultPct(preset)
    return S.FromPercent(pct, preset)
end

--- a * b, clamped (a window's own scale under a master one).
function S.Product(a, b)
    local p = F.Defaults and F.Defaults.scale and F.Defaults.scale.product or { 0.3, 2.0 }
    return math.max(p[1], math.min(p[2], (a or 1) * (b or 1)))
end

local FIT = 0.95      -- a window never takes more than this much of the screen
local FIT_MIN = 0.2

--- The largest scale at which `frame` (at its current size) still fits in
--- FIT of UIParent's width and height. Returns `scale` unchanged when it fits
--- (or when the frame has no size yet).
function S.Fit(frame, scale)
    if not (frame and UIParent and frame.GetWidth) then return scale end
    local w, h = frame:GetWidth(), frame:GetHeight()
    local uw, uh = UIParent:GetWidth(), UIParent:GetHeight()
    if not (w and h and uw and uh) or w <= 0 or h <= 0 or uw <= 0 or uh <= 0 then return scale end
    -- Frame units -> UIParent units, at scale 1 (a parent other than UIParent
    -- may carry its own scale).
    local k = 1
    if frame ~= UIParent and frame.GetEffectiveScale and UIParent.GetEffectiveScale then
        local fe, fs, ue = frame:GetEffectiveScale(), frame:GetScale(), UIParent:GetEffectiveScale()
        if fe and fs and ue and fs > 0 and ue > 0 then k = (fe / fs) / ue end
    end
    local fit = math.min(uw * FIT / (w * k), uh * FIT / (h * k))
    if scale > fit then return math.max(FIT_MIN, fit) end
    return scale
end

local tracked = setmetatable({}, { __mode = "k" })   -- frame -> function() raw scale
local fitWatcher

local function fitFrame(frame)
    local raw = tracked[frame]
    if not raw then return end
    local ok, s = pcall(raw)
    if ok and type(s) == "number" and s > 0 then S.Apply(frame, s) end
end

local function startFitWatcher()
    if fitWatcher then return end
    fitWatcher = CreateFrame("Frame")
    fitWatcher:RegisterEvent("UI_SCALE_CHANGED")
    fitWatcher:RegisterEvent("DISPLAY_SIZE_CHANGED")
    fitWatcher:RegisterEvent("PLAYER_REGEN_ENABLED")
    fitWatcher:SetScript("OnEvent", function()
        for frame in pairs(tracked) do
            if frame:IsShown() then fitFrame(frame) end
        end
    end)
end

--- Register a window so a change of screen or UI scale fits it again.
--- `raw` returns the scale the setting asks for (before fitting).
function S.Track(frame, raw)
    if not (frame and raw) then return end
    tracked[frame] = raw
    startFitWatcher()
    if not frame.fgFitHooked then
        frame.fgFitHooked = true
        frame:HookScript("OnShow", function(self) fitFrame(self) end)
    end
end

--- Change a frame's scale without moving it on screen: its point offsets
--- are in its own (scaled) units, so they are converted too. The scale is
--- capped so the frame fits the screen (the saved setting is not touched).
function S.Apply(frame, scale)
    if frame.IsProtected and frame:IsProtected() and InCombatLockdown and InCombatLockdown() then
        return
    end
    scale = S.Fit(frame, scale)
    local old = frame:GetScale() or 1
    if math.abs(old - scale) < 0.001 then return end
    local point, rel, relPoint, x, y = frame:GetPoint()
    frame:SetScale(scale)
    if point then
        frame:ClearAllPoints()
        frame:SetPoint(point, rel, relPoint, (x or 0) * old / scale, (y or 0) * old / scale)
    end
end

--- "/forge resetscale": every scale setting back to its default (100%), the
--- settings window back in the middle. Returns a list of what it did.
function S.ResetAll()
    local did, n = {}, 0
    local core = F.Config and F.Config:GetStore("core")
    if core then core:Set("general.scale", 100) end
    for key, info in F.Registry:Iterate() do
        local store = F.Config:GetStore(key)
        for _, cat in ipairs(info.schema or {}) do
            for _, o in ipairs(cat.options or {}) do
                local k = o.key
                if store and type(k) == "string" and o.type == "slider" and k:lower():find("scale$")
                    and not (key == "core" and k == "general.scale") then
                    local d = tonumber(o.default) or 100
                    if store:Get(k, d) ~= d then store:Set(k, d) n = n + 1 end
                end
            end
        end
    end
    local sf = F.Settings and F.Settings.frame
    if sf then
        if sf.ResetPosition then sf:ResetPosition() end
        if sf.ApplyScale then sf:ApplyScale() end
    elseif type(ForeverForgeCharDB) == "table" and type(ForeverForgeCharDB.settingsPos) == "table" then
        local p = ForeverForgeCharDB.settingsPos
        ForeverForgeCharDB.settingsPos = (p.w or p.h) and { w = p.w, h = p.h } or nil
    end
    for frame in pairs(tracked) do
        if frame:IsShown() then fitFrame(frame) end
    end
    return n
end

--- The settings window's scale (core general.scale, 50-130%).
function S.Settings()
    return S.Read("core", "general.scale", "settings")
end

------------------------------------------------------------------ Follow

local followers = {}     -- frame -> spec
local pending = {}       -- frame -> true: waiting for the mouse / combat
local watcher

local function target(spec)
    local s = S.Read(spec.module or "core", spec.path or "general.scale", spec.preset or "settings")
    if spec.multiplier then
        local ok, m = pcall(spec.multiplier)
        if ok and type(m) == "number" then s = S.Product(s, m) end
    end
    return s
end

--- The scale a Follow spec asks for right now (for a frame placed before
--- it is first shown).
S.Target = function(spec) return target(spec or {}) end

local function apply(frame, spec)
    if frame.IsProtected and frame:IsProtected() and InCombatLockdown and InCombatLockdown() then
        pending[frame] = true
        return false
    end
    local s = target(spec)
    if spec.inPlace == false then
        frame:SetScale(S.Fit(frame, s))
    else
        S.Apply(frame, s)
    end
    if spec.onApplied then pcall(spec.onApplied, frame, s) end
    return true
end

local function flush()
    -- Applied once the mouse is let go (scaling under a dragged slider
    -- moves the slider, which moves the value...) and out of combat.
    if IsMouseButtonDown and IsMouseButtonDown("LeftButton") then return end
    if InCombatLockdown and InCombatLockdown() then return end
    watcher:Hide()
    for frame in pairs(pending) do
        pending[frame] = nil
        local spec = followers[frame]
        if spec and frame:IsShown() then apply(frame, spec) end
    end
end

local function schedule(frame)
    pending[frame] = true
    if not watcher then
        watcher = CreateFrame("Frame")
        watcher:SetScript("OnUpdate", flush)
        watcher:RegisterEvent("PLAYER_REGEN_ENABLED")
        watcher:SetScript("OnEvent", function(self) self:Show() end)
    end
    watcher:Show()
end

local listening
local function listen()
    if listening or not (F.Registry and F.Registry.On) then return end
    listening = true
    F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
        for frame, spec in pairs(followers) do
            local m, p = spec.module or "core", spec.path or "general.scale"
            -- A reset, an import or an undo (no path) can change it too.
            if (path == nil and (moduleKey == nil or moduleKey == m)) or (moduleKey == m and path == p)
                or (spec.alsoPaths and moduleKey == m and spec.alsoPaths[path]) then
                if frame:IsShown() then schedule(frame) end
            end
        end
    end)
end

--- Keep `frame` at a setting's scale: on every show, and live while shown.
---   spec.module, spec.path, spec.preset   default core / general.scale / "settings"
---   spec.multiplier = function() return n end   (e.g. a window's own scale)
---   spec.inPlace = false                         plain SetScale (no move)
---   spec.onApplied = function(frame, scale) end
---   spec.alsoPaths = { [path] = true }           more paths that change it
function S.Follow(frame, spec)
    if not frame then return end
    spec = spec or {}
    followers[frame] = spec
    S.Track(frame, function() return target(spec) end)
    listen()
    if not frame.fgScaleHooked then
        frame.fgScaleHooked = true
        frame:HookScript("OnShow", function(self)
            local sp = followers[self]
            if sp then apply(self, sp) end
        end)
    end
    if frame:IsShown() then apply(frame, spec) end
end

--- Follow the settings scale (core general.scale).
function S.FollowSettings(frame, opts)
    local spec = { module = "core", path = "general.scale", preset = "settings" }
    for k, v in pairs(opts or {}) do spec[k] = v end
    S.Follow(frame, spec)
end

--- Stop following (a frame being thrown away).
function S.Unfollow(frame)
    followers[frame] = nil
    pending[frame] = nil
end

------------------------------------------------------------------ Text size

--[[ One text size for the whole suite (Waywatcher 11-22: he plays further
    from the screen; the game's UI scale makes every window huge, and
    raising each addon's own sizes is a dozen places). Core general.textSize
    is a percent that multiplies every font size the suite sets (Media
    M:ApplyFont, so every window, and the UI module's frames, tooltips and
    bars through its own font path) - window sizes stay as they are.

      F.TextSize.Percent()      the size in use (100 = Normal)
      F.TextSize.Set(pct)       pick one (the same as the setting)
      F.TextSize.Toggle()       Far / Close: Normal <-> your size
                                (the key, /forge bigtext, the FAR button)
      F.TextSize.Apply()        put the saved size in effect (at load; on a
                                change: live, then FG_TEXT_SCALE_CHANGED)

    The setting keeps your far size too (general.textSizeFar), so the
    toggle goes back to the size you picked. ]]

local T = {}
F.TextSize = T

T.PRESETS = { { 100, "Normal" }, { 115, "Large" }, { 130, "Larger" }, { 150, "Largest" } }
T.MIN, T.MAX, T.STEP = 80, 175, 5
T.FAR_DEFAULT = 130

local function coreStore() return F.Config and F.Config:GetStore("core") end

local function clampPct(v)
    v = tonumber(v) or 100
    v = math.floor(v + 0.5)
    return math.max(T.MIN, math.min(T.MAX, v))
end
T.Clamp = clampPct

function T.Percent()
    local st = coreStore()
    return clampPct(st and st:Get("general.textSize", 100) or 100)
end

--- The size FAR goes to: the last one you picked other than Normal.
function T.FarPercent()
    local st = coreStore()
    local v = st and tonumber(st:Get("general.textSizeFar", T.FAR_DEFAULT))
    v = clampPct(v or T.FAR_DEFAULT)
    if v == 100 then v = T.FAR_DEFAULT end
    return v
end

function T.IsFar() return T.Percent() ~= 100 end

--- The name for a size: "Large (115%)", or "120%" for a custom one.
function T.Label(pct)
    pct = clampPct(pct or T.Percent())
    for _, p in ipairs(T.PRESETS) do
        if p[1] == pct then return pct == 100 and p[2] or (p[2] .. " (" .. pct .. "%)") end
    end
    return pct .. "%"
end

function T.Set(pct)
    local st = coreStore()
    if st then st:Set("general.textSize", clampPct(pct)) end
end

local toldReopen = false

--- Put the saved size in effect: every sized font string now, then the
--- windows and frames that lay out around their text redraw
--- (FG_TEXT_SCALE_CHANGED). quiet: at load, nothing to say.
function T.Apply(quiet)
    local pct = T.Percent()
    local M = F.Media
    if not (M and M.SetTextScale) then return false end
    -- The size you pick (other than Normal) is the one FAR goes back to.
    local st = coreStore()
    if st and pct ~= 100 and tonumber(st:Get("general.textSizeFar", T.FAR_DEFAULT)) ~= pct then
        st:Set("general.textSizeFar", pct)
    end
    if not M:SetTextScale(pct / 100) then return false end
    if F.Registry and F.Registry.Broadcast then F.Registry:Broadcast("FG_TEXT_SCALE_CHANGED", M.textScale) end
    if not quiet and not toldReopen then
        toldReopen = true
        F.Print("text size " .. T.Label(pct) .. ". It's live; a window that was already open sizes its rows to it the next time it opens.")
    end
    return true
end

--- Far / Close: Normal <-> the size you picked.
function T.Toggle()
    local now = T.Percent()
    local st = coreStore()
    T.toggling = true
    if now ~= 100 then
        if st then st:Set("general.textSizeFar", now) end
        T.Set(100)
    else
        T.Set(T.FarPercent())
    end
    T.toggling = false
    local pct = T.Percent()
    -- Applied right away (the setting's own listener waits for a slider
    -- to be let go; a key press has no slider).
    T.Apply(true)
    F.Print("text size: " .. (pct == 100 and "Close (Normal)" or ("Far, " .. T.Label(pct))) .. ".")
    if not toldReopen then
        toldReopen = true
        F.Print("A window that was already open sizes its rows to it the next time it opens.")
    end
    return pct
end

-- The setting, however it changed (the slider, a preset, an import, a
-- reset): applied once a slider being dragged is let go - resizing the
-- text under the slider moves the slider.
local waiter
local function applySoon()
    if not IsMouseButtonDown or not IsMouseButtonDown("LeftButton") then T.Apply() return end
    waiter = waiter or CreateFrame("Frame")
    waiter:SetScript("OnUpdate", function(w)
        if IsMouseButtonDown("LeftButton") then return end
        w:SetScript("OnUpdate", nil)
        T.Apply()
    end)
end

if F.Registry and F.Registry.On then
    F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
        if T.toggling then return end
        if (moduleKey == "core" and path == "general.textSize")
            or (path == nil and (moduleKey == nil or moduleKey == "core")) then
            applySoon()
        end
    end)
end

--- The settings row (Settings \194\187 Core \194\187 General \194\187 Text size): the
--- four sizes, and FAR / CLOSE next to them.
function T.BuildRow(row)
    local W, M = F.Widgets, F.Media
    local holder = F.NewFrame("Frame", nil, row)
    local seg = W:Segmented(holder, T.PRESETS, function(v) T.Set(v) end, { height = 26, fontSize = 11, pad = 16 })
    seg:SetPoint("LEFT", holder, "LEFT", 0, 0)
    seg:SetValue(T.Percent(), true)
    holder.seg = seg

    local far = W:Button(holder, T.IsFar() and "CLOSE" or "FAR", "ghost", 84, 26)
    far:SetPoint("LEFT", seg, "RIGHT", 10, 0)
    W.AttachTooltip(far, "Far / Close",
        "Swap between Normal text and your size (" .. T.Label(T.FarPercent()) .. "). Also /forge bigtext, and a key of your own: Key Bindings \194\187 AddOns \194\187 ForeverForge: Toggle large text.")
    far:SetScript("OnClick", function() T.Toggle() end)
    holder.far = far

    holder:SetSize((seg:GetWidth() or 240) + 10 + 84, 28)
    function holder.fgUpdate()
        seg:SetValue(T.Percent(), true)
        local label = far.label or far.text or (far.GetFontString and far:GetFontString())
        if label and label.SetText then label:SetText(T.IsFar() and "CLOSE" or "FAR") end
    end
    return holder
end

BINDING_HEADER_FOREVERFORGE = BINDING_HEADER_FOREVERFORGE or "ForeverForge"
BINDING_NAME_FOREVERFORGE_BIGTEXT = "Toggle large text"
