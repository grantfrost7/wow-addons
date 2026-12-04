--[[---------------------------------------------------------------------------
    ForeverForge - Core/Compat.lua

    Thin shims over API calls that moved between client lineages. The Forever
    client reports Interface 11509 (Classic Era numbering) but is a custom
    build, so nothing here assumes a namespace exists: every lookup falls back
    to the older global.

    Copyright 2026 Walord. All rights reserved.
-------------------------------------------------------------------------------]]

local ADDON, NS = ...

ForeverForge = ForeverForge or {}
local F = ForeverForge
F.NS = NS

F.ADDON_NAME = ADDON
F.MEDIA_PATH = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"

--------------------------------------------------------------------------- API

local C = {}
F.API = C

-- Containers -----------------------------------------------------------------
C.GetContainerNumSlots =
    (C_Container and C_Container.GetContainerNumSlots) or _G.GetContainerNumSlots

--- The bags you carry: the backpack, the bag slots and - on clients with
--- one - the profession (reagent) bag slot. Not the keyring. Every module
--- that looks through your bags uses this, so the profession bag is never
--- missed (it was, before core 1.25.9).
local playerBags
function C.PlayerBags()
    if playerBags then return playerBags end
    playerBags = {}
    local n = _G.NUM_BAG_SLOTS or 4
    for bag = 0, n do playerBags[#playerBags + 1] = bag end
    local reagent = _G.Enum and _G.Enum.BagIndex and _G.Enum.BagIndex.ReagentBag
    if reagent and reagent > n then playerBags[#playerBags + 1] = reagent end
    return playerBags
end
C.GetContainerItemID =
    (C_Container and C_Container.GetContainerItemID) or _G.GetContainerItemID
C.GetContainerItemLink =
    (C_Container and C_Container.GetContainerItemLink) or _G.GetContainerItemLink
C.GetContainerNumFreeSlots =
    (C_Container and C_Container.GetContainerNumFreeSlots) or _G.GetContainerNumFreeSlots
C.PickupContainerItem =
    (C_Container and C_Container.PickupContainerItem) or _G.PickupContainerItem
C.UseContainerItem =
    (C_Container and C_Container.UseContainerItem) or _G.UseContainerItem
C.GetContainerItemCooldown =
    (C_Container and C_Container.GetContainerItemCooldown) or _G.GetContainerItemCooldown
C.SplitContainerItem =
    (C_Container and C_Container.SplitContainerItem) or _G.SplitContainerItem

-- GetContainerItemInfo returns a table on newer clients and a tuple on older
-- ones. Normalise to a table so callers never branch.
local rawContainerItemInfo =
    (C_Container and C_Container.GetContainerItemInfo) or _G.GetContainerItemInfo

function C.GetContainerItemInfo(bag, slot)
    if not rawContainerItemInfo then return nil end
    local a, b, c, d, e, f, g, h, i, j = rawContainerItemInfo(bag, slot)
    if type(a) == "table" then return a end
    if a == nil and b == nil then return nil end
    return {
        iconFileID = a,
        stackCount = b,
        isLocked = c,
        quality = d,
        isReadable = e,
        hasLoot = f,
        hyperlink = g,
        isFiltered = h,
        hasNoValue = i,
        itemID = j,
    }
end

-- Addon metadata --------------------------------------------------------------
C.GetAddOnMetadata =
    (C_AddOns and C_AddOns.GetAddOnMetadata) or _G.GetAddOnMetadata
C.IsAddOnLoaded =
    (C_AddOns and C_AddOns.IsAddOnLoaded) or _G.IsAddOnLoaded
C.GetNumAddOns =
    (C_AddOns and C_AddOns.GetNumAddOns) or _G.GetNumAddOns
C.GetAddOnInfo =
    (C_AddOns and C_AddOns.GetAddOnInfo) or _G.GetAddOnInfo
C.LoadAddOn =
    (C_AddOns and C_AddOns.LoadAddOn) or _G.LoadAddOn

-- Item info -------------------------------------------------------------------
C.GetItemInfo = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo

-- Addon messaging -------------------------------------------------------------
C.RegisterAddonMessagePrefix =
    (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) or _G.RegisterAddonMessagePrefix
C.SendAddonMessage =
    (C_ChatInfo and C_ChatInfo.SendAddonMessage) or _G.SendAddonMessage

------------------------------------------------------------------- Frame maker

-- CreateFrame errors on an unknown template, and BackdropTemplate does not
-- exist on every lineage. Try the template, fall back to a plain frame.
--- Is Blizzard's gamepad interface on (Options > Controller)? With it on,
--- the pad's buttons, its action bars and its popups are driven by
--- Blizzard Lua (GamepadSharedUtility.InputBindingManager re-binds every
--- pad button with SetOverrideBindingClick whenever a popup or window comes
--- or goes). If OUR code makes the game open or close one of its boxes or
--- windows, that re-binding runs as ForeverForge: every pad button is then
--- "ours", and in a fight the game blocks them (action bars, targeting,
--- interact) until a /reload (UggaBugga 11-24). Automations that answer the
--- game's boxes or pick NPC options for you stand down while this is true.
function F.GamepadUI()
    local IU = _G.InputUtil
    if IU and type(IU.IsGamepadUIEnabled) == "function" then
        local ok, on = pcall(IU.IsGamepadUIEnabled)
        if ok then return on and true or false end
    end
    local S, E = _G.C_InputInterfaceStyle, _G.Enum and _G.Enum.InputDeviceInterfaceType
    if S and type(S.GetCurrentStyle) == "function" and E and E.Gamepad ~= nil then
        local ok, style = pcall(S.GetCurrentStyle)
        if ok then return style == E.Gamepad end
    end
    return false
end

function F.NewFrame(kind, name, parent, template)
    if template then
        local ok, frame = pcall(CreateFrame, kind, name, parent, template)
        if ok and frame then return frame end
    end
    return CreateFrame(kind, name, parent)
end

------------------------------------------------------------------- Events

--- Register events without assuming the client defines them.
---
--- RegisterEvent throws on an unknown event name, and a throw at file scope
--- stops that file loading, which takes the rest of the addon down with it.
--- This is a custom build: an event that exists in one lineage may simply not
--- be here. Anything that fails is skipped and recorded, so a missing event
--- costs a feature rather than the addon.
---
--- Returns a list of the names this client rejected.
function F.RegisterEvents(frame, ...)
    local missing
    for i = 1, select("#", ...) do
        local event = select(i, ...)
        if event then
            local ok = pcall(frame.RegisterEvent, frame, event)
            if not ok then
                missing = missing or {}
                missing[#missing + 1] = event
            end
        end
    end

    if missing then
        F.missingEvents = F.missingEvents or {}
        for _, e in ipairs(missing) do F.missingEvents[e] = true end
    end

    return missing
end

---------------------------------------------------------------------- Identity

-- Realm helpers, used by the name below and by F.RealmKey (2.9.8).
local UNKNOWN_REALM = "Unknown"
F.UNKNOWN_REALM = UNKNOWN_REALM

local function isSecretValue(v)
    if not issecretvalue then return false end
    local ok, s = pcall(issecretvalue, v)
    return (not ok) or (s and true or false)
end

--- A realm name with its spaces taken out, or nil for "", "Unknown", a
--- secret value or anything that isn't a string.
local function cleanRealm(v)
    if type(v) ~= "string" or isSecretValue(v) then return nil end
    v = v:gsub("%s+", "")
    if v == "" or v == UNKNOWN_REALM then return nil end
    return v
end
F.CleanRealm = cleanRealm

--- fn(...) under pcall: its first two values, or nil when it's missing or fails.
local function tryCall(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if not ok then return nil end
    return a, b
end

-- The realm F.RealmKey last settled on this session (see there).
local realmCache

--- Forever characters have a first name and a surname ("Walord Icyhot"),
--- and several characters can share the first name. The client's UnitName
--- returns them as TWO values - name, surname - which is how Blizzard's own
--- Forever NameUtil builds a full name. Only reading the first value is what
--- made every Walord look like the same character. Some builds have also
--- handed back one combined string, so both forms are accepted, and the
--- last full name seen is remembered as a fallback.
---
--- Nothing that LOADS settings depends on this: each character's settings
--- live in its own per-character file, which the client keeps apart. The name
--- only labels the account-wide copy that other characters import from.

--- The first word of a name, or nil when the client has no name yet.
function F.FirstName(name)
    name = name and string.match(name, "^%s*(%S+)") or nil
    if not name or name == "" or name == UNKNOWNOBJECT or name == "Unknown" then
        return nil
    end
    return name
end

--- "Walord Icyhot", or just "Walord" when the surname has never been seen.
local function surnameSeparator()
    local c = Constants and Constants.CharacterNameSeparatorConsts
    local sep = c and c.CHARACTERNAME_SURNAME_SEPARATOR
    return (type(sep) == "string" and sep ~= "") and sep or nil
end

--- First name and surname for the player, from whichever form the client
--- uses. The surname is nil when there isn't one.
local function playerNameParts()
    local getName = _G.UnitNameUnmodified or _G.UnitName
    if not getName then return nil end
    local name, second = getName("player")
    if type(name) ~= "string" then return nil end

    -- Form 1: name, surname as two return values.
    -- (The API documents the second value as a server name; never take the
    -- realm the game names, or a Forever shard name, for a surname. Not the
    -- saved realm either way round: a 2.9.8 test build saved the SURNAME as
    -- the realm (F.IsSurnameRealm), and comparing with it lost the surname.)
    -- (Never F.RealmKey here: it reads the name to find a saved realm.)
    local realm = cleanRealm((tryCall(_G.GetRealmName)))
    local bare = type(second) == "string" and not isSecretValue(second) and second:gsub("%s+", "") or nil
    if bare and bare ~= "" and bare ~= realm and not bare:find("^CAMWOW") then
        return F.FirstName(name), (second:gsub("^%s+", ""):gsub("%s+$", ""))
    end

    -- Form 2: one string, split on the client's separator or a space.
    local sep = surnameSeparator()
    if sep then
        local a, b = string.match(name, "^(.-)" .. sep:gsub("%p", "%%%0") .. "(.+)$")
        if a and a ~= "" then return F.FirstName(a), b end
    end
    local a, b = string.match(name, "^%s*(%S+)%s+(%S.-)%s*$")
    if a then return a, b end

    return F.FirstName(name), nil
end

function F.CharacterName()
    local first, surname = playerNameParts()
    if not first then return nil end

    local db = type(ForeverForgeCharDB) == "table" and ForeverForgeCharDB or nil
    if surname then
        local full = first .. " " .. surname
        if db then db.fullName = full end
        return full
    end
    if db and type(db.fullName) == "string" and F.FirstName(db.fullName) == first then
        return db.fullName
    end
    return first
end

------------------------------------------------------------------------ Realm
--- Blizzard stopped telling addons the realm on WoW Forever (client build
--- 71037, 2026-11-20, when layer-swap addons were shut out): GetRealmName()
--- answers "" and Blizzard's own UI no longer reads it. Every key that had
--- the realm in it ("Walord Icyhot-CAMWOWEU5Realm3PvE") turned into
--- "Walord Icyhot-", a new character with none of its data. A Forever
--- "realm" was only ever a shard of one big world; the ruleset ("PvE") is
--- what decides who can mail, trade and share (F.RealmGroup).
---
--- F.RealmKey() is never "" now. In order:
---   1. what the game says (GetRealmName, GetNormalizedRealmName), when it
---      says anything - but a character whose saved
---      realm is another shard of the same ruleset keeps the saved one: one
---      character, one key, whatever shard the game puts it on;
---   2. the realm saved for this character (ForeverForgeCharDB.realmKey,
---      saved whenever one is known);
---   3. the realm this character's saved data is under: its settings copy's
---      key, then its alt records (its GUID, else its full name) and their
---      old keys;
---   4. a character with none of that (made since the game went quiet): the
---      ruleset your characters in this region were last on - "PvE" - from
---      ForeverForgeDB.realmInfo or, the first time, your saved alt data;
---   5. "Unknown" (F.UNKNOWN_REALM).
--- F.RealmSource() says which: "game", "saved", "guess" or "unknown".

local REGIONS = { [1] = "US", [2] = "KR", [3] = "EU", [4] = "TW", [5] = "CN" }

local svLoaded = false              -- ForeverForge's saved variables are in
local realmCacheRaw, realmCacheDB, realmCacheFn, realmSource
local realmBusy = false
local surnameChecked = false        -- F.RepairSurnameRealm ran this session

local function realmPart(key) return type(key) == "string" and key:match("%-([^%-]*)$") or nil end
local function namePart(key) return type(key) == "string" and key:match("^(.*)%-[^%-]*$") or nil end
F.KeyRealm, F.KeyName = realmPart, namePart

--- The region in a Forever shard name ("CAMWOWEU5Realm3PvE" -> "EU"), or nil.
local function shardRegion(realm)
    return type(realm) == "string" and realm:match("^CAMWOW(%u%u)%d") or nil
end

--- The region the game says you play in ("EU"), or nil.
local function liveRegion()
    local name = tryCall(_G.GetCurrentRegionName)
    if type(name) == "string" and not isSecretValue(name) and name:match("^%a%a$") then return name:upper() end
    local id = tryCall(_G.GetCurrentRegion)
    if type(id) == "number" and REGIONS[id] then return REGIONS[id] end
    return nil
end

--- A realm's group: "PvE" for a Forever shard, "Unknown" for none, any
--- other realm name its own group.
local function groupOf(realm)
    if type(realm) ~= "string" then return realm end
    local r = cleanRealm(realm)
    if not r then return UNKNOWN_REALM end
    if r:find("^CAMWOW") then
        local rules = r:match("Realm%d+(.+)$")
        if rules then return rules end
    end
    return r
end

--- The realm the game names right now, or nil when it names none.
--- (Never UnitFullName: on Forever its second value is the SURNAME -
--- "Walord", "Evermorn" - not a realm. A 2.9.8 test build read it and
--- keyed characters "Walord Evermorn-Evermorn"; F.IsSurnameRealm below.)
function F.LiveRealm()
    local r = cleanRealm((tryCall(_G.GetRealmName)))
    if r then return r end
    return cleanRealm((tryCall(_G.GetNormalizedRealmName)))
end

local function accountDB() return type(ForeverForgeDB) == "table" and ForeverForgeDB or nil end
local function altsDB() return type(ForeverForgeAltsDB) == "table" and ForeverForgeAltsDB or nil end

--- A surname as a realm (a 2.9.8 test build, 11-20). With the realm blank
--- it took UnitFullName's second value - on Forever the surname - for the
--- realm: "Walord Evermorn-Evermorn", the account's "last realm" Evermorn,
--- a price book "Evermorn-Alliance". Evermorn isn't PvE, so every alt on
--- your linked accounts looked like another realm and was hidden. Such a
--- realm is never used, and what was saved under one goes back
--- (F.RepairSurnameRealm here, AS.RepairRealms in Core/AltStore.lua).

--- The surname in a full name with its spaces taken out ("Walord Van Dyke"
--- -> "VanDyke"), and its last word ("Dyke"); nil for a name without one.
local function surnameParts(name)
    if type(name) ~= "string" or isSecretValue(name) then return nil end
    local rest = name:match("^%s*%S+%s+(%S.-)%s*$")
    if not rest then return nil end
    return (rest:gsub("%s+", "")), rest:match("(%S+)$")
end

local function surnameOf(r, name)
    local whole, last = surnameParts(name)
    return whole ~= nil and (r == whole or r == last)
end

--- Is `realm` a surname rather than a realm? With `name` (a full name):
--- that character's surname. Without: this character's, or any character
--- saved on this account or a linked one. A Forever shard
--- ("CAMWOWUS2Realm5PvE") never is; nor is anything on a client without
--- surnames (no saved name has one).
function F.IsSurnameRealm(realm, name)
    local r = cleanRealm(realm)
    if not r or r:find("^CAMWOW") then return false end
    if name ~= nil then return surnameOf(r, name) end
    local first, surname = playerNameParts()
    if first and surname and surnameOf(r, first .. " " .. surname) then return true end
    local c = type(ForeverForgeCharDB) == "table" and ForeverForgeCharDB or nil
    if c and surnameOf(r, c.fullName) then return true end
    local function look(t)
        for k, rec in pairs(type(t) == "table" and t or {}) do
            if surnameOf(r, namePart(k)) or (type(rec) == "table" and surnameOf(r, rec.name)) then return true end
        end
        return false
    end
    local a, d = altsDB(), accountDB()
    if look(a and a.chars) or look(d and d.inventory) then return true end
    local links = d and type(d.accounts) == "table" and type(d.accounts.links) == "table" and d.accounts.links or nil
    for _, l in pairs(links or {}) do
        if type(l) == "table" and (look(l.chars) or surnameOf(r, l.seenAs)) then return true end
    end
    return false
end

--- A realm worth keeping: cleaned, and not a surname (see above).
local function goodRealm(realm, name)
    local r = cleanRealm(realm)
    if not r or F.IsSurnameRealm(r, name) then return nil end
    return r
end

--- Note `realm` as the one this account last played on (per region), for
--- characters that never get one of their own.
local function noteAccountRealm(realm)
    local d = accountDB()
    if not d or not goodRealm(realm) then return end
    local info = type(d.realmInfo) == "table" and d.realmInfo or {}
    d.realmInfo = info
    if type(info.byRegion) ~= "table" then info.byRegion = {} end
    local region = shardRegion(realm) or liveRegion() or "?"
    local last = info.byRegion[region]
    if type(last) == "table" and last.realm == realm and info.last == last then return end
    local e = { realm = realm, group = groupOf(realm), at = time and time() or 0 }
    info.byRegion[region] = e
    info.last = e
end

--- The ruleset ("PvE") this account's characters in this region were last
--- on, or nil when nothing is known.
local function accountGuess()
    local d = accountDB()
    local info = d and type(d.realmInfo) == "table" and d.realmInfo or nil
    local region = liveRegion()
    local e = info and region and type(info.byRegion) == "table" and info.byRegion[region] or nil
    if type(e) ~= "table" and info and type(info.last) == "table" then
        local lr = shardRegion(info.last.realm)
        if not (region and lr and lr ~= region) then e = info.last end
    end
    if type(e) == "table" and goodRealm(e.group) and goodRealm(e.realm) then return e.group end
    -- Nothing noted yet (the first load since the game went quiet): the
    -- newest realm in the saved alt data.
    local best, bestAt
    local function look(t)
        for k, r in pairs(type(t) == "table" and t or {}) do
            if type(r) == "table" then
                local name = namePart(k) or r.name
                local realm = goodRealm(r.realm, name) or goodRealm(realmPart(k), name)
                local rr = shardRegion(realm)
                if realm and not (region and rr and rr ~= region) then
                    local at = tonumber(r.seen) or tonumber(r.stamp) or 0
                    if not bestAt or at > bestAt then best, bestAt = realm, at end
                end
            end
        end
    end
    local a = altsDB()
    look(a and a.chars)
    look(d and d.inventory)
    if not best then return nil end
    noteAccountRealm(best)
    return groupOf(best)
end
F.RealmGuess = accountGuess

--- The realm this character's saved data is under, or nil.
local function recoverRealm(c)
    -- Its settings copy in the account file is saved under its key.
    local r = goodRealm(realmPart(c.mirrorKey), namePart(c.mirrorKey))
    if r and not F.IsSurnameRealm(r) then return r end
    local guid = tryCall(_G.UnitGUID, "player")
    if type(guid) ~= "string" or guid == "" or isSecretValue(guid) then guid = nil end
    local full = F.CharacterName and F.CharacterName()
    if type(full) ~= "string" or not full:find("%S%s+%S") then full = nil end
    local best, bestAt
    local function consider(realm, at)
        realm = goodRealm(realm)
        if realm and (not bestAt or at > bestAt) then best, bestAt = realm, at end
    end
    local function look(t, byGuid)
        for k, rec in pairs(type(t) == "table" and t or {}) do
            if type(k) == "string" and type(rec) == "table" then
                local mine
                if byGuid then
                    mine = rec.guid == guid
                else
                    mine = namePart(k) == full and not (guid and type(rec.guid) == "string" and rec.guid ~= guid)
                end
                if mine then
                    local at = tonumber(rec.seen) or tonumber(rec.stamp) or 0
                    consider(realmPart(k), at)
                    consider(rec.realm, at)
                    for i, old in ipairs(type(rec.prevKeys) == "table" and rec.prevKeys or {}) do
                        consider(realmPart(old), at - i)
                    end
                end
            end
        end
    end
    local a, d = altsDB(), accountDB()
    -- By its GUID first; by its full name when no record has the GUID.
    if guid then
        look(a and a.chars, true)
        look(d and d.inventory, true)
    end
    if not best and full then
        look(a and a.chars, false)
        look(d and d.inventory, false)
    end
    return best
end

--- Drop a surname saved as a realm (see F.IsSurnameRealm): this
--- character's saved realm (kept as realmKeySurname) and the account's
--- last realm per region (a copy kept in ForeverForgeDB.realmBackup.
--- realmInfo). Safe to run again; returns how many were dropped.
function F.RepairSurnameRealm()
    local n = 0
    local c = type(ForeverForgeCharDB) == "table" and ForeverForgeCharDB or nil
    if c and c.realmKey ~= nil and F.IsSurnameRealm(c.realmKey) then
        c.realmKeySurname, c.realmKey, c.realmGuess = c.realmKey, nil, nil
        n = n + 1
    end
    local d = accountDB()
    local info = d and type(d.realmInfo) == "table" and d.realmInfo or nil
    if info then
        local function bad(e)
            return type(e) == "table" and (F.IsSurnameRealm(e.realm) or F.IsSurnameRealm(e.group))
        end
        local drop = bad(info.last)
        for _, e in pairs(type(info.byRegion) == "table" and info.byRegion or {}) do
            if bad(e) then drop = true end
        end
        if drop then
            if type(d.realmBackup) ~= "table" then d.realmBackup = { at = time and time() or 0, version = "2.9.8" } end
            if d.realmBackup.realmInfo == nil then d.realmBackup.realmInfo = F.CopyTable(info) end
            if bad(info.last) then info.last = nil n = n + 1 end
            for region, e in pairs(type(info.byRegion) == "table" and info.byRegion or {}) do
                if bad(e) then info.byRegion[region] = nil n = n + 1 end
            end
        end
    end
    if n > 0 then realmCache = nil end
    return n
end

--- This character's realm: realm, source, and whether it's settled for
--- the session.
local function computeRealm()
    if svLoaded and not surnameChecked then
        surnameChecked = true
        pcall(F.RepairSurnameRealm)
    end
    local c = type(ForeverForgeCharDB) == "table" and ForeverForgeCharDB or nil
    local live = F.LiveRealm()
    if live and F.IsSurnameRealm(live) then live = nil end
    if c and c.realmKey ~= nil and F.IsSurnameRealm(c.realmKey) then
        c.realmKeySurname, c.realmKey, c.realmGuess = c.realmKey, nil, nil
    end
    if live then
        local kept = c and cleanRealm(c.realmKey)
        if kept and kept ~= live and groupOf(kept) == groupOf(live) then
            return kept, "saved", true
        end
        if c then c.realmKey, c.realmGuess = live, nil end
        noteAccountRealm(live)
        return live, "game", c ~= nil
    end
    if c then
        local kept = cleanRealm(c.realmKey)
        if kept then return kept, c.realmGuess and "guess" or "saved", true end
        local found = recoverRealm(c)
        if found then
            c.realmKey, c.realmGuess = found, nil
            return found, "saved", true
        end
    end
    local guess = accountGuess()
    if guess then
        -- Kept once it can be: the saved data is in and the full name known
        -- (before that, this character's own realm may still turn up).
        local full = F.CharacterName and F.CharacterName()
        if c and svLoaded and type(full) == "string" and full:find("%S%s+%S") then
            c.realmKey, c.realmGuess = guess, true
            return guess, "guess", true
        end
        return guess, "guess", false
    end
    return UNKNOWN_REALM, "unknown", false
end

--- This character's realm, never "" (see above).
function F.RealmKey()
    local fn = _G.GetRealmName
    local raw = tryCall(fn)
    if isSecretValue(raw) then raw = nil end
    local c = type(ForeverForgeCharDB) == "table" and ForeverForgeCharDB or nil
    if realmCache and raw == realmCacheRaw and c == realmCacheDB and fn == realmCacheFn then return realmCache end
    if realmBusy then return realmCache or UNKNOWN_REALM end
    realmBusy = true
    local ok, key, source, settled = pcall(computeRealm)
    realmBusy = false
    if not ok or type(key) ~= "string" or key == "" then key, source, settled = UNKNOWN_REALM, "unknown", false end
    realmSource = source
    if settled then
        realmCache, realmCacheRaw, realmCacheDB, realmCacheFn = key, raw, c, fn
    else
        realmCache = nil
    end
    return key
end

--- Where this character's realm came from: "game", "saved", "guess" or "unknown".
function F.RealmSource()
    F.RealmKey()
    return realmSource
end

--- Work the realm out again on the next F.RealmKey (tests; a new login).
function F.ResetRealmCache() realmCache = nil end

--- The part of a realm name that decides who can mail, trade and share
--- with whom. On Forever "CAMWOWUS2Realm5PvE" names a shard of one big
--- world, not a realm of its own: characters on any shard of the same
--- ruleset (PvE, PvP, RP...) and faction mail each other. So its group is
--- "PvE"; any other realm name is its own group; "" or "Unknown" is
--- "Unknown". nil: this character's - never "" (2.9.8).
function F.RealmGroup(realm)
    if realm == nil then realm = F.RealmKey() end
    return groupOf(realm)
end

--- The region ("EU", "US"...) of a shard name, or this character's (the
--- game's answer, else its shard's); nil when not known.
function F.RealmRegion(realm)
    if realm ~= nil then return shardRegion(realm) end
    return liveRegion() or shardRegion(F.RealmKey())
end

--- The group with its region when known: "EU-PvE" (else "PvE").
function F.RealmGroupKey(realm)
    local g = F.RealmGroup(realm)
    local region = F.RealmRegion(realm)
    if region and g ~= UNKNOWN_REALM then return region .. "-" .. g end
    return g
end

--- One market / one world: realm group and faction, "PvE-Horde". Shards
--- never count. `faction` defaults to yours ("?" when it isn't known).
function F.RealmFactionKey(faction)
    if faction == nil then faction = tryCall(_G.UnitFactionGroup, "player") end
    if type(faction) ~= "string" or faction == "" or isSecretValue(faction) then faction = "?" end
    return F.RealmGroup() .. "-" .. faction
end

--- Same realm group (see F.RealmGroup). A realm that isn't known ("",
--- "Unknown") counts as the same: an alt is never hidden for a realm the
--- game wouldn't name. Two Forever shards of different regions are not.
function F.SameRealm(a, b)
    local ga, gb = F.RealmGroup(a), F.RealmGroup(b)
    if ga == UNKNOWN_REALM or gb == UNKNOWN_REALM then return true end
    if ga ~= gb then return false end
    local ra = shardRegion(a == nil and F.RealmKey() or a)
    local rb = shardRegion(b == nil and F.RealmKey() or b)
    return not (ra and rb and ra ~= rb)
end

--- "Walord Icyhot-CAMWOWUS2Realm5PvE" (or "-PvE" for a character first
--- seen after the game stopped naming realms). Labels this character's
--- account-wide copy. Never ends in "-".
function F.PlayerKey()
    return (F.CharacterName() or "Unknown") .. "-" .. F.RealmKey()
end

local realmEvents = CreateFrame("Frame")
F.RegisterEvents(realmEvents, "ADDON_LOADED", "PLAYER_LOGIN")
realmEvents:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        svLoaded = true
        surnameChecked = true
        pcall(F.RepairSurnameRealm)
    end
    realmCache = nil
end)

------------------------------------------------------------------------- Utils

function F.CopyTable(src)
    if type(src) ~= "table" then return src end
    local out = {}
    for k, v in pairs(src) do
        out[k] = (type(v) == "table") and F.CopyTable(v) or v
    end
    return out
end

-- Deep-merge `src` INTO `dst`, src winning. Returns dst.
function F.MergeInto(dst, src)
    if type(src) ~= "table" then return dst end
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            F.MergeInto(dst[k], v)
        else
            dst[k] = v
        end
    end
    return dst
end

-- Each path's keys, split once. Settings are read many times a second
-- (some windows every frame), and splitting the path on every read made
-- steady garbage. The lists are shared: never change one.
local pathKeys = {}
local function keysOf(path)
    local keys = pathKeys[path]
    if not keys then
        keys = {}
        for key in string.gmatch(path, "[^%.]+") do keys[#keys + 1] = key end
        pathKeys[path] = keys
    end
    return keys
end

-- A path that is one plain key ("enabled") needs no splitting at all.
local function singleKey(path)
    return type(path) == "string" and path ~= "" and not string.find(path, ".", 1, true)
end

-- "quality.thickness" -> walks a nested table.
function F.GetPath(tbl, path)
    if type(tbl) ~= "table" then return nil end
    if singleKey(path) then return tbl[path] end
    local node = tbl
    local keys = keysOf(path)
    for i = 1, #keys do
        if type(node) ~= "table" then return nil end
        node = node[keys[i]]
        if node == nil then return nil end
    end
    return node
end

function F.SetPath(tbl, path, value)
    if singleKey(path) then tbl[path] = value return end
    local keys = keysOf(path)
    local node = tbl
    for i = 1, #keys - 1 do
        if type(node[keys[i]]) ~= "table" then node[keys[i]] = {} end
        node = node[keys[i]]
    end
    node[keys[#keys]] = value
end

function F.ClearPath(tbl, path)
    if type(tbl) ~= "table" then return end
    local keys = keysOf(path)
    local node = tbl
    for i = 1, #keys - 1 do
        node = node[keys[i]]
        if type(node) ~= "table" then return end
    end
    node[keys[#keys]] = nil
end

-- Compare "1.2.10" style strings. Returns 1, 0 or -1.
function F.CompareVersions(a, b)
    local function parts(v)
        local t = {}
        for n in string.gmatch(tostring(v or ""), "%d+") do t[#t + 1] = tonumber(n) end
        return t
    end
    local pa, pb = parts(a), parts(b)
    for i = 1, math.max(#pa, #pb) do
        local x, y = pa[i] or 0, pb[i] or 0
        if x > y then return 1 elseif x < y then return -1 end
    end
    return 0
end

------------------------------------------------------- Chat tab for our lines

-- Which chat tab ForeverForge's own lines go to (YourSin 11-24): core
-- General > CHAT. The tab is kept by NAME (general.chatTab, "" = the main
-- chat) so it survives the tabs being reordered, with its number
-- (general.chatTabIndex) as the fallback when it was renamed. It's looked
-- up on every line - no frame is kept - so a closed tab just means the main
-- chat again.
local CHAT_COMBAT_LOG = 2    -- the Combat Log window: never a target
F.CHAT_TAB_NAME = "ForeverForge"

--- A chat window that's in use (shown or docked): its name, else nil.
local function chatWindowName(i)
    if type(GetChatWindowInfo) ~= "function" then return nil end
    local ok, name, _, _, _, _, _, shown, _, docked = pcall(GetChatWindowInfo, i)
    if not ok or type(name) ~= "string" or name == "" then return nil end
    if not (shown or (docked and docked ~= 0)) then return nil end
    return name
end

local function chatWindowFrame(i)
    local f = _G["ChatFrame" .. i]
    if type(f) == "table" and type(f.AddMessage) == "function" then return f end
    return nil
end

local function chatWindowCount() return tonumber(NUM_CHAT_WINDOWS) or 10 end

--- The open chat window with this name: its number, or nil.
function F.ChatWindowIndex(name)
    if type(name) ~= "string" or name == "" then return nil end
    for i = 1, chatWindowCount() do
        if i ~= CHAT_COMBAT_LOG and chatWindowName(i) == name and chatWindowFrame(i) then return i end
    end
    return nil
end

--- The chat windows a line can go to besides the main one (and never the
--- Combat Log): { { index = 3, name = "Addons" }, ... }, one per name.
function F.ChatWindows()
    local out, seen = {}, {}
    for i = 1, chatWindowCount() do
        local name = chatWindowName(i)
        local f = name and chatWindowFrame(i)
        if f and f ~= DEFAULT_CHAT_FRAME and i ~= CHAT_COMBAT_LOG and not seen[name] then
            seen[name] = true
            out[#out + 1] = { index = i, name = name }
        end
    end
    return out
end

local function chatOutSetting()
    local C = F.Config
    local s = C and C.GetStore and C:GetStore("core")
    if not s then return nil, nil end
    local ok, name = pcall(s.Get, s, "general.chatTab")
    local okI, index = pcall(s.Get, s, "general.chatTabIndex")
    return ok and name or nil, okI and index or nil
end

--- The chat window ForeverForge's lines go to: the tab picked in core
--- General > CHAT while it's still open, else the main chat.
function F.ChatOut()
    local name, index = chatOutSetting()
    if type(name) ~= "string" or name == "" then return DEFAULT_CHAT_FRAME end
    local at = F.ChatWindowIndex(name)
    if at then return chatWindowFrame(at) or DEFAULT_CHAT_FRAME end
    -- Renamed: the same window by its number, while it's still open.
    index = tonumber(index)
    if index and index ~= CHAT_COMBAT_LOG and index >= 1 and index <= chatWindowCount() and chatWindowName(index) then
        return chatWindowFrame(index) or DEFAULT_CHAT_FRAME
    end
    return DEFAULT_CHAT_FRAME
end

--- Send ForeverForge's lines to this tab (nil or "" = the main chat).
function F.SetChatOut(name, index)
    local s = F.Config and F.Config.GetStore and F.Config:GetStore("core")
    if not s then return end
    if type(name) ~= "string" or name == "" then
        s:Set("general.chatTab", "")
        s:Set("general.chatTabIndex", nil)
        return
    end
    s:Set("general.chatTab", name)
    s:Set("general.chatTabIndex", index or F.ChatWindowIndex(name))
end

--- Make (or find) a "ForeverForge" chat tab and send our lines there. Out
--- of combat only, Blizzard's FCF_ calls in a pcall like the setup import's
--- (Core/Setup.lua). Returns true, or nil and "combat" / "full" / "failed".
function F.ChatOutCreateTab()
    if InCombatLockdown and InCombatLockdown() then return nil, "combat" end
    local want = F.CHAT_TAB_NAME
    local at = F.ChatWindowIndex(want)
    if not at then
        if type(FCF_OpenNewWindow) ~= "function" then return nil, "failed" end
        -- A free window first: with none, Blizzard would rename your last tab.
        local free
        for i = CHAT_COMBAT_LOG + 1, chatWindowCount() do
            local f = chatWindowFrame(i)
            if f and not chatWindowName(i) and not f.isDocked then free = i break end
        end
        if not free then return nil, "full" end
        -- true: no Say, Yell or channels in it - just our lines.
        if not pcall(FCF_OpenNewWindow, want, true) then return nil, "failed" end
        at = F.ChatWindowIndex(want)
        if not at then return nil, "failed" end
    end
    F.SetChatOut(want, at)
    return true
end

function F.Print(msg)
    -- The skin's accent: teal in ForeverForge's, Blizzard's gold in its.
    local M = F.Media
    local prefix = (M and M.ccRole) and M.ccRole("accent") or "|cff4FD6D2"
    F.ChatOut():AddMessage(prefix .. "ForeverForge|r " .. tostring(msg))
end
