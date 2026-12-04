--[[---------------------------------------------------------------------------
    ForeverForge - Core/FlightTimer.lua

    Flight timer (Walord, 10-12): take a flight and a small window shows
    where you're going and how long until you land - a countdown with a bar
    for a route flown before, a stopwatch counting up for a new one. Each
    landing saves the route's time (account-wide), so the next flight on it
    counts down. Drag the window to move it; its x hides it until the
    next flight. Drawn in the suite's skin: a parchment scroll with the old
    flight map's route art in the Blizzard skins, the suite's panel with a
    glowing route in ForeverForge's. Core » Tweaks: "Flight timer".

    How: TakeTaxiNode (hooked, nothing replaced) says where from and where
    to; the flight starts when the game puts you on the taxi and ends when
    it takes you off. A flight cut short (Request early landing) or one
    that ends oddly fast or slow isn't saved. A /reload mid-flight picks the
    clock up again from the saved start (server time).

    Routes: "from>to#hops" by the flight master names - a new flight path
    learned in between can change the hops, and with them the time.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
local M = F.Media

local FT = {}
F.FlightTimer = FT

FT.MIN, FT.MAX = 5, 30 * 60     -- a flight shorter or longer than this isn't saved
FT.START_WAIT = 6               -- seconds after the click for the game to put you on the taxi
FT.DONE_SHOW = 4                -- seconds the "arrived" line stays

local function store() return F.Config:GetStore("core") end
function FT.Enabled() return store():Get("tweaks.flightTimer", true) ~= false end

local function now() return GetTime() end
local function serverNow() return (GetServerTime and GetServerTime()) or time() end

--- The saved routes: { [route] = { t = seconds, n = flights, at = server time } }.
function FT.Data()
    ForeverForgeDB = ForeverForgeDB or {}
    ForeverForgeDB.flights = ForeverForgeDB.flights or { routes = {} }
    local d = ForeverForgeDB.flights
    d.routes = d.routes or {}
    return d
end

function FT.Route(from, to, hops)
    if not (from and to) then return nil end
    return tostring(from) .. ">" .. tostring(to) .. "#" .. tostring(tonumber(hops) or 1)
end

--- The saved time for a route, or nil (never flown).
function FT.Known(route)
    local r = route and FT.Data().routes[route]
    return type(r) == "table" and tonumber(r.t) or nil
end

--- A finished flight: saved (the newest time wins - routes don't change
--- speed, and an old guess shouldn't linger).
function FT.Save(route, secs)
    secs = tonumber(secs)
    if not route or not secs or secs < FT.MIN or secs > FT.MAX then return false end
    local routes = FT.Data().routes
    local r = routes[route] or { n = 0 }
    r.t, r.n, r.at = math.floor(secs + 0.5), (r.n or 0) + 1, serverNow()
    routes[route] = r
    return true
end

------------------------------------------------------- Estimated times

-- A route never flown (dupre3867 / malithor 11-08: "can this be added
-- without timing it ourselves?"): its length comes from the game's taxi
-- map (every hop, start to end), and your own flights tell how fast you
-- fly - so the perk that shortens flights is counted by itself. Speed is
-- kept per taxi map (each continent's map has its own scale):
-- d.speed[mapID] = { dist = map units flown, secs = seconds }.

--- The route's length on the taxi map (map units), and that map's ID.
function FT.PathLength(index)
    if not (GetNumRoutes and TaxiGetSrcX and TaxiGetSrcY and TaxiGetDestX and TaxiGetDestY) then return nil end
    local ok, hops = pcall(GetNumRoutes, index)
    if not ok or type(hops) ~= "number" or hops < 1 then return nil end
    local total = 0
    for r = 1, hops do
        local ok2, sx, sy, dx, dy = pcall(function()
            return TaxiGetSrcX(index, r), TaxiGetSrcY(index, r), TaxiGetDestX(index, r), TaxiGetDestY(index, r)
        end)
        if not (ok2 and type(sx) == "number" and type(sy) == "number" and type(dx) == "number" and type(dy) == "number") then
            return nil
        end
        total = total + math.sqrt((dx - sx) ^ 2 + (dy - sy) ^ 2)
    end
    local map = GetTaxiMapID and select(2, pcall(GetTaxiMapID)) or nil
    if type(map) ~= "number" then map = 0 end
    return total > 0 and total or nil, map
end

--- How long a route of `dist` should take on `map`, from your flights
--- there (nil until you've flown one on that map).
function FT.Estimate(dist, map)
    local sp = FT.Data().speed
    sp = type(sp) == "table" and sp[map or 0]
    if not (dist and type(sp) == "table" and (sp.dist or 0) > 0 and (sp.secs or 0) > 0) then return nil end
    return dist * sp.secs / sp.dist
end

--- A flight that landed: its length and time feed the speed for its map
--- (the last 20 flights' worth, so a slower start fades).
function FT.Learn(dist, map, secs)
    if not (dist and dist > 0 and secs and secs >= FT.MIN and secs <= FT.MAX) then return end
    local d = FT.Data()
    d.speed = d.speed or {}
    local sp = d.speed[map or 0] or { dist = 0, secs = 0, n = 0 }
    if (sp.n or 0) >= 20 then
        sp.dist, sp.secs, sp.n = sp.dist * 19 / sp.n, sp.secs * 19 / sp.n, 19
    end
    sp.dist, sp.secs, sp.n = sp.dist + dist, sp.secs + secs, (sp.n or 0) + 1
    d.speed[map or 0] = sp
end

--- "1:05", "12:40", "1:02:03".
function FT.Clock(secs)
    secs = math.max(0, math.floor((tonumber(secs) or 0) + 0.5))
    local h, m, s = math.floor(secs / 3600), math.floor(secs / 60) % 60, secs % 60
    if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
    return string.format("%d:%02d", m, s)
end

--- A flight master's name without the zone ("Stormwind, Elwynn" -> "Stormwind").
local function short(name)
    return (tostring(name or ""):match("^([^,]+)")) or tostring(name or "")
end

------------------------------------------------------------- The flight

-- pending: clicked, waiting for the game to put you on the taxi.
-- flight: { route, to, start (GetTime), known (secs or nil), early }
local pending, flight

local function onTaxi() return UnitOnTaxi and UnitOnTaxi("player") and true or false end

--- The flight master you're at: the node the map says is CURRENT.
local function currentNode()
    if not (NumTaxiNodes and TaxiNodeGetType and TaxiNodeName) then return nil end
    for i = 1, NumTaxiNodes() or 0 do
        if TaxiNodeGetType(i) == "CURRENT" then return TaxiNodeName(i) end
    end
end

--- TakeTaxiNode ran (a click on a flight point): remember the route.
function FT.OnTake(index)
    if not FT.Enabled() then return end
    local to = TaxiNodeName and TaxiNodeName(index)
    local from = currentNode()
    local hops = GetNumRoutes and GetNumRoutes(index) or 1
    local route = FT.Route(from, to, hops)
    if not route then return end
    local dist, map = FT.PathLength(index)
    pending = { route = route, to = to, at = now(), dist = dist, map = map }
    FT.Watch()
end

--- On the taxi: the clock starts (or picks up after a /reload).
function FT.Begin(p, elapsed)
    flight = { route = p.route, to = p.to, start = now() - (elapsed or 0), known = FT.Known(p.route),
        dist = p.dist, map = p.map }
    -- Never flown: an estimate from its length and your speed.
    if not flight.known then
        local est = FT.Estimate(p.dist, p.map)
        if est then flight.known, flight.estimated = est, true end
    end
    pending = nil
    -- Kept for a /reload mid-flight.
    FT.Data().current = { route = flight.route, to = flight.to, start = serverNow() - (elapsed or 0) }
    FT.Show()
end

--- Off the taxi: saved unless it was cut short, then "arrived" for a moment.
function FT.Finish()
    local f = flight
    flight = nil
    FT.Data().current = nil
    if not f then FT.Hide() return end
    local secs = now() - f.start
    local saved = not f.early and not f.resumed and FT.Save(f.route, secs)
    if saved then FT.Learn(f.dist, f.map, secs) end
    FT.Arrived(f, secs, saved)
end

-- Taxi state is checked a few times a second while something is going on
-- (the game's control events alone miss a /reload or a dismount).
local watcher = CreateFrame("Frame")
local acc = 0
watcher:Hide()

--- One look: on the taxi yet, still on it, landed? false = nothing left
--- to watch.
function FT.Step()
    if pending and not flight then
        if onTaxi() then FT.Begin(pending)
        elseif now() - pending.at > FT.START_WAIT then pending = nil end
    elseif flight then
        if not onTaxi() then FT.Finish() else FT.Tick() end
    end
    return (pending or flight) and true or false
end

watcher:SetScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if acc < 0.2 then return end
    acc = 0
    if not FT.Step() then watcher:Hide() end
end)
function FT.Watch() acc = 0.2 watcher:Show() end
function FT.State() return pending, flight end

------------------------------------------------------------- The window

-- Two looks, by the suite's skin (Walord, 10-12):
--   Blizzard skins: a rolled parchment scroll (the game's own art), the
--     destination in gold, and the route drawn the way the old flight map
--     drew it - taxi node icons at each end, the taxi line between - with
--     your faction's flight mount flying along it.
--   ForeverForge: the suite's panel, a glowing teal route between two
--     node dots, the same mount.
-- The traveler is the game's own 3D model of the flight mount - the
-- flight master's gryphon (Alliance) or wind rider (Horde) - flapping its
-- wings (no image files; Walord 10-12). A known route: it flies from start
-- to end as the clock counts down. A new route (stopwatch): it flies back
-- and forth, turning at each end. No model frame: the winged-boot icon.
-- The x hides the window until the next flight.

local SCROLL = "islands-queue-card-namescroll"   -- 198 x 58, rolled ends
-- The flight map's own art (atlases this client has; checked before use).
local TRAVELER = "flightmaster"                 -- the winged boot
local NODE = "taxinode_neutral"                 -- a flight point
local LINE = "_ui-taxi-line-horizontal"         -- the route line

-- The flight mounts (CreatureDisplayInfo, from the client's own data):
-- the brown flight master gryphon and the wind rider.
FT.MOUNT = { Alliance = 1149, Horde = 295 }
-- Flying, else running (an animation the model lacks is skipped).
FT.FLY_ANIMS = { 135, 548, 5 }
-- Side on, a little toward you: facing right / left along the route
-- (10-13 in game: the first try had these the wrong way round).
FT.FACE_RIGHT = math.pi / 2 - 0.35
FT.FACE_LEFT = -math.pi / 2 + 0.35
-- The model's frame, and how far above the route line its middle sits.
-- In game the gryphon draws ~11 below its frame's middle: 18 puts it
-- just over the line, close under the clock (10-13 screenshot).
FT.MODEL_W, FT.MODEL_H = 70, 54
FT.MODEL_LIFT = 18

local win, closedThisFlight

--- Which look the window is drawn in now.
local function lookNow()
    if M:IsBlizzard() then return (M.IsClassic and M:IsClassic()) and "classic" or "metal" end
    return "forge"
end

local function savePos(w)
    local x, y = w:GetCenter()
    local ux, uy = UIParent:GetCenter()
    if not (x and ux) then return end
    local s = w:GetEffectiveScale() / UIParent:GetEffectiveScale()
    store():Set("tweaks.flightPos", { x = x * s - ux, y = y * s - uy })
end

local function texture(parent, layer, sub)
    local t = parent:CreateTexture(nil, layer or "ARTWORK", nil, sub)
    return t
end

--- The traveler: the flight mount as a live 3D model, flapping, or (no
--- model frames) the winged-boot icon.
function FT.Traveler(parent, blizz)
    local ok, m = pcall(CreateFrame, "PlayerModel", nil, parent)
    if ok and m and m.SetDisplayInfo then
        m.isModel = true
        m:SetSize(FT.MODEL_W, FT.MODEL_H)
        m:SetFrameLevel((parent:GetFrameLevel() or 1) + 5)
        -- Facing and the flying animation: again whenever the model
        -- (re)loads, since a new model faces you and stands still.
        local function pose(self)
            if self.posing then return end
            self.posing = true
            self.faced = false
            FT.Face(self, self.right ~= false)
            for _, anim in ipairs(FT.FLY_ANIMS) do
                local has = true
                if self.HasAnimation then
                    local okH, yes = pcall(self.HasAnimation, self, anim)
                    has = not okH or yes ~= false
                end
                if has then pcall(self.SetAnimation, self, anim) break end
            end
            self.posing = false
        end
        -- Which mount. SetDisplayInfo can fire OnModelLoaded at once (a
        -- cached model): that only poses it - setting the model again
        -- from there looped until the stack ran out (10-13).
        local function dress(self)
            if self.dressing then return end
            self.dressing = true
            local faction = UnitFactionGroup and UnitFactionGroup("player")
            local id = FT.MOUNT[faction] or FT.MOUNT.Alliance
            pcall(self.SetDisplayInfo, self, id)
            if self.SetPortraitZoom then pcall(self.SetPortraitZoom, self, 0) end
            self.dressing = false
            pose(self)
        end
        m:SetScript("OnShow", dress)
        if m.HookScript then pcall(m.HookScript, m, "OnModelLoaded", pose) end
        dress(m)
        return m
    end
    local t = texture(parent, "OVERLAY")
    if M:AtlasOK(TRAVELER) then t:SetAtlas(TRAVELER, false) else t:SetTexture(M.texture.circle) end
    t:SetSize(blizz and 20 or 18, blizz and 20 or 18)
    return t
end

--- Turn the model to fly right (true) or left. The icon doesn't turn.
function FT.Face(trav, right)
    if not (trav and trav.isModel) then return end
    right = right and true or false
    if trav.right == right and trav.faced then return end
    trav.right, trav.faced = right, true
    if trav.SetFacing then pcall(trav.SetFacing, trav, right and FT.FACE_RIGHT or FT.FACE_LEFT) end
end

local function build()
    local look = lookNow()
    if win and win.look == look then return win end
    if win then win:Hide() end
    local blizz = look ~= "forge"
    local scroll = blizz and M:AtlasOK(SCROLL)

    local w = F.NewFrame("Frame", win and nil or "ForeverForgeFlightTimer", UIParent)
    w.look = look
    w.scroll = scroll and true or false
    w:SetFrameStrata("MEDIUM")
    w:SetClampedToScreen(true)
    w:SetMovable(true)
    w:EnableMouse(true)
    w:RegisterForDrag("LeftButton")
    w:SetScript("OnDragStart", function(f) f:StartMoving() end)
    w:SetScript("OnDragStop", function(f) f:StopMovingOrSizing() savePos(f) end)

    -- The inside the text and route keep to (the scroll's rolled ends and
    -- curled edges stay clear).
    local padL, padR
    if scroll then
        -- Taller than the art: its flat band holds the title, the clock
        -- and the whole route with the mount flying on it, inside the
        -- parchment (Walord 10-12: not on its bottom edge).
        w:SetSize(330, 150)
        -- The parchment's flat band is about 28-113 down (measured on two
        -- 10-13 screenshots, middle ~71): title, clock, mount and route
        -- sit in one block, 42-100, centred on it (Walord 10-13).
        w.titleTop, w.lineY = 42, 98
        local bg = texture(w, "BACKGROUND")
        bg:SetAtlas(SCROLL, false)
        bg:SetAllPoints()
        w.bg = bg
        padL, padR = 52, 58
    else
        w:SetSize(262, 104)
        M:CreatePanel(w, "panel")
        padL, padR = 16, 16
        w.titleTop, w.lineY = 16, 76
        -- ForeverForge: a soft teal glow along the top edge.
        if not blizz then
            local glow = texture(w, "BORDER")
            glow:SetTexture(M.texture.glowSoft)
            glow:SetVertexColor(M.unpackColor(M.color.accent))
            glow:SetAlpha(0.18)
            glow:SetPoint("TOPLEFT", w, "TOPLEFT", 6, -1)
            glow:SetPoint("TOPRIGHT", w, "TOPRIGHT", -6, -1)
            glow:SetHeight(18)
        end
    end
    w.padL, w.padR = padL, padR

    -- Title: "Flying to" small, the place big.
    local gold = { 1, 0.82, 0 }
    w.title = M:Label(w, "", "display", 13, blizz and gold or M.color.text)
    w.title:SetPoint("TOP", w, "TOP", 0, -w.titleTop)
    w.title:SetWidth(w:GetWidth() - padL - padR - 40)
    w.title:SetWordWrap(false)
    if blizz then w.title:SetShadowColor(0, 0, 0, 1) w.title:SetShadowOffset(1, -1) end

    -- The clock, and what it means beside it.
    w.clock = M:Label(w, "", "mono", blizz and 19 or 20, blizz and { 1, 0.96, 0.86 } or M.color.text)
    w.clock:SetPoint("TOP", w.title, "BOTTOM", -24, -2)
    w.clock:SetShadowColor(0, 0, 0, 1)
    w.clock:SetShadowOffset(1, -1)
    w.note = M:Label(w, "", "body", 10, blizz and { 0.93, 0.85, 0.66 } or M.color.textDim)
    w.note:SetPoint("LEFT", w.clock, "RIGHT", 8, -1)
    w.note:SetWordWrap(false)
    if blizz then w.note:SetShadowColor(0, 0, 0, 1) w.note:SetShadowOffset(1, -1) end

    -- The route: a node at each end, the line between, the traveler on it.
    local route = F.NewFrame("Frame", nil, w)
    -- Its line just under the clock: the mount flies over it.
    route:SetPoint("LEFT", w, "TOPLEFT", padL, -w.lineY)
    route:SetPoint("RIGHT", w, "TOPRIGHT", -padR, -w.lineY)
    route:SetHeight(14)
    w.route = route
    local from = texture(route, "ARTWORK", 2)
    local to = texture(route, "ARTWORK", 2)
    local line = texture(route, "ARTWORK", 0)
    local done = texture(route, "ARTWORK", 1)
    if blizz and M:AtlasOK(NODE) and M:AtlasOK(LINE) then
        for _, n in ipairs({ from, to }) do n:SetAtlas(NODE, false) n:SetSize(16, 16) end
        line:SetAtlas(LINE, false) line:SetHeight(10) line:SetVertexColor(1, 0.88, 0.6, 0.8)
        done:SetAtlas(LINE, false) done:SetHeight(10) done:SetVertexColor(0.6, 1, 0.5, 1)
    elseif blizz then
        for _, n in ipairs({ from, to }) do
            n:SetTexture(M.texture.circle) n:SetSize(9, 9) n:SetVertexColor(1, 0.82, 0)
        end
        line:SetTexture(M.texture.blank) line:SetHeight(2) line:SetVertexColor(1, 0.88, 0.6, 0.5)
        done:SetTexture(M.texture.blank) done:SetHeight(2) done:SetVertexColor(0.6, 1, 0.5, 1)
    else
        for _, n in ipairs({ from, to }) do
            n:SetTexture(M.texture.circle)
            n:SetSize(9, 9)
        end
        from:SetVertexColor(M.unpackColor(M.color.accent))
        to:SetVertexColor(M.unpackColor(M.color.text))
        line:SetTexture(M.texture.blank) line:SetHeight(2) line:SetVertexColor(1, 1, 1, 0.12)
        done:SetTexture(M.texture.blank) done:SetHeight(2) done:SetVertexColor(M.unpackColor(M.color.accent))
        local glow = texture(route, "ARTWORK", 1)
        glow:SetTexture(M.texture.glowSoft)
        glow:SetVertexColor(M.unpackColor(M.color.accent))
        glow:SetAlpha(0.35)
        glow:SetHeight(12)
        glow:SetPoint("LEFT", done, "LEFT", -4, 0)
        glow:SetPoint("RIGHT", done, "RIGHT", 4, 0)
        w.doneGlow = glow
    end
    from:SetPoint("CENTER", route, "LEFT", 0, 0)
    to:SetPoint("CENTER", route, "RIGHT", 0, 0)
    line:SetPoint("LEFT", from, "CENTER", 0, 0)
    line:SetPoint("RIGHT", to, "CENTER", 0, 0)
    done:SetPoint("LEFT", from, "CENTER", 0, 0)
    w.line, w.done, w.from, w.to = line, done, from, to

    w.trav = FT.Traveler(route, blizz)

    -- The x: hidden until the next flight.
    local close = F.Widgets and F.Widgets.CloseButton and F.Widgets:CloseButton(w)
    if close then
        if not blizz then close:SetSize(18, 18) end
        close:SetScale(blizz and 0.8 or 1)
        if scroll then
            close:SetPoint("TOPRIGHT", w, "TOPRIGHT", -60, -34)
        else
            close:SetPoint("TOPRIGHT", w, "TOPRIGHT", -5, -5)
        end
        close:SetScript("OnClick", function()
            closedThisFlight = flight and flight.route or true
            w:Hide()
        end)
        w.close = close
    end

    if F.Widgets and F.Widgets.AttachTooltip then
        F.Widgets.AttachTooltip(w, "Flight timer",
            "How long until you land. A route you haven't flown before counts up, and its time is saved when you land, so next time it counts down. Drag to move it; the x hides it until your next flight. Core \194\187 Tweaks: Flight timer.")
    end

    -- A new route (no end to aim for): back and forth, turning at the
    -- ends. Always a gentle rise and fall, as on a real flight.
    w:SetScript("OnUpdate", function(f, dt)
        f.t = (f.t or 0) + dt
        local bob = math.sin(f.t * 2.2) * 2
        if f.drift then
            f.frac = math.sin(f.t * 0.45) * 0.5 + 0.5
            FT.Face(f.trav, math.cos(f.t * 0.45) >= 0)
        end
        local width = f.route:GetWidth() or 0
        f.trav:ClearAllPoints()
        f.trav:SetPoint("CENTER", f.route, "LEFT", width * (f.frac or 0), (f.trav.isModel and FT.MODEL_LIFT or 1) + bob)
    end)

    w:Hide()
    win = w
    return w
end
FT.Frame = function() return win end

local function place(w)
    w:ClearAllPoints()
    local p = store():Get("tweaks.flightPos")
    if type(p) == "table" and p.x and p.y then
        w:SetPoint("CENTER", UIParent, "CENTER", p.x, p.y)
    else
        w:SetPoint("TOP", UIParent, "TOP", 0, -140)
    end
end

function FT.Show()
    if closedThisFlight and flight and closedThisFlight == flight.route then return end
    closedThisFlight = nil
    local w = build()
    place(w)
    w.doneToken = nil
    w.title:SetText((w.look ~= "forge" and "|cffd8c69aFlying to|r " or "|cff8aa6b4Flying to|r ") .. short(flight and flight.to))
    FT.Tick()
    w:Show()
end

function FT.Hide()
    if win then win:Hide() end
end

--- The clock and its words, centered together under the title.
local function centerClock(w)
    local cw = w.clock:GetStringWidth() or 0
    local nw = (w.note:GetText() or "") ~= "" and ((w.note:GetStringWidth() or 0) + 8) or 0
    w.clock:ClearAllPoints()
    w.clock:SetPoint("TOPLEFT", w.title, "BOTTOM", -(cw + nw) / 2, -3)
end

--- Where the traveler is on the route: 0 = start, 1 = landed.
local function setProgress(w, frac)
    local width = w.route:GetWidth() or 0
    frac = math.min(math.max(frac or 0, 0), 1)
    w.done:SetWidth(math.max(width * frac, 0.01))
    w.done:SetShown(frac > 0)
    if w.doneGlow then w.doneGlow:SetShown(frac > 0) end
    w.frac = frac
    FT.Face(w.trav, true)
    w.trav:ClearAllPoints()
    w.trav:SetPoint("CENTER", w.route, "LEFT", width * frac, w.trav.isModel and FT.MODEL_LIFT or 1)
end

--- The clock: down for a known route (the traveler moving along), up for
--- a new one (the traveler drifting).
function FT.Tick()
    local w, f = win, flight
    if not (w and f) then return end
    local gone = now() - f.start
    local known = f.known
    if known then
        local left = known - gone
        w.clock:SetText(FT.Clock(math.max(left, 0)))
        w.note:SetText(left > 0 and (f.estimated and "about - first time on this route" or "until you land") or "landing")
        centerClock(w)
        w.drift = false
        setProgress(w, gone / known)
    else
        w.clock:SetText(FT.Clock(gone))
        w.note:SetText(f.resumed and "time not saved (reload)" or "first time - timing it")
        centerClock(w)
        w.drift = true
        w.done:Hide()
        if w.doneGlow then w.doneGlow:Hide() end
    end
end

--- Landed: "Arrived" for a moment, with the time saved for next time.
function FT.Arrived(f, secs, saved)
    closedThisFlight = nil
    local w = win
    if not (w and w:IsShown()) then return end
    w.title:SetText((w.look ~= "forge" and "|cffd8c69aArrived at|r " or "|cff8aa6b4Arrived at|r ") .. short(f.to))
    w.clock:SetText(FT.Clock(secs))
    w.note:SetText(saved and ((f.known and not f.estimated) and "time updated" or "time saved for next time") or "")
    centerClock(w)
    w.drift = false
    setProgress(w, 1)
    local token = {}
    w.doneToken = token
    C_Timer.After(FT.DONE_SHOW, function()
        if w.doneToken == token and not flight then w:Hide() end
    end)
end

------------------------------------------------------------- Wiring

if type(TakeTaxiNode) == "function" then
    hooksecurefunc("TakeTaxiNode", function(index) pcall(FT.OnTake, index) end)
end
-- Asked to land early: that flight's time isn't the route's.
if type(TaxiRequestEarlyLanding) == "function" then
    hooksecurefunc("TaxiRequestEarlyLanding", function() if flight then flight.early = true end end)
end

local ev = CreateFrame("Frame")
F.RegisterEvents(ev, "PLAYER_ENTERING_WORLD", "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED")
ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_ENTERING_WORLD" then
        -- A /reload (or a loading screen) mid-flight: pick the clock up.
        local cur = FT.Data().current
        if onTaxi() and type(cur) == "table" and cur.route and FT.Enabled() then
            local elapsed = serverNow() - (tonumber(cur.start) or serverNow())
            if elapsed >= 0 and elapsed < FT.MAX then
                FT.Begin({ route = cur.route, to = cur.to }, elapsed)
                -- Server time is whole seconds: a resumed flight isn't saved.
                if flight then flight.resumed = true end
                FT.Watch()
                return
            end
        end
        if not onTaxi() then FT.Data().current = nil end
    elseif pending or flight then
        FT.Watch()
    end
end)

F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
    if moduleKey ~= "core" or path ~= "tweaks.flightTimer" then return end
    if not FT.Enabled() then
        pending, flight = nil, nil
        FT.Hide()
    end
end)
