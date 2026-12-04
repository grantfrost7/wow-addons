--[[---------------------------------------------------------------------------
    ForeverForge - Core/Bust.lua

    When you talk to an NPC, their bust flies into the window: a live 3D
    model of them leaves the NPC (their nameplate if it's on screen, else
    where you clicked), flies to the spot where the window's round portrait
    will be, the window unfurls out of that corner, and the bust melts into
    the portrait.

      F.Bust.Open(frame, portrait, opts)   the whole entrance: `frame` is the
                     window (already built, placed and shown), `portrait` its
                     portrait texture. The window stays invisible until the
                     bust lands. Returns false (window shown as is) when it
                     can't - setting off, no NPC, no model support.
      F.Bust.Fly(target, opts)             just the flight
        opts.unit      "npc" (default)
        opts.duration  seconds (default 0.5)
        opts.from      { x, y } in UIParent units
        opts.owner     a frame: the flight stops if it hides
        opts.hold      stay at the target when landed (until F.Bust.Release)
        opts.onLand    called once when it lands

    A 3D model can't be clipped to a circle, so the round portrait texture
    takes over as the model fades. The model sits on UIParent - never under
    a hidden holder (a PlayerModel under a scale-0.001 holder crashes the
    client).

    Setting: core "general.npcBust" (Automations » NPCs).

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge

local B = {}
F.Bust = B

local START_SIZE = 190
local FADE = 0.25       -- the bust melting into the portrait
local UNFURL = 0.28     -- the window opening out of the portrait corner
local model, driver
local flight            -- the flight in progress

local function enabled()
    local store = F.Config and F.Config:GetStore("core")
    return not store or store:Get("general.npcBust", true)
end
B.Enabled = enabled

local function ease(t) return 1 - (1 - t) ^ 3 end           -- fast, then settling
local function lerp(a, b, t) return a + (b - a) * t end

--- A region's centre and size in UIParent units.
local function placeOf(region)
    local x, y = region:GetCenter()
    if not x then return nil end
    local s = region:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return x * s, y * s, (region:GetWidth() or 40) * s
end

local function isSecret(v) return issecretvalue and issecretvalue(v) or false end

--- May this nameplate be measured? Forever restricts some nameplates, and
--- asking where one is throws "Can't measure restricted regions" - which
--- stopped the shop window from ever appearing (Breitan, 10-03).
local function measurable(plate)
    if plate.IsForbidden and plate:IsForbidden() then return false end
    if plate.IsAnchoringRestricted then
        local ok, restricted = pcall(plate.IsAnchoringRestricted, plate)
        if not ok or isSecret(restricted) or restricted then return false end
    end
    return true
end

--- Where the NPC is on screen: their nameplate (just under it, at the
--- head), else the cursor (you just clicked them), else mid-screen.
local function startPoint(unit)
    local NP = C_NamePlate
    if NP and NP.GetNamePlates and UnitIsUnit then
        for _, plate in ipairs(NP.GetNamePlates() or {}) do
            local tok = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
            local okU, same = pcall(UnitIsUnit, tok or "", unit)
            if tok and okU and same == true and measurable(plate) then
                local ok, x, y = pcall(plate.GetCenter, plate)
                if ok and x and not isSecret(x) and not isSecret(y) then
                    local s = plate:GetEffectiveScale() / UIParent:GetEffectiveScale()
                    return x * s, y * s - 40
                end
            end
        end
    end
    local cx, cy = GetCursorPosition()
    local es = UIParent:GetEffectiveScale()
    if cx and cy and (cx > 0 or cy > 0) then return cx / es, cy / es end
    return UIParent:GetWidth() / 2, UIParent:GetHeight() * 0.55
end

local function stop()
    local fl = flight
    flight = nil
    if model then model:Hide() end
    if driver then driver:Hide() end
    if fl then
        if fl.target and fl.target.SetAlpha then fl.target:SetAlpha(fl.targetAlpha or 1) end
        if fl.onStop then pcall(fl.onStop) end
    end
end
B.Stop = stop

--- Let a held bust go: it melts into the portrait.
function B.Release()
    local fl = flight
    if fl and fl.landed and not fl.releasedAt then fl.releasedAt = fl.t end
end

local function step(_, elapsed)
    local fl = flight
    if not fl then driver:Hide() return end
    if fl.owner and not fl.owner:IsShown() then stop() return end
    fl.t = fl.t + elapsed

    if not fl.landed then
        local p = math.min(1, fl.t / fl.duration)
        local e = ease(p)
        -- The portrait may still be moving (the window laying out).
        local tx, ty, tw = placeOf(fl.target)
        if tx then fl.tx, fl.ty, fl.tw = tx, ty, tw end
        local size = lerp(START_SIZE, fl.tw, e)
        model:ClearAllPoints()
        model:SetPoint("CENTER", UIParent, "BOTTOMLEFT", lerp(fl.fx, fl.tx, e), lerp(fl.fy, fl.ty, e))
        model:SetSize(size, size)
        model:SetAlpha(math.min(1, p / 0.15))
        if p >= 1 then
            fl.landed = true
            fl.landedAt = fl.t
            if fl.onLand then pcall(fl.onLand) end
            if not fl.hold then fl.releasedAt = fl.t end
        end
        return
    end

    -- Landed: follow the portrait (the window may be unfurling round it).
    local tx, ty, tw = placeOf(fl.target)
    if tx then
        model:ClearAllPoints()
        model:SetPoint("CENTER", UIParent, "BOTTOMLEFT", tx, ty)
        model:SetSize(tw, tw)
    end
    if fl.releasedAt then
        local q = math.min(1, (fl.t - fl.releasedAt) / FADE)
        model:SetAlpha(1 - q)
        if fl.target.SetAlpha then fl.target:SetAlpha((fl.targetAlpha or 1) * q) end
        if q >= 1 then stop() end
    elseif fl.t - fl.landedAt > 3 then
        B.Release()     -- never left hanging
    end
end

local function ensure()
    if model then return true end
    local ok, m = pcall(CreateFrame, "PlayerModel", "ForeverForgeBustModel", UIParent)
    if not ok or not m then return false end
    model = m
    model:SetFrameStrata("DIALOG")
    model:EnableMouse(false)
    model:Hide()
    driver = CreateFrame("Frame")
    driver:Hide()
    -- An error mid-flight (a client whose model or anchors behave
    -- differently) must end the flight, or the window it was opening stays
    -- invisible - shown and clickable but not drawn (Krowe, core 1.27.1).
    driver:SetScript("OnUpdate", function(self, elapsed)
        local ok = pcall(step, self, elapsed)
        if not ok then stop() end
    end)
    return true
end

--- Fly the NPC's bust into `target` (a portrait texture or frame).
function B.Fly(target, opts)
    if not (target and enabled()) then return false end
    opts = opts or {}
    local unit = opts.unit or "npc"
    if not (UnitExists and UnitExists(unit)) then return false end
    if not ensure() then return false end
    stop()

    local tx, ty, tw = placeOf(target)
    if not tx then return false end
    local fx, fy
    if opts.from then fx, fy = opts.from[1], opts.from[2]
    else
        local ok, x, y = pcall(startPoint, unit)
        if ok and x then fx, fy = x, y else fx, fy = UIParent:GetWidth() / 2, UIParent:GetHeight() * 0.55 end
    end

    model:SetSize(START_SIZE, START_SIZE)
    model:ClearAllPoints()
    model:SetPoint("CENTER", UIParent, "BOTTOMLEFT", fx, fy)
    model:SetAlpha(0)
    model:Show()
    pcall(model.ClearModel, model)
    pcall(model.SetUnit, model, unit)
    -- Head and shoulders, facing us.
    pcall(model.SetPortraitZoom, model, 0.85)
    pcall(model.SetCamDistanceScale, model, 1)
    pcall(model.SetRotation, model, 0)

    flight = {
        target = target, owner = opts.owner, duration = opts.duration or 0.5, t = 0,
        fx = fx, fy = fy, tx = tx, ty = ty, tw = tw,
        hold = opts.hold, onLand = opts.onLand, onStop = opts.onStop,
        targetAlpha = target.GetAlpha and target:GetAlpha() or 1,
    }
    if target.SetAlpha then target:SetAlpha(0) end
    driver:Show()
    return true
end

------------------------------------------------------------------ Unfurl

-- The window grows out of its portrait corner and fades in. `done` runs
-- when it has opened. Without animation support it just appears.
local function unfurl(frame, portrait, done)
    -- Visible first, whatever happens below.
    frame:SetAlpha(1)
    local ag = frame.fgUnfurl
    if not ag then
        local ok, g = pcall(frame.CreateAnimationGroup, frame)
        if not ok or not g then frame:SetAlpha(1) if done then done() end return end
        ag = g
        ag.scale = ag:CreateAnimation("Scale")
        ag.alpha = ag:CreateAnimation("Alpha")
        frame.fgUnfurl = ag
    end
    local sc, al = ag.scale, ag.alpha
    -- Grow from the portrait's centre (offset from the window's top left).
    local ox, oy = 40, -40
    local px, py = portrait:GetCenter()
    local l, t = frame:GetLeft(), frame:GetTop()
    if px and l and t then
        local k = portrait:GetEffectiveScale() / frame:GetEffectiveScale()
        ox, oy = px * k - l, py * k - t
    end
    if sc.SetScaleFrom then sc:SetScaleFrom(0.08, 0.08) sc:SetScaleTo(1, 1)
    elseif sc.SetFromScale then sc:SetFromScale(0.08, 0.08) sc:SetToScale(1, 1) end
    if sc.SetOrigin then sc:SetOrigin("TOPLEFT", ox, oy) end
    sc:SetDuration(UNFURL)
    if sc.SetSmoothing then sc:SetSmoothing("OUT") end
    al:SetFromAlpha(0)
    al:SetToAlpha(1)
    al:SetDuration(UNFURL * 0.7)
    ag:SetScript("OnFinished", function() if done then done() end end)
    ag:SetScript("OnStop", function() frame:SetAlpha(1) if done then done() end end)
    -- Visible from now: the animation draws it from its first state (tiny,
    -- transparent). Never left waiting on the animation to make it show.
    frame:SetAlpha(1)
    ag:Play()
end

--- The whole entrance (see the top of the file).
function B.Open(frame, portrait, opts)
    if not (frame and portrait and enabled()) then return false end
    opts = opts or {}
    local unit = opts.unit or "npc"
    if not (UnitExists and UnitExists(unit)) then return false end
    -- Invisible but laid out, so the portrait's final spot is known.
    frame:SetAlpha(0)
    -- Whatever goes wrong in the flight, the window is never left invisible
    -- (an error in here used to leave it at alpha 0 - Breitan, 10-03).
    local flew, ok = pcall(B.Fly, portrait, {
        unit = unit, owner = frame, hold = true, duration = opts.duration,
        onLand = function()
            if not pcall(unfurl, frame, portrait, function() B.Release() end) then
                frame:SetAlpha(1)
                B.Release()
            end
        end,
        -- Stopped early (window closed, a new flight): never leave it invisible.
        onStop = function() frame:SetAlpha(1) end,
    })
    if not (flew and ok) then
        frame:SetAlpha(1)
        if not flew then stop() end
        return false
    end
    -- Last safety net: whatever went wrong, the window is visible a moment
    -- after the flight should have ended.
    C_Timer.After((opts.duration or 0.5) + 1.5, function()
        if frame:IsShown() and frame:GetAlpha() < 1 then frame:SetAlpha(1) end
    end)
    return ok
end
