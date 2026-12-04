--[[---------------------------------------------------------------------------
    ForeverForge - Core/AltCapture.lua

    What this character is like, saved as it plays so your OTHER characters
    can ask about it later (Core/Alts.lua): what it wears, its level and
    rested XP, how much room its bags have, which armor and weapons it can
    use, its professions and its ruleset. Item counts are Core/Inventory.lua's.

    Each part is read when the game can read it, and its stamp (at.X) is
    written only when it really was:

        equip        PEW + 5 s, a gear change (0.5 s), logout - a read
                     where every slot is empty (a loading screen) is skipped
        level / xp   level up, XP (10 s), rested and resting changes, every
                     5 minutes, logout. Rested is shown as an estimate.
        free slots   PEW + 5 s, bags settling (1.5 s), logout; the bank's
                     only while it is open
        skills       PEW + 5 s, spells changing - nothing while the
                     spellbook can't say you know cloth
        professions  PEW + 5 s, skill lines changing
        ruleset      login and logout (hardcore, self-found, dead)
        stat picks   login, and when Core » Upgrades changes: the three
                     stats this character ranks gear by (an edit made for
                     it from another character is taken at its login)
        bag sizes    with free slots: each bag's slots and family
        skills       PEW + 5 s, skill lines changing: weapon skills,
                     defense, lockpicking... ranks (skills)
        guild        PEW + 5 s, guild changes: name and rank (guild)
        hearth       PEW + 5 s, hearthstone bound (bind)
        position     logout: map, x, y, zone (pos)
        durability   PEW + 5 s, durability changes, logout (dur)
        lockouts     login (asked), instance info (lockouts)
        ignore list  PEW + 5 s, list changes: ignored and friends (social)
        flight paths a flight map opening: nodes known (taxi)
        currencies   PEW + 5 s, changes: per-character ones (currency)
        mounts       PEW + 5 s, a new mount (mounts)
        gold         login and logout: gold over time (goldHist)
        played       one quiet /played 10 s after login (played)
        missed play  login, before anything is saved: a higher level or
                     other gold than this PC saw means it was played on
                     another PC (ForeverForgeAltsDB.missed)

    Nothing heavy in a fight: what comes up then waits for it to end. All
    of it lives in ForeverForgeAltsDB.chars[key] (Core/AltStore.lua).

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local F = ForeverForge
local CAP = {}
F.AltCapture = CAP

local SLOT_FIRST, SLOT_LAST = 1, 19
local HEARTBEAT = 300            -- seconds between level/XP saves while playing

-- How long each kind of change settles before it is read.
local WAIT = { equip = 0.5, xp = 10, free = 1.5, prof = 2, profs = 2 }

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e, f, g = pcall(fn, ...)
    if ok then return a, b, c, d, e, f, g end
end

local function isSecret(v) return issecretvalue and issecretvalue(v) or false end

local function inCombat() return InCombatLockdown and InCombatLockdown() and true or false end

local function store() return F.Config:GetStore("core") end

local function same(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for k, v in pairs(a) do if b[k] ~= v then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

local function mine()
    local AS = F.AltStore
    if not (AS and AS.Mine) then return nil end
    return AS.Mine()
end

local function changed(key, section)
    local AS = F.AltStore
    if AS and AS.Changed then AS.Changed(key, section) end
end

------------------------------------------------------------------ Readers

--- What this character wears: { [slot] = item string }, or nil when every
--- slot reads empty (a loading screen; nobody plays naked in every slot).
function CAP.ReadEquip()
    local AS = F.AltStore
    local out, any = {}, false
    for slot = SLOT_FIRST, SLOT_LAST do
        local link = call(_G.GetInventoryItemLink, "player", slot)
        if type(link) == "string" and not isSecret(link) then
            local s = AS.ItemString(link)
            if s then
                out[slot] = s
                any = true
            end
        end
    end
    return any and out or nil
end

function CAP:Equip()
    local r, key = mine()
    if not r then return end
    local equip = self.ReadEquip()
    if not equip then return end
    local moved = not same(r.equip, equip)
    r.equip = equip
    F.AltStore.Stamp(r, "equip")
    if moved then changed(key, "equip") end
end

--- Level, XP, rested XP and whether resting. `atLogout` also notes when.
function CAP:Level(atLogout)
    local r, key = mine()
    if not r then return end
    local level = call(UnitLevel, "player")
    if type(level) ~= "number" or level < 1 then return end
    local before = r.level
    r.level = level
    r.est.level = nil
    r.xp = call(UnitXP, "player") or r.xp
    r.xpMax = call(UnitXPMax, "player") or r.xpMax
    r.rested = call(_G.GetXPExhaustion) or 0
    r.resting = call(_G.IsResting) and true or false
    F.AltStore.Stamp(r, "xp")
    if atLogout then r.logoutAt = F.Now() end
    if before ~= level then changed(key, "level") end
end

--- Free slots: general bags, profession bags, and the bank while it's open.
function CAP:Free()
    local r, key = mine()
    if not r then return end
    local INV, API = F.Inventory, F.API
    local numSlots = (C_Container and C_Container.GetContainerNumSlots) or API.GetContainerNumSlots
    local numFree = (C_Container and C_Container.GetContainerNumFreeSlots) or API.GetContainerNumFreeSlots
    if not (INV and INV.CarriedBags and numSlots and numFree) then return end

    -- Also each bag's size and family ("bag:slots:family", an empty bag
    -- slot 0:0) for "Bigger bag for" (plan GEAR-07). The backpack (0)
    -- and the main bank (-1) can't change size: left out. So are the
    -- reagent bag slot and the keyring: an ordinary bag can't go there.
    local reagent = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
    local lastGeneral = _G.NUM_BAG_SLOTS or 4
    local function sizeable(bag, carried)
        if bag <= 0 or bag == reagent then return false end
        return not carried or bag <= lastGeneral
    end
    local function count(bags, carried)
        local free, total, pfree, ptotal = 0, 0, 0, 0
        local sizes = {}
        for _, bag in ipairs(bags) do
            local n = call(numSlots, bag) or 0
            local family = 0
            if n > 0 then
                local f, fam = call(numFree, bag)
                f, family = tonumber(f) or 0, tonumber(fam) or 0
                if family == 0 then
                    free, total = free + f, total + n
                else
                    pfree, ptotal = pfree + f, ptotal + n
                end
            end
            if sizeable(bag, carried) then sizes[#sizes + 1] = bag .. ":" .. n .. ":" .. family end
        end
        return free, total, pfree, ptotal, table.concat(sizes, ",")
    end

    local free, total, pfree, ptotal, sizes = count(INV.CarriedBags(), true)
    if total == 0 then return end   -- not readable yet (login)
    local out = type(r.free) == "table" and r.free or {}
    local before = out.bags
    out.bags, out.bagsTotal = free, total
    out.prof, out.profTotal = ptotal > 0 and pfree or nil, ptotal > 0 and ptotal or nil
    out.sizes = sizes
    if INV.IsBankOpen and INV:IsBankOpen() and INV.BankBags then
        local bfree, btotal, bpfree, bptotal, bsizes = count(INV.BankBags())
        if btotal + bptotal > 0 then
            out.bank, out.bankTotal = bfree + bpfree, btotal + bptotal
            out.bankSizes = bsizes
            F.AltStore.Stamp(r, "bankFree")
        end
    end
    r.free = out
    F.AltStore.Stamp(r, "free")
    if before ~= free then changed(key, "free") end
end

--- Armor and weapon skills as a bitmask (Core/Upgrade.lua UP.PROF_BITS).
--- Nothing while the spellbook can't say you know cloth.
function CAP:Prof()
    local r, key = mine()
    local UP = F.Upgrade
    if not r or not (UP and UP.ProfMask and UP.Knows) then return end
    local ok, mask = pcall(UP.ProfMask, UP.Knows)
    if not ok or type(mask) ~= "number" then return end
    local before = r.prof
    r.prof = mask
    F.AltStore.Stamp(r, "prof")
    if before ~= mask then changed(key, "prof") end
end

-- Professions read empty once this session already: believed the next time.
local profsEmptySeen = false

--- Professions, as the game lists them (on Forever: two professions, then
--- First Aid, Fishing and Cooking): { [skillLine] = { s, m, at, n } }.
function CAP:Profs()
    local r, key = mine()
    if not r or type(_G.GetProfessions) ~= "function" then return end
    local idx = { call(_G.GetProfessions) }
    local out, now, any = {}, F.Now(), false
    for i = 1, 7 do
        local index = idx[i]
        if type(index) == "number" then
            local name, _, rank, maxRank, _, _, skillLine = call(_G.GetProfessionInfo, index)
            if type(skillLine) == "number" and type(rank) == "number" then
                out[skillLine] = { s = rank, m = tonumber(maxRank) or rank, at = now, n = name }
                any = true
            end
        end
    end
    -- An empty list right after login, over a saved one: read again first.
    if not any and type(r.profs) == "table" and next(r.profs) ~= nil and not profsEmptySeen then
        profsEmptySeen = true
        return
    end
    local moved = false
    local old = type(r.profs) == "table" and r.profs or {}
    for line, p in pairs(out) do
        local o = old[line]
        if not o or o.s ~= p.s or o.m ~= p.m then moved = true end
    end
    for line in pairs(old) do if not out[line] then moved = true end end
    r.profs = out
    F.AltStore.Stamp(r, "profs")
    if moved then changed(key, "profs") end
end

--- The ruleset: hardcore, self-found, and (at logout) dead.
function CAP:Rules(atLogout)
    local r, key = mine()
    if not r then return end
    local rules = type(r.rules) == "table" and r.rules or {}
    local hc = C_GameRules and call(C_GameRules.IsHardcoreActive)
    local sf = C_PlayerInfo and call(C_PlayerInfo.IsSelfFoundActive)
    rules.hc = hc and true or nil
    rules.sf = sf and true or nil
    if atLogout then rules.dead = call(_G.UnitIsDeadOrGhost, "player") and true or nil end
    local before = r.rules and (tostring(r.rules.hc) .. tostring(r.rules.sf) .. tostring(r.rules.dead))
    r.rules = rules
    F.AltStore.Stamp(r, "rules")
    if before ~= (tostring(rules.hc) .. tostring(rules.sf) .. tostring(rules.dead)) then changed(key, "rules") end
end

--- The three stats this character ranks gear by (Core » Upgrades), so
--- another character can say what's an upgrade for it. The newest edit
--- wins (plan GEAR-03): an edit made for this character from another one
--- (F.Alts:SetStats, by = that character's key) is newer than any of its
--- own - its own write here at once - so at login it goes into this
--- character's settings. Only a real change moves the stamp.
function CAP:Stats(atLogin)
    local AS = F.AltStore
    local key = AS and AS.EnsureIdentity and AS.EnsureIdentity()
    if not key then return end
    local m = AS.Meta(key, true)
    local s = store()
    local st = type(m.stats) == "table" and m.stats or {}
    local by = st.by
    if atLogin and type(by) == "string" and by ~= "self" and AS.Resolve(by) ~= key and F.Config and F.Config.Write then
        -- Someone else's edit: this character takes it (its own settings).
        st.pushing = true
        m.stats = st
        for i = 1, 3 do
            local want = st["s" .. i]
            if s:Get("upgrades.stat" .. i, nil) ~= want then pcall(F.Config.Write, F.Config, "core", "upgrades.stat" .. i, want, "char") end
        end
        st.pushing = nil
        st.editedBy, st.editedAt = by, st.at
        st.by = "self"
        changed(key, "stats")
        return
    end
    if st.pushing then return end
    local moved = false
    for i = 1, 3 do
        local v = s:Get("upgrades.stat" .. i, nil)
        if st["s" .. i] ~= v then moved = true end
        st["s" .. i] = v
    end
    if moved or not st.at then st.at, st.by, st.editedBy, st.editedAt = F.Now(), "self", nil, nil end
    m.stats = st
    if moved then changed(key, "stats") end
end

------------------------------------------------- More about the character

-- Skill ranks (weapon skills, defense, lockpicking...): { [skillID] =
-- "rank:max" } (plan GEAR-08, TIP-08). Professions are in profs.
function CAP:Skills()
    local r, key = mine()
    local SI = C_SkillInfo
    if not r or not (SI and type(SI.GetNumSkillLines) == "function" and type(SI.GetSkillLineInfo) == "function") then return end
    local out, any, folded = {}, false, false
    for i = 1, tonumber(call(SI.GetNumSkillLines)) or 0 do
        local info = call(SI.GetSkillLineInfo, i)
        if type(info) == "table" and info.isHeader and info.isCollapsed then folded = true end
        if type(info) == "table" and not info.isHeader and tonumber(info.skillID) and tonumber(info.rank) then
            out[info.skillID] = math.floor(info.rank) .. ":" .. math.floor(tonumber(info.maxRank) or info.rank)
            any = true
        end
    end
    if not any then return end
    -- A header folded in the Skills window hides its lines (never opened
    -- from here): what was read before under it stays.
    if folded and type(r.skills) == "table" then
        for id, v in pairs(r.skills) do
            if out[id] == nil then out[id] = v end
        end
    end
    local moved = not same(r.skills, out)
    r.skills = out
    F.AltStore.Stamp(r, "skills")
    if moved then changed(key, "skills") end
end

-- Guild and rank (plan GAP-08): { n, r, ri } or {} for no guild. Nothing
-- while the guild isn't loaded yet.
function CAP:Guild()
    local r, key = mine()
    if not r then return end
    local inGuild = call(_G.IsInGuild)
    local out
    if inGuild then
        local name, rank, rankIndex = call(_G.GetGuildInfo, "player")
        if type(name) ~= "string" or name == "" or isSecret(name) then return end
        out = { n = name, r = type(rank) == "string" and rank or nil, ri = tonumber(rankIndex) }
    elseif inGuild == false then
        out = {}
    else
        return
    end
    local moved = not same(r.guild, out) or (r.guild and out.r ~= r.guild.r)
    r.guild = out
    F.AltStore.Stamp(r, "guild")
    if moved then changed(key, "guild") end
end

-- Where the hearthstone goes (plan WORLD-13).
function CAP:Bind()
    local r, key = mine()
    if not r then return end
    local place = call(_G.GetBindLocation)
    if type(place) ~= "string" or place == "" or isSecret(place) then return end
    local moved = r.bind ~= place
    r.bind = place
    F.AltStore.Stamp(r, "bind")
    if moved then changed(key, "bind") end
end

-- Where it logged out (plan WORLD-14: saved now, pins later): { m (map
-- ID), x, y (0-1), z (zone name) }. Nothing in an instance (no position).
function CAP:Position()
    local r = mine()
    local M = C_Map
    if not r or not (M and type(M.GetBestMapForUnit) == "function") then return end
    local map = call(M.GetBestMapForUnit, "player")
    if type(map) ~= "number" then return end
    local pos = type(M.GetPlayerMapPosition) == "function" and call(M.GetPlayerMapPosition, map, "player")
    local x, y
    if type(pos) == "table" and type(pos.GetXY) == "function" then x, y = call(pos.GetXY, pos) end
    if type(x) ~= "number" or type(y) ~= "number" or isSecret(x) then return end
    local zone = call(_G.GetRealZoneText)
    r.pos = { m = map, x = math.floor(x * 10000 + 0.5) / 10000, y = math.floor(y * 10000 + 0.5) / 10000,
        z = type(zone) == "string" and not isSecret(zone) and zone or nil }
    F.AltStore.Stamp(r, "pos")
end

-- The most worn item (plan GAP-10): { p (percent left, 0-100), s (slot),
-- b (broken items) }.
function CAP:Durability()
    local r, key = mine()
    if not r or type(_G.GetInventoryItemDurability) ~= "function" then return end
    local worst, slotOf, broken, any = 101, nil, 0, false
    for slot = SLOT_FIRST, SLOT_LAST do
        local cur, max = call(_G.GetInventoryItemDurability, slot)
        cur, max = tonumber(cur), tonumber(max)
        if cur and max and max > 0 then
            any = true
            local p = math.floor(cur / max * 100)
            if cur == 0 then broken = broken + 1 end
            if p < worst then worst, slotOf = p, slot end
        end
    end
    if not any then return end
    local out = { p = worst, s = slotOf, b = broken > 0 and broken or nil }
    local moved = not same(r.dur, out)
    r.dur = out
    F.AltStore.Stamp(r, "dur")
    if moved then changed(key, "dur") end
end

-- Instance lockouts (plan WORLD-20): { { n, e (resets at), r (raid) , p
-- ("2/9") }, ... }, the ones still locked.
function CAP:Lockouts()
    local r, key = mine()
    if not r or type(_G.GetNumSavedInstances) ~= "function" then return end
    local n = tonumber(call(_G.GetNumSavedInstances))
    if not n then return end
    local out, now = {}, F.Now()
    for i = 1, math.min(n, 30) do
        -- (Twelve values: more than call() hands back.)
        local ok, name, _, reset, _, locked, _, _, isRaid, _, _, numEnc, progress = pcall(_G.GetSavedInstanceInfo, i)
        if ok and type(name) == "string" and locked and tonumber(reset) and reset > 0 then
            out[#out + 1] = { n = name, e = now + math.floor(reset), r = isRaid and 1 or nil,
                p = tonumber(numEnc) and (tostring(progress or 0) .. "/" .. numEnc) or nil }
        end
    end
    local function sig(list)
        local parts = {}
        for i, e in ipairs(list or {}) do parts[i] = e.n .. ":" .. math.floor(e.e / 3600) .. ":" .. tostring(e.p) end
        return table.concat(parts, ",")
    end
    local moved = sig(r.lockouts) ~= sig(out)
    r.lockouts = #out > 0 and out or nil
    F.AltStore.Stamp(r, "lockouts")
    if moved then changed(key, "lockouts") end
end

-- Ignore and friends lists (plan GAP-09): { ignore = { names }, friends
-- = { names } }. An empty read over a saved list right after login is
-- tried again first (the lists arrive late).
local SOCIAL_MAX = 100
local socialEmptySeen = false
function CAP:Social()
    local r, key = mine()
    local FL = C_FriendList
    if not r or not (FL and type(FL.GetNumIgnores) == "function") then return end
    local ignore, friends = {}, {}
    for i = 1, math.min(tonumber(call(FL.GetNumIgnores)) or 0, SOCIAL_MAX) do
        local name = call(FL.GetIgnoreName, i)
        if type(name) == "string" and name ~= "" and not isSecret(name) then ignore[#ignore + 1] = name end
    end
    if type(FL.GetNumFriends) == "function" and type(FL.GetFriendInfoByIndex) == "function" then
        for i = 1, math.min(tonumber(call(FL.GetNumFriends)) or 0, SOCIAL_MAX) do
            local info = call(FL.GetFriendInfoByIndex, i)
            local name = type(info) == "table" and info.name
            if type(name) == "string" and name ~= "" and not isSecret(name) then friends[#friends + 1] = name end
        end
    end
    local old = type(r.social) == "table" and r.social or nil
    if #ignore + #friends == 0 and old and (#(old.ignore or {}) + #(old.friends or {})) > 0 and not socialEmptySeen then
        socialEmptySeen = true
        return
    end
    table.sort(ignore)
    table.sort(friends)
    local out = { ignore = #ignore > 0 and ignore or nil, friends = #friends > 0 and friends or nil }
    local moved = not old or table.concat(old.ignore or {}, ",") ~= table.concat(ignore, ",")
        or table.concat(old.friends or {}, ",") ~= table.concat(friends, ",")
    r.social = out
    F.AltStore.Stamp(r, "social")
    if moved then changed(key, "social") end
end

-- Flight paths this character knows (plan GAP-05), read when a flight map
-- opens: { [nodeID or name] = true }, added to (a map only shows its own
-- continent's). Only when the map says which nodes are known.
function CAP:Taxi()
    local r, key = mine()
    if not r then return end
    local known, found = {}, false
    local TM = C_TaxiMap
    local mapID = call(_G.GetTaxiMapID)
    if TM and type(TM.GetAllTaxiNodes) == "function" and tonumber(mapID) then
        local unreachable = Enum and Enum.FlightPathState and Enum.FlightPathState.Unreachable or 2
        for _, node in ipairs(call(TM.GetAllTaxiNodes, mapID) or {}) do
            if type(node) == "table" and node.nodeID then
                found = true
                if node.state ~= unreachable then known[node.nodeID] = true end
            end
        end
    end
    if not found and type(_G.NumTaxiNodes) == "function" then
        for i = 1, tonumber(call(_G.NumTaxiNodes)) or 0 do
            local kind = call(_G.TaxiNodeGetType, i)
            local name = call(_G.TaxiNodeName, i)
            if type(name) == "string" and name ~= "" and not isSecret(name) then
                found = true
                if kind == "CURRENT" or kind == "REACHABLE" then known[name] = true end
            end
        end
    end
    if not found or next(known) == nil then return end
    local out = type(r.taxi) == "table" and r.taxi or {}
    local moved = false
    for k in pairs(known) do
        if not out[k] then out[k], moved = true, true end
    end
    r.taxi = out
    F.AltStore.Stamp(r, "taxi")
    if moved then changed(key, "taxi") end
end

-- Currencies this character holds (plan GAP-12): { [currencyID] = n },
-- only the ones that aren't account-wide. Headers are never opened.
function CAP:Currency()
    local r, key = mine()
    local CI = C_CurrencyInfo
    if not r or not (CI and type(CI.GetCurrencyListSize) == "function" and type(CI.GetCurrencyListInfo) == "function") then return end
    local size = tonumber(call(CI.GetCurrencyListSize))
    if not size or size == 0 then return end
    local out, any, folded, seen = {}, false, false, {}
    for i = 1, math.min(size, 200) do
        local info = call(CI.GetCurrencyListInfo, i)
        if type(info) == "table" and info.isHeader and info.isHeaderExpanded == false then folded = true end
        if type(info) == "table" and not info.isHeader and not info.isAccountWide then
            local id = tonumber(info.currencyID)
            if not id then
                local link = type(CI.GetCurrencyListLink) == "function" and call(CI.GetCurrencyListLink, i)
                id = type(link) == "string" and not isSecret(link) and tonumber(link:match("currency:(%d+)"))
            end
            local qty = tonumber(info.quantity)
            if id then seen[id] = true end
            if id and qty and qty > 0 then
                out[id] = qty
                any = true
            end
        end
    end
    -- A header folded in the Currency tab hides its rows (never opened
    -- from here): what was read before under it stays.
    if folded and type(r.currency) == "table" then
        for id, n in pairs(r.currency) do
            if not seen[id] and out[id] == nil then
                out[id] = n
                any = true
            end
        end
    end
    local moved = not same(r.currency, any and out or nil)
    r.currency = any and out or nil
    F.AltStore.Stamp(r, "currency")
    if moved then changed(key, "currency") end
end

-- Mounts collected (plan GAP-13): "id,id,..." of mount IDs. Whether they
-- are per character on this client is told by comparing characters
-- (F.Alts:CollectionScope); shown only when they are.
function CAP:Mounts()
    local r, key = mine()
    local MJ = C_MountJournal
    if not r or not (MJ and type(MJ.GetMountIDs) == "function" and type(MJ.GetMountInfoByID) == "function") then return end
    local ids = call(MJ.GetMountIDs)
    if type(ids) ~= "table" then return end
    local have = {}
    for _, id in ipairs(ids) do
        local ok, _, _, _, _, _, _, _, _, _, _, collected = pcall(MJ.GetMountInfoByID, id)
        if ok and collected then have[#have + 1] = id end
    end
    table.sort(have)
    local s = table.concat(have, ",")
    local moved = r.mounts ~= s
    r.mounts = s
    F.AltStore.Stamp(r, "mounts")
    if moved then changed(key, "mounts") end
end

-- Gold over time (plan GAP-15): "t:copper,..." - one sample per login
-- and logout, the same 6 hours sharing one; the last GOLD_SAMPLES kept.
local GOLD_SAMPLES, GOLD_STEP = 60, 6 * 3600
function CAP:GoldSample(atLogout)
    local r, key = mine()
    if not r then return end
    -- Never the 0 this client reads while logging out (F.KnownMoney).
    local money = F.KnownMoney and F.KnownMoney(atLogout) or call(_G.GetMoney)
    if type(money) ~= "number" or isSecret(money) then return end
    local list = {}
    for t, c in string.gmatch(type(r.goldHist) == "string" and r.goldHist or "", "(%d+):(%d+)") do
        list[#list + 1] = { tonumber(t), tonumber(c) }
    end
    local now = F.Now()
    local last = list[#list]
    if last and now - last[1] < GOLD_STEP then
        last[2] = money
    else
        list[#list + 1] = { now, money }
    end
    while #list > GOLD_SAMPLES do table.remove(list, 1) end
    local parts = {}
    for i, e in ipairs(list) do parts[i] = string.format("%d:%d", e[1], e[2]) end
    r.goldHist = table.concat(parts, ",")
end

-- When this session began, and when this PC last saw the character
-- before it (its logout, or its last save if the game crashed): the
-- /played check below needs both.
local sessionStart, lastSeenHere

-- Played this PC missed (plan GAP-36): at login, before anything is
-- saved, the record says what this PC last saw. A higher level or other
-- gold now means the character was played somewhere else since.
function CAP:CheckMissed()
    sessionStart, lastSeenHere = F.Now(), nil
    local AS = F.AltStore
    local key = AS and AS.EnsureIdentity and AS.EnsureIdentity()
    if not key then return end
    local d = AS.DB()
    local r = AS.Char(key)
    if type(r) == "table" then
        -- (A "seen" already moved on this session says nothing: another
        -- file's write at login got there first. Then only the logout counts.)
        local seenAt = tonumber(r.seen)
        if seenAt and seenAt >= sessionStart - 5 then seenAt = nil end
        local seen = math.max(tonumber(r.logoutAt) or 0, seenAt or 0)
        lastSeenHere = seen > 0 and seen or nil
    end
    local inv = AS.Inventory()
    local ir = inv and inv[key]
    if not (d and type(r) == "table" and r.logoutAt) then return end
    local level = call(UnitLevel, "player")
    -- (A 0 at login may not be real yet, and a saved 0 may be the logout
    -- misread: neither counts as "played elsewhere".)
    local money = F.KnownMoney and F.KnownMoney() or nil
    local why = {}
    if type(level) == "number" and type(r.level) == "number" and level > r.level then why.level = { r.level, level } end
    if type(money) == "number" and type(ir) == "table" and type(ir.money) == "number" and ir.money > 0
        and money ~= ir.money then
        why.money = money - ir.money
    end
    d.missed = type(d.missed) == "table" and d.missed or {}
    if next(why) then
        why.at, why.since = F.Now(), r.logoutAt
        d.missed[key] = why
    end
end

-- /played without the chat line (plan GAP-11): asked once, about 10 s
-- after login. Only our own answer is kept out of chat: the chat windows
-- stop listening for that one reply (or 5 s), then listen again.
local playedAsked, playedMuted = false, nil
local function unmutePlayed()
    if not playedMuted then return end
    for _, f in ipairs(playedMuted) do pcall(f.RegisterEvent, f, "TIME_PLAYED_MSG") end
    playedMuted = nil
end

function CAP:AskPlayed()
    if playedAsked or type(_G.RequestTimePlayed) ~= "function" then return false end
    if store():Get("alts.played", false) ~= true or store():Get("alts.enabled", true) == false then return false end
    playedAsked = true
    playedMuted = {}
    for i = 1, tonumber(_G.NUM_CHAT_WINDOWS) or 10 do
        local f = _G["ChatFrame" .. i]
        if type(f) == "table" and type(f.IsEventRegistered) == "function" and call(f.IsEventRegistered, f, "TIME_PLAYED_MSG") then
            if pcall(f.UnregisterEvent, f, "TIME_PLAYED_MSG") then playedMuted[#playedMuted + 1] = f end
        end
    end
    pcall(_G.RequestTimePlayed)
    if C_Timer and C_Timer.After then C_Timer.After(5, unmutePlayed) else unmutePlayed() end
    return true
end

function CAP:OnPlayed(total, level)
    unmutePlayed()
    local r, key = mine()
    total, level = tonumber(total), tonumber(level)
    if not r or not total or isSecret(total) then return end
    -- Played longer than this PC saw: missed play. This PC expects the
    -- last reading, plus what it played after it (up to its last sight of
    -- the character), plus this session. Offline time doesn't count.
    local old = type(r.played) == "table" and r.played or nil
    local at = tonumber(r.at and r.at.played)
    -- (A reading from this session: just the time since.)
    local expected
    if old and tonumber(old.t) and at and sessionStart then
        if at >= sessionStart then
            expected = old.t + math.max(0, F.Now() - at)
        elseif lastSeenHere and lastSeenHere >= at then
            -- (Last seen here before that reading: this PC's last sight is
            -- lost - no check rather than a wrong one.)
            expected = old.t + math.max(0, lastSeenHere - at) + math.max(0, F.Now() - sessionStart)
        end
    end
    if expected then
        local gap = total - expected
        local d = F.AltStore.DB()
        if gap > 600 and d then
            d.missed = type(d.missed) == "table" and d.missed or {}
            local m = d.missed[key] or { at = F.Now(), since = r.logoutAt }
            m.played = gap
            d.missed[key] = m
        end
    end
    r.played = { t = total, l = level }
    F.AltStore.Stamp(r, "played")
    changed(key, "played")
end

-------------------------------------------------------------------- Timing

local queued = {}       -- name -> true: waiting for its timer
local afterFight = {}   -- name -> true: came up in a fight

local RUN = {
    equip = function() CAP:Equip() end,
    xp = function() CAP:Level() end,
    free = function() CAP:Free() end,
    prof = function() CAP:Prof() end,
    profs = function() CAP:Profs() end,
    skills = function() CAP:Skills() end,
    guild = function() CAP:Guild() end,
    bind = function() CAP:Bind() end,
    social = function() CAP:Social() end,
    dur = function() CAP:Durability() end,
    lockouts = function() CAP:Lockouts() end,
    currency = function() CAP:Currency() end,
    mounts = function() CAP:Mounts() end,
}
-- Read only when asked (a flight map opening), not at every loading screen.
local ON_DEMAND = { taxi = function() CAP:Taxi() end }
for k, fn in pairs(ON_DEMAND) do RUN[k] = fn end
WAIT.skills, WAIT.guild, WAIT.bind, WAIT.social, WAIT.dur = 2, 3, 1, 2, 2
WAIT.lockouts, WAIT.currency, WAIT.mounts, WAIT.taxi = 1, 3, 3, 0.3

local function run(name)
    queued[name] = nil
    if inCombat() then
        afterFight[name] = true
        return
    end
    local ok, err = pcall(RUN[name])
    if not ok and not CAP.errored then
        CAP.errored = true
        F.Errors.Caught("alt capture", err)
    end
end

local function soon(name, secs)
    if queued[name] then return end
    queued[name] = true
    if C_Timer and C_Timer.After then
        C_Timer.After(secs or WAIT[name] or 1, function() run(name) end)
    else
        run(name)
    end
end

--- Read everything readable now (login settled, or a test).
function CAP:All()
    for name in pairs(RUN) do
        if not ON_DEMAND[name] then run(name) end
    end
    pcall(self.Rules, self)
    pcall(self.Stats, self)
end

local function logout()
    -- No waiting: the game is closing. Each part on its own, so one
    -- failing doesn't lose the others.
    pcall(CAP.Equip, CAP)
    pcall(CAP.Level, CAP, true)
    pcall(CAP.Free, CAP)
    pcall(CAP.Rules, CAP, true)
    pcall(CAP.Position, CAP)
    pcall(CAP.Durability, CAP)
    pcall(CAP.GoldSample, CAP, true)
    local r = mine()
    if r then r.logoutAt = F.Now() end
end

local ev = CreateFrame("Frame")
CAP.frame = ev
F.RegisterEvents(ev, "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT", "PLAYER_REGEN_ENABLED",
    "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "PLAYER_XP_UPDATE", "UPDATE_EXHAUSTION",
    "PLAYER_UPDATE_RESTING", "SPELLS_CHANGED", "SKILL_LINES_CHANGED", "BAG_UPDATE_DELAYED",
    "BANKFRAME_OPENED", "PLAYERBANKSLOTS_CHANGED", "PLAYER_GUILD_UPDATE", "HEARTHSTONE_BOUND",
    "IGNORELIST_UPDATE", "FRIENDLIST_UPDATE", "UPDATE_INVENTORY_DURABILITY", "UPDATE_INSTANCE_INFO",
    "CURRENCY_DISPLAY_UPDATE", "NEW_MOUNT_ADDED", "TAXIMAP_OPENED", "TIME_PLAYED_MSG")

-- Events that only ask for one part to be read again.
local SOON = {
    PLAYER_EQUIPMENT_CHANGED = "equip", SPELLS_CHANGED = "prof", PLAYER_GUILD_UPDATE = "guild",
    HEARTHSTONE_BOUND = "bind", IGNORELIST_UPDATE = "social", FRIENDLIST_UPDATE = "social",
    UPDATE_INVENTORY_DURABILITY = "dur", UPDATE_INSTANCE_INFO = "lockouts", CURRENCY_DISPLAY_UPDATE = "currency",
    NEW_MOUNT_ADDED = "mounts", TAXIMAP_OPENED = "taxi",
}

local heartbeat
ev:SetScript("OnEvent", function(_, event, a1, a2)
    if event == "PLAYER_LOGIN" then
        -- First: what this PC last saw, before anything is saved over it.
        pcall(CAP.CheckMissed, CAP)
        pcall(CAP.Rules, CAP)
        pcall(CAP.Stats, CAP, true)
        pcall(CAP.GoldSample, CAP)
        if type(_G.RequestRaidInfo) == "function" then pcall(_G.RequestRaidInfo) end
        if C_Timer and C_Timer.After then
            C_Timer.After(10, function() if not inCombat() then pcall(CAP.AskPlayed, CAP) end end)
        end
        if not heartbeat and C_Timer and C_Timer.NewTicker then
            -- A crash skips logout: level and XP are saved now and then too.
            heartbeat = C_Timer.NewTicker(HEARTBEAT, function() if not inCombat() then pcall(CAP.Level, CAP) end end)
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- Not at once: right after a loading screen the game reads some of
        -- this empty.
        for name in pairs(RUN) do
            if not ON_DEMAND[name] then soon(name, 5) end
        end
    elseif event == "PLAYER_LOGOUT" then
        logout()
    elseif event == "PLAYER_REGEN_ENABLED" then
        for name in pairs(afterFight) do
            afterFight[name] = nil
            soon(name, 1)
        end
    elseif event == "TIME_PLAYED_MSG" then
        pcall(CAP.OnPlayed, CAP, a1, a2)
    elseif SOON[event] then
        soon(SOON[event])
    elseif event == "PLAYER_LEVEL_UP" then
        soon("xp", 1)
        soon("prof")
    elseif event == "PLAYER_XP_UPDATE" or event == "UPDATE_EXHAUSTION" or event == "PLAYER_UPDATE_RESTING" then
        soon("xp")
    elseif event == "SKILL_LINES_CHANGED" then
        soon("profs")
        soon("skills")
    else
        soon("free")
    end
end)

-- This character's stat picks (Core » Upgrades) changed.
F.Registry:On("FG_SETTING_CHANGED", function(moduleKey, path)
    if moduleKey == nil or (moduleKey == "core" and (path == nil or string.find(path, "^upgrades%.stat"))) then
        pcall(CAP.Stats, CAP)
    end
end)
