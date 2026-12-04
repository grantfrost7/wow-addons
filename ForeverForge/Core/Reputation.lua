--[[---------------------------------------------------------------------------
    ForeverForge - Core/Reputation.lua

    Reputation, read one way for the whole suite: ForeverForge UI's
    reputation bars, Skill Tracker's reputation bars and the Custom Info
    Panels reputation items all come from here (10-04: a player asked how
    to track reputation, and not everyone runs the whole UI).

        F.Reputation.Faction(id)      -> one faction, or nil
            id: a faction ID, or "watched" / nil for the one you watch.
            { id, name, reaction (1-8), cur, max (within the standing),
              capped, standing (overall), watched }
        F.Reputation.Known()          -> every faction you have met (the
            reputation panel's open rows, headers left out), as the game's
            own faction data tables
        F.Reputation.StandingLabel(reaction) -> "Friendly", ...
        F.Reputation.Color(reaction)  -> r, g, b (the game's standing colors)

    Your other characters (2.0 "alt-aware", OVER-08): each character's
    standing is saved as it plays, into its own record (F.Alts:SetSection
    "rep", stamp at.rep), packed "factionID:reaction:cur:max,..." (max 0:
    the top of its standing). Read at the first UPDATE_FACTION and at
    PLAYER_ENTERING_WORLD (5 s), FACTION_STANDING_CHANGED (5 s), after a
    fight and at logout. Factions under a closed header keep their last
    saved standing. Nothing is saved or shown while "Alt-aware features"
    is off.

        F.Reputation.Capture(now)     -> true when something new was saved
            (now: at logout, no waiting)
        F.Reputation.AltLines(factionID, opts) -> list, more
            your included alts of this faction who met it, best first:
            { { key, reaction, cur, max }, ... }, at most opts.max (4),
            and how many more there are
        F.Reputation.AltText(entry)   -> "Honored 3,200/12,000" ("Exalted")
        F.Reputation.Pack(map) / .Parse(packed)   the saved format
        F.Reputation.TurnInLines(item, opts)   items a faction takes for
            reputation, and who still gains from them (WORLD-12; see
            "Turn-ins" below)

    Core/AutoQuest.lua's F.WorldAlts keeps its old names for these
    (CaptureRep, RepLines, RepText, PackRep, ParseRep).

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
if not F then return end

local R = {}
F.Reputation = R

function R.Faction(id)
    local d
    if C_Reputation then
        if id == "watched" or id == nil then
            d = C_Reputation.GetWatchedFactionData and C_Reputation.GetWatchedFactionData()
        elseif C_Reputation.GetFactionDataByID then
            local ok, data = pcall(C_Reputation.GetFactionDataByID, tonumber(id) or id)
            if ok then d = data end
        end
    end
    if type(d) ~= "table" or not d.name or d.name == "" then return nil end
    local lo, hi = d.currentReactionThreshold or 0, d.nextReactionThreshold or 0
    local cur, max = (d.currentStanding or 0) - lo, hi - lo
    local capped = max <= 0
    if capped then cur, max = 1, 1 end
    return {
        id = d.factionID, name = d.name, reaction = d.reaction or 4,
        cur = cur, max = max, capped = capped, standing = d.currentStanding or 0,
        watched = d.isWatched,
    }
end

function R.Known()
    local out = {}
    if not (C_Reputation and C_Reputation.GetNumFactions and C_Reputation.GetFactionDataByIndex) then return out end
    for i = 1, C_Reputation.GetNumFactions() or 0 do
        local ok, d = pcall(C_Reputation.GetFactionDataByIndex, i)
        if ok and type(d) == "table" and d.factionID and d.factionID > 0 and (not d.isHeader or d.isHeaderWithRep) then
            out[#out + 1] = d
        end
    end
    return out
end

function R.StandingLabel(reaction)
    return _G["FACTION_STANDING_LABEL" .. (reaction or 4)] or ""
end

-- Hated .. Exalted, for a client without FACTION_BAR_COLORS.
local FALLBACK = {
    { 0.8, 0.3, 0.22 }, { 0.8, 0.3, 0.22 }, { 0.75, 0.27, 0 }, { 0.9, 0.7, 0 },
    { 0, 0.6, 0.1 }, { 0, 0.6, 0.1 }, { 0, 0.6, 0.1 }, { 0, 0.6, 0.1 },
}

function R.Color(reaction)
    local c = FACTION_BAR_COLORS and FACTION_BAR_COLORS[reaction or 4]
    if c then return c.r, c.g, c.b end
    local f = FALLBACK[reaction or 4] or { 0.2, 0.6, 0.9 }
    return f[1], f[2], f[3]
end

------------------------------------------------------- Your other characters

local REP_WAIT, LOGIN_WAIT = 5, 5

--- F.Alts when alt-aware features are on and it has what's asked here.
local function altsOn()
    local A = F.Alts
    if not (A and A.Enabled and A.List and A.Get and A.Me) then return nil end
    if not A:Enabled() then return nil end
    return A
end

local function inCombat() return InCombatLockdown and InCombatLockdown() and true or false end

--- A character's saved "rep" section (read-only), or nil.
local function savedOf(key)
    local A = F.Alts
    local v = A and A.Get and A:Get(key)
    return type(v) == "table" and v.rep or nil
end

--- "72:5:500:6000,..." -> { [72] = { reaction, cur, max } }.
function R.Parse(packed)
    local out = {}
    if type(packed) ~= "string" then return out end
    for fid, r, cur, max in packed:gmatch("(%d+):(%d+):(%-?%d+):(%d+)") do
        out[tonumber(fid)] = { tonumber(r), tonumber(cur), tonumber(max) }
    end
    return out
end

--- The other way round, by faction ID (the same map packs the same).
function R.Pack(map)
    local ids = {}
    for id in pairs(map) do ids[#ids + 1] = id end
    table.sort(ids)
    local parts = {}
    for _, id in ipairs(ids) do
        local e = map[id]
        parts[#parts + 1] = string.format("%d:%d:%d:%d", id, e[1] or 4, e[2] or 0, e[3] or 0)
    end
    return table.concat(parts, ",")
end

local lastSig                -- the last string saved (no write when unchanged)
local deferred = false       -- a read asked for in a fight: done after it

--- Read and save every faction this character has met. now: at logout
--- (no waiting, not even for a fight). True when something new was saved.
function R.Capture(now)
    local A = altsOn()
    if not (A and A.SetSection) then return false end
    if not now and inCombat() then
        deferred = true
        return false
    end
    local me = A:Me()
    local map = R.Parse(savedOf(me))
    local n = 0
    for _, d in ipairs(R.Known() or {}) do
        local f = type(d) == "table" and d.factionID and R.Faction(d.factionID)
        if f and tonumber(f.id) then
            map[f.id] = { f.reaction or 4, f.capped and 0 or math.floor(f.cur or 0), f.capped and 0 or math.floor(f.max or 0) }
            n = n + 1
        end
    end
    if n == 0 then return false end      -- not loaded yet
    local s = R.Pack(map)
    -- Unchanged mid-session: no write. At logout always, so the "read"
    -- stamp is the last real read.
    if s == lastSig and not now then return false end
    -- Remembered only once saved (the record can be missing early on).
    local ok = A:SetSection(me, "rep", s) and true or false
    if ok then lastSig = s end
    return ok
end

--- Your included alts' standing with a faction, best first (see the top).
--- Alts that never met the faction are left out.
function R.AltLines(factionID, opts)
    opts = opts or {}
    local out = {}
    local A = altsOn()
    local id = tonumber(factionID)
    if not (A and id) then return out, 0 end
    for _, row in ipairs(A:List()) do
        local e = R.Parse(savedOf(row.key))[id]
        if e then out[#out + 1] = { key = row.key, reaction = e[1] or 4, cur = e[2] or 0, max = e[3] or 0 } end
    end
    table.sort(out, function(a, b)
        if a.reaction ~= b.reaction then return a.reaction > b.reaction end
        if a.cur ~= b.cur then return a.cur > b.cur end
        return a.key < b.key
    end)
    local max, more = opts.max or 4, 0
    if #out > max then
        more = #out - max
        for i = #out, max + 1, -1 do out[i] = nil end
    end
    return out, more
end

--- "Honored 3,200/12,000" (or "Exalted" at the top) for an AltLines entry.
function R.AltText(e)
    local label = R.StandingLabel(e.reaction)
    if (e.max or 0) <= 0 then return label end
    local fmt = _G.BreakUpLargeNumbers or tostring
    return label .. " " .. fmt(e.cur or 0) .. "/" .. fmt(e.max)
end

------------------------------------------------------------ Turn-ins

--[[ WORLD-12: items a faction takes for reputation, and who still gains
     from handing them in. A curated list (the game has no table of it):
     itemID -> { factionID, ... }; `cap` is the standing the turn-in stops
     at (8 Exalted when not known - only a character at the cap is "no
     use", never a guess below it). Add Forever's own as they turn up.

        F.Reputation.TurnIns(item)       -> { factionID, ... } | nil
        F.Reputation.TurnInCap(item, factionID) -> reaction (1-8)
        F.Reputation.TurnInLines(item, opts) -> list | nil
            one entry per faction (at most opts.max, 2), the factions a
            character still gains with first:
            { faction, name, cap,
              you = { reaction, cur, max, needs } | nil (never met),
              alts = { { key, reaction, cur, max, needs, met, at }, ... },
              title  "Turn-in for Argent Dawn",
              youText "You: Friendly 1,200/6,000 (needs it)" | nil,
              altText "Alts: Brandy Mae Exalted (no use) · Kara Stone
                       Friendly 200/6,000 (needs it) · 2d" | nil }
     Setting alts.repTurnIns (core, default on). Your alts' part follows
     "Alt-aware features"; an alt whose standing was never read is left
     out (unknown is never yes), one read without the faction is "not met
     yet" (it would gain from the start).
]]

-- City factions take Runecloth (each side its own four).
local CITIES = { 72, 47, 69, 54, 76, 68, 81, 530 }

R.TURN_INS = {
    -- Darkmoon Faire
    [5134] = { 909 }, [11407] = { 909 }, [4582] = { 909 }, [5117] = { 909 }, [11404] = { 909 }, [19933] = { 909 },
    -- Argent Dawn: scourgestones
    [12840] = { 529 }, [12841] = { 529 }, [12843] = { 529 },
    -- Timbermaw Hold: feathers and beads
    [21377] = { 576 }, [21383] = { 576 },
    -- Cenarion Circle
    [20404] = { 609 },
    -- Thorium Brotherhood
    [18945] = { 59 },
    -- Zandalar Tribe: the troll coins
    [19698] = { 270 }, [19699] = { 270 }, [19700] = { 270 }, [19701] = { 270 }, [19702] = { 270 },
    [19703] = { 270 }, [19704] = { 270 }, [19705] = { 270 }, [19706] = { 270 },
    -- Alterac Valley: armor scraps (each side its own)
    [17422] = { 729, 730 },
    -- Runecloth to the cities
    [14047] = CITIES,
}

-- Where a turn-in stops, when it isn't Exalted: [itemID] = { [factionID] = reaction }.
R.TURN_IN_CAP = {
    [12840] = { [529] = 6 },          -- Minion's Scourgestone: to Honored
}

local function idOf(item)
    if type(item) == "number" then return item end
    if type(item) == "string" then return tonumber(item:match("item:(%-?%d+)") or item:match("^(%d+)$")) end
    return nil
end

function R.TurnIns(item)
    local id = idOf(item)
    local list = id and R.TURN_INS[id]
    if type(list) ~= "table" or #list == 0 then return nil end
    return list
end

function R.TurnInCap(item, factionID)
    local id = idOf(item)
    local c = id and R.TURN_IN_CAP[id]
    return (type(c) == "table" and tonumber(c[factionID])) or 8
end

local DOT = " \194\183 "

local function standingWords(e, cap)
    if not e then return "not met yet (needs it)" end
    return R.AltText(e) .. ((e.reaction or 4) >= cap and " (no use)" or " (needs it)")
end

--- The turn-in lines for an item (see above), or nil.
function R.TurnInLines(item, opts)
    opts = opts or {}
    local factions = R.TurnIns(item)
    if not factions then return nil end
    local A = F.Alts
    if A and A.Enabled and not A:Enabled() then A = nil end
    local store = F.Config and F.Config:GetStore("core")
    if store and store:Get("alts.repTurnIns", true) == false then return nil end
    local out = {}
    -- Met by you: on your reputation panel (the game answers by ID for
    -- factions you've never met too), or in your saved standings - the
    -- panel lists only the rows under open headers.
    local met = {}
    for _, d in ipairs(R.Known() or {}) do
        if type(d) == "table" and d.factionID then met[d.factionID] = true end
    end
    local me = F.Alts and F.Alts.Me and F.Alts:Me()
    if me then
        for fid in pairs(R.Parse(savedOf(me))) do met[fid] = true end
    end
    -- Each alt's saved standings, parsed once for all the factions.
    local altReps = {}
    if A and A.List and A.Get then
        for _, row in ipairs(A:List()) do
            local v = A:Get(row.key)
            local packed = type(v) == "table" and v.rep or nil
            local at = type(v) == "table" and type(v.at) == "table" and v.at.rep or nil
            if type(packed) == "string" and at then
                altReps[#altReps + 1] = { key = row.key, at = at, map = R.Parse(packed) or {} }
            end
        end
    end
    for _, fid in ipairs(factions) do
        local cap = R.TurnInCap(item, fid)
        local live = met[fid] and R.Faction(fid) or nil
        local entry = { faction = fid, name = live and live.name, cap = cap, alts = {} }
        if live then
            local e = { reaction = live.reaction, cur = live.capped and 0 or live.cur, max = live.capped and 0 or live.max }
            e.needs = (e.reaction or 4) < cap
            entry.you = e
        end
        local any = entry.you ~= nil
        for _, ar in ipairs(altReps) do
            local s = ar.map[fid]
            local e = { key = ar.key, at = ar.at, met = s ~= nil }
            if s then e.reaction, e.cur, e.max = s[1] or 4, s[2] or 0, s[3] or 0 end
            e.needs = not s or (e.reaction or 4) < cap
            entry.alts[#entry.alts + 1] = e
            if s then any = true end
        end
        -- A faction none of your characters has met isn't shown (the
        -- other side's city, the other AV faction).
        if any then
            local named = entry.name or (R.Faction(fid) or {}).name
            entry.name = named or ("Faction " .. fid)
            table.sort(entry.alts, function(a, b)
                if a.needs ~= b.needs then return a.needs end
                if a.met ~= b.met then return a.met end
                if (a.reaction or 0) ~= (b.reaction or 0) then return (a.reaction or 0) > (b.reaction or 0) end
                return a.key < b.key
            end)
            entry.title = "Turn-in for " .. entry.name
            if entry.you then entry.youText = "You: " .. standingWords(entry.you, cap) end
            if #entry.alts > 0 and A then
                local parts, oldest = {}, nil
                local maxAlts = opts.alts or 3
                for i, e in ipairs(entry.alts) do
                    if i > maxAlts then
                        parts[#parts + 1] = "+" .. (#entry.alts - maxAlts) .. " more"
                        break
                    end
                    parts[#parts + 1] = A:Name(e.key) .. " " .. standingWords(e.met and e or nil, cap)
                    if not oldest or e.at < oldest.at then oldest = e end
                end
                local age = oldest and A.AgeText and A:AgeText(oldest.key, "rep", { color = true }) or ""
                entry.altText = "Alts: " .. table.concat(parts, DOT) .. ((age ~= "") and (DOT .. age) or "")
            end
            entry.gains = (entry.you and entry.you.needs) or false
            for _, e in ipairs(entry.alts) do if e.needs then entry.gains = true end end
            out[#out + 1] = entry
        end
    end
    if #out == 0 then return nil end
    table.sort(out, function(a, b)
        if a.gains ~= b.gains then return a.gains end
        return a.faction < b.faction
    end)
    local max = opts.max or 2
    for i = #out, max + 1, -1 do out[i] = nil end
    return out
end

-- One timer: a new request moves it back.
local token = 0
local function later(secs)
    token = token + 1
    local mine = token
    if not (C_Timer and C_Timer.After) then R.Capture() return end
    C_Timer.After(secs, function() if token == mine then R.Capture() end end)
end

local ev = CreateFrame("Frame")
F.RegisterEvents(ev, "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT", "PLAYER_REGEN_ENABLED",
    "UPDATE_FACTION", "FACTION_STANDING_CHANGED")

local factionSeen = false

ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_ENTERING_WORLD" then
        later(LOGIN_WAIT)
    elseif event == "PLAYER_LOGOUT" then
        pcall(R.Capture, true)
    elseif event == "PLAYER_REGEN_ENABLED" then
        if deferred then
            deferred = false
            R.Capture()
        end
    elseif event == "UPDATE_FACTION" then
        -- Only the first: it fires for every little change after.
        if not factionSeen then
            factionSeen = true
            later(REP_WAIT)
        end
    elseif event == "FACTION_STANDING_CHANGED" then
        later(REP_WAIT)
    end
end)

-- For the test harness.
R.Steps = { reset = function() lastSig, deferred, factionSeen = nil, false, false end }
