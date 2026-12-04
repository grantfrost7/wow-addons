--[[---------------------------------------------------------------------------
    ForeverForge - Core/AltStore.lua

    Where everything the suite knows about your other characters is kept,
    and the rules that keep it honest. F.Alts (Core/Alts.lua) is the only
    thing modules talk to; this file is its storage.

    Two places, for now ("Stage A", until the cross-account sync v2):

        ForeverForgeDB.inventory[key]   counts, as Core/Inventory.lua has
                                        always kept them (Accounts v1 sync
                                        reads them there):
            { name, realm, faction, class, money, stamp (last online),
              bags = {[id]=n}, bagsStamp, bagsEst, keys = {[id]=n},
              bank = {[id]=n}, bankStamp, guid, epoch }

        ForeverForgeAltsDB              everything new, in its own file so
                                        alt data can be reset without
                                        touching settings:
            { v, epoch = "beta"|"live", pruned = { at, count },
              chars = { [key] = { v, guid, prevKeys, firstSeen, seen,
                  name, realm, faction, class, race, epoch,
                  level, xp, xpMax, rested, resting, logoutAt,
                  rules = { hc, dead, sf },
                  at = { equip, free, prof, profs, xp, ... },  -- nil = never read
                  est = { level = true, ... },                 -- estimates
                  free = { bags, bagsTotal, prof, profTotal, bank, bankTotal },
                  equip = { [slot] = "item:7413:0:0:0:0:0:1018" },
                  prof = bitmask (Core/Upgrade.lua UP.PROF_BITS) or nil,
                  profs = { [skillLine] = { s, m, at, n } },
                  gear = { [itemString] = "n:where:bound[,n:where:bound]" },
                      weapons and armor in the bags (b), bank (k) and
                      mailbox (m), random suffix kept; bound 1/0. Cap
                      GEAR_MAX, unbound first. Each place's age is its
                      own read (bagsStamp, bankStamp, at.mail).
                  skills, guild, bind, pos, dur, lockouts, social, taxi,
                  currency, mounts, played, goldHist - Core/AltCapture.lua
                  <module sections> } },
              meta = { [key] = { include, bank, color = {r,g,b},
                                 levelWindow, stats = { s1, s2, s3, at, by },
                                 roles = { de, main, crafter } } },
              renames = { [oldKey] = newKey },
              noSuggest = { [itemID] = at }, accountBank = { items, at, by },
              guildBanks = { [guild-group] ("Guild-PvE") = { name, tabs = { [tab] = { items, at, n } } } },
              realmBackup = { at, version, chars, meta, missed, renames, guildBanks } (2.9.8, one release),
              missed = { [key] = { at, level, money } } }

    Stamps never fake freshness: each at.X (and bagsStamp, bankStamp) is
    written only when that section was really read. "seen" means last
    online. Every new stamp is server time, F.Now().

    Identity: each record carries the character's GUID. The same name with
    a new GUID is a new character (deleted and remade, or the realm was
    wiped): its old data goes. The same GUID under a new name is a rename:
    the record moves and FG_ALT_RENAMED(old, new) tells the modules.

    Launch: records written before launch (S.LAUNCH, Core/Survey.lua) are
    "beta". On the first login after launch they're cleared, with a notice
    and an Undo for that session. The same pass clears those characters'
    settings copies (ForeverForgeDB.chars, seen, setups) and the 1.x
    first-name copies (legacyChars). The character you log in on is never
    cleared: it's there.

    Size: about 12 KB per character at most (plan 3.7). AS.Size() and
    AS.OverBudget() say where it goes.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON = ...
local F = ForeverForge
local AS = {}
F.AltStore = AS

AS.VERSION = 1

-- 2026-11-04 00:00 UTC, as Core/Survey.lua has it (S.LAUNCH wins when
-- that file is there: one launch date for the whole suite).
local LAUNCH_FALLBACK = 1793750400

-- At most this many old keys remembered per character, and renames in all.
local PREV_MAX = 5
local RENAMES_MAX = 100

-- Fields of a character record that are its identity, not data: a module's
-- SetSection can't write them.
AS.RESERVED = {
    v = true, guid = true, prevKeys = true, firstSeen = true, seen = true, at = true, est = true,
    name = true, realm = true, faction = true, class = true, race = true, epoch = true,
}

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
end

local function isSecret(v) return issecretvalue and issecretvalue(v) or false end

------------------------------------------------------------------- Time

--- Server time in seconds (GetServerTime), the clock every alt stamp uses.
--- The local clock when the server's can't be read.
function F.Now()
    local t = call(_G.GetServerTime)
    if type(t) == "number" and not isSecret(t) then return t end
    return time and time() or 0
end

function AS.Launch()
    local S = F.Survey
    return (S and type(S.LAUNCH) == "number") and S.LAUNCH or LAUNCH_FALLBACK
end

--- "live" from launch on, "beta" before.
function AS.Epoch(t) return (t or F.Now()) >= AS.Launch() and "live" or "beta" end

------------------------------------------------------------------ Storage

-- The SavedVariables arrive at ForeverForge's ADDON_LOADED. Before that
-- nothing is created: a table made then would be thrown away by the load.
local loaded = false

local function changed(key, section)
    local R = F.Registry
    if R and R.Broadcast then R:Broadcast("FG_ALTS_CHANGED", key, section) end
end
AS.Changed = changed

--- ForeverForgeAltsDB with its parts in place, or nil before it has loaded.
function AS.DB()
    if not loaded then return nil end
    local d = ForeverForgeAltsDB
    if type(d) ~= "table" then
        d = {}
        ForeverForgeAltsDB = d
    end
    if type(d.chars) ~= "table" then d.chars = {} end
    if type(d.meta) ~= "table" then d.meta = {} end
    if type(d.renames) ~= "table" then d.renames = {} end
    if d.v == nil then d.v = AS.VERSION end
    return d
end

--- ForeverForgeDB.inventory (Core/Inventory.lua's counts), or nil before
--- the saved settings have loaded.
function AS.Inventory()
    if not loaded or type(ForeverForgeDB) ~= "table" then return nil end
    ForeverForgeDB.inventory = ForeverForgeDB.inventory or {}
    return ForeverForgeDB.inventory
end

--- A character's AltsDB record; made when `create` and it isn't there.
function AS.Char(key, create)
    local d = AS.DB()
    if not d or type(key) ~= "string" then return nil end
    local r = d.chars[key]
    if type(r) ~= "table" then
        if not create then return nil end
        local now = F.Now()
        r = { v = AS.VERSION, firstSeen = now, at = {}, est = {} }
        d.chars[key] = r
    end
    if type(r.at) ~= "table" then r.at = {} end
    if type(r.est) ~= "table" then r.est = {} end
    return r
end

--- A character's settings (include, bank, color, level window, stats).
function AS.Meta(key, create)
    local d = AS.DB()
    if not d or type(key) ~= "string" then return nil end
    local m = d.meta[key]
    if type(m) ~= "table" then
        if not create then return nil end
        m = {}
        d.meta[key] = m
    end
    return m
end

--- Mark section `section` of record `r` as read at `at` (now by default).
function AS.Stamp(r, section, at)
    if type(r) ~= "table" or type(section) ~= "string" then return end
    if type(r.at) ~= "table" then r.at = {} end
    r.at[section] = at or F.Now()
    if type(r.est) == "table" then r.est[section] = nil end
end

---------------------------------------------------------------- Packing

--- The item ID in an ID, an item string or a link.
function AS.ItemID(item)
    if type(item) == "number" then return item end
    if type(item) == "table" then
        return AS.ItemID(item.link or item.itemID or item.id)
    end
    if type(item) ~= "string" then return nil end
    return tonumber(item:match("item:(%-?%d+)")) or tonumber(item)
end

--- A link's item string without the parts that change on their own
--- (unique ID, link level, spec...): "item:7413:0:0:0:0:0:1018". A random
--- suffix with a negative ID scales with the unique ID, so that one stays.
function AS.ItemString(link)
    if type(link) ~= "string" then return nil end
    local s = link:match("|H(item:[^|]+)|h") or link:match("^(item:[%-%d:]+)")
    if not s then return nil end
    local f = {}
    for part in (s:sub(6) .. ":"):gmatch("([^:]*):") do f[#f + 1] = part end
    if not tonumber(f[1]) then return nil end
    local keep = (tonumber(f[7]) or 0) < 0 and 8 or 7
    local out = {}
    for i = 1, keep do
        local n = f[i]
        out[i] = (n == nil or n == "") and "0" or n
    end
    -- Trailing empty parts say nothing: "item:2589:0:0:0:0:0:0" -> "item:2589".
    while #out > 1 and out[#out] == "0" do out[#out] = nil end
    return "item:" .. table.concat(out, ":")
end

--- "id:n,id:n" in ID order, and back.
function AS.PackCounts(t)
    local ids = {}
    for id, n in pairs(type(t) == "table" and t or {}) do
        if type(id) == "number" and type(n) == "number" and n > 0 then ids[#ids + 1] = id end
    end
    table.sort(ids)
    local out = {}
    for i, id in ipairs(ids) do out[i] = id .. ":" .. t[id] end
    return table.concat(out, ",")
end

function AS.UnpackCounts(s)
    local out = {}
    for id, n in string.gmatch(s or "", "(%d+):(%d+)") do
        id, n = tonumber(id), tonumber(n)
        if id and n and n > 0 then out[id] = n end
    end
    return out
end

------------------------------------------------------------------ Gear

-- Weapons and armor a character carries, by item string so a random
-- suffix ("of the Eagle") stays itself (plan DATA-05). One entry per item
-- string: "n:where:bound", several places joined by ",". where: b bags,
-- k bank, m mailbox. Unbound first; at most GEAR_MAX item strings.
AS.GEAR_MAX = 80
AS.GEAR_WHERE = { b = "bags", k = "bank", m = "mail" }

--- The places of one gear entry: { { n, where ("b"/"k"/"m"), bound }, ... }.
function AS.GearPlaces(v)
    local out = {}
    for n, w, b in string.gmatch(type(v) == "string" and v or "", "(%d+):(%a):(%d)") do
        n = tonumber(n)
        if n and n > 0 and AS.GEAR_WHERE[w] then out[#out + 1] = { n = n, where = w, bound = b == "1" } end
    end
    return out
end

--- Replace one place's gear on record `r`: list = { [itemString] = { n,
--- bound } } (what that place holds now). The other places stay. Stamps
--- at.gear. Returns true when anything changed.
function AS.SetGear(r, where, list)
    if type(r) ~= "table" or not AS.GEAR_WHERE[where] then return false end
    local old = type(r.gear) == "table" and r.gear or {}
    local places = {}      -- itemString -> { places }
    for s, v in pairs(old) do
        if type(s) == "string" then
            for _, p in ipairs(AS.GearPlaces(v)) do
                if p.where ~= where then
                    places[s] = places[s] or {}
                    table.insert(places[s], p)
                end
            end
        end
    end
    for s, e in pairs(type(list) == "table" and list or {}) do
        local n = type(e) == "table" and tonumber(e.n) or tonumber(e)
        if type(s) == "string" and n and n > 0 then
            places[s] = places[s] or {}
            table.insert(places[s], { n = math.floor(n), where = where, bound = type(e) == "table" and e.bound and true or false })
        end
    end
    -- Unbound before bound, then by item string: the same data always
    -- keeps the same GEAR_MAX.
    local keys = {}
    for s, ps in pairs(places) do
        local unbound = false
        for _, p in ipairs(ps) do if not p.bound then unbound = true end end
        keys[#keys + 1] = { s = s, u = unbound }
    end
    table.sort(keys, function(a, b)
        if a.u ~= b.u then return a.u end
        return a.s < b.s
    end)
    local out = {}
    for i, k in ipairs(keys) do
        if i > AS.GEAR_MAX then break end
        local parts = {}
        table.sort(places[k.s], function(a, b) return a.where < b.where end)
        for _, p in ipairs(places[k.s]) do parts[#parts + 1] = p.n .. ":" .. p.where .. ":" .. (p.bound and 1 or 0) end
        out[k.s] = table.concat(parts, ",")
    end
    local moved = false
    for s, v in pairs(out) do if old[s] ~= v then moved = true break end end
    if not moved then for s in pairs(old) do if out[s] == nil then moved = true break end end end
    r.gear = next(out) and out or nil
    AS.Stamp(r, "gear")
    return moved
end

------------------------------------------------------------- Migration

-- An AltsDB record for a character this account already has counts for,
-- made by a migration: it takes its "last online" and epoch from the
-- counts, so the launch pass judges it the same way (a live character's
-- seeded record isn't taken for one from the beta).
local function seededChar(key, irec)
    if type(irec) ~= "table" then return AS.Char(key) end
    local r = AS.Char(key, true)
    if not r then return nil end
    if r.seen == nil and type(irec.stamp) == "number" then r.seen = irec.stamp end
    if r.epoch == nil then
        r.epoch = irec.epoch or (type(r.seen) == "number" and AS.Epoch(r.seen)) or "beta"
    end
    r.class = r.class or irec.class
    r.faction = r.faction or irec.faction
    r.name = r.name or irec.name
    r.realm = r.realm or irec.realm
    return r
end

--- Bring old saved data up to this version. Safe to run more than once.
--- Stage A: counts stay in ForeverForgeDB.inventory; their records get a
--- bag stamp (an estimate: the old one moved with gold changes), an
--- epoch, and levels come from the saved setups (also estimates).
function AS.Migrate()
    local d, inv = AS.DB(), AS.Inventory()
    if not d or not inv then return end
    local launch = AS.Launch()
    for _, r in pairs(inv) do
        if type(r) == "table" then
            if r.bagsStamp == nil and type(r.stamp) == "number" and type(r.bags) == "table" then
                r.bagsStamp, r.bagsEst = r.stamp, true
            end
            if r.epoch == nil then
                r.epoch = (type(r.stamp) == "number" and r.stamp >= launch) and "live" or "beta"
            end
        end
    end
    -- Levels from the setups each character saved (Core/Setup.lua).
    local setups = type(ForeverForgeDB) == "table" and ForeverForgeDB.setups
    if type(setups) == "table" and not d.migratedLevels then
        for key, snap in pairs(setups) do
            if type(snap) == "table" and type(snap.level) == "number" and type(inv[key]) == "table" then
                local r = seededChar(key, inv[key])
                if r and r.level == nil then
                    r.level, r.est.level = snap.level, true
                    r.class = r.class or snap.class
                end
            end
        end
        d.migratedLevels = true
    end
    d.v = AS.VERSION
end

--- Once the modules have loaded: Auction's saved mailbox gold becomes each
--- character's mail money (partial: only what Auction kept).
function AS.MigrateModules()
    local d, inv = AS.DB(), AS.Inventory()
    if not d or not inv or d.migratedAuctionMail then return end
    local A = type(ForeverForgeAuctionDB) == "table" and ForeverForgeAuctionDB or nil
    if A and type(A.mail) == "table" then
        for key, m in pairs(A.mail) do
            if type(key) == "string" and type(m) == "table" and type(m.seenAt) == "number" then
                -- Made for any character this account has counts for (most
                -- have no AltsDB record yet on the first 2.0 login).
                local r = seededChar(key, inv[key])
                if r and r.mail == nil then
                    local money = 0
                    for _, letter in ipairs(type(m.mailbox) == "table" and m.mailbox or {}) do
                        if type(letter) == "table" then money = money + (tonumber(letter.amount) or 0) end
                    end
                    r.mail = { money = money, partial = true }
                    r.at.mail, r.est.mail = m.seenAt, true
                end
            end
        end
    end
    d.migratedAuctionMail = true
end

------------------------------------------------- No realm name (2.9.8)

-- On 2026-11-20 Blizzard stopped naming the realm (GetRealmName() answers
-- ""; Core/Compat.lua F.RealmKey). Until 2.9.8 every key then came out
-- "Walord Icyhot-": the character looked new, and its data was moved to
-- that key (or started over there). F.RealmKey now gives the character's
-- own realm again, so whatever sits under a key with no realm ("Name-", or
-- "Name-Unknown") goes back to the character's key, merged with what is
-- there: the newer record wins, field by field, except parts the older
-- one read more recently. A copy of every entry touched, as it was, is
-- kept for one release (ForeverForgeAltsDB.realmBackup and
-- ForeverForgeDB.realmBackup), and FG_ALT_RENAMED(old, new) tells the
-- modules at login so their own data follows.
-- A key whose realm is its character's surname ("Walord Evermorn-Evermorn",
-- a 2.9.8 test build that took UnitFullName's surname for the realm) goes
-- back the same way, and so do linked accounts' characters
-- (AS.RepairSurnameFields).
--
-- Guild banks are kept per realm group from 2.9.8 ("Guild-PvE"): shards
-- never mattered, and a blank realm split them too (AS.FoldGuildBanks).

-- (Old key, new key) pairs moved at load, said at PLAYER_LOGIN.
local pendingRenames = {}

do
    local function isBlankKey(k)
        if type(k) ~= "string" then return false end
        local name, realm = F.KeyName(k), F.KeyRealm(k)
        return name ~= nil and name ~= "" and realm ~= nil and F.CleanRealm(realm) == nil
    end
    AS.IsBlankKey = isBlankKey

    -- A key whose realm is its own character's surname ("Walord
    -- Evermorn-Evermorn": a 2.9.8 test build, Core/Compat.lua
    -- F.IsSurnameRealm) goes back the same way.
    local function isSurnameKey(k)
        if type(k) ~= "string" or not F.IsSurnameRealm then return false end
        local name = F.KeyName(k)
        return name ~= nil and name ~= "" and F.IsSurnameRealm(F.KeyRealm(k), name) == true
    end
    AS.IsSurnameKey = isSurnameKey
    local function isBadKey(k) return isBlankKey(k) or isSurnameKey(k) end

    --- A realm that can be kept for `name`: not blank, not its surname.
    local function goodRealm(realm, name)
        local r = F.CleanRealm(realm)
        if r and F.IsSurnameRealm and (F.IsSurnameRealm(r, name) or F.IsSurnameRealm(r)) then return nil end
        return r
    end

    local function stampOf(r)
        return type(r) == "table" and (tonumber(r.seen) or tonumber(r.stamp)) or 0
    end

    -- Parts of an inventory record whose freshness is kept beside them.
    local INV_STAMPS = { bags = "bagsStamp", keys = "bagsStamp", bagsEst = "bagsStamp", bank = "bankStamp" }
    local MAX_FIELDS = { bagsStamp = true, bankStamp = true }

    --- Two records of one character as one: the newer one's fields win,
    --- except a part the older one read later (at[part] or its stamp).
    --- Neither table is changed; the result is new.
    local function mergeRecords(a, b)
        if type(a) ~= "table" then return type(b) == "table" and F.CopyTable(b) or b end
        if type(b) ~= "table" then return F.CopyTable(a) end
        local old, new = a, b
        if stampOf(a) > stampOf(b) then old, new = b, a end
        local oat = type(old.at) == "table" and old.at or {}
        local nat = type(new.at) == "table" and new.at or {}
        local function olderWins(k)
            if old[k] == nil then return false end
            local ot, nt
            local sk = INV_STAMPS[k]
            if sk then ot, nt = tonumber(old[sk]), tonumber(new[sk]) else ot, nt = tonumber(oat[k]), tonumber(nat[k]) end
            return ot ~= nil and (nt == nil or ot > nt)
        end
        local out = F.CopyTable(old)
        for k, v in pairs(new) do
            if k == "at" or k == "est" or k == "prevKeys" then
                -- below
            elseif MAX_FIELDS[k] then
                local ot, nt = tonumber(old[k]), tonumber(v)
                out[k] = (ot and nt and ot > nt) and ot or v
            elseif k == "firstSeen" then
                local ot, nt = tonumber(old[k]), tonumber(v)
                out[k] = (ot and nt and ot < nt) and ot or v
            elseif not olderWins(k) then
                out[k] = F.CopyTable(v)
            end
        end
        if type(old.at) == "table" or type(new.at) == "table" then
            out.at = {}
            for k, t in pairs(oat) do out.at[k] = t end
            for k, t in pairs(nat) do
                local ot = tonumber(out.at[k])
                if not ot or (tonumber(t) or 0) > ot then out.at[k] = t end
            end
        end
        if type(old.est) == "table" or type(new.est) == "table" then
            local oe = type(old.est) == "table" and old.est or {}
            local ne = type(new.est) == "table" and new.est or {}
            out.est = {}
            for k in pairs(out.at or {}) do
                if olderWins(k) then out.est[k] = oe[k] else out.est[k] = ne[k] end
            end
            for k, v in pairs(ne) do if out.est[k] == nil and not olderWins(k) then out.est[k] = v end end
            for k, v in pairs(oe) do if out.est[k] == nil and olderWins(k) then out.est[k] = v end end
        end
        local prev, seen = {}, {}
        for _, list in ipairs({ new.prevKeys, old.prevKeys }) do
            for _, p in ipairs(type(list) == "table" and list or {}) do
                if type(p) == "string" and not seen[p] then seen[p] = true prev[#prev + 1] = p end
            end
        end
        out.prevKeys = #prev > 0 and prev or nil
        return out
    end
    AS.MergeRecords = mergeRecords

    --- The realm a key with none belongs to: the record's old keys, then
    --- a rename that led to it, then the same character's other records
    --- (its GUID, else its name), then the account's guess, else "Unknown".
    local function realmFor(bk, d, inv)
        local name = F.KeyName(bk)
        local rec, irec = d.chars[bk], inv[bk]
        local guid = (type(rec) == "table" and type(rec.guid) == "string" and rec.guid)
            or (type(irec) == "table" and type(irec.guid) == "string" and irec.guid) or nil
        for _, r in ipairs({ rec, irec }) do
            for _, old in ipairs(type(r) == "table" and type(r.prevKeys) == "table" and r.prevKeys or {}) do
                local realm = goodRealm(F.KeyRealm(old), name)
                if realm then return realm end
            end
        end
        local fromRename
        for old, new in pairs(d.renames) do
            local realm = new == bk and goodRealm(F.KeyRealm(old), name)
            if realm and (fromRename == nil or F.KeyName(old) == name) then fromRename = realm end
        end
        if fromRename then return fromRename end
        local best, bestAt
        for _, t in ipairs({ d.chars, inv }) do
            for k, r in pairs(t) do
                if k ~= bk and type(r) == "table" then
                    local realm = goodRealm(F.KeyRealm(k), F.KeyName(k)) or goodRealm(r.realm, F.KeyName(k))
                    local same
                    if guid and type(r.guid) == "string" then same = r.guid == guid
                    else same = F.KeyName(k) == name end
                    if realm and same and (not bestAt or stampOf(r) > bestAt) then best, bestAt = realm, stampOf(r) end
                end
            end
        end
        if best then return best end
        local ok, guess = pcall(F.RealmGuess)
        return (ok and goodRealm(guess, name)) or F.UNKNOWN_REALM
    end
    AS.RealmFor = realmFor

    local function backups()
        local d = AS.DB()
        local acc = ForeverForgeDB
        local now = F.Now()
        if type(d.realmBackup) ~= "table" then d.realmBackup = { at = now, version = "2.9.8" } end
        if type(acc.realmBackup) ~= "table" then acc.realmBackup = { at = now, version = "2.9.8" } end
        return d.realmBackup, acc.realmBackup
    end

    --- Keep a copy of t[key] as it was, once, in backup[part].
    local function keep(backup, part, t, key)
        if type(t) ~= "table" or t[key] == nil then return end
        backup[part] = type(backup[part]) == "table" and backup[part] or {}
        if backup[part][key] == nil then backup[part][key] = F.CopyTable(t[key]) end
    end

    --- Move everything under keys with no realm to the character's own
    --- key (see above). Safe to run again: returns how many keys moved.
    function AS.RepairRealms()
        local d, inv = AS.DB(), AS.Inventory()
        if not d or not inv or type(ForeverForgeDB) ~= "table" then return 0 end
        local acc = ForeverForgeDB
        local cfg = type(acc.chars) == "table" and acc.chars or nil
        local seenT = type(acc.seen) == "table" and acc.seen or nil
        local setups = type(acc.setups) == "table" and acc.setups or nil
        local missed = type(d.missed) == "table" and d.missed or nil
        -- A surname saved as a realm (Core/Compat.lua): the account's last
        -- realm, and the realm noted in records and linked characters.
        if F.RepairSurnameRealm then pcall(F.RepairSurnameRealm) end
        local fixed = AS.RepairSurnameFields()
        local blanks, list = {}, {}
        for _, t in ipairs({ d.chars, d.meta, inv, missed or {}, cfg or {}, seenT or {}, setups or {} }) do
            for k in pairs(t) do
                if not blanks[k] and isBadKey(k) then blanks[k] = true list[#list + 1] = k end
            end
        end
        if #list == 0 then
            if fixed > 0 and F.ResetRealmCache then F.ResetRealmCache() end
            return 0
        end
        table.sort(list)
        local myMirror = type(ForeverForgeCharDB) == "table" and ForeverForgeCharDB.mirrorKey or nil
        local myName = F.CharacterName and F.CharacterName() or nil
        local bA, bF = backups()
        local moved = 0
        for _, bk in ipairs(list) do
            local realm = realmFor(bk, d, inv)
            -- The playing character: the key F.PlayerKey gives it.
            if F.KeyName(bk) == myName then
                local mine = F.RealmKey()
                local src = F.RealmSource and F.RealmSource()
                if (src == "game" or src == "saved") and goodRealm(mine, myName) then realm = mine end
            end
            local to = F.KeyName(bk) .. "-" .. realm
            if to ~= bk then
                moved = moved + 1
                for _, k in ipairs({ bk, to }) do
                    keep(bA, "chars", d.chars, k)
                    keep(bA, "meta", d.meta, k)
                    keep(bA, "missed", missed, k)
                    keep(bF, "inventory", inv, k)
                    keep(bF, "chars", cfg, k)
                    keep(bF, "seen", seenT, k)
                    keep(bF, "setups", setups, k)
                end
                if bA.renames == nil then bA.renames = F.CopyTable(d.renames) end

                -- Alt records and counts: one record, the newest wins.
                local function fold(t)
                    if t[bk] == nil then return end
                    local m = mergeRecords(t[to], t[bk])
                    if type(m) == "table" then
                        if not goodRealm(m.realm, F.KeyName(bk)) then m.realm = realm end
                        if type(m.prevKeys) == "table" then
                            for i = #m.prevKeys, 1, -1 do
                                local p = m.prevKeys[i]
                                if p == to or p == bk or isBadKey(p) then table.remove(m.prevKeys, i) end
                            end
                            if #m.prevKeys == 0 then m.prevKeys = nil end
                        end
                    end
                    t[to], t[bk] = m, nil
                end
                fold(d.chars)
                fold(inv)
                -- Its settings (include, colour, levels...): what the
                -- character's key had stays; the blank key's fills the gaps.
                if d.meta[bk] ~= nil then
                    if type(d.meta[to]) ~= "table" then
                        d.meta[to] = d.meta[bk]
                    elseif type(d.meta[bk]) == "table" then
                        for k, v in pairs(d.meta[bk]) do
                            if d.meta[to][k] == nil then d.meta[to][k] = v end
                        end
                    end
                    d.meta[bk] = nil
                end
                if missed and missed[bk] ~= nil then
                    if missed[to] == nil or stampOf(missed[bk]) > stampOf(missed[to]) then missed[to] = missed[bk] end
                    missed[bk] = nil
                end
                -- Renames: what led to the blank key leads to the real one.
                for old, new in pairs(d.renames) do
                    if new == bk then d.renames[old] = (old ~= to) and to or nil end
                end
                d.renames[bk] = to
                if d.renames[to] == bk then d.renames[to] = nil end
                if type(d.accountBank) == "table" and d.accountBank.by == bk then d.accountBank.by = to end
                -- Its settings copy, last seen and setup (Core/Config.lua,
                -- Core/Setup.lua): the newer one. The playing character's
                -- own copy is Config's to move (linkMirror).
                if cfg and cfg[bk] ~= nil and bk ~= myMirror then
                    if to ~= myMirror and (cfg[to] == nil
                        or (tonumber(seenT and seenT[bk]) or 0) >= (tonumber(seenT and seenT[to]) or 0)) then
                        cfg[to] = cfg[bk]
                    end
                    cfg[bk] = nil
                end
                if seenT and seenT[bk] ~= nil then
                    local a, b = tonumber(seenT[bk]) or 0, tonumber(seenT[to]) or 0
                    seenT[to] = math.max(a, b)
                    if bk ~= myMirror then seenT[bk] = nil end
                end
                if setups and setups[bk] ~= nil then
                    local sa = type(setups[bk]) == "table" and tonumber(setups[bk].stamp) or 0
                    local sb = type(setups[to]) == "table" and tonumber(setups[to].stamp) or 0
                    if setups[to] == nil or sa >= sb then setups[to] = setups[bk] end
                    setups[bk] = nil
                end
                pendingRenames[#pendingRenames + 1] = { bk, to }
            end
        end
        if moved > 0 then
            bA.moved = (tonumber(bA.moved) or 0) + moved
            bF.moved = (tonumber(bF.moved) or 0) + moved
        end
        return moved
    end

    --- A surname noted as a realm (Core/Compat.lua F.IsSurnameRealm), in
    --- what RepairRealms doesn't move by key: the realm field of every alt
    --- record and count (its key's realm, else none), and the characters
    --- of linked accounts (Core/Accounts.lua) - "Walord Bowflex-Bowflex"
    --- goes to its old key's realm, its other record's, else "Unknown"
    --- (shown on every realm until that account next syncs, which sends
    --- its real key and drops this one). Safe to run again: returns how
    --- many it changed.
    function AS.RepairSurnameFields()
        local d, inv = AS.DB(), AS.Inventory()
        if not d or not inv or not F.IsSurnameRealm then return 0 end
        local n = 0
        local function fixField(t)
            for k, r in pairs(type(t) == "table" and t or {}) do
                if type(k) == "string" and type(r) == "table" and type(r.realm) == "string"
                    and F.IsSurnameRealm(r.realm, F.KeyName(k) or r.name) then
                    local kr = goodRealm(F.KeyRealm(k), F.KeyName(k))
                    r.realm = kr
                    n = n + 1
                end
            end
        end
        fixField(d.chars)
        fixField(inv)

        local acc = type(ForeverForgeDB) == "table" and ForeverForgeDB or nil
        local links = acc and type(acc.accounts) == "table" and type(acc.accounts.links) == "table" and acc.accounts.links or nil
        local linked = type(d.linked) == "table" and d.linked or nil
        for id, l in pairs(links or {}) do
            if type(l) == "table" and type(l.chars) == "table" then
                local store = linked and type(linked[id]) == "table" and linked[id] or nil
                local bad = {}
                for k in pairs(l.chars) do if isSurnameKey(k) then bad[#bad + 1] = k end end
                if store then
                    for k in pairs(store) do
                        if isSurnameKey(k) and l.chars[k] == nil then bad[#bad + 1] = k end
                    end
                end
                table.sort(bad)
                for _, bk in ipairs(bad) do
                    local name = F.KeyName(bk)
                    local r = l.chars[bk]
                    local slot = store and store[bk]
                    local realm
                    for _, rr in ipairs({ r, type(slot) == "table" and slot.rec or nil }) do
                        for _, old in ipairs(type(rr) == "table" and type(rr.prevKeys) == "table" and rr.prevKeys or {}) do
                            realm = realm or goodRealm(F.KeyRealm(old), name)
                        end
                    end
                    if not realm then
                        local bestAt
                        for k, o in pairs(l.chars) do
                            local kr = k ~= bk and F.KeyName(k) == name and goodRealm(F.KeyRealm(k), name)
                            if kr and (not bestAt or stampOf(o) > bestAt) then realm, bestAt = kr, stampOf(o) end
                        end
                    end
                    realm = realm or F.UNKNOWN_REALM
                    local to = name .. "-" .. realm
                    local bF = select(2, backups())
                    bF.links = type(bF.links) == "table" and bF.links or {}
                    bF.links[id] = type(bF.links[id]) == "table" and bF.links[id] or {}
                    if r ~= nil and bF.links[id][bk] == nil then bF.links[id][bk] = F.CopyTable(r) end
                    if r ~= nil then
                        local m = mergeRecords(l.chars[to], r)
                        if type(m) == "table" then
                            if not goodRealm(m.realm, name) then m.realm = realm end
                            m.prevKeys = nil
                        end
                        l.chars[to], l.chars[bk] = m, nil
                    end
                    if store and store[bk] ~= nil then
                        local have = store[to]
                        local function at(s) return type(s) == "table" and stampOf(s.rec) or 0 end
                        if have == nil or at(store[bk]) >= at(have) then store[to] = store[bk] end
                        store[bk] = nil
                    end
                    n = n + 1
                end
                fixField(l.chars)
            end
        end
        for _, store in pairs(linked or {}) do
            for k, s in pairs(type(store) == "table" and store or {}) do
                local rec = type(s) == "table" and s.rec or nil
                if type(rec) == "table" and type(rec.realm) == "string" and F.IsSurnameRealm(rec.realm, F.KeyName(k)) then
                    rec.realm = goodRealm(F.KeyRealm(k), F.KeyName(k))
                    n = n + 1
                end
            end
        end
        return n
    end

    --- Guild banks by realm group ("Guild-PvE"): every "Guild-<shard>" and
    --- "Guild-" of that group folded into one, each tab the newest read.
    function AS.FoldGuildBanks()
        local d = AS.DB()
        if not d or type(d.guildBanks) ~= "table" then return 0 end
        local moves = {}
        for k, g in pairs(d.guildBanks) do
            local name, realm = F.KeyName(k), F.KeyRealm(k)
            if name and name ~= "" and type(g) == "table" then
                -- (A surname taken for the realm, 2.9.8 test build: yours.)
                local surname = F.IsSurnameRealm and F.CleanRealm(realm) and F.IsSurnameRealm(realm)
                local group = (F.CleanRealm(realm) and not surname) and F.RealmGroup(realm) or F.RealmGroup()
                local to = name .. "-" .. tostring(group)
                if to ~= k then moves[#moves + 1] = { k, to } end
            end
        end
        if #moves == 0 then return 0 end
        table.sort(moves, function(x, y) return x[1] < y[1] end)
        local bA = backups()
        bA.guildBanks = type(bA.guildBanks) == "table" and bA.guildBanks or {}
        for _, mv in ipairs(moves) do
            local from, to = mv[1], mv[2]
            local g, into = d.guildBanks[from], d.guildBanks[to]
            if bA.guildBanks[from] == nil then bA.guildBanks[from] = F.CopyTable(g) end
            if type(into) ~= "table" then
                d.guildBanks[to] = g
            else
                into.tabs = type(into.tabs) == "table" and into.tabs or {}
                for tab, t in pairs(type(g.tabs) == "table" and g.tabs or {}) do
                    local have = into.tabs[tab]
                    if type(have) ~= "table" or (type(t) == "table" and (tonumber(t.at) or 0) > (tonumber(have.at) or 0)) then
                        into.tabs[tab] = t
                    end
                end
                if (tonumber(g.opened) or 0) > (tonumber(into.opened) or 0) then
                    into.opened = g.opened
                    into.numTabs = g.numTabs or into.numTabs
                end
                into.name = into.name or g.name
            end
            d.guildBanks[from] = nil
        end
        return #moves
    end

    --- Say the keys moved at load (modules move their own data).
    function AS.AnnounceRealmRepairs()
        if #pendingRenames == 0 then return 0 end
        local list = pendingRenames
        pendingRenames = {}
        local R = F.Registry
        for _, mv in ipairs(list) do
            if R and R.Broadcast then pcall(R.Broadcast, R, "FG_ALT_RENAMED", mv[1], mv[2]) end
            changed(mv[2], "renamed")
        end
        return #list
    end
end

------------------------------------------------------- Launch: beta data

-- The records the launch pass cleared, kept for Undo until /reload or
-- logout. Never saved: "Undo for this session".
local stash

local function isBeta(r, launch)
    if type(r) ~= "table" then return false end
    if r.epoch == "live" then return false end
    if r.epoch == "beta" then return true end
    local t = r.seen or r.stamp
    return type(t) ~= "number" or t < launch
end

--- On the first login after launch, clear every character record from the
--- beta (its characters are gone). Returns how many characters went.
--- Before launch it only notes the epoch. Runs once: AltsDB.epoch says
--- "live" from then on.
function AS.EpochPass()
    local d, inv = AS.DB(), AS.Inventory()
    if not d or not inv then return 0 end
    local launch = AS.Launch()
    if F.Now() < launch then
        d.epoch = d.epoch or "beta"
        return 0
    end
    if d.epoch == "live" then return 0 end

    -- The character logging in now is there at launch, whatever its stamps:
    -- by key, by GUID, and - while its surname isn't read yet (the key is
    -- "First-Realm") - any "First Surname-Realm" record too.
    local me = F.CharacterName and F.CharacterName() and F.PlayerKey() or nil
    local myGuid = call(_G.UnitGUID, "player")
    if type(myGuid) ~= "string" or myGuid == "" or isSecret(myGuid) then myGuid = nil end
    -- (A GUID match counts only under the same first name: a fresh launch
    -- realm can hand an old beta character's GUID to someone new.)
    local function firstOf(key) return type(key) == "string" and string.match(key, "^([^%s%-]+)") or nil end
    local myFirst = firstOf(me)
    local first, realm
    if type(me) == "string" and not string.find(me, "^%S+ ") then
        first, realm = string.match(me, "^([^%-]+)%-(.+)$")
    end
    local function mine(key, r, other)
        if key == me then return true end
        if myGuid and myFirst and firstOf(key) == myFirst
            and ((type(r) == "table" and r.guid == myGuid) or (type(other) == "table" and other.guid == myGuid)) then
            return true
        end
        if first and type(key) == "string" then
            local f, rest = string.match(key, "^(%S+) (.+)$")
            if f == first and rest and string.sub(rest, -(#realm + 1)) == "-" .. realm then return true end
        end
        return false
    end
    local gone, keys = { inv = {}, chars = {}, meta = {} }, {}
    local invBeta = {}
    for key, r in pairs(inv) do
        if type(r) == "table" and not mine(key, r, d.chars[key]) then invBeta[key] = isBeta(r, launch) end
        if invBeta[key] then
            gone.inv[key], inv[key], keys[key] = r, nil, true
        end
    end
    for key, r in pairs(d.chars) do
        local beta
        if mine(key, r, inv[key]) then
            beta = false
        elseif type(r) == "table" and r.epoch == nil and r.seen == nil and r.stamp == nil then
            -- A record with nothing to date it by (an old migration's) goes
            -- with its counts; with no counts either it says nothing and stays.
            beta = invBeta[key] == true
        else
            beta = isBeta(r, launch)
        end
        if beta then
            gone.chars[key], d.chars[key], keys[key] = r, nil, true
        end
    end
    local n = 0
    local list = {}
    for key in pairs(keys) do
        n = n + 1
        list[#list + 1] = key
        if d.meta[key] then gone.meta[key], d.meta[key] = d.meta[key], nil end
    end
    -- Their settings copies and setups too, and the 1.x first-name copies
    -- (all from before launch). Kept for Undo like the rest.
    local C = F.Config
    if C and C.PruneCharacters then
        local ok, s = pcall(C.PruneCharacters, C, list, true)
        if ok and type(s) == "table" then gone.settings = s end
    end
    d.epoch = "live"
    d.pruned = { at = F.Now(), count = n }
    if n > 0 then
        stash = gone
        changed(nil, "all")
    end
    return n
end

--- { count, at, canUndo } for the launch clear-out, or nil when there was none.
function AS.PruneInfo()
    local d = AS.DB()
    local p = d and d.pruned
    if type(p) ~= "table" or (p.count or 0) == 0 then return nil end
    return { count = p.count, at = p.at, canUndo = stash ~= nil }
end

--- Put back what the launch pass cleared (this session only). Characters
--- that already have a new record keep it. True when anything came back.
function AS.UndoPrune()
    local d, inv = AS.DB(), AS.Inventory()
    if not stash or not d or not inv then return false end
    for key, r in pairs(stash.inv) do
        if inv[key] == nil then inv[key] = r end
    end
    for key, r in pairs(stash.chars) do
        if d.chars[key] == nil then d.chars[key] = r end
    end
    -- One bank per faction: a bank chosen since launch wins over one that
    -- comes back.
    local function factionOf(key)
        local r = inv[key] or d.chars[key] or stash.inv[key] or stash.chars[key]
        return type(r) == "table" and r.faction or nil
    end
    for key, m in pairs(stash.meta) do
        if d.meta[key] == nil then
            if type(m) == "table" and m.bank then
                local faction = factionOf(key)
                for other, om in pairs(d.meta) do
                    if type(om) == "table" and om.bank and factionOf(other) == faction then
                        m.bank = nil
                        break
                    end
                end
            end
            d.meta[key] = m
        end
    end
    local C = F.Config
    if stash.settings and C and C.RestoreCharacters then pcall(C.RestoreCharacters, C, stash.settings) end
    stash = nil
    d.pruned.undone = F.Now()
    changed(nil, "all")
    return true
end

-- The notice, once the login has settled and never in a fight.
local function pruneNotice(n)
    local text = "Alt data from the beta was cleared (" .. n .. " character" .. (n == 1 and "" or "s") .. ")."
    F.Print(text)
    local W = F.Widgets
    if not (W and W.Dialog) then return end
    local function show()
        if not stash then return end
        W:Dialog({
            title = "Welcome to launch",
            text = text .. " Characters from the beta are gone at launch. If any of yours are still there,"
                .. " press UNDO to bring their data back (only until you log out).",
            buttons = {
                { "OK", "primary", function() end },
                { "UNDO", "ghost", function()
                    if AS.UndoPrune() then F.Print("Beta alt data is back.") end
                end },
            },
            noCancel = true,
        })
    end
    local function when()
        if InCombatLockdown and InCombatLockdown() then
            if C_Timer and C_Timer.After then C_Timer.After(10, when) end
            return
        end
        pcall(show)
    end
    if C_Timer and C_Timer.After then C_Timer.After(8, when) else when() end
end

-------------------------------------------------------------- Identity

-- The key the identity pass last ran for (it runs again if the name
-- becomes known later, or changes).
local identityKey
local epochDone = false
-- The half name ("Walord-Realm") this session wrote under before the
-- surname was read, if any: folded into the full key once it's known.
local halfKey

-- "Walord Icyhot-Realm" has one; "Walord-Realm" (surname not read yet) hasn't.
local function hasSurname(key) return type(key) == "string" and string.find(key, "^%S+ ") ~= nil end

--- Once the full key is settled: what this session saved under its half
--- name goes to the full one (or away, when the full one has its own).
--- Only records that are this character's (its GUID, or none yet).
local function settleHalf(key, guid)
    local half = halfKey
    if not half or half == key or not hasSurname(key) then return end
    halfKey = nil
    local d = AS.DB()
    local hr = d.chars[half]
    if type(hr) == "table" and (hr.guid == nil or hr.guid == guid) then
        if d.chars[key] == nil then d.chars[key] = hr end
        d.chars[half] = nil
    end
    -- Settings under the half name can only be the stats this character
    -- noted for itself; anything more was set by hand and stays.
    local hm = d.meta[half]
    if type(hm) == "table" then
        local onlyStats = true
        for k in pairs(hm) do
            if k ~= "stats" then onlyStats = false break end
        end
        if onlyStats then
            if d.meta[key] == nil then d.meta[key] = hm end
            d.meta[half] = nil
        end
    end
end

--- Move every saved part of `from` to `to` (a rename).
local function moveKey(from, to)
    local d, inv = AS.DB(), AS.Inventory()
    if inv[from] ~= nil then
        if inv[to] == nil or type(inv[to].guid) ~= "string" then inv[to] = inv[from] end
        inv[from] = nil
    end
    if d.chars[from] ~= nil then
        d.chars[to] = d.chars[from]
        d.chars[from] = nil
    end
    -- The settings go with the character (whatever the new name had came
    -- from a record with no GUID: not this character's).
    if d.meta[from] ~= nil then
        d.meta[to] = d.meta[from]
        d.meta[from] = nil
    end
    -- Its settings copy, last-seen time and saved setup follow (Core/
    -- Config.lua; a half-read name is Config's own business).
    local C = F.Config
    if C and C.RenameCharacter and hasSurname(from) and hasSurname(to) then pcall(C.RenameCharacter, C, from, to) end
end

--- Run once per session (and again if the key changes) before anything is
--- written for this character: the launch pass, then the GUID checks.
--- Returns the key, or nil while the name or the data isn't ready (nil,
--- "wait": the surname isn't read yet and this character is saved under
--- its full name - write nothing until it is).
function AS.EnsureIdentity()
    local d, inv = AS.DB(), AS.Inventory()
    if not d or not inv or not F.CharacterName() then return nil end
    local key = F.PlayerKey()
    if identityKey == key then return key end
    if not hasSurname(key) then halfKey = key end

    if not epochDone then
        epochDone = true
        local n = AS.EpochPass()
        if n > 0 then pruneNotice(n) end
    end

    local guid = call(_G.UnitGUID, "player")
    if type(guid) ~= "string" or guid == "" or isSecret(guid) then
        return key   -- not known yet: checked again on the next write
    end

    local rec, irec = d.chars[key], inv[key]
    local stored = (type(rec) == "table" and rec.guid) or (type(irec) == "table" and irec.guid) or nil

    if stored and stored ~= guid then
        -- Same name, new character: what was saved belongs to one that's gone.
        inv[key], d.chars[key] = nil, nil
        local m = d.meta[key]
        if m then m.bank, m.include, m.color, m.levelWindow, m.stats, m.roles = nil, nil, nil, nil, nil, nil end
        F.Print((F.CharacterName() or key) .. " is a new character with an old name: the alt data saved for the old one was cleared.")
        changed(key, "replaced")
    elseif not stored then
        -- Saved under another name (a rename, a district transfer, or the
        -- name read before its surname was known)?
        local from
        for k, r in pairs(d.chars) do
            if k ~= key and type(r) == "table" and r.guid == guid then from = k break end
        end
        if not from then
            for k, r in pairs(inv) do
                if k ~= key and type(r) == "table" and r.guid == guid then from = k break end
            end
        end
        if from and not hasSurname(key) and hasSurname(from) then
            -- The surname isn't read yet but this character is saved under
            -- its full name: never move it onto the half name. Nothing is
            -- written until the surname is known (asked again then).
            halfKey = key
            return nil, "wait"
        end
        if from then
            moveKey(from, key)
            local r = AS.Char(key, true)
            r.prevKeys = type(r.prevKeys) == "table" and r.prevKeys or {}
            table.insert(r.prevKeys, 1, from)
            while #r.prevKeys > PREV_MAX do table.remove(r.prevKeys) end
            -- A half-read name ("Walord-Realm") moving to the full one isn't
            -- a rename anyone else needs to hear about.
            if hasSurname(from) and hasSurname(key) then
                d.renames[from] = key
                local n = 0
                for _ in pairs(d.renames) do n = n + 1 end
                if n > RENAMES_MAX then d.renames = { [from] = key } end
                local R = F.Registry
                if R and R.Broadcast then R:Broadcast("FG_ALT_RENAMED", from, key) end
            end
            changed(key, "renamed")
        end
    end

    settleHalf(key, guid)
    local r = AS.Char(key, true)
    r.guid = guid
    if type(inv[key]) == "table" then inv[key].guid = guid end
    identityKey = key
    return key
end

--- Check identity again on the next write (a test, or a name read late).
function AS.ResetIdentity() identityKey = nil end

--- This character's AltsDB record, identity checked, its "seen" moved on
--- and its name fields current. nil while the name isn't known.
function AS.Mine()
    local key = AS.EnsureIdentity()
    if not key then return nil end
    local r = AS.Char(key, true)
    local _, class = call(UnitClass, "player")
    local _, race = call(UnitRace, "player")
    r.name = F.CharacterName()
    r.realm = F.RealmKey()
    r.class = class or r.class
    r.race = race or r.race
    r.faction = call(UnitFactionGroup, "player") or r.faction
    r.seen = F.Now()
    r.epoch = AS.Epoch(r.seen)
    return r, key
end

--- The key a character was renamed to (following a chain), or `key`.
function AS.Resolve(key)
    local d = AS.DB()
    local seen = 0
    while d and type(key) == "string" and d.renames[key] and seen < 10 do
        key, seen = d.renames[key], seen + 1
    end
    return key
end

--- Remove everything saved about a character (FORGET). Never this one.
function AS.Forget(key)
    local d, inv = AS.DB(), AS.Inventory()
    if not d or type(key) ~= "string" or key == F.PlayerKey() then return false end
    local had = inv[key] ~= nil or d.chars[key] ~= nil or d.meta[key] ~= nil
    inv[key], d.chars[key], d.meta[key] = nil, nil, nil
    for old, new in pairs(d.renames) do
        if new == key or old == key then d.renames[old] = nil end
    end
    if type(d.missed) == "table" then d.missed[key] = nil end
    -- Its settings copy, last-seen time and saved setup go too.
    local C = F.Config
    if C and C.ForgetCharacter then
        local ok, gone = pcall(C.ForgetCharacter, C, key)
        if ok and gone then had = true end
    end
    return had
end

-------------------------------------------------------------------- Size

-- Rough bytes of a value as the SavedVariables file writes it.
local function sizeOf(v, depth)
    local t = type(v)
    if t == "string" then return #v + 4 end
    if t == "number" then return 8 end
    if t == "boolean" then return 6 end
    if t ~= "table" or (depth or 0) > 6 then return 0 end
    local n = 4
    for k, x in pairs(v) do n = n + sizeOf(k, depth) + sizeOf(x, (depth or 0) + 1) + 4 end
    return n
end

--- About how big the alt data is: total bytes, { [section] = bytes }, and
--- the number of characters.
function AS.Size()
    local d, inv = AS.DB(), AS.Inventory()
    local by, total, chars = {}, 0, 0
    local function add(section, v)
        local n = sizeOf(v)
        by[section] = (by[section] or 0) + n
        total = total + n
    end
    for _, r in pairs(inv or {}) do
        if type(r) == "table" then
            chars = chars + 1
            add("bags", r.bags) add("keys", r.keys) add("bank", r.bank)
        end
    end
    for _, r in pairs(d and d.chars or {}) do
        if type(r) == "table" then
            for k, v in pairs(r) do
                if type(v) == "table" then add(k, v) else add("record", v) end
            end
        end
    end
    add("meta", d and d.meta)
    -- The account's own lists: requests, purchases, the account and guild
    -- banks, items never suggested.
    if d then
        for _, k in ipairs({ "requests", "intents", "noSuggest", "accountBank", "guildBanks", "missed" }) do
            if d[k] ~= nil then add("shared", d[k]) end
        end
    end
    return total, by, chars
end

-- About this much per character at most (plan 3.7: 9 KB typical, 12 KB
-- worst case), counts and AltsDB record together.
AS.BUDGET = 12 * 1024

--- One character's bytes: total, { [section] = bytes }.
function AS.CharSize(key)
    local d, inv = AS.DB(), AS.Inventory()
    local by, total = {}, 0
    local function add(section, v)
        local n = sizeOf(v)
        by[section] = (by[section] or 0) + n
        total = total + n
    end
    local ir = inv and inv[key]
    if type(ir) == "table" then add("bags", ir.bags) add("keys", ir.keys) add("bank", ir.bank) end
    local r = d and d.chars[key]
    if type(r) == "table" then
        for k, v in pairs(r) do
            if type(v) == "table" then add(k, v) else add("record", v) end
        end
    end
    return total, by
end

--- The characters over AS.BUDGET, biggest first: { { key, bytes, biggest
--- (section name) }, ... }.
function AS.OverBudget()
    local d, inv = AS.DB(), AS.Inventory()
    local keys, out = {}, {}
    for k in pairs(inv or {}) do keys[k] = true end
    for k in pairs(d and d.chars or {}) do keys[k] = true end
    for key in pairs(keys) do
        local total, by = AS.CharSize(key)
        if total > AS.BUDGET then
            local big, bigN = nil, 0
            for s, n in pairs(by) do if n > bigN then big, bigN = s, n end end
            out[#out + 1] = { key = key, bytes = total, biggest = big }
        end
    end
    table.sort(out, function(a, b) return a.bytes > b.bytes end)
    return out
end

----------------------------------------------------------------- Loading

local ev = CreateFrame("Frame")
F.RegisterEvents(ev, "ADDON_LOADED", "PLAYER_LOGIN")
ev:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        loaded = true
        local ok, err = pcall(AS.Migrate)
        if not ok then F.Errors.Caught("alt data", err) end
        -- Keys with no realm (2.9.8): back to each character's own.
        local okR, n = pcall(AS.RepairRealms)
        if not okR then F.Errors.Caught("alt data", n) elseif n > 0 and F.ResetRealmCache then F.ResetRealmCache() end
    elseif event == "PLAYER_LOGIN" then
        loaded = true
        self:UnregisterEvent("ADDON_LOADED")
        local okR, errR = pcall(function()
            if AS.RepairRealms() > 0 and F.ResetRealmCache then F.ResetRealmCache() end
            AS.FoldGuildBanks()
            AS.AnnounceRealmRepairs()
        end)
        if not okR then F.Errors.Caught("alt data", errR) end
        local ok, err = pcall(function()
            AS.MigrateModules()
            AS.EnsureIdentity()
        end)
        if not ok then F.Errors.Caught("alt data", err) end
    end
end)
